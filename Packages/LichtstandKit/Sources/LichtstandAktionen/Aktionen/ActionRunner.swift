import Foundation
import LichtstandKit

/// Was der Ablauf von der App braucht: eigene Daten, Sichern und Apple Health. Die Tests setzen hier eine Nachbildung ein.
@MainActor
public protocol ActionHost: AnyObject {
    var clock: Date { get }
    /// `false`, solange beim Start nicht alle Dateien lesbar waren.
    var isFullyLoaded: Bool { get }
    var changes: [ChangeRecord] { get }
    /// Der ungefilterte Stand. Er dient nur zum Ausführen und für den Knopf des Nutzers, nie für eine Antwort nach außen.
    var editable: EditableData { get }
    /// Erledigte Einheiten aller Pläne, auch die nur durch ein Training belegten.
    var allCompletedUnits: Set<UUID> { get }
    func editContext(for changeID: UUID, from source: ChangeRecord.Source) -> EditContext

    func updateChanges(_ change: (inout [ChangeRecord]) -> Void)
    /// Ändert die Daten in der App. Getränke sind nie dabei, die gehen über `enter` und `remove`.
    func apply(_ edits: [Edit])
    /// Kehrt erst zurück, wenn alles auf der Platte steht.
    func saveNow() async throws
    func report(_ problem: String)

    /// Kehrt zurück, sobald das Getränk in Apple Health steht oder auf der Platte liegt, ohne neu zu rechnen.
    func enter(_ drink: LocalValue) async
    /// Ebenso nach dem Löschen. Ist das Getränk schon weg, passiert nichts.
    func remove(_ drink: LocalValue) async throws
    /// Meldet, dass neu zu rechnen ist. Absichtlich ohne `async`: Eine Bestätigung wartet nie auf die Berichte.
    func recalculate()
    /// Schreibt nach Apple Health, beliebig oft mit demselben Ergebnis. `false`: Dort liegt danach sicher nichts von diesem Aufruf.
    func writeMealToHealth(_ meal: MealEntry) async -> Bool
    /// Alle auf einmal, damit von einer Mahlzeit nicht nur ein Teil verschwindet.
    func deleteMealsFromHealth(_ ids: [UUID]) async throws
}

/// Führt Aktionen aus: `running` sichern, ausführen, `applied` sichern. Bricht die App dazwischen ab, bringt `recover` es beim
/// nächsten Start zu Ende. Mahlzeiten und Änderungen an Plänen warten immer auf den Nutzer.
@MainActor
public final class ActionRunner {
    public enum Answer: Equatable, Sendable {
        /// Die Antwort an die KI steht in `reply`.
        case done(ChangeRecord), waiting(ChangeRecord)
        /// Der Text ist ein Satz für Menschen. An eine KI geht nur `ActionFailure.reply`, der eigene Text kann von anderem handeln.
        case failed(String, ActionFailure)
        /// Rückgängig: Der Nutzer hat danach selbst etwas geändert, erst fragen.
        case changedSince
    }

    private unowned let host: any ActionHost
    /// Aktionen laufen nacheinander, sonst rechnete eine mit einem Stand, den die andere gerade ändert.
    private var last: Task<Void, Never>?
    private var lastBasket: Basket?

    public init(host: any ActionHost) { self.host = host }

    // MARK: Aufrufen

    /// `callID`: Kennung des Aufrufs. Kommt derselbe Aufruf noch einmal, läuft er nicht erneut, sondern liefert den Stand von damals.
    /// `asksFirst`: Auch ein einzelner Eintrag fürs Gedächtnis wartet auf den Nutzer. `place`: Das Gespräch, in dessen Korb eine Mahlzeit kommt.
    public func run(_ id: String, _ arguments: JSONValue, from source: ChangeRecord.Source, callID: UUID = UUID(), asksFirst: Bool = false, in place: ChatPlace? = nil) async -> Answer {
        await inOrder { [self] in
            if let earlier = change(callID) { return repeated(earlier, id, source) }
            var record = ChangeRecord(id: callID, date: host.clock, source: source, actionID: id, summary: "", state: .running, arguments: arguments)
            let channel: ActionSpec.Channel = if case .connection = source { .mcp } else { .assistant }
            var context = host.editContext(for: callID, from: source)
            context.asksFirst = asksFirst
            switch ActionEngine.plan(id, arguments, channel: channel, in: context) {
            case .failure(let failure): return .failed(failure.userText, failure)
            case .success(let outcome):
                record.target = outcome.target; record.reply = outcome.reply
                if !outcome.needsConfirmation {
                    let answer = await execute(record, isConfirmed: false)
                    guard answer == .changedSince else { return answer }
                }
                record.arguments = ActionEngine.dated(arguments, outcome, in: context)
                record.state = .waiting; record.summary = outcome.proposal; record.reply = ActionEngine.waiting(outcome.reply)
                var replaced: [ChangeRecord] = []
                if id == "log_meal", let place {
                    record.chat = place.id; record.isConfidential = place.isConfidential ? true : nil
                    replaced = baskets(in: place.id)
                    let new = BasketMeal(outcome.edits, context.calendar)
                    let others = replaced.map { (id: $0.id, meal: (try? plan($0).get()).flatMap { BasketMeal($0.edits, context.calendar) }) }
                    if let failure = place.conflict(new, with: others) { return .failed(failure.userText, failure) }
                    let now = record
                    host.updateChanges { list in
                        for (old, other) in zip(replaced, others) { list.put(old.replaced(bySameMeal: other.meal == new)) }
                        list.put(now)
                    }
                } else { put(record) }
                do { try await host.saveNow() } catch {
                    discard(record.id, restoring: nil)
                    for old in replaced { put(old) }
                    return .failed(Self.unsaved(error), .notSaved)
                }
                return .waiting(record)
            }
        }
    }

