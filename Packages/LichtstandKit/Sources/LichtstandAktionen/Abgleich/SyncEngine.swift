import Foundation
import LichtstandKit
import Observation

/// Was der Abgleich von der App braucht.
public struct SyncHost: Sendable {
    /// Beispieldaten oder noch nicht geladen: Dann geht gar nichts hinaus, auch kein Löschen.
    var isBlocked: @MainActor @Sendable () -> Bool
    /// Werte von jetzt, mit allem Eingetragenen. `nil`, wenn Apple Health sich nicht lesen ließ: Ein leerer Stand ersetzt nie einen guten.
    var values: @MainActor @Sendable () async throws -> ReadContext?
    var save: @MainActor @Sendable (SyncState) -> Void
    var now: @Sendable () -> Date, sleep: @Sendable (Duration) async throws -> Void

    public init(isBlocked: @escaping @MainActor @Sendable () -> Bool, values: @escaping @MainActor @Sendable () async throws -> ReadContext?, save: @escaping @MainActor @Sendable (SyncState) -> Void,
                now: @escaping @Sendable () -> Date = { Date() }, sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }) {
        self.isBlocked = isBlocked; self.values = values; self.save = save; self.now = now; self.sleep = sleep
    }
}

/// Hält die Kopie der freigegebenen Bereiche auf dem Server aktuell und löscht, was nicht mehr freigegeben ist.
/// Alles läuft nacheinander in `pass`: So kann kein verspätetes Löschen eine neue Freigabe treffen.
@MainActor @Observable
public final class SyncEngine {
    public private(set) var state: SyncState
    /// Warum die letzte Übertragung oder Löschung nicht ging.
    public private(set) var problem: ServerProblem?
    public private(set) var isWorking = false
    /// Aus der letzten Antwort des Servers. `nil`: noch nicht gefragt.
    public private(set) var account: AccountState?
    public private(set) var connectionProblem: ServerProblem?
    public private(set) var isLoadingConnections = false

    @ObservationIgnored let session: ServerSession
    @ObservationIgnored private let host: SyncHost
    @ObservationIgnored private var wanted = 0
    @ObservationIgnored private var finished = 0
    @ObservationIgnored private var failures = 0
    /// Zählt „Alles löschen“. Was davor begann, schreibt danach nichts mehr.
    @ObservationIgnored private var round = 0
    /// Zählt getrennte Verbindungen und entfernte Bereiche.
    @ObservationIgnored private var removals = 0
    @ObservationIgnored private var current: Task<Void, Never>?
    @ObservationIgnored private var pause: Task<Void, Never>?
    @ObservationIgnored private var upload: Task<Void, any Error>?
    /// Freigaben, mit denen der gerade gesendete Inhalt entstand. Ändern sie sich, geht er nicht mehr hinaus.
    @ObservationIgnored private var basis: [ShareArea] = []

    public init(session: ServerSession, state: SyncState = SyncState(), host: SyncHost) { self.session = session; self.state = state; self.host = host }

    /// Letzte Frage vor dem Senden, siehe `ServerSession`.
    public func allows(_ call: ServerCall) -> Bool {
        guard state.hasConsent, !state.isStopping, !host.isBlocked() else { return false }
        guard let area = call.area else { return true }
        return state[area]?.phase == .on && state.shared == basis
    }

    private func change(_ change: (inout SyncState) -> Void) {
        var next = state
        change(&next)
        guard next != state else { return }
        state = next; host.save(next)
    }

    // MARK: Freigeben

    public func giveConsent() { if !state.isStopping { change { $0.hasConsent = true } } }

    /// Ein Bereich, dessen Kopie gerade gelöscht wird, lässt sich erst danach wieder freigeben.
    public func mayShare(_ area: ShareArea) -> Bool { !state.isStopping && state[area]?.phase != .deleting }

    public func share(_ areas: [ShareArea]) {
        guard state.hasConsent else { return }
        change { for area in areas where mayShare(area) && $0[area]?.phase != .on { $0[area] = SyncState.Area() } }
        start()
    }

    /// Wirkt hier sofort. Auf dem Server gilt es, sobald `state` den Bereich nicht mehr nennt.
    public func stopSharing(_ area: ShareArea) {
        guard let phase = state[area]?.phase, phase != .deleting else { return }
        // Was der Server selbst beendet hat, liegt dort nicht mehr. Doch dann stimmt vielleicht sein Stand nicht mit unserem überein: lieber einmal zu viel löschen.
        change { $0[area]?.phase = .deleting }
        upload?.cancel()
        start()
    }

