import Foundation
import Testing
@testable import LichtstandAktionen
@testable import LichtstandKit

/// Unser Server im Kleinen: Kopie, Nummern der Freigaben, Verbindungen und ein laufendes Verbinden.
final class CopyServer: ServerTransport, TokenStore, @unchecked Sendable {
    typealias Kind = ServerCall.Kind
    private let lock = NSLock()
    private var token: ServerToken?
    private(set) var calls: [ServerCall] = []
    var areas: [String: JSONValue] = [:], numbers: [String: Int] = [:], hasSync = true
    var connections: [[String: JSONValue]] = [], revoked: [String] = []
    /// Nächste Antworten dieser Art statt der normalen: Status und Code, 0 heißt ohne Netz.
    var refusals: [Kind: [(Int, String)]] = [:]
    /// So oft wirkt eine Anfrage dieser Art, und nur ihre Antwort geht verloren.
    var lostReplies: [Kind: Int] = [:]
    var pairing: JSONValue = ["state": "open"], number = 42
    /// Was verbundene KIs abgegeben haben, der gemeldete Zustand dazu und jede Meldung.
    var changes: [[String: JSONValue]] = [], states: [String: String] = [:], reports: [(id: String, state: String, reason: String?)] = []
    /// Was in einem früheren Konto liegt. Mit einem neuen Code kommt niemand mehr heran.
    var left: [(areas: [String: JSONValue], connections: [[String: JSONValue]])] = [], isRefreshRefused = false, isLocked = false
    /// Läuft vor jeder Antwort dieser Art.
    var before: [Kind: @Sendable () async -> Void] = [:]

    init() { token = ServerToken(["access_token": "a", "refresh_token": "r", "expires_in": 3600], now: Date()); token?.signIn = "konto" }
    func read() throws -> ServerToken? { if isLocked { throw CocoaError(.fileReadNoPermission) }; return lock.withLock { token } }
    func markSetUp() { lock.withLock { token?.hadCopy = true } }
    /// `hadCopy`: Mit dieser Anmeldung war schon eine eigene KI eingerichtet. `nil` lässt stehen, was die App sich gemerkt hat.
    func expire(hadCopy: Bool? = true) { lock.withLock { token?.isExpired = true; if let hadCopy { token?.hadCopy = hadCopy } } }
    func save(_ token: ServerToken) throws { lock.withLock { self.token = token } }
    func delete() throws { lock.withLock { token = nil } }
    var kinds: [Kind] { lock.withLock { calls.map(\.kind) } }
    func count(_ kind: Kind) -> Int { kinds.filter { $0 == kind }.count }

    func send(_ request: ServerRequest) async throws -> ServerResponse {
        let call = request.call
        let (wait, refusal) = lock.withLock { () -> ((@Sendable () async -> Void)?, (Int, String)?) in
            calls.append(call)
            let next = refusals[call.kind]?.first
            if next != nil { refusals[call.kind]?.removeFirst() }
            return (before[call.kind], next)
        }
        await wait?()
        try Task.checkCancellation()
        if let refusal {
            if refusal.0 == 0 { throw ServerProblem(.offline) }
            return Self.reply(refusal.0, ["type": "error", "code": .string(refusal.1)])
        }
        let (status, body, isLost) = lock.withLock { () -> (Int, JSONValue?, Bool) in
            let (status, body) = answer(call), left = lostReplies[call.kind] ?? 0
            if left > 0 { lostReplies[call.kind] = left - 1 }
            return (status, body, left > 0)
        }
        if isLost { throw ServerProblem(.interrupted) }
        return Self.reply(status, body)
    }
    private static func reply(_ status: Int, _ body: JSONValue?) -> ServerResponse { ServerResponse(status: status, body: pieces(body?.encoded() ?? Data())) }
    private func refuse(_ status: Int, _ code: String) -> (Int, JSONValue?) { (status, ["type": "error", "code": .string(code)]) }

    private func target(of change: [String: JSONValue]) -> [String: JSONValue]? {
        change["args"]?["change_id"]?.text.flatMap { id in changes.first { $0["id"]?.text?.hasPrefix(id.lowercased()) == true } }
    }
    private func isAllowed(_ change: [String: JSONValue]) -> Bool {
        let original = change["action"]?.text == "undo_change" ? target(of: change) ?? [:] : change
        guard case .area(let area)? = ActionCatalog.find(original["action"]?.text ?? "")?.access else { return true }
        return connections.first { $0["id"] == change["connection_id"] }?["write_areas"]?.items?.contains(.string(area.rawValue)) == true
    }
    /// Wie der echte Server: Offenes ohne Recht gilt als verworfen, mit der Verbindung verschwindet alles von ihr.
    private func discard() {
        changes.removeAll { change in !connections.contains { $0["id"] == change["connection_id"] } }
        for change in changes where !isAllowed(change) { if let id = change["id"]?.text, [nil, "needs_confirmation"].contains(states[id]) { states[id] = "discarded" } }
    }

    private func answer(_ call: ServerCall) -> (Int, JSONValue?) {
        let last = String(call.path.split(separator: "/").last ?? "")
        switch call.kind {
        case .account:
            let sharing = Dictionary(uniqueKeysWithValues: ShareArea.allCases.map { ($0.rawValue, JSONValue.number(Double(numbers[$0.rawValue] ?? 1))) })
            return (200, ["features": ["ai": true, "sync": .bool(hasSync), "mcp_read": true, "mcp_write": true], "models": [], "quota": ["used": 0, "resets_at": "2026-06-21T22:00:00Z"], "photos_left": 1, "sharing": .object(sharing)])
        case .putArea:
            guard let area = ShareArea(rawValue: last), let data = call.content?["data"], AreaExport.isValid(data, for: area) else { return refuse(400, "invalid_request") }
            guard call.content?["sharing"]?.int == numbers[last] ?? 1 else { return refuse(409, "sharing_stopped") }
            areas[last] = call.content?["data"]
            return (204, nil)
        case .deleteArea: 
            areas[last] = nil; numbers[last, default: 1] += 1
            for i in connections.indices { for key in ["areas", "write_areas"] { connections[i][key] = .array((connections[i][key]?.items ?? []).filter { $0.text != last }) } }
            discard(); return (204, nil)
        case .deleteCopy: areas = [:]; connections = []; discard(); for area in ShareArea.allCases { numbers[area.rawValue, default: 1] += 1 }; return (204, nil)
        case .connections: return (200, ["connections": .array(connections.map { .object($0) })])
        case .deleteConnection: connections.removeAll { $0["id"]?.text == last }; discard(); return (204, nil)
        case .changeConnection:
            guard let i = connections.firstIndex(where: { $0["id"]?.text == last }) else { return refuse(404, "not_found") }
            connections[i]["areas"] = call.content?["areas"]; connections[i]["write_areas"] = call.content?["write_areas"]; discard(); return (204, nil)
        case .changes: return (200, ["changes": .array(changes.filter { states[$0["id"]?.text ?? ""] == nil && isAllowed($0) }.prefix(50).map { .object($0) })])
        // Wie der echte Server: Was abgeschlossen ist, bleibt es. Dieselbe Meldung noch einmal ist in Ordnung.
        case .reportChange:
            guard let change = changes.first(where: { $0["id"]?.text == last }), let state = call.content?["state"]?.text else { return refuse(404, "not_found") }
            reports.append((last, state, call.content?["reason"]?.text))
            let now = states[last] ?? "waiting", isUndo = change["action"]?.text == "undo_change"
            if now == state { return (204, nil) }
            let mayFollow = switch state {
            case "needs_confirmation": now == "waiting"
            case "applied", "rejected": ["waiting", "needs_confirmation", "discarded", "expired"].contains(now)
            default: now != "rejected" && !isUndo
            }
            guard mayFollow else { return refuse(409, "change_closed") }
            states[last] = state
            if isUndo, state == "applied", let target = target(of: change)?["id"]?.text, states[target] != "rejected" { states[target] = "undone" }
            return (204, nil)
        case .revokeClient: revoked.append(String(call.path.split(separator: "=").last ?? "")); return (204, nil)
        case .newPairing: pairing = ["state": "open"]; return (200, ["code": "ABCD-EFGH", "expires_at": "2026-06-17T17:10:00Z"])
        case .pairing: return (200, pairing)
        case .confirmPairing:
            guard pairing["state"]?.text == "claimed" else { return refuse(409, "not_ready") }
            guard call.content?["number"]?.int == number else { pairing = ["state": "denied", "reason": "wrong_number"]; return refuse(403, "wrong_number") }
            pairing = pairing.with("state", "confirmed"); return (200, ["authorization_id": "auth-1"])
        case .authorization: return (200, ["client": ["name": "x"]])
        case .consentToClient: return (200, ["redirect_url": "https://claude.ai/api/mcp/auth_callback?code=c"])
        // Wie der echte Server: Erlauben geht nur einmal. Dieselbe KI behält ihre Kennung und bekommt einen neuen Beginn.
        case .approvePairing:
            guard pairing["state"]?.text == "confirmed" else { return refuse(409, "not_ready") }
            pairing = pairing.with("state", "approved")
            var new = connection(1, call.content?["areas"]); new["created_at"] = "2026-06-17T17:05:00.123456+00:00"; new["write_areas"] = call.content?["write_areas"]
            connections.removeAll { $0["id"] == new["id"] }; connections.append(new); return (204, nil)
        // Steht die Verbindung schon, ändert Ablehnen nichts mehr.
        case .denyPairing: if pairing["state"]?.text != "approved" { pairing = ["state": "denied", "reason": "denied"] }; return (204, nil)
        case .signUp:
            left.append((areas, connections)); areas = [:]; connections = []; numbers = [:]
            return (200, ["access_token": "neu", "refresh_token": "neu", "expires_in": 3600])
        case .refresh: return isRefreshRefused ? refuse(400, "invalid_grant") : (200, ["access_token": "b", "refresh_token": "s", "expires_in": 3600])
        case .deleteAccount: areas = [:]; connections = []; return (204, nil)
        case .chat, .meal, .research, .cards: return (500, nil)
        }
    }
}