    private func repeated(_ earlier: ChangeRecord, _ id: String, _ source: ChangeRecord.Source) -> Answer {
        func failed(_ text: String) -> Answer { .failed(text, .conflict(.both(text))) }
        guard earlier.actionID == id, earlier.source.isSame(as: source) else { return failed("Diese Kennung gehört schon zu einer anderen Änderung.") }
        switch earlier.state {
        case .applied, .undone: return .done(earlier)
        case .waiting: return .waiting(earlier)
        case .running, .declined, .failed, .expired: return failed("„\(earlier.summary)“ \(earlier.state.explanation).")
        }
    }

    /// Der Nutzer stimmt zu. `skipping`: abgewählte Zeilen einer Planänderung. `asDraft`: einen neuen Plan nur sichern, nicht starten.
    /// `meals`: die Lebensmittel, wie der Nutzer sie auf der Prüfseite berichtigt hat. Gerechnet wird mit dem Stand von jetzt.
    public func accept(_ id: UUID, skipping: Set<Int> = [], asDraft: Bool = false, meals: [MealEntry]? = nil) async -> Answer {
        await inOrder { [self] in
            guard var record = change(id), record.state == .waiting else { return .failed("Diese Änderung wartet nicht mehr.", .notFound(.both("Diese Änderung wartet nicht mehr."))) }
            if asDraft, record.actionID == "create_plan", var fields = record.arguments?.fields { fields["active"] = false; record.arguments = .object(fields) }
            if let meals, meals.isEmpty || record.actionID != "log_meal" { return .failed("Ohne Lebensmittel gibt es nichts einzutragen.", .invalid(.both("Ohne Lebensmittel gibt es nichts einzutragen."))) }
            return await execute(record, skipping: skipping, meals: meals, isConfirmed: true)
        }
    }

    public func decline(_ id: UUID) async {
        await inOrder { [self] in
            guard var record = change(id), record.state == .waiting else { return }
            record.state = .declined; record.arguments = nil; record.edits = []; record.note = nil
            put(record)
        }
    }

    /// Der Knopf des Nutzers, wirkt sofort. `force`: auch zurücksetzen, was er danach selbst geändert hat.
    public func undo(_ id: UUID, force: Bool = false) async -> Answer {
        await inOrder { [self] in
            guard let target = change(id) else { return .failed("Diese Änderung gibt es nicht mehr.", .notFound(.both("Diese Änderung gibt es nicht mehr."))) }
            var record = ChangeRecord(id: UUID(), date: host.clock, source: target.source, actionID: "undo_change", summary: "", state: .running,
                                      arguments: ["change_id": .string(id.uuidString)], target: id)
            record.isByUser = true
            return await execute(record, isConfirmed: force)
        }
    }

    /// Vor dem ersten Laden: bringt zu Ende, was beim letzten Mal unterbrochen wurde, und räumt den Verlauf auf.
    /// Fehlt noch eine gesperrte Datei, wartet es bis zum nächsten Laden, sonst stünde „ausgeführt“ ohne den Eintrag da.
    public func recover() async {
        await inOrder { [self] in
            guard host.isFullyLoaded, !host.changes.isEmpty else { return }
            let now = host.clock      // vorher lesen: `updateChanges` hält die Daten der App fest
            host.updateChanges { $0.tidy(now: now) }
            for record in host.changes where record.state == .running {
                guard host.editable.recovery(of: record) != .ask else {
                    var waiting = record
                    waiting.state = .waiting; waiting.note = "Lichtstand wurde beim Ausführen beendet, und danach hat sich etwas geändert."
                    // Dort steht noch die Antwort „ausgeführt“.
                    waiting.reply = ActionEngine.waiting(record.reply ?? .null)
                    if case .success(let outcome) = plan(record) { waiting.summary = outcome.proposal }
                    put(waiting)
                    continue
                }
                _ = await carryOut(record, restoring: nil, isRepeated: true)
            }
        }
    }

