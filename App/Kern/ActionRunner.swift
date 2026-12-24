import Foundation
import LichtstandAktionen
import LichtstandKit

/// Führt Aktionen aus: `running` sichern, ausführen, `applied` sichern. Bricht die App dazwischen ab, bringt `recover` es beim
/// nächsten Start zu Ende. Mahlzeiten und Änderungen an Plänen warten immer auf den Nutzer.
@MainActor
final class ActionRunner {
    enum Answer: Equatable {
        case done(ChangeRecord), waiting(ChangeRecord), failed(String)
        /// Rückgängig: Der Nutzer hat danach selbst etwas geändert, erst fragen.
        case changedSince
    }

    private unowned let model: AppModel
    /// Aktionen laufen nacheinander, sonst rechnete eine mit einem Stand, den die andere gerade ändert.
    private var last: Task<Void, Never>?

    init(model: AppModel) { self.model = model }

    // MARK: Aufrufen

    func run(_ id: String, _ arguments: JSONValue, from source: ChangeRecord.Source) async -> Answer {
        await inOrder { [self] in
            var record = ChangeRecord(id: UUID(), date: model.clock, source: source, actionID: id, summary: "", state: .running, arguments: arguments)
            switch plan(record) {
            case .failure(let failure): return .failed(failure.text)
            case .success(let outcome):
                record.summary = outcome.summary; record.target = outcome.target
                guard outcome.needsConfirmation else { return await execute(record) }
                record.state = .waiting; record.summary = outcome.proposal
                put(record)
                do { try await model.saveNow() } catch { discard(record.id, restoring: nil); return .failed(Self.unsaved(error)) }
                return .waiting(record)
            }
        }
    }

    /// Der Nutzer stimmt zu. `skipping`: abgewählte Zeilen einer Planänderung. Gerechnet wird mit dem Stand von jetzt.
    func accept(_ id: UUID, skipping: Set<Int> = []) async -> Answer {
        await inOrder { [self] in
            guard let record = change(id), record.state == .waiting else { return .failed("Diese Änderung wartet nicht mehr.") }
            return await execute(record, skipping: skipping)
        }
    }

    func decline(_ id: UUID) async {
        await inOrder { [self] in
            guard var record = change(id), record.state == .waiting else { return }
            record.state = .declined; record.arguments = nil; record.edits = []; record.note = nil
            put(record)
        }
    }

    /// `force`: auch zurücksetzen, was der Nutzer danach selbst geändert hat.
    func undo(_ id: UUID, force: Bool = false) async -> Answer {
        await inOrder { [self] in
            guard let target = change(id) else { return .failed("Diese Änderung gibt es nicht mehr.") }
            let record = ChangeRecord(id: UUID(), date: model.clock, source: target.source, actionID: "undo_change", summary: "", state: .running,
                                      arguments: ["change_id": .string(id.uuidString)], target: id)
            switch plan(record) {
            case .failure(let failure): return .failed(failure.text)
            case .success(let outcome):
                if outcome.needsConfirmation, !force { return .changedSince }
                return await execute(record)
            }
        }
    }

    /// Vor dem ersten Laden: bringt zu Ende, was beim letzten Mal unterbrochen wurde, und räumt den Verlauf auf.
    func recover() async {
        await inOrder { [self] in
            guard !model.data.changes.isEmpty else { return }
            model.update(\.changes, recompute: false) { $0.tidy(now: Date()) }
            for record in model.data.changes where record.state == .running {
                guard model.data.editable.recovery(of: record) != .ask else {
                    var waiting = record
                    waiting.state = .waiting; waiting.note = "Lichtstand wurde beim Ausführen beendet, und danach hat sich etwas geändert."
                    if case .success(let outcome) = plan(record) { waiting.summary = outcome.proposal }
                    put(waiting)
                    continue
                }
                _ = await carryOut(record)
            }
        }
    }

    // MARK: Vorschau

    /// Was eine wartende Änderung jetzt täte.
    func preview(_ record: ChangeRecord, skipping: Set<Int> = []) -> Result<ActionOutcome, ActionFailure> { plan(record, skipping: skipping) }

    /// Die Zeilen einer wartenden Planänderung, `nil` bei anderen Aktionen.
    func review(_ record: ChangeRecord, skipping: Set<Int> = []) -> PlanReview? {
        guard record.actionID == "change_plan", let arguments = record.arguments else { return nil }
        return try? ActionEngine.review(arguments, skipping: skipping, in: model.editContext(for: record.id, from: record.source)).get()
    }