private func id(_ number: Int) -> String { "00000000-0000-4000-8000-00000000000\(number)" }
private func connection(_ number: Int, _ areas: JSONValue? = ["sleep"]) -> [String: JSONValue] {
    ["id": .string(id(number)), "client_id": .string(id(number + 4)), "areas": areas ?? [], "write_areas": [], "created_at": "2026-06-10T10:00:00Z", "last_used": .null,
     "label": "Claude", "client_name": "Claude", "address": "https://claude.ai/api/mcp/auth_callback"]
}
private let claimed: JSONValue = ["state": "claimed", "label": "Claude", "client_name": "Clau\u{202E}de\n", "address": "https://claude.ai/api/mcp/auth_callback"]

extension CopyServer {
    /// Eine Verbindung, die ändern darf.
    static func writer(_ number: Int = 1, _ areas: JSONValue = ["training", "nutrition", "journal"]) -> [String: JSONValue] {
        var new = connection(number, areas); new["write_areas"] = areas; return new
    }
    static func id(_ number: Int) -> UUID { UUID(uuidString: "00000000-0000-4000-8000-00000000000\(number)")! }
}

/// Ein iPhone mit Werten, Uhr und Speicher.
@MainActor final class Phone {
    let server = CopyServer()
    var world = World.shared, isDemo = false, canRead = true, waits: [Duration] = []
    /// Eigene Daten und Änderungen von außen.
    let app = FakeApp()
    private(set) var inbox: ChangeInbox!
    var arrivals: [ChangeInbox.Arrivals] = []
    /// Gesetzt gehen die eigenen Daten aus `app` hinaus, und Apple Health wurde zuletzt dann gelesen.
    var lastRefresh: Date?
    /// Beide Ablagen als Datei, wie sie ein Neustart fände. `nil`: nicht da.
    var saved: Data?, order: Data?, failsToSaveOrder = false, accountDeletions = 0, hasAssistant = false
    private(set) var engine: SyncEngine!
    private(set) var session: ServerSession!
    init(_ state: SyncState = SyncState(signIn: "konto", connections: [])) { start(state) }

    /// Beendet die App und öffnet sie wieder.
    func restart() throws { start(try saved.map { try JSONDecoder().decode(SyncState.self, from: $0) } ?? SyncState()) }
    var savedState: SyncState? { saved.flatMap { try? JSONDecoder().decode(SyncState.self, from: $0) } }
    var savedOrder: Removals? { order.flatMap { try? JSONDecoder().decode(Removals.self, from: $0) } }
    private func write(_ removals: Removals) throws { if failsToSaveOrder { throw CocoaError(.fileWriteNoPermission) }; order = try JSONEncoder().encode(removals) }

    private func start(_ state: SyncState) {
        let clock = TestClock()
        self.clock = clock
        session = ServerSession(transport: server, store: server, isAllowed: { [weak self] in await self?.hasAssistant ?? false }, mayCopy: { [weak self] call in await self?.engine.allows(call) ?? false })
        engine = SyncEngine(session: session, state: state, host: SyncHost(
            isBlocked: { [weak self] in self?.isDemo ?? true }, values: { [weak self] in self.flatMap { $0.canRead ? $0.values : nil } },
            save: { [weak self] in self?.saved = try? JSONEncoder().encode($0) }, readRemovals: { [weak self] in try self?.order.map { try JSONDecoder().decode(Removals.self, from: $0) } },
            saveRemovals: { [weak self] in try self?.write($0) }, accountDeleted: { [weak self] in self?.accountDeletions += 1 }, takeChanges: { [weak self] in await self?.inbox.run() }, rightsShrank: { [weak self] in Task { await self?.inbox.sweep() } }, now: { clock.now }, sleep: { [weak self] time in
                await self?.note(time)
                // Die Pause vor einem neuen Durchgang läuft im Test nie ab, die kurzen zwischen drei Versuchen sofort.
                if time > .seconds(9) { try await Task.sleep(for: .seconds(3600)) }
            }))
        inbox = ChangeInbox(engine: engine, runner: app.actions, host: app) { [weak self] in self?.arrivals.append($0) }
        app.rights = { [weak self] in self?.isDemo == true ? .forDemo : self?.engine.rights(of: $0) }
        app.isBlocked = { [weak self] in self?.isDemo == true }
        app.askServer = { [weak self] _ in await self?.inbox.clearance() }
    }
    private var values: ReadContext {
        guard let lastRefresh else { return world.read }
        var values = app.world.read
        values.valuesFrom = lastRefresh
        return values
    }
    private(set) var clock = TestClock()
    private func note(_ time: Duration) { waits.append(time) }
    func share(_ areas: [ShareArea]) async { engine.agree(); try? await engine.setUp(areas); await engine.run() }
    /// Neuer Einladungscode für den Assistenten, wie in `ServerZugang`.
    func signUp() async throws { hasAssistant = true; try await session.signUp(InviteCode("ABCDEFGH23")!); try await engine.startOver(); await engine.run() }
    func offline(_ kind: ServerCall.Kind, _ times: Int = 3) { server.refusals[kind] = Array(repeating: (0, ""), count: times) }
}
final class TestClock: @unchecked Sendable { var now = at(lastDay, 19) }

@MainActor @Suite struct AbgleichTests {
    // MARK: Übertragen

    @Test func uebertraegtNurFreigegebenes() async throws {
        let phone = Phone()
        await phone.engine.run()
        #expect(phone.server.calls.isEmpty)
        phone.engine.share([.sleep]); await phone.engine.run()
        #expect(phone.server.calls.isEmpty && phone.engine.state.shared.isEmpty, "Ohne Zustimmung geht nichts hinaus")
        await phone.share([.sleep, .load])
        #expect(Set(phone.server.areas.keys) == ["sleep", "load"] && phone.server.kinds == [.account, .putArea, .putArea] && phone.engine.problem == nil)
        #expect(phone.engine.state.lastSent == at(lastDay, 19) && phone.savedState == phone.engine.state)
    }

    @Test func gleicherInhaltGehtNichtNochmal() async throws {
        let phone = Phone()
        await phone.share([.sleep, .nutrition])
        let before = phone.server.calls.count
        phone.clock.now += 3600; phone.world.now += 60
        await phone.engine.run()
        #expect(phone.server.calls.count == before, "Eine neue Uhrzeit allein ist kein neuer Inhalt")
        phone.world.own.meals.removeLast()
        await phone.engine.run()
        #expect(phone.server.calls.count == before + 1 && phone.server.calls.last?.area == .nutrition)
        // Nach sechs Stunden zeigt ein neuer Zeitpunkt, dass sich wirklich nichts geändert hat.
        phone.clock.now += 6 * 3600
        await phone.engine.run()
        #expect(phone.server.calls.count == before + 3)
    }

    /// Von den Beispieldaten geht nichts hinaus. Löschen und Trennen brauchen keine Werte und laufen trotzdem.
    @Test func beispieldatenLoesenNichtsAus() async throws {
        let phone = Phone()
        await phone.share(ShareArea.allCases)
        phone.server.connections = [connection(1)]; await phone.engine.loadConnections()
        let before = phone.server.calls.count
        phone.isDemo = true; phone.world.own.meals = []
        phone.engine.stopSharing(.sleep)
        if let first = phone.engine.state.connections?.first { phone.engine.disconnect(first) }
        await phone.engine.run(); await phone.engine.loadConnections()
        let flow = PairingFlow(engine: phone.engine, page: "seite.invalid")
        await flow.requestCode()
        #expect(Array(phone.server.kinds.dropFirst(before)) == [.deleteArea, .deleteConnection, .revokeClient] && flow.phase == .failed(ServerProblem(.noConsent)))
        #expect(phone.server.areas["sleep"] == nil && phone.server.connections.isEmpty)
        await phone.engine.run()
        #expect(phone.server.calls.count == before + 3)
    }

    @Test func ungeleseneWerteErsetzenNichts() async throws {
        let phone = Phone()
        await phone.share([.sleep])
        let good = phone.server.areas["sleep"]
        phone.canRead = false; phone.world = World(own: UserCollections(), records: [:]); phone.clock.now += 9 * 3600
        await phone.engine.run()
        #expect(phone.server.areas["sleep"] == good && phone.server.count(.putArea) == 1)
        await phone.engine.uploadNow()
        #expect(phone.engine.problem?.code == .notLoaded, "„Jetzt übertragen“ darf nicht wie ein Erfolg aussehen")
        phone.canRead = true; phone.world = .shared
        await phone.engine.run()
        #expect(phone.engine.problem == nil && phone.server.count(.putArea) == 2)
    }