    // MARK: Vorschau

    /// Was eine wartende Änderung jetzt täte.
    public func preview(_ record: ChangeRecord, skipping: Set<Int> = []) -> Result<ActionOutcome, ActionFailure> { plan(record, skipping: skipping) }

    /// Die Zeilen einer wartenden Planänderung, `nil` bei anderen Aktionen.
    public func review(_ record: ChangeRecord, skipping: Set<Int> = []) -> PlanReview? {
        guard record.actionID == "change_plan", let arguments = record.arguments else { return nil }
        return try? ActionEngine.review(arguments, skipping: skipping, in: host.editContext(for: record.id, from: record.source)).get()
    }

    /// Die Zeilen eines wartenden Vorschlags fürs Gedächtnis, `nil` bei anderen Aktionen.
    public func memoryReview(_ record: ChangeRecord, skipping: Set<Int> = []) -> MemoryReview? {
        guard record.actionID == "remember", let arguments = record.arguments else { return nil }
        return MemoryReview(arguments, skipping: skipping, in: host.editContext(for: record.id, from: record.source))
    }

    /// Eine Rücknahme rechnet hier mit dem ganzen Stand: Ihr Ziel steht fest, und eine KI bekommt davon nichts zu sehen.
    private func plan(_ record: ChangeRecord, skipping: Set<Int> = []) -> Result<ActionOutcome, ActionFailure> {
        if let target = record.target {
            guard let original = change(target) else { return .failure(.notFound(.both("Diese Änderung gibt es nicht mehr."))) }
            return ActionEngine.undoing(original, in: UndoContext(data: host.editable, completed: host.allCompletedUnits, now: host.clock))
        }
        let channel: ActionSpec.Channel = if case .connection = record.source { .mcp } else { .assistant }
        return ActionEngine.plan(record.actionID, record.arguments ?? [:], channel: channel, skipping: skipping, in: host.editContext(for: record.id, from: record.source))
    }

    // MARK: Korb

    private func baskets(in chat: UUID) -> [ChangeRecord] { host.changes.filter { $0.chat == chat && $0.state == .waiting } }

    /// Was in einem Gespräch darauf wartet, geprüft und eingetragen zu werden.
    public func basket(in chat: UUID) -> Basket? {
        guard let record = baskets(in: chat).first else { return nil }
        // Das Gespräch fragt bei jedem Zeichnen. Solange dieselbe Mahlzeit wartet, ist auch der Korb derselbe.
        if let known = lastBasket, known.record == record { return known }
        let basket = Basket(record, (try? plan(record).get())?.edits ?? [])
        lastBasket = basket
        return basket
    }

    /// Wie es um eine Mahlzeit steht, deren Prüfseite offen ist. Claude kann den Korb inzwischen ersetzt haben, oder das vertrauliche Gespräch ist abgelaufen.
    public func standing(of record: ChangeRecord, slot: MealSlot, date: Date) -> BasketStanding {
        guard let now = change(record.id) else { return record.chat == nil ? .decided : .gone }
        if now.state == .waiting { return .waiting(now) }
        guard now.isReplaced, let chat = record.chat, let new = basket(in: chat) else { return .decided }
        return new.slot == slot && new.day() == DayKey(date) ? .waiting(new.record) : .gone
    }

    // MARK: Ausführen