    private func plan(_ record: ChangeRecord, skipping: Set<Int> = []) -> Result<ActionOutcome, ActionFailure> {
        let context = model.editContext(for: record.id, from: record.source)
        if let target = record.target {
            guard let original = change(target) else { return .failure(.notFound("Diese Änderung gibt es nicht mehr.")) }
            return ActionEngine.undoing(original, in: context)
        }
        let channel: ActionSpec.Channel = if case .connection = record.source { .mcp } else { .assistant }
        return ActionEngine.plan(record.actionID, record.arguments ?? [:], channel: channel, skipping: skipping, in: context)
    }

    // MARK: Ausführen

    private func execute(_ asked: ChangeRecord, skipping: Set<Int> = []) async -> Answer {
        var record = asked
        let waiting = change(asked.id)
        // Während des Sicherns kann der Nutzer weiter ändern. Dann gilt der neue Stand, also noch einmal rechnen.
        for _ in 0..<3 {
            switch plan(record, skipping: skipping) {
            case .failure(let failure): discard(record.id, restoring: waiting); return .failed(failure.text)
            case .success(let outcome): record.summary = outcome.summary; record.edits = outcome.edits
            }
            record.state = .running; record.note = nil
            put(record)
            do { try await model.saveNow() } catch { discard(record.id, restoring: waiting); return .failed(Self.unsaved(error)) }
            guard change(record.id) != nil else { return .failed(Self.replaced) }
            if model.data.editable.recovery(of: record) == .execute { return await carryOut(record) }
        }
        discard(record.id, restoring: waiting)
        return .failed("Gerade ändert sich zu viel gleichzeitig. Versuch es noch einmal.")
    }

    /// Ab hier darf jeder Schritt ein zweites Mal laufen.
    private func carryOut(_ record: ChangeRecord) async -> Answer {
        // Zuerst das, was scheitern kann: Bleibt der Eintrag in Apple Health, bleibt auch hier alles, wie es war.
        do { for edit in record.edits { try await removeFromHealth(edit) } } catch {
            let text = "Das ließ sich in Apple Health nicht löschen. \(error.localizedDescription)"
            model.update(\.changes, recompute: false) { list in
                list.removeAll { $0.id == record.id }
                if let i = list.firstIndex(where: { $0.id == record.target }) { list[i].note = text }
            }
            return .failed(text)
        }
        guard change(record.id) != nil else { return .failed(Self.replaced) }
        let local = record.edits.filter { if case .drink = $0 { false } else { true } }
        if !local.isEmpty { model.update(\.editable, recompute: model.phase != .loading) { data in for edit in local { data.apply(edit) } } }
        for edit in record.edits { await addToHealth(edit) }
        guard change(record.id) != nil else { return .failed(Self.replaced) }
        model.update(\.changes, recompute: false) { list in list.finish(record); list.tidy(now: Date()) }
        // Scheitert das, steht auf der Platte noch `running`, und der nächste Start wiederholt den Schritt.
        do { try await model.saveNow() } catch { model.notice = Self.unsaved(error) }
        return change(record.id).map(Answer.done) ?? .failed(Self.replaced)
    }

    private func removeFromHealth(_ edit: Edit) async throws {
        switch edit {
        case .drink(let value, isAdded: false): try await model.remove(value)
        case .meal(let before?, nil) where !model.data.settings.demoMode: try await model.health.deleteMeal(before.id)
        default: break
        }
    }

    private func addToHealth(_ edit: Edit) async {
        switch edit {
        case .drink(let value, isAdded: true): await model.enter(value)
        case .meal(_, let after?) where !model.data.settings.demoMode:
            do { try await model.health.saveMeal(after, isRepeatable: true) } catch { model.reportUnsynced("Die Mahlzeit", error) }
        default: break
        }
    }

    // MARK: Hilfen

    private static let replaced = "Inzwischen zeigt Lichtstand andere Daten."
    private static func unsaved(_ error: Error) -> String { "Sichern fehlgeschlagen: \(error.localizedDescription)" }

    /// `nil` auch dann, wenn inzwischen der Demo-Modus wechselte oder alles gelöscht wurde.
    private func change(_ id: UUID) -> ChangeRecord? { model.data.changes.first { $0.id == id } }
    private func put(_ record: ChangeRecord) { model.update(\.changes, recompute: false) { $0.put(record) } }
    private func discard(_ id: UUID, restoring old: ChangeRecord?) {
        model.update(\.changes, recompute: false) { list in if let old { list.put(old) } else { list.removeAll { $0.id == id } } }
    }

    private func inOrder<Value: Sendable>(_ work: @escaping @MainActor () async -> Value) async -> Value {
        let before = last
        let task = Task { @MainActor in
            await before?.value
            return await work()
        }
        last = Task { _ = await task.value }
        return await task.value
    }
}