    @Test func dreiVersucheMitWachsendemAbstand() async throws {
        let phone = Phone()
        phone.server.refusals[.putArea] = [(0, ""), (503, "unavailable")]
        await phone.share([.sleep])
        #expect(phone.server.count(.putArea) == 3 && phone.waits == [.seconds(2), .seconds(8)] && phone.engine.problem == nil)
        phone.server.refusals[.putArea] = Array(repeating: (0, ""), count: 3); phone.clock.now += 7 * 3600
        await phone.engine.run()
        #expect(phone.server.count(.putArea) == 6 && phone.engine.problem?.code == .offline && phone.engine.state.lastSent == at(lastDay, 19), "Die Zeit bleibt die der letzten gelungenen Übertragung")
        await phone.engine.run()
        #expect(phone.engine.problem == nil)
    }

    @Test func pauseUndAlteVersionOhneWiederholung() async throws {
        for (status, code) in [(503, "sync_off"), (409, "app_outdated"), (403, "blocked")] {
            let phone = Phone()
            phone.server.refusals[.putArea] = [(status, code)]
            await phone.share([.sleep])
            #expect(phone.server.count(.putArea) == 1 && phone.engine.problem?.code.rawValue == code && phone.waits.isEmpty)
        }
        let phone = Phone()
        phone.server.hasSync = false
        await phone.share([.sleep])
        #expect(phone.server.kinds == [.account] && phone.engine.problem?.code == .syncOff)
    }

    @Test func zuGrossNurEinmal() async throws {
        let phone = Phone()
        phone.server.refusals[.putArea] = [(413, "area_too_large")]
        await phone.share([.sleep]); await phone.engine.run()
        #expect(phone.server.count(.putArea) == 1 && phone.engine.problem?.code == .areaTooLarge)
    }

    // MARK: Freigabe beenden

    /// Nach 409 bleibt die Freigabe aus. Erst der Nutzer holt eine neue Nummer.
    @Test func serverBeendetDieFreigabe() async throws {
        let phone = Phone()
        await phone.share([.sleep, .load])
        phone.server.numbers["sleep"] = 5; phone.clock.now += 7 * 3600
        await phone.engine.run(); await phone.engine.run()
        #expect(phone.engine.state[.sleep]?.phase == .ended && phone.engine.state.shared == [.load])
        #expect(phone.server.calls.filter { $0.area == .sleep }.count == 2 && phone.server.count(.account) == 1)
        phone.engine.share([.sleep]); await phone.engine.run()
        #expect(phone.server.count(.account) == 2 && phone.engine.state[.sleep]?.phase == .on && phone.server.calls.last { $0.area == .sleep }?.content?["sharing"] == 5)
    }

    /// Bis der Server das Löschen bestätigt, heißt es „wird gelöscht“ und lässt sich nicht neu einschalten. Das übersteht auch einen Neustart.
    @Test func loeschenOhneNetzWirdNachgeholt() async throws {
        let phone = Phone()
        await phone.share([.sleep])
        phone.offline(.deleteArea)
        phone.engine.stopSharing(.sleep); await phone.engine.run()
        #expect(phone.engine.deleting == [.sleep] && phone.engine.problem?.code == .offline && !phone.engine.mayShare(.sleep) && phone.server.areas["sleep"] != nil)
        try phone.restart()
        phone.engine.share([.sleep])
        #expect(phone.engine.state.shared.isEmpty)
        await phone.engine.run()
        #expect(phone.server.areas.isEmpty && phone.engine.state[.sleep] == nil && phone.engine.mayShare(.sleep) && phone.engine.state.hasConsent)
        phone.engine.share([.sleep]); await phone.engine.run()
        #expect(phone.server.areas["sleep"] != nil && phone.server.calls.last?.content?["sharing"] == 2)
    }

    /// Während ein Bereich unterwegs ist, schaltet der Nutzer ihn aus: Am Ende liegt nichts mehr dort, und es kommt nichts nach.
    @Test func ausschaltenWaehrendDerUebertragung() async throws {
        let phone = Phone()
        phone.server.before[.putArea] = { await MainActor.run { phone.engine.stopSharing(.sleep) } }
        await phone.share([.sleep]); await phone.engine.run()
        #expect(phone.server.areas.isEmpty && phone.engine.state[.sleep] == nil && phone.server.kinds.last == .deleteArea)
    }

    /// Endet das Journal, geht das biologische Alter sofort ohne Alkohol und Rauchen hinaus.
    @Test func journalEndetUndKoerperFolgt() async throws {
        let phone = Phone()
        for back in 0..<60 { for tag in ["alcohol", "smoking"] { phone.world.own.journal.append(JournalEntry(day: lastDay.adding(-back), tagID: tag, value: 2)) } }
        phone.world.compute()
        await phone.share([.journal, .body])
        #expect(phone.server.areas["body"]?.string.contains("Alkohol") == true)
        phone.engine.stopSharing(.journal); await phone.engine.run()
        let left = try #require(phone.server.areas["body"]).string
        #expect(phone.server.areas["journal"] == nil && !left.contains("Alkohol") && !left.contains("Rauchen") && phone.server.kinds.suffix(2) == [.deleteArea, .putArea])
    }

    @Test func allesBeendenTrenntUndWiderruft() async throws {
        let phone = Phone()
        phone.server.connections = [connection(1), connection(2)]
        await phone.share([.sleep])
        phone.server.refusals[.revokeClient] = [(0, "")]
        try await phone.engine.stopEverything(); await phone.engine.run()
        #expect(phone.server.areas.isEmpty && phone.server.connections.isEmpty && !phone.engine.state.hasCopy && !phone.engine.state.hasConsent && phone.engine.problem == nil)
        await phone.engine.run()
        #expect(phone.server.revoked == [id(5), id(6)] && phone.savedOrder?.isEmpty == true && phone.engine.hasConfirmedStop && !phone.engine.hasSomething)
        // Nach dem Ende geht ohne neue Zustimmung nichts mehr.
        let before = phone.server.calls.count
        phone.engine.share([.sleep]); await phone.engine.run()
        #expect(phone.server.calls.count == before)
    }

    // MARK: Die App vergisst nie still, was dort noch liegt

    /// „Übertragung beenden“ ging nicht mehr, dann kommt ein neuer Code: Die App sagt, was bleibt und bis wann, auch nach einem Neustart.
    @Test func neuerCodeVergisstKeineLoeschung() async throws {
        let phone = Phone()
        phone.server.connections = [connection(1)]
        await phone.share([.sleep, .journal])
        phone.offline(.deleteCopy)
        try await phone.engine.stopEverything(); await phone.engine.run()
        #expect(phone.engine.isStopping && phone.engine.leftover == nil)
        phone.server.expire(); try phone.restart()
        await phone.engine.run()
        let left = try #require(phone.engine.leftover)
        #expect(!phone.engine.isStopping && left.wasPromised && left.until == at(lastDay, 19).addingTimeInterval(31 * 86_400))
        try await phone.signUp()
        #expect(phone.server.left.first?.areas.count == 2 && phone.server.areas.isEmpty && phone.engine.leftover == left && phone.engine.state.shared.isEmpty && !phone.engine.state.hasConsent)
        try phone.restart()
        #expect(phone.engine.leftover == left)
        let text = SyncText.leftover(left, calendar: berlin)
        #expect(text.contains("18.07.2026") && text.contains("weiter lesen") && text.contains("Entferne Lichtstand"))
        phone.engine.dismissLeftover(); try phone.restart()
        #expect(phone.engine.leftover == nil)
    }

    /// Ohne vorherigen Auftrag, nur abgelaufen: Auch dann bleibt der Hinweis, und ein getrennter Bereich gilt als nicht mehr gelöscht.
    @Test func neuerCodeSagtWasBleibt() async throws {
        for stops in [false, true] {
            let phone = Phone()
            await phone.share([.sleep, .load])
            phone.server.expire(); try phone.restart(); phone.clock.now += 7 * 3600
            if stops { phone.engine.stopSharing(.load) }
            await phone.engine.run()
            #expect(phone.engine.state.hasConsent && phone.engine.leftover == nil && phone.engine.problem?.code == .unauthorized)
            try await phone.signUp()
            #expect(phone.engine.leftover?.wasPromised == stops && phone.engine.leftover?.until != nil && !phone.engine.state.hasConsent && phone.server.areas.isEmpty)
        }
    }

    /// „Nur hier löschen“ leert alles andere auf dem iPhone. Der Auftrag bleibt und löscht später Kopie und Konto.
    @Test func nurHierLoeschenHoltNach() async throws {
        let phone = Phone()
        phone.server.connections = [connection(1)]
        await phone.share([.sleep])
        phone.offline(.deleteCopy)
        try await phone.engine.stopEverything(); await phone.engine.run()
        // Der Stand im Speicher ist schon „beendet“. Gesichert wird trotzdem neu.
        phone.order = nil; phone.offline(.deleteAccount)
        try await phone.engine.stopEverything(deletesAccount: true)
        phone.saved = nil
        await phone.engine.run(); try phone.restart()
        #expect(phone.engine.isStopping && phone.server.areas.count == 1 && phone.accountDeletions == 0)
        await phone.engine.run()
        #expect(phone.server.areas.isEmpty && phone.server.connections.isEmpty && phone.accountDeletions == 1 && phone.engine.hasConfirmedStop && phone.savedOrder?.isEmpty == true)
        #expect(try await phone.session.signIn() == nil && phone.engine.leftover == nil)
    }