    /// `changedSince`: Es bräuchte eine Zustimmung, und es gibt keine. Dann ist nichts geschehen.
    private func execute(_ asked: ChangeRecord, skipping: Set<Int> = [], meals: [MealEntry]? = nil, isConfirmed: Bool) async -> Answer {
        var record = asked
        let earlier = change(asked.id)
        // Während des Sicherns kann der Nutzer weiter ändern. Dann gilt der neue Stand, also noch einmal rechnen.
        for _ in 0..<3 {
            let planned = meals.map { .success(ActionEngine.meals($0, in: host.editContext(for: record.id, from: record.source))) } ?? plan(record, skipping: skipping)
            switch planned {
            case .failure(let failure): discard(record.id, restoring: earlier); return .failed(failure.userText, failure)
            case .success(let outcome):
                guard isConfirmed || !outcome.needsConfirmation else { discard(record.id, restoring: earlier); return .changedSince }
                record.summary = outcome.summary; record.edits = outcome.edits
            }
            record.state = .running; record.note = nil
            put(record)
            do { try await host.saveNow() } catch { discard(record.id, restoring: earlier); return .failed(Self.unsaved(error), .notSaved) }
            guard change(record.id) != nil else { return .failed(Self.replaced, .notSaved) }
            // Auch `applied`: Hat der Nutzer das Objekt schon selbst entfernt, bleibt nur, den Verlauf abzuschließen.
            if host.editable.recovery(of: record) != .ask { return await carryOut(record, restoring: earlier, isRepeated: false) }
        }
        discard(record.id, restoring: earlier)
        let text = "Gerade ändert sich zu viel gleichzeitig. Versuch es noch einmal."
        return .failed(text, .conflict(.both(text)))
    }

    /// Ab hier darf jeder Schritt ein zweites Mal laufen.
    private func carryOut(_ asked: ChangeRecord, restoring earlier: ChangeRecord?, isRepeated: Bool) async -> Answer {
        var record = asked
        // Zuerst das, was scheitern kann: Bleibt der Eintrag in Apple Health, bleibt auch hier alles, wie es war.
        do { try await removeFromHealth(record) } catch {
            let text = "Das ließ sich in Apple Health nicht löschen. \(error.localizedDescription)"
            discard(record.id, restoring: earlier)
            host.updateChanges { list in if let i = list.firstIndex(where: { $0.id == record.target }) { list[i].note = text } }
            return .failed(text, .notSaved)
        }
        guard change(record.id) != nil else { return .failed(Self.replaced, .notSaved) }
        let local = record.edits.filter { if case .drink = $0 { false } else { true } }
        if !local.isEmpty { host.apply(local) }
        for edit in record.edits {
            switch edit {
            case .drink(let value, isAdded: true): await host.enter(value)
            case .meal(_, let meal?):
                // Nach einem Abbruch kann der erste Versuch schon geschrieben haben, auch wenn es jetzt nicht mehr geht.
                if await host.writeMealToHealth(meal) || isRepeated { record.mealsInHealth = (record.mealsInHealth ?? []) + [meal.id] }
                else { record.mealsInHealth = record.mealsInHealth ?? [] }
            default: break
            }
        }
        guard change(record.id) != nil else { return .failed(Self.replaced, .notSaved) }
        let now = host.clock
        // Die Daten sind geändert, und auf der Platte steht, was zu tun war. Ab hier stimmt die Bestätigung, auch nach einem Abbruch.
        // Im selben Schritt gemeldet: Wer sie sieht und gleich fragt, bekommt den neuen Stand.
        host.updateChanges { list in list.finish(record); list.tidy(now: now) }
        host.recalculate()
        // Scheitert das, steht auf der Platte noch `running`, und der nächste Start wiederholt den Schritt.
        do { try await host.saveNow() } catch { host.report(Self.unsaved(error)) }
        return change(record.id).map(Answer.done) ?? .failed(Self.replaced, .notSaved)
    }

    private func removeFromHealth(_ record: ChangeRecord) async throws {
        let written = record.target.flatMap(change)?.mealsInHealth
        // Was Apple Health nie angenommen hat, muss dort auch nicht weg. Sonst scheiterte es ohne Schreibrecht für immer.
        let meals = record.edits.compactMap { edit -> UUID? in if case .meal(let before?, nil) = edit { before.id } else { nil } }.filter { written?.contains($0) ?? true }
        if !meals.isEmpty { try await host.deleteMealsFromHealth(meals) }
        for edit in record.edits { if case .drink(let value, isAdded: false) = edit { try await host.remove(value) } }
    }

    // MARK: Hilfen

    private static let replaced = "Inzwischen zeigt Lichtstand andere Daten."
    private static func unsaved(_ error: Error) -> String { "Sichern fehlgeschlagen: \(error.localizedDescription)" }

    /// `nil` auch dann, wenn inzwischen der Demo-Modus wechselte oder alles gelöscht wurde.
    private func change(_ id: UUID) -> ChangeRecord? { host.changes.first { $0.id == id } }
    private func put(_ record: ChangeRecord) { host.updateChanges { $0.put(record) } }
    private func discard(_ id: UUID, restoring old: ChangeRecord?) {
        host.updateChanges { list in if let old { list.put(old) } else { list.removeAll { $0.id == id } } }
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