    /// Beendet alles: Kopie löschen, jede Verbindung trennen, Zustimmung vergessen.
    public func stopEverything() {
        change { $0.isStopping = true; $0.hasConsent = false }
        upload?.cancel(); pause?.cancel()
        start()
    }

    /// Nach dem Löschen des ganzen Kontos. Der Server hat dann nichts mehr.
    public func forget() {
        round += 1
        upload?.cancel(); pause?.cancel()
        change { $0 = SyncState() }
        problem = nil; connectionProblem = nil; account = nil; failures = 0
    }

    /// Nach einem neuen Einladungscode: Nummern und Verbindungen gehörten zum alten Konto, die Auswahl bleibt.
    public func startOver() {
        round += 1
        upload?.cancel()
        change { state in
            let areas = state.shared, hadConsent = state.hasConsent
            state = SyncState(); state.hasConsent = hadConsent
            for area in areas { state[area] = SyncState.Area() }
        }
        problem = nil; connectionProblem = nil; account = nil; failures = 0
        start()
    }

    // MARK: Verbindungen

    public func loadConnections() async {
        guard !isLoadingConnections, !host.isBlocked() else { return }
        isLoadingConnections = true; defer { isLoadingConnections = false }
        do { try await fetchConnections(); connectionProblem = nil } catch { if let problem = error as? ServerProblem { connectionProblem = problem } }
    }

    private func fetchConnections() async throws {
        let started = round
        var list: [JSONValue]?, before = 0
        // Eine Liste von vor dem Trennen nennt die getrennte Verbindung noch.
        repeat { before = removals; list = try await session.perform(.connections)?["connections"]?.items } while before != removals && started == round
        guard started == round else { return }
        guard let list else { throw ServerProblem(.unavailable) }
        let found = list.compactMap(AIConnection.init)
        change {
            $0.connections = found
            // Mit demselben Programm neu verbunden: Dessen Zustimmung gilt wieder.
            $0.revocations.subtract(found.map(\.clientID))
        }
    }

    /// Ändert die Rechte. Schlägt es fehl, bleibt der alte Stand sichtbar.
    public func change(_ connection: AIConnection, to areas: [ShareArea]) async throws {
        guard !host.isBlocked() else { throw ServerProblem(.noConsent) }
        guard !areas.isEmpty else { throw ServerProblem(.invalidRequest) }
        do { try await session.perform(.changeConnection(connection, areas)) } catch let problem as ServerProblem where problem.code == .notFound {
            change { $0.connections?.removeAll { $0.id == connection.id } }
            throw problem
        }
        change { state in if let i = state.connections?.firstIndex(where: { $0.id == connection.id }) { state.connections?[i].areas = areas } }
    }

    public func disconnect(_ connection: AIConnection) {
        change { $0.leaving.insert(connection.id) }
        start()
    }

    // MARK: Ablauf

    /// Es gibt vielleicht neue Werte. Schnelle Änderungen hintereinander werden zusammengefasst.
    public func changed(after delay: Duration = .seconds(10)) {
        guard state.hasWork, !host.isBlocked() else { return }
        pause?.cancel()
        pause = Task { [weak self, host] in
            try? await host.sleep(delay)
            if !Task.isCancelled { self?.start() }
        }
    }

    private func start() { Task { await run() } }

    /// Überträgt und löscht, was offen ist, und kehrt danach zurück. Läuft schon etwas, folgt danach genau ein weiterer Durchgang.
    public func run() async {
        wanted += 1
        if current == nil {
            pause?.cancel()
            current = Task {
                while finished < wanted { let goal = wanted; await pass(); finished = goal }
                current = nil
            }
        }
        await current?.value
    }

    private func pass() async {
        guard !host.isBlocked(), state.hasWork else { if !state.hasWork { problem = nil }; return }
        let started = round
        isWorking = true; defer { isWorking = false }
        do {
            try await delete()
            let left = try await transfer()
            guard started == round else { return }
            problem = left; failures = 0
        } catch let found as ServerProblem {
            // Zurückgezogen, während etwas unterwegs war. Der nächste Durchgang räumt auf.
            guard started == round, found.code != .noConsent else { return }
            problem = found
            guard found.isPassing else { return }
            failures += 1
            changed(after: .seconds(min(60 << min(failures - 1, 4), 900)))
        } catch {}      // abgebrochen
    }

    /// Drei Versuche mit wachsendem Abstand.
    @discardableResult private func trying<Value: Sendable>(_ work: () async throws -> Value) async throws -> Value {
        for wait in [2, 8] {
            do { return try await work() } catch let problem as ServerProblem where problem.isPassing { try await host.sleep(.seconds(wait)) }
            // Beim Warten kann der Demo-Modus begonnen haben.
            if host.isBlocked() { throw ServerProblem(.noConsent) }
        }
        return try await work()
    }