    /// Benutzt er den Zugang vorher wieder, bleibt das Konto, und nur die Kopie geht weg.
    @Test func kontoBleibtWennManEsWiederBenutzt() async throws {
        let phone = Phone()
        await phone.share([.sleep])
        phone.offline(.deleteAccount)
        try await phone.engine.stopEverything(deletesAccount: true); await phone.engine.run()
        phone.engine.keepAccount(); await phone.engine.run()
        #expect(phone.server.areas.isEmpty && phone.server.count(.deleteCopy) == 1 && phone.accountDeletions == 0 && phone.server.count(.deleteAccount) == 3)
    }

    /// Lässt sich der Auftrag nicht sichern, gilt er nicht als zugesagt, und gesichert wird auch kein Stand, der ihn voraussetzt.
    @Test func auftragOhneSpeicherplatz() async throws {
        let phone = Phone()
        await phone.share([.sleep])
        phone.failsToSaveOrder = true
        await #expect(throws: ServerProblem(.notSaved)) { try await phone.engine.stopEverything(deletesAccount: true) }
        // Die Seite sagt „Es ist nichts gelöscht“. Dabei bleibt es, auch wenn der Speicher wieder geht.
        phone.failsToSaveOrder = false; await phone.engine.run()
        #expect(!phone.engine.isStopping && phone.server.areas.count == 1 && phone.accountDeletions == 0 && phone.server.count(.deleteCopy) == 0 && phone.engine.state.shared == [.sleep])
        phone.failsToSaveOrder = true
        phone.offline(.deleteArea)
        phone.engine.stopSharing(.sleep); await phone.engine.run()
        #expect(phone.savedState?.shared == [.sleep])
        phone.failsToSaveOrder = false
        await phone.engine.run()
        #expect(phone.server.areas.isEmpty)
    }

    /// Der Stand kommt aus der Sicherung mit, die Anmeldung nicht: Zustimmung und Auswahl gelten hier nicht mehr.
    @Test func neuesIPhoneFragtNeu() async throws {
        let phone = Phone()
        await phone.share([.sleep, .load, .journal])
        try phone.server.delete(); try phone.restart()
        let before = phone.server.calls.count
        await phone.engine.run()
        #expect(phone.server.calls.count == before && !phone.engine.state.hasConsent && phone.engine.state.shared.isEmpty && phone.engine.leftover?.wasPromised == false)
        // Eine Anmeldung nur für den Assistenten überträgt nichts.
        try await phone.signUp()
        #expect(phone.server.count(.putArea) == 3 && phone.server.areas.isEmpty && !phone.engine.hasSomething)
        await phone.share([.sleep])
        #expect(Set(phone.server.areas.keys) == ["sleep"] && phone.engine.state.shared == [.sleep])
    }

    @Test func einrichtungSetztDieAuswahl() async throws {
        let phone = Phone()
        await phone.share([.sleep, .journal])
        await #expect(throws: ServerProblem(.noConsent), "Ohne neue Zustimmung keine neue Einrichtung") { try await phone.engine.setUp([.load]) }
        await phone.share([.load])
        #expect(phone.engine.state.shared == [.load] && Set(phone.server.areas.keys) == ["load"])
    }

