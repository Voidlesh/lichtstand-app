import Foundation
import LichtstandKit
import Observation

/// Holt ab, was verbundene KIs ändern möchten, lässt `ActionRunner` entscheiden und meldet das Ergebnis. Alles läuft nacheinander, auch
/// die Rückfrage vor „Übernehmen“: So trifft nie ein Übernehmen auf eine Rücknahme, die gerade ankommt.
@MainActor @Observable
public final class ChangeInbox {
    /// Was ein Durchgang gebracht hat, für die Mitteilung. Ohne Inhalt.
    public struct Arrivals: Sendable, Equatable { public internal(set) var applied: [ChangeRecord] = [], waiting: [ChangeRecord] = [] }

    /// Warum das letzte Abholen oder Melden nicht ging.
    public private(set) var problem: ServerProblem?

    @ObservationIgnored private let engine: SyncEngine
    @ObservationIgnored private let runner: ActionRunner
    @ObservationIgnored private let host: any ActionHost
    @ObservationIgnored private let arrived: @MainActor (Arrivals) -> Void
    @ObservationIgnored private var last: Task<Void, Never>?
    @ObservationIgnored private var queued: Round?
    /// Ein Durchgang und wie viele auf ihn warten.
    private final class Round { var task: Task<Void, Never>?, waiting = 0 }

    public init(engine: SyncEngine, runner: ActionRunner, host: any ActionHost, arrived: @escaping @MainActor (Arrivals) -> Void = { _ in }) {
        self.engine = engine; self.runner = runner; self.host = host; self.arrived = arrived
    }

    // MARK: Anlässe

    /// Holt und meldet, was offen ist. Wer dazukommt, bevor ein Durchgang begonnen hat, wartet auf denselben.
    public func run() async {
        let next = queued ?? Round()
        if queued == nil {
            let before = last
            let task = Task {
                await before?.value
                if queued === next { queued = nil }
                await round()
            }
            next.task = task; queued = next; last = task
        }
        next.waiting += 1
        let task = next.task
        // Nimmt iOS die Laufzeit zurück, endet das Warten auf das Netz, sofern sonst niemand wartet. Eine begonnene Änderung läuft in `ActionRunner` zu Ende.
        await withTaskCancellationHandler { await task?.value } onCancel: { Task { @MainActor in self.leave(next) } }
    }
    private func leave(_ round: Round) {
        round.waiting -= 1
        guard round.waiting == 0 else { return }
        // Wer jetzt dazukommt, bekommt einen eigenen Durchgang.
        if queued === round { queued = nil }
        round.task?.cancel()
    }

    /// Wirkt ohne Netz: Karten ohne Recht verschwinden sofort.
    public func sweep() async { if !engine.isBlocked { await runner.closeForbidden() } }

    /// Vor dem Übernehmen: Verbindung, Rechte und Rücknahmen frisch vom Server. Ein Text heißt, dass nichts übernommen wird.
    public func clearance() async -> String? {
        let before = last
        let task = Task { () -> String? in
            await before?.value
            guard !engine.isBlocked else { return "Gerade zeigt Lichtstand andere Daten." }
            do {
                try await engine.refreshConnections()
                await runner.closeForbidden()
                do { try await take() } catch let found as ServerProblem where [.mcpOff, .syncOff, .blocked, .noConsent].contains(found.code) {}
                guard !engine.isBlocked else { return "Gerade zeigt Lichtstand andere Daten." }
                return nil
            } catch let found as ServerProblem {
                return "Noch nicht übernommen. \(found.copyText()) Vorher fragt Lichtstand den Server, ob der Vorschlag noch gilt."
            } catch { return "Noch nicht übernommen. Versuche es noch einmal." }
        }
        last = Task { _ = await task.value }
        return await task.value
    }

    // MARK: Ablauf

    private func round() async {
        guard !engine.isBlocked, host.isFullyLoaded, engine.state.connections != nil else { return }
        await runner.closeForbidden()
        do {
            try await report()
            if engine.hasWriters { try await take() }
            problem = nil
        } catch let found as ServerProblem { problem = found.code == .noConsent ? nil : found } catch {}      // abgebrochen
    }

    /// Bis nichts Neues mehr kommt. Der Server nennt höchstens 50 auf einmal und jede so lange, bis sie gemeldet ist.
    private func take() async throws {
        var handled: Set<UUID> = [], arrivals = Arrivals()
        defer { if arrivals != Arrivals() { arrived(arrivals) } }
        while engine.hasWriters {
            guard let list = try await engine.session.perform(.changes)?["changes"]?.items else { throw ServerProblem(.unavailable) }
            let new = list.compactMap(IncomingChange.init).filter { handled.insert($0.id).inserted }
            guard !new.isEmpty else { return }
            // Mit dieser Liste entscheidet `receive`. Ein Entzug auf diesem iPhone gilt schon vorher.
            try await engine.refreshConnections()
            for change in new {
                guard !engine.isBlocked else { return }
                let isKnown = host.changes.contains { $0.id == change.id }
                switch await runner.receive(change, name: engine.connection(change.connection)?.who.title ?? AIService.unknownName) {
                case .later: continue
                case .closed(let result): try await send(result, for: change.id)
                case .logged(let record):
                    if !isKnown { if record.state == .waiting { arrivals.waiting.append(record) } else { arrivals.applied.append(record) } }
                    try await report()
                }
            }
        }
    }

    /// Meldet jeden Zustand, den der Server noch nicht kennt, die ältesten zuerst.
    private func report() async throws {
        func open(_ record: ChangeRecord) -> ChangeReport? {
            guard case .connection(let id, _) = record.source, engine.connection(id) != nil, let result = ChangeReport(record) else { return nil }
            return record.outside?.reported == result.state.rawValue ? nil : result
        }
        let ids = host.changes.filter { open($0) != nil }.sorted { $0.date < $1.date }.map(\.id)
        guard !ids.isEmpty else { return }
        // Erst steht es auf der Platte, dann erfährt es der Server. Umgekehrt fragte die App nach einem Absturz noch einmal nach Erledigtem.
        do { try await host.saveNow() } catch { throw ServerProblem(.notSaved) }
        for id in ids {
            guard let record = host.changes.first(where: { $0.id == id }), let result = open(record) else { continue }
            try await send(result, for: id)
        }
    }

    private func send(_ result: ChangeReport, for id: UUID) async throws {
        // Inzwischen Beispieldaten: Was dort steht, sagt nichts über die eigenen.
        guard !engine.isBlocked else { throw ServerProblem(.noConsent) }
        do {
            try await engine.session.perform(.reportChange(id, result))
            await runner.noteReported(result, for: id, isGone: false)
        } catch let found as ServerProblem where [.notFound, .changeClosed, .invalidRequest].contains(found.code) {
            // Ein zweiter Versuch bekäme dieselbe Antwort.
            await runner.noteReported(result, for: id, isGone: found.code != .invalidRequest)
        }
    }
}