    // MARK: Löschen

    private func delete() async throws {
        let started = round
        if state.isStopping {
            // Die Liste nennt die Programme, deren Zustimmung danach zu widerrufen ist. Fehlt sie, zählt der letzte bekannte Stand.
            try? await fetchConnections()
            let clients = (state.connections ?? []).map(\.clientID)
            try await trying { try await session.perform(.deleteCopy) }
            guard started == round else { return }
            let revocations = state.revocations.union(clients)
            change { $0 = SyncState(); $0.connections = []; $0.revocations = revocations }
        }
        while let area = state.deleting.first {
            try await trying { try await session.perform(.deleteArea(area)) }
            guard started == round else { return }
            removals += 1
            change { state in
                state[area] = nil
                // Der Server nimmt den Bereich auch aus den Rechten jeder Verbindung.
                for i in (state.connections ?? []).indices { state.connections?[i].areas.removeAll { $0 == area } }
            }
        }
        while let id = state.leaving.min() {
            if let call = ServerCall.deleteConnection(id) {
                try await trying { do { try await session.perform(call) } catch let problem as ServerProblem where problem.code == .notFound {} }
            }
            guard started == round else { return }
            removals += 1
            change { state in
                state.leaving.remove(id)
                let client = state.connections?.first { $0.id == id }?.clientID
                state.connections?.removeAll { $0.id == id }
                if let client, state.connections?.contains(where: { $0.clientID == client }) != true { state.revocations.insert(client) }
            }
        }
        // Getrennt ist die KI schon. Der Widerruf räumt nur auf und hält deshalb nichts auf.
        for client in state.revocations.sorted() {
            guard let call = ServerCall.revokeClient(client) else { change { $0.revocations.remove(client) }; continue }
            guard let (status, _) = try? await session.authorized(call) else { return }
            guard started == round else { return }
            if status < 500, status != 401, status != 429 { change { $0.revocations.remove(client) } }
        }
    }

    // MARK: Übertragen

    /// Kehrt mit dem Grund zurück, wenn einzelne Bereiche nicht gingen.
    private func transfer() async throws -> ServerProblem? {
        let started = round, areas = state.shared
        guard state.hasConsent, !areas.isEmpty else { return nil }
        if areas.contains(where: { state[$0]?.sharing == nil }) {
            let account = try await trying { try await session.account() }
            guard started == round else { return nil }
            self.account = account
            guard account.hasSync else { throw ServerProblem(.syncOff) }
            // Nur wer noch keine Nummer hat, bekommt eine. Eine neue Nummer für eine alte Freigabe hieße, ein Ende zu übergehen.
            change { state in for area in areas where state[area]?.phase == .on && state[area]?.sharing == nil { state[area]?.sharing = account.sharing[area.rawValue] } }
        }
        guard var values = try await host.values(), started == round, state.shared == areas else { return nil }
        values.shared = Set(areas)
        basis = areas
        let context = values
        let contents = await Task.detached(priority: .utility) { areas.map { area in (area: area, data: AreaExport.data(area, in: context)) } }.value
        var left: ServerProblem?
        // Das biologische Alter zuerst: Endet das Journal, stehen dort sonst noch Alkohol und Rauchen.
        for (area, data) in contents.sorted(by: { $0.area == .body && $1.area != .body }) {
            guard started == round, state.shared == areas else { return left }
            let mark = SyncState.mark(data)
            guard state.needsUpload(area, mark, now: host.now()) else {
                if state[area]?.refused == mark { left = ServerProblem(.areaTooLarge) }
                continue
            }
            guard let sharing = state[area]?.sharing, let call = ServerCall.putArea(area, data, sharing: sharing) else { throw ServerProblem(.unavailable) }
            do {
                try await trying {
                    let task = Task { [session] in _ = try await session.perform(call) }
                    upload = task; defer { upload = nil }
                    try await task.value
                }
                guard started == round else { return nil }
                change { $0[area]?.sent = mark; $0[area]?.sentAt = host.now(); $0[area]?.refused = nil }
            } catch let problem as ServerProblem where problem.code == .sharingStopped {
                guard started == round else { return nil }
                change { if $0[area]?.phase == .on { $0[area]?.phase = .ended } }
                left = problem
                // Der Rest entstand noch mit dieser Freigabe. Ein neuer Durchgang rechnet ohne sie.
                start()
                return left
            } catch let problem as ServerProblem where problem.code == .areaTooLarge {
                change { $0[area]?.refused = mark }
                left = problem
            }
        }
        return left
    }
}