    /// App gelöscht und neu geladen: Die Anmeldung liegt noch im Schlüsselbund, vom Rest weiß nur der Server.
    @Test func anmeldungOhneStandWirdGeprueft() async throws {
        let phone = Phone(SyncState())
        phone.server.connections = [connection(1, ["sleep", "journal"])]; phone.server.areas = ["sleep": [:], "journal": [:]]
        phone.offline(.connections, 1)
        await phone.engine.run()
        #expect(phone.engine.isUnchecked && phone.engine.hasSomething && phone.engine.connectionProblem?.code == .offline)
        await phone.engine.run()
        #expect(!phone.engine.isUnchecked && phone.engine.hasSomething && phone.engine.state.connections?.first?.areas == [.sleep, .journal] && phone.server.count(.putArea) == 0)
        // Die gefundene Verbindung lässt sich ändern, ohne etwas freizugeben.
        try await phone.engine.change(try #require(phone.engine.state.connections?.first), to: [.sleep, .journal], writing: [])
        // Was die Einrichtung nicht nennt, verschwindet auch aus der alten Kopie.
        await phone.share([.sleep])
        #expect(Set(phone.server.areas.keys) == ["sleep"] && phone.server.areas["sleep"] != [:] && phone.engine.state.connections?.first?.areas == [.sleep])
        // Dasselbe bei gesperrtem Schlüsselbund: Der Stand bleibt, statt als fremd zu gelten.
        phone.server.isLocked = true; try phone.restart()
        await phone.engine.run()
        #expect(phone.engine.state.shared == [.sleep] && phone.engine.leftover == nil && phone.engine.problem?.code == .notSaved)
        #expect(await phone.session.access() == .unreadable)
    }

    /// Dasselbe ohne Verbindung: Die alte Kopie liest niemand mehr. Sie geht von selbst weg, auch wenn es erst später klappt.
    @Test func kopieOhneVerbindungGehtVonSelbstWeg() async throws {
        let phone = Phone(SyncState())
        phone.server.areas = ["sleep": [:]]; phone.offline(.deleteCopy)
        await phone.engine.run()
        #expect(!phone.engine.hasSomething && phone.server.areas.count == 1 && phone.engine.problem?.code == .offline)
        try phone.restart(); await phone.engine.run()
        #expect(phone.server.areas.isEmpty && phone.engine.problem == nil && !phone.engine.hasConfirmedStop)
        let before = phone.server.calls.count
        await phone.engine.run(); try phone.restart(); await phone.engine.run()
        #expect(phone.server.calls.count == before, "Einmal reicht")
        // Besteht noch eine Verbindung, entscheidet der Nutzer. Trennt er die letzte, geht die Kopie mit.
        let other = Phone(SyncState())
        other.server.areas = ["sleep": [:]]; other.server.connections = [connection(1)]
        await other.engine.run()
        #expect(other.server.areas.count == 1 && other.server.count(.deleteCopy) == 0)
        other.engine.disconnect(try #require(other.engine.state.connections?.first)); await other.engine.run()
        #expect(other.server.areas.isEmpty && other.server.connections.isEmpty)
    }

    /// Neu geladen, und die Anmeldung ist schon abgelaufen: Prüfen geht nicht mehr. Das sagt die App einmal, statt „nicht verbunden“.
    @Test func abgelaufeneAnmeldungOhneStand() async throws {
        let phone = Phone(SyncState())
        phone.server.expire(); try phone.restart()
        await phone.engine.run()
        let left = try #require(phone.engine.leftover)
        #expect(left.isUnsure && !left.wasPromised && phone.server.calls.isEmpty)
        let text = SyncText.leftover(left, calendar: berlin)
        #expect(text.contains("kann Lichtstand nicht mehr prüfen") && text.contains("18.07.2026") && text.contains("Entferne Lichtstand"))
        try phone.restart(); #expect(phone.engine.leftover == left)
        phone.engine.dismissLeftover(); try phone.restart(); await phone.engine.run()
        #expect(phone.engine.leftover == nil, "Gelesen ist gelesen")
        // Geprüft war noch nichts, und dann ist die Anmeldung ganz weg.
        let other = Phone(SyncState())
        other.server.markSetUp(); other.offline(.connections); await other.engine.run()
        #expect(other.engine.isUnchecked)
        try other.server.delete(); try other.restart(); await other.engine.run()
        #expect(other.engine.leftover?.isUnsure == true)
    }

    // MARK: Hintergrund

    /// iOS nimmt die Laufzeit zurück, während der Server nicht antwortet.
    @Test func hintergrundlaufLaesstSichAbbrechen() async throws {
        let phone = Phone(), gate = Gate(isOpen: false)
        phone.engine.agree(); phone.server.before[.account] = { await gate.pass() }
        try await phone.engine.setUp([.sleep])
        while await gate.count == 0 { await Task.yield() }
        // Der Lauf der Einrichtung wartet noch, dieser hier nicht mehr.
        let first = Task { await phone.engine.run() }
        first.cancel()
        _ = try #require(await inTime { await first.value; return true })
        await gate.open(); await phone.engine.run()
        #expect(phone.server.areas["sleep"] != nil)

        phone.server.before[.putArea] = { try? await Task.sleep(for: .seconds(3600)) }
        phone.clock.now += 7 * 3600
        let second = Task { await phone.engine.run() }
        while phone.server.count(.putArea) < 2 { await Task.yield() }
        second.cancel()
        _ = try #require(await inTime { await second.value; return true })
        #expect(phone.engine.state.lastSent == at(lastDay, 19), "Abgebrochen heißt nicht übertragen")
        phone.server.before[.putArea] = nil
        await phone.engine.run()
        #expect(phone.engine.state.lastSent == phone.clock.now)
    }

    @Test func imHintergrundZuerstLoeschen() async throws {
        let phone = Phone()
        await phone.share([.sleep, .load])
        phone.offline(.deleteArea)
        phone.engine.stopSharing(.load); await phone.engine.run()
        phone.clock.now += 7 * 3600; try phone.restart(); phone.clock.now += 7 * 3600
        let before = phone.server.calls.count
        await phone.engine.run()
        #expect(Array(phone.server.kinds.dropFirst(before)) == [.deleteArea, .putArea])
    }

    // MARK: Einzelne Bereiche

    /// Einer wird abgelehnt oder lässt sich nicht lesen, die übrigen gehen trotzdem hinaus.
    @Test func einBereichHaeltDieUebrigenNichtAuf() async throws {
        for (status, code) in [(400, "invalid_request"), (413, "area_too_large"), (404, "not_found")] {
            let phone = Phone()
            phone.server.refusals[.putArea] = [(status, code)]
            await phone.share([.sleep, .load, .stress]); await phone.engine.run()
            #expect(Set(phone.server.areas.keys) == ["load", "stress"] && phone.server.count(.putArea) == 3 && phone.engine.problem?.code.rawValue == code)
            #expect(phone.engine.state[.sleep]?.problem?.code.rawValue == code)
            await phone.engine.uploadNow()
            #expect(phone.server.areas.count == 3 && phone.engine.problem == nil && phone.server.count(.putArea) == 6)
        }
        let phone = Phone()
        phone.server.refusals[.putArea] = Array(repeating: (500, "internal"), count: 3)
        await phone.share([.sleep, .load])
        #expect(phone.server.areas["load"] != nil && phone.engine.problem?.code == .internal)
    }

    // MARK: Verbindungen

    @Test func rechteUndTrennen() async throws {
        let phone = Phone()
        phone.server.connections = [connection(1, ["sleep", "load"]), connection(2)]
        await phone.share([.sleep, .load]); await phone.engine.loadConnections()
        let first = try #require(phone.engine.state.connections?.first)
        #expect(first.who.title == "Claude" && first.who.host == "claude.ai" && first.areas == [.sleep, .load] && first.lastUsed == nil)
        phone.server.refusals[.changeConnection] = [(0, "")]
        await #expect(throws: ServerProblem(.offline)) { try await phone.engine.change(first, to: [.sleep], writing: []) }
        #expect(phone.engine.state.connections?.first?.areas == [.sleep, .load], "Was der Server nicht bestätigt hat, zeigt die Seite nicht")
        try await phone.engine.change(first, to: [.sleep], writing: [])
        #expect(phone.engine.state.connections?.first?.areas == [.sleep])
        phone.server.refusals[.deleteConnection] = Array(repeating: (0, ""), count: 3)
        phone.engine.disconnect(first); await phone.engine.run()
        #expect(phone.engine.leaving == [first.id] && phone.engine.state.connections?.count == 2)
        await phone.engine.run()
        #expect(phone.engine.leaving.isEmpty && phone.engine.state.connections?.map(\.id) == [id(2)] && phone.server.revoked == [id(5)])
        phone.server.refusals[.connections] = [(0, "")]
        await phone.engine.loadConnections()
        #expect(phone.engine.state.connections?.count == 1 && phone.engine.connectionProblem?.code == .offline)
    }

    @Test func fremderNameUndFremdeAdresse() {
        #expect(AIService(claimed).calledItself == "Claude" && AIService(claimed).kind == .claude)
        #expect(AIService(claimed.with("address", "http://localhost:5555/callback")).kind == .computer)
        #expect(AIService(claimed.with("address", "https://claude.ai.example.org/x")).kind == .computer)
        #expect(AIService(["label": "Programm auf einem Computer", "client_name": .string(String(repeating: "a", count: 90)), "address": "http://localhost:5555/callback"]).calledItself?.count == 40)
    }

    // MARK: Verbinden

    private func asking(_ phone: Phone) async -> PairingFlow {
        await phone.share([.sleep, .load])
        let clock = phone.clock, flow = PairingFlow(engine: phone.engine, page: "seite.invalid", now: { clock.now })
        await flow.requestCode()
        #expect(flow.phase == .waiting(code: "ABCD-EFGH", expires: Date(timeIntervalSince1970: 1_781_716_200)))
        await flow.poll()
        phone.server.pairing = claimed
        await flow.poll()
        #expect(flow.phase == .asking(AIService(claimed)))
        return flow
    }

    @Test func erlaubenMitDerRichtigenZahl() async throws {
        let phone = Phone(), flow = await asking(phone)
        await flow.approve(number: 42, areas: [.sleep])
        #expect(flow.phase == .connected(AIService(claimed)) && phone.engine.state.connections?.first?.areas == [.sleep])
        #expect(phone.server.calls.first { $0.kind == .approvePairing }?.content == ["areas": ["sleep"], "write_areas": [], "redirect_url": "https://claude.ai/api/mcp/auth_callback?code=c"])
    }

    /// Die Zahl gilt für einen Versuch. Eine Störung danach kostet ihn nicht.
    @Test func stoerungNachDerZahl() async throws {
        for kind in [ServerCall.Kind.authorization, .consentToClient, .approvePairing] {
            let phone = Phone(), flow = await asking(phone)
            phone.server.refusals[kind] = [(0, "")]
            await flow.approve(number: 42, areas: [.sleep])
            #expect(flow.phase == .asking(AIService(claimed)) && flow.problem?.code == .offline)
            await flow.poll()
            #expect(flow.phase == .asking(AIService(claimed)) && flow.problem?.code == .offline, "\(kind)")
            await flow.approve(number: 42, areas: [.sleep])
            #expect(flow.phase == .connected(AIService(claimed)) && phone.server.count(.confirmPairing) == 1, "\(kind)")
        }
    }

    // MARK: Erlauben ohne Antwort

    /// Der Server führt das Erlauben aus, nur seine Antwort geht verloren. Bis zur nächsten sagt die App nicht „nichts freigegeben“.
    private func unclear(_ phone: Phone) async -> PairingFlow {
        let flow = await asking(phone)
        phone.server.lostReplies[.approvePairing] = 1
        await flow.approve(number: 42, areas: [.sleep])
        #expect(flow.phase == .asking(AIService(claimed)) && flow.isUnclear && flow.problem?.code == .interrupted && phone.server.connections.count == 1)
        return flow
    }

    @Test func erlaubenOhneAntwortKlaertSich() async throws {
        // Beim nächsten Nachsehen.
        var phone = Phone(), flow = await unclear(phone)
        await flow.poll()
        #expect(flow.phase == .connected(AIService(claimed)) && phone.engine.state.connections?.count == 1)
        // Oder ein zweites Erlauben, das der Server ablehnt, weil es schon geklappt hat. Es schickt dieselbe Auswahl.
        phone = Phone(); flow = await unclear(phone)
        await flow.approve(number: 42, areas: [.sleep, .load])
        #expect(flow.phase == .connected(AIService(claimed)) && phone.server.count(.approvePairing) == 2)
        #expect(phone.server.calls.last { $0.kind == .approvePairing }?.content?["areas"] == ["sleep"])
        // Auch dann fehlt vielleicht das Netz: Es bleibt offen.
        phone = Phone(); flow = await unclear(phone)
        phone.offline(.pairing, 1)
        await flow.approve(number: 42, areas: [.sleep])
        #expect(flow.phase == .asking(AIService(claimed)) && flow.isUnclear)
        await flow.poll()
        #expect(flow.phase == .connected(AIService(claimed)))
        // Kam das Erlauben gar nicht an, ist nach dem Ablaufen wirklich nichts verbunden.
        phone = Phone(); flow = await asking(phone)
        phone.offline(.approvePairing, 1)
        await flow.approve(number: 42, areas: [.sleep])
        phone.server.refusals[.approvePairing] = [(410, "request_expired")]
        await flow.approve(number: 42, areas: [.sleep])
        #expect(flow.phase == .ended(.server(.requestExpired)) && phone.server.connections.isEmpty)
        // Sagt der Server gleich nein, ist nichts unklar.
        phone = Phone(); flow = await asking(phone)
        phone.server.refusals[.approvePairing] = [(503, "mcp_off")]
        await flow.approve(number: 42, areas: [.sleep])
        #expect(!flow.isUnclear && flow.problem?.code == .mcpOff)
    }

    /// Ablehnen ändert am Server nichts mehr, wenn die Verbindung steht. Also trennt die App sie, auch eine neu verbundene mit alter Kennung.
    @Test func ablehnenNachErlaubenOhneAntwortTrennt() async throws {
        for (stranger, before) in [(false, [connection(2)]), (true, [connection(1, ["load"]), connection(2)])] {
            let phone = Phone()
            phone.server.connections = before
            let flow = await asking(phone)
            phone.server.lostReplies[.approvePairing] = 1
            await flow.approve(number: 42, areas: [.sleep])
            await flow.refuse(isStranger: stranger)
            #expect(flow.phase == .ended(.withdrawn) && flow.isCertain(.withdrawn) && flow.text(of: .withdrawn).hasPrefix("Abgelehnt. Es besteht keine neue Verbindung."))
            // Dieselbe KI war schon verbunden: Das neue Erlauben hat die frühere Verbindung ersetzt, also ist auch sie weg.
            #expect(flow.text(of: .withdrawn).contains("Diese KI war schon vorher verbunden") == stranger)
            #expect(phone.server.connections.map { $0["id"]?.text } == [id(2)] && phone.engine.state.connections?.map(\.id) == [id(2)] && phone.savedOrder?.isEmpty == true)
        }
    }

    /// Ohne Netz bleibt der Auftrag, auch über einen Neustart. Bis dahin heißt es „weiß noch nicht“, und einen neuen Code gibt es erst danach.
    @Test func ablehnenOhneNetzTrenntSpaeter() async throws {
        let phone = Phone()
        phone.server.connections = [connection(2)]
        let flow = await unclearWithOther(phone)
        phone.offline(.denyPairing)
        await flow.refuse()
        #expect(flow.phase == .ended(.withdrawn) && !flow.isCertain(.withdrawn) && flow.text(of: .withdrawn).contains("weiß noch nicht") && !flow.text(of: .withdrawn).contains("nichts freigegeben"))
        #expect(phone.engine.isWithdrawing && phone.server.connections.count == 2)
        phone.offline(.denyPairing)
        await flow.requestCode()
        #expect(flow.phase == .failed(ServerProblem(.offline)) && phone.server.count(.newPairing) == 1)
        phone.offline(.connections); try phone.restart()
        await phone.engine.run()
        #expect(phone.engine.isWithdrawing && phone.server.connections.count == 2)
        // Die Liste zeigt die neue Verbindung sofort als eine, die getrennt wird.
        await phone.engine.loadConnections()
        #expect(phone.engine.leaving == [id(1)])
        await phone.engine.run()
        #expect(!phone.engine.isWithdrawing && phone.engine.hasWithdrawn && phone.server.connections.map { $0["id"]?.text } == [id(2)])
        // Danach trifft der alte Auftrag keine neue Verbindung.
        let next = PairingFlow(engine: phone.engine, page: "seite.invalid")
        await next.requestCode(); phone.server.pairing = claimed; await next.poll()
        await next.approve(number: 42, areas: [.sleep]); await phone.engine.run()
        #expect(next.phase == .connected(AIService(claimed)) && phone.server.connections.count == 2)
    }
    private func unclearWithOther(_ phone: Phone) async -> PairingFlow {
        let flow = await asking(phone)
        phone.server.lostReplies[.approvePairing] = 1
        await flow.approve(number: 42, areas: [.sleep])
        #expect(flow.isUnclear && phone.server.connections.count == 2)
        return flow
    }

    /// „Übertragung beenden“ und eine verlorene Anmeldung schließen den offenen Auftrag mit ab.
    @Test func offenesAblehnenGehtNieVerloren() async throws {
        let phone = Phone(), flow = await unclear(phone)
        phone.offline(.denyPairing)
        await flow.refuse()
        try await phone.engine.stopEverything(); await phone.engine.run()
        #expect(phone.server.connections.isEmpty && !phone.engine.isWithdrawing && phone.engine.hasConfirmedStop)
        let other = Phone(), second = await unclear(other)
        other.offline(.denyPairing)
        await second.refuse()
        try other.server.delete(); try other.restart(); await other.engine.run()
        #expect(other.engine.leftover?.wasPromised == true && !second.isCertain(.withdrawn))
    }

    /// Lehnt der Nutzer ab, während noch ein früheres Löschen läuft, gehört das erst zum nächsten Durchgang. Keiner bestätigt, was er nicht geprüft hat.
    @Test func ablehnenWaehrendEinesLoeschens() async throws {
        for kind in [ServerCall.Kind.deleteArea, .deleteConnection] {
            let phone = Phone()
            phone.server.connections = [connection(2)]
            let flow = await unclearWithOther(phone), engine = phone.engine!
            phone.server.before[kind] = {
                Task { await flow.refuse() }
                while await flow.isOpen { await Task.yield() }
                while await !engine.isWithdrawing { await Task.yield() }
            }
            if kind == .deleteArea { engine.stopSharing(.load) } else { engine.disconnect(try #require(engine.state.connections?.first { $0.id == id(2) })) }
            while phone.server.count(kind) == 0 { await Task.yield() }
            await engine.run()
            #expect(phone.server.count(.denyPairing) == 1, "\(kind)")
            #expect(!phone.server.connections.contains { $0["id"]?.text == id(1) }, "\(kind): Die abgelehnte KI liest weiter")
            #expect(flow.isCertain(.withdrawn) && !engine.isWithdrawing && phone.savedOrder?.isEmpty == true, "\(kind)")
        }
    }

    /// Der Server vergisst auch gelungene Vorgänge. Dann entscheidet die Liste der Verbindungen.
    @Test func vergessenerVorgangHeisstNichtGetrennt() async throws {
        var phone = Phone(), flow = await unclear(phone)
        phone.server.pairing = ["state": "expired"]; phone.offline(.connections, 1)
        await flow.poll()
        #expect(flow.phase == .asking(AIService(claimed)) && flow.isUnclear, "Ohne Liste steht nichts fest")
        await flow.poll()
        #expect(flow.phase == .connected(AIService(claimed)))
        // Dasselbe beim zweiten Erlauben.
        phone = Phone(); flow = await unclear(phone)
        phone.server.pairing = ["state": "expired"]; phone.server.refusals[.approvePairing] = [(410, "request_expired")]
        await flow.approve(number: 42, areas: [.sleep])
        #expect(flow.phase == .connected(AIService(claimed)))
        // Kam es nie an, ist wirklich nichts verbunden.
        phone = Phone(); flow = await asking(phone)
        phone.offline(.approvePairing, 1)
        await flow.approve(number: 42, areas: [.sleep]); phone.server.pairing = ["state": "expired"]
        await flow.poll()
        #expect(flow.phase == .ended(.server(.codeExpired)) && phone.server.connections.isEmpty)
    }

    /// Dieselbe KI behält ihre Kennung. Ein Trennen, das noch wartet, darf ihre neue Verbindung nicht treffen.
    @Test func altesTrennenTrifftNieDieNeueVerbindung() async throws {
        let phone = Phone()
        phone.server.connections = [connection(1)]
        await phone.share([.sleep]); await phone.engine.loadConnections()
        phone.offline(.deleteConnection)
        phone.engine.disconnect(try #require(phone.engine.state.connections?.first)); await phone.engine.run()
        #expect(phone.engine.leaving == [id(1)])
        let flow = PairingFlow(engine: phone.engine, page: "seite.invalid")
        phone.offline(.deleteConnection)
        await flow.requestCode()
        #expect(flow.phase == .failed(ServerProblem(.offline)) && phone.server.count(.newPairing) == 0)
        await flow.requestCode(); phone.server.pairing = claimed; await flow.poll()
        await flow.approve(number: 42, areas: [.sleep]); await phone.engine.run()
        #expect(flow.phase == .connected(AIService(claimed)) && phone.server.connections.count == 1 && phone.engine.state.connections?.count == 1)
    }

    /// Das Löschen einer alten Kopie hängt, inzwischen richtet der Nutzer ein: Der zweite Versuch träfe den neuen Code und die neue Verbindung.
    @Test func alteKopieTrifftNieDieNeueEinrichtung() async throws {
        let phone = Phone(SyncState()), engine = phone.engine!
        phone.server.areas = ["sleep": [:]]; phone.offline(.deleteCopy, 1)
        phone.server.before[.deleteCopy] = { @MainActor in engine.agree(); try? await engine.setUp([.sleep]) }
        await engine.run()
        #expect(phone.server.count(.deleteCopy) == 1 && phone.server.areas["sleep"] != nil && engine.state.shared == [.sleep])
    }

    /// Schließt der Nutzer die Seite, statt abzulehnen, fragt die App nach. Bis zur Antwort behauptet niemand „nicht verbunden“, auch nach einem Neustart.
    @Test func schliessenNachErlaubenOhneAntwort() async throws {
        let phone = Phone(), flow = await unclear(phone)
        phone.offline(.connections, 1)
        await flow.closed()
        #expect(phone.engine.isApprovalOpen && phone.engine.state.connections?.isEmpty == true && phone.savedState?.isApprovalOpen == true)
        try phone.restart()
        #expect(phone.engine.isApprovalOpen)
        // Der Stand der Freigaben ändert daran nichts, und der nächste Durchgang fragt von selbst.
        phone.engine.agree(); phone.offline(.connections); try await phone.engine.setUp([.sleep]); await phone.engine.run()
        #expect(phone.engine.isApprovalOpen && phone.engine.problem?.code == .offline)
        phone.server.refusals = [:]; await phone.engine.run()
        #expect(!phone.engine.isApprovalOpen && phone.engine.state.connections?.map(\.id) == [id(1)] && phone.engine.problem == nil)
        // Mit Netz steht es gleich beim Schließen fest.
        let other = Phone(), second = await unclear(other)
        await second.closed()
        #expect(!other.engine.isApprovalOpen && other.engine.state.connections?.count == 1)
        // Sagt der Server nein, ist nichts offen.
        let third = Phone(), last = await asking(third)
        third.server.refusals[.approvePairing] = [(503, "mcp_off")]
        await last.approve(number: 42, areas: [.sleep])
        #expect(!third.engine.isApprovalOpen)
    }

    /// „Darf ändern“ geht denselben Weg hinaus wie das Lesen, auch beim zweiten Versuch und nur für noch freigegebene Bereiche.
    @Test func schreibrechteBeimErlauben() async throws {
        let phone = Phone(), flow = await asking(phone)
        phone.engine.share([.training, .nutrition]); await phone.engine.run()
        phone.offline(.approvePairing, 1)
        await flow.approve(number: 42, areas: [.sleep, .training, .nutrition], writing: [.sleep, .training, .nutrition])
        #expect(phone.engine.isApprovalOpen && phone.engine.hasWriters == false)
        phone.server.lostReplies[.approvePairing] = 1
        await flow.approve(number: 42, areas: [.sleep], writing: [])
        #expect(phone.engine.isApprovalOpen && !phone.engine.hasWriters)
        phone.engine.stopSharing(.nutrition)
        await flow.approve(number: 42, areas: [.sleep])
        let sent = phone.server.calls.filter { $0.kind == .approvePairing }.map { $0.content?["write_areas"] }
        #expect(sent == [["training", "nutrition"], ["training", "nutrition"], ["training"]])
        #expect(flow.phase == .connected(AIService(claimed)) && phone.engine.state.connections?.first?.mayChange == [.training])
    }

    /// Eine Liste, die während des Erlaubens geladen wurde, sagt nichts darüber, ob es ankam.
    @Test func listeWaehrendDesErlaubensZaehltNicht() async throws {
        let phone = Phone(), flow = await asking(phone), engine = phone.engine!
        phone.server.lostReplies[.approvePairing] = 1
        phone.server.before[.approvePairing] = { await engine.loadConnections() }
        await flow.approve(number: 42, areas: [.sleep])
        #expect(engine.isApprovalOpen && flow.isUnclear && engine.state.connections?.isEmpty == true)
    }

    /// Wer nur den Assistenten benutzt hat, bekommt keinen Hinweis auf eine Kopie, die es nie gab.
    @Test func abgelaufenOhneEigeneKI() async throws {
        let phone = Phone(SyncState())
        phone.server.expire(hadCopy: false); try phone.restart(); await phone.engine.run()
        #expect(phone.engine.leftover == nil && !phone.engine.hasSomething)
        // Die Einrichtung merkt es sich bei der Anmeldung. Das übersteht das Neuladen der App und das Erneuern des Zugangs.
        let other = Phone()
        await other.share([.sleep])
        other.server.refusals[.connections] = [(401, "unauthorized")]
        await other.engine.loadConnections()
        #expect(other.server.count(.refresh) == 1)
        other.server.expire(hadCopy: nil); other.saved = nil; try other.restart(); await other.engine.run()
        #expect(other.engine.leftover?.isUnsure == true)
    }

    /// Getrennt, nur der Widerruf danach blieb liegen. Dieselbe KI verbindet sich neu: Er darf ihre neue Zustimmung nicht zurücknehmen.
    @Test func alterWiderrufTrifftNieDieNeueVerbindung() async throws {
        func waiting() async throws -> Phone {
            let phone = Phone()
            phone.server.connections = [connection(1)]
            await phone.share([.sleep]); await phone.engine.loadConnections()
            phone.offline(.revokeClient, 1)
            phone.engine.disconnect(try #require(phone.engine.state.connections?.first)); await phone.engine.run()
            #expect(phone.server.connections.isEmpty && phone.server.revoked.isEmpty && phone.savedOrder?.isEmpty == false)
            return phone
        }
        // Mit Netz geht er vor dem neuen Code hinaus.
        let phone = try await waiting(), flow = PairingFlow(engine: phone.engine, page: "seite.invalid")
        await flow.requestCode()
        #expect(phone.server.kinds.last == .newPairing && phone.server.revoked == [id(5)])
        // Geht er weiter nicht, hält das niemanden auf. Er ruht, bis die Verbindung feststeht, und fällt dann weg.
        for isLost in [false, true] {
            let phone = try await waiting(), engine = phone.engine!
            phone.offline(.revokeClient, 2)
            let flow = PairingFlow(engine: engine, page: "seite.invalid")
            await flow.requestCode(); phone.server.pairing = claimed; await flow.poll()
            #expect(flow.phase == .asking(AIService(claimed)))
            phone.server.before[.approvePairing] = { await engine.run() }
            if isLost { phone.server.lostReplies[.approvePairing] = 1 }
            await flow.approve(number: 42, areas: [.sleep])
            #expect(flow.isUnclear == isLost)
            await engine.run(); await flow.poll(); await engine.run()
            #expect(flow.phase == .connected(AIService(claimed)) && phone.server.connections.count == 1)
            #expect(phone.server.revoked.isEmpty && phone.savedOrder?.isEmpty == true, "Verloren: \(isLost)")
        }
    }

    /// Lässt sich das offene Erlauben nicht sichern, geht es nicht hinaus: Nach einem Neustart wüsste niemand davon.
    @Test func erlaubenOhneSpeicherplatz() async throws {
        let phone = Phone(), flow = await asking(phone)
        phone.failsToSaveOrder = true; phone.offline(.deleteArea)
        phone.engine.stopSharing(.load); await phone.engine.run()
        await flow.approve(number: 42, areas: [.sleep])
        #expect(flow.problem?.code == .notSaved && !flow.isUnclear && phone.server.count(.approvePairing) == 0)
        phone.failsToSaveOrder = false
        await flow.approve(number: 42, areas: [.sleep])
        #expect(flow.phase == .connected(AIService(claimed)) && phone.server.count(.approvePairing) == 1)
    }

    /// Nur den Assistenten benutzt, und erst der Server sagt, dass die Anmeldung nicht mehr gilt: Auch dann warnt niemand vor einer Kopie.
    @Test func ablaufenFaelltErstJetztAuf() async throws {
        let phone = Phone(SyncState())
        phone.server.refusals[.connections] = [(401, "unauthorized")]; phone.server.isRefreshRefused = true
        await phone.engine.run()
        #expect(phone.engine.leftover == nil && !phone.engine.isUnchecked && !phone.engine.hasSomething)
        try await phone.signUp()
        #expect(phone.engine.leftover == nil)
        // Oder der Assistent bekommt einen neuen Zugang, bevor hier jemand nachgesehen hat.
        let other = Phone(SyncState())
        other.offline(.connections, 1); await other.engine.run()
        #expect(other.engine.isUnchecked)
        try await other.signUp()
        #expect(other.engine.leftover == nil)
    }

    @Test func ablehnungenGebenNichtsFrei() async throws {
        var phone = Phone(), flow = await asking(phone)
        await flow.approve(number: 43, areas: [.sleep])
        #expect(flow.phase == .ended(.server(.wrongNumber)))
        phone = Phone(); flow = await asking(phone)
        await flow.approve(number: 42, areas: [])
        #expect(flow.phase == .asking(AIService(claimed)) && phone.server.count(.confirmPairing) == 0)
        await flow.refuse(isStranger: true)
        #expect(flow.phase == .ended(.noNumber) && phone.server.calls.last?.kind == .denyPairing)
        for reason in ["used_twice", "address_not_allowed", "started_before", "wrong_number", "denied", "etwas Neues"] {
            phone = Phone(); flow = await asking(phone)
            phone.server.pairing = ["state": "denied", "reason": .string(reason)]
            await flow.poll()
            #expect(flow.phase == .ended(.server(ServerProblem.Code(rawValue: reason) ?? .denied)), "\(reason)")
        }
        #expect(phone.server.connections.isEmpty && phone.server.count(.approvePairing) == 0)
    }

    @Test func abgelaufenerCode() async throws {
        let phone = Phone(), flow = await asking(phone)
        await flow.requestCode()
        phone.server.refusals[.pairing] = [(0, ""), (0, "")]
        await flow.poll()
        #expect(flow.isOpen && flow.problem?.code == .offline)
        phone.clock.now += 3600
        await flow.poll()
        #expect(flow.phase == .ended(.server(.codeExpired)))
        phone.server.refusals[.newPairing] = [(503, "mcp_off")]
        await flow.requestCode()
        #expect(flow.phase == .failed(ServerProblem(.mcpOff)))
    }

    /// Ohne bekannte Seite könnte niemand eine nachgebaute erkennen.
    @Test func ohneSeiteKeinVerbinden() async throws {
        let phone = Phone()
        await phone.share([.sleep])
        let before = phone.server.calls.count, flow = PairingFlow(engine: phone.engine, page: nil)
        await flow.requestCode()
        #expect(!flow.canConnect && !flow.isOpen && phone.server.calls.count == before)
        let known = PairingFlow(engine: phone.engine, page: "seite.invalid")
        for note in [known.codeNote, known.numberNote] { #expect(note.contains("seite.invalid") && note.contains("niemandem")) }
        #expect(known.canConnect && known.numberNote.contains("einen Versuch"))
    }

    // MARK: Texte

    @Test func alterDerKopie() {
        let now = at(lastDay, 19)
        func text(_ hours: Double) -> SyncText.Freshness { SyncText.freshness(now.addingTimeInterval(-hours * 3600), now: now, today: lastDay, calendar: berlin) }
        #expect(text(0).text == "heute, 19:00\u{A0}Uhr" && SyncText.moment(now, today: lastDay.adding(1), calendar: berlin) == "gestern, 19:00\u{A0}Uhr" && text(20).text == "gestern, 23:00\u{A0}Uhr" && !text(23.9).isOld)
        #expect(text(24).text == "vor 1\u{A0}Tag" && text(50) == .init(text: "vor 2\u{A0}Tagen", hint: "Öffne Lichtstand öfter, damit deine KI neue Werte bekommt.", isOld: true))
        #expect(SyncText.freshness(nil, now: now, today: lastDay).text == "Noch nichts übertragen")
        let texts = ShareArea.allCases.flatMap { [$0.title, $0.content, $0.caution ?? "", $0.question] } + [SyncText.schedule, SyncText.neverShared, SyncText.expiry, SyncText.expiryOtherwise, PairingFlow.Ending.withdrawn.text] + ServerProblem.Code.allCases.map { ServerProblem($0).copyText() }
        for word in ["live", "Echtzeit", "Ende zu Ende", "Abo", "Pro "] { for text in texts { #expect(!text.contains(word), "\(text)") } }
        for code in ServerProblem.Code.allCases { #expect(ServerProblem(code).copyText(calendar: berlin).hasSuffix("."), "\(code)") }
    }

    /// Mit dem letzten Bereich geht auch die Zeit seiner Übertragung. „Noch nichts übertragen“ stünde dann falsch da.
    @Test func ohneBereichKeineZeitDerUebertragung() async throws {
        let phone = Phone()
        await phone.share([.sleep, .load])
        func shown() -> SyncText.Freshness? { SyncText.freshness(of: phone.engine.state, now: phone.clock.now, today: lastDay, calendar: berlin) }
        #expect(shown()?.text == "heute, 19:00\u{A0}Uhr")
        phone.engine.stopSharing(.sleep); await phone.engine.run()
        #expect(shown()?.text == "heute, 19:00\u{A0}Uhr")
        phone.engine.stopSharing(.load); await phone.engine.run()
        #expect(phone.engine.state.shared.isEmpty && shown() == nil, "\(shown()?.text ?? "")")
    }

    /// Jeder Bereich allein: Die Beispielfrage passt zu dem, was diese Verbindung lesen darf, auch wenn mehr freigegeben ist.
    @Test func beispielfragePasstZurVerbindung() async throws {
        #expect(Set(ShareArea.allCases.map(\.question)).count == ShareArea.allCases.count)
        for area in ShareArea.allCases {
            let phone = Phone()
            await phone.share([area, area == .sleep ? .body : .sleep])
            let flow = PairingFlow(engine: phone.engine, page: "seite.invalid")
            await flow.requestCode(); phone.server.pairing = claimed; await flow.poll()
            #expect(flow.example == nil)
            await flow.approve(number: 42, areas: [area])
            #expect(flow.phase == .connected(AIService(claimed)) && flow.granted == [area] && flow.example == area.question, "\(area)")
        }
        // Fehlte nur die Antwort auf das Erlauben, gilt dieselbe Auswahl.
        let phone = Phone(), flow = await unclear(phone)
        await flow.poll()
        #expect(flow.phase == .connected(AIService(claimed)) && flow.example == ShareArea.sleep.question)
    }

    // MARK: Geschütztes

    /// Der ganze Weg der eigenen KI, bis zu dem, was den Abgleich verlässt: Alle Bereiche sind gleich, ob es geschützte Werte gibt oder nicht.
    @Test func kanarieImAbgleich() async throws {
        let clean = Phone(), marked = Phone()
        clean.world.records[lastDay.adding(-118)] = nil; clean.world.compute()
        marked.world = FreigabeTests().marked()
        #expect(marked.world.carriesMarks(on: lastDay))
        await clean.share(ShareArea.allCases); await marked.share(ShareArea.allCases)
        #expect(clean.server.areas.count == ShareArea.allCases.count && clean.server.areas == marked.server.areas && clean.savedState == marked.savedState)
        for text in marked.server.calls.compactMap({ $0.content?.string }) { for word in CanaryValue.allCases.flatMap(\.words) { #expect(!text.contains(word), "\(word) geht hinaus") } }
    }

    /// Ein vertrauliches Gespräch mit Text, Übertrag und Frist ändert nichts an dem, was Abgleich, Verbinden und die Leseaktionen der eigenen KI
    /// hinausgeben, und löst auch keine Übertragung aus.
    @Test func vertraulichesBleibtAusAbgleichUndVerbindung() async throws {
        let word = "Zwirbelkur", clean = Phone(), marked = Phone(), lastMoment = at(lastDay, 19)
        func add(_ lifetime: Conversation.Lifetime, _ text: String) {
            var talk = Conversation(at: marked.world.now, lifetime: lifetime, usesMemory: true, provider: .claude, isThorough: false, persona: .calm, sharing: "a")
            talk.items = [Conversation.Item(isQuestion: true, text: text), Conversation.Item(isQuestion: false, text: text)]
            // So steht der Übertrag aus dem Gespräch davor im Verlauf.
            talk.chat = ChatRecord(wire: [["role": "user", "content": [["type": "text", "text": .string("Zuletzt hast du geschrieben: „\(text)“")]]]], hints: [text], asked: 1)
            marked.world.own.talks.put(talk)
        }
        add(.hour, word); add(.day, word)
        clean.world.compute(); marked.world.compute()
        #expect(marked.world.own.talks.sorted.filter(\.isConfidential).count == 2)
        for phone in [clean, marked] {
            await phone.share(ShareArea.allCases)
            let flow = PairingFlow(engine: phone.engine, page: "seite.invalid", now: { lastMoment })
            await flow.requestCode(); phone.server.pairing = claimed; await flow.poll()
            await flow.approve(number: 42, areas: ShareArea.allCases)
            #expect(flow.phase == .connected(AIService(claimed)) && phone.server.areas.count == ShareArea.allCases.count)
        }
        #expect(clean.server.calls == marked.server.calls && clean.savedState == marked.savedState && clean.savedOrder == marked.savedOrder)
        #expect(!marked.server.calls.contains { $0.path.contains(word) || $0.content?.string.contains(word) == true })
        for spec in ActionCatalog.all where spec.kind == .read && spec.channels.contains(.mcp) {
            let old = clean.world.get(spec.id, question(spec, days: 31), .mcp), new = marked.world.get(spec.id, question(spec, days: 31), .mcp)
            #expect(old == new && !new.string.contains(word), "\(spec.id)")
        }
        let before = marked.server.calls.count
        add(.day, word + " neu"); marked.world.compute(); await marked.engine.run()
        #expect(marked.server.calls.count == before, "Ein neues vertrauliches Gespräch löst eine Übertragung aus")
    }

    /// Käme ein Markierwert im Export anders heraus oder fiele er unterwegs weg, wäre die Probe dort blind. In erlaubten Feldern muss er deshalb
    /// ankommen, als Zahl gerundet und als Text am Stück, neben einem geschützten Wort nie.
    @Test(arguments: ["Rekord", "Blutzucker"]) func markierwerteUeberstehenDenExport(word: String) async throws {
        let phone = Phone(), lab = "\(CanaryValue.lab.value)", glucose = "\(CanaryValue.glucose.value)"
        phone.world.own.tags.append(JournalTag(id: "custom-" + UUID().uuidString, name: "\(word) \(lab)", symbol: "book", isCustom: true, isShared: true))
        phone.world.own.journal.append(JournalEntry(day: lastDay, tagID: try #require(phone.world.own.tags.last?.id), value: 1))
        let newest = try #require(phone.world.own.meals.indices.max { phone.world.own.meals[$0].date < phone.world.own.meals[$1].date })
        phone.world.own.meals[newest].food.name = "\(word) \(glucose)"
        phone.world.records[lastDay]?.weightKg = CanaryValue.systolic.value; phone.world.records[lastDay]?.caffeineMg = CanaryValue.diastolic.value; phone.world.records[lastDay]?.waterMl = CanaryValue.glucose.value
        phone.world.compute()
        await phone.share(ShareArea.allCases)
        func sent(_ area: ShareArea) -> String { phone.server.areas[area.rawValue]?.string ?? "" }
        #expect(phone.server.areas.count == ShareArea.allCases.count)
        func today(_ area: ShareArea) -> JSONValue? { phone.server.areas[area.rawValue]?["days"]?.items?.first { $0["date"]?.text == lastDay.description } }
        #expect(today(.vitals)?["weight_kg"] == 187.7 && today(.nutrition)?["caffeine_mg"] == 123 && today(.nutrition)?["water_ml"] == 988, "Zahlen fehlen")
        #expect(sent(.journal).contains(lab) == (word == "Rekord") && sent(.nutrition).contains(glucose) == (word == "Rekord"))
    }

    @Test func gespeicherterStandNenntKeineWerte() async throws {
        let phone = Phone()
        await phone.share(ShareArea.allCases)
        let text = String(decoding: try JSONEncoder().encode(phone.engine.state), as: UTF8.self)
        #expect(!text.contains("asleep") && !text.contains("score") && text.count < 2500, "\(text)")
    }
}
