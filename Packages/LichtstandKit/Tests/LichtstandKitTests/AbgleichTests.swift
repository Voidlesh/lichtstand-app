import Foundation
import Testing
@testable import LichtstandAktionen
@testable import LichtstandKit

/// Unser Server im Kleinen: Kopie, Nummern der Freigaben, Verbindungen und ein laufendes Verbinden.
private final class CopyServer: ServerTransport, TokenStore, @unchecked Sendable {
    typealias Kind = ServerCall.Kind
    private let lock = NSLock()
    private var token: ServerToken?
    private(set) var calls: [ServerCall] = []
    var areas: [String: JSONValue] = [:], numbers: [String: Int] = [:], hasSync = true
    var connections: [[String: JSONValue]] = [], revoked: [String] = []
    /// Nächste Antworten dieser Art statt der normalen: Status und Code, 0 heißt ohne Netz.
    var refusals: [Kind: [(Int, String)]] = [:]
    var pairing: JSONValue = ["state": "open"], number = 42
    /// Was in einem früheren Konto liegt. Mit einem neuen Code kommt niemand mehr heran.
    var left: [(areas: [String: JSONValue], connections: [[String: JSONValue]])] = [], isRefreshRefused = false, isLocked = false
    /// Läuft vor jeder Antwort dieser Art.
    var before: [Kind: @Sendable () async -> Void] = [:]

    init() { token = ServerToken(["access_token": "a", "refresh_token": "r", "expires_in": 3600], now: Date()); token?.signIn = "konto" }
    func read() throws -> ServerToken? { if isLocked { throw CocoaError(.fileReadNoPermission) }; return lock.withLock { token } }
    func expire() { lock.withLock { token?.isExpired = true } }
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
        let (status, body) = lock.withLock { answer(call) }
        return Self.reply(status, body)
    }
    private static func reply(_ status: Int, _ body: JSONValue?) -> ServerResponse { ServerResponse(status: status, body: pieces(body?.encoded() ?? Data())) }
    private func refuse(_ status: Int, _ code: String) -> (Int, JSONValue?) { (status, ["type": "error", "code": .string(code)]) }

    private func answer(_ call: ServerCall) -> (Int, JSONValue?) {
        let last = String(call.path.split(separator: "/").last ?? "")
        switch call.kind {
        case .account:
            let sharing = Dictionary(uniqueKeysWithValues: ShareArea.allCases.map { ($0.rawValue, JSONValue.number(Double(numbers[$0.rawValue] ?? 1))) })
            return (200, ["features": ["ai": true, "sync": .bool(hasSync), "mcp_read": true], "models": [], "quota": ["used": 0, "resets_at": "2026-06-21T22:00:00Z"], "photos_left": 1, "sharing": .object(sharing)])
        case .putArea:
            guard let area = ShareArea(rawValue: last), let data = call.content?["data"], AreaExport.isValid(data, for: area) else { return refuse(400, "invalid_request") }
            guard call.content?["sharing"]?.int == numbers[last] ?? 1 else { return refuse(409, "sharing_stopped") }
            areas[last] = call.content?["data"]
            return (204, nil)
        case .deleteArea: 
            areas[last] = nil; numbers[last, default: 1] += 1
            for i in connections.indices { connections[i]["areas"] = .array((connections[i]["areas"]?.items ?? []).filter { $0.text != last }) }
            return (204, nil)
        case .deleteCopy: areas = [:]; connections = []; for area in ShareArea.allCases { numbers[area.rawValue, default: 1] += 1 }; return (204, nil)
        case .connections: return (200, ["connections": .array(connections.map { .object($0) })])
        case .deleteConnection: connections.removeAll { $0["id"]?.text == last }; return (204, nil)
        case .changeConnection:
            guard let i = connections.firstIndex(where: { $0["id"]?.text == last }) else { return refuse(404, "not_found") }
            connections[i]["areas"] = call.content?["areas"]; return (204, nil)
        case .revokeClient: revoked.append(String(call.path.split(separator: "=").last ?? "")); return (204, nil)
        case .newPairing: pairing = ["state": "open"]; return (200, ["code": "ABCD-EFGH", "expires_at": "2026-06-17T17:10:00Z"])
        case .pairing: return (200, pairing)
        case .confirmPairing:
            guard pairing["state"]?.text == "claimed" else { return refuse(409, "not_ready") }
            guard call.content?["number"]?.int == number else { pairing = ["state": "denied", "reason": "wrong_number"]; return refuse(403, "wrong_number") }
            pairing = pairing.with("state", "confirmed"); return (200, ["authorization_id": "auth-1"])
        case .authorization: return (200, ["client": ["name": "x"]])
        case .consentToClient: return (200, ["redirect_url": "https://claude.ai/api/mcp/auth_callback?code=c"])
        case .approvePairing:
            pairing = pairing.with("state", "approved")
            connections.append(connection(1, call.content?["areas"])); return (204, nil)
        case .denyPairing: pairing = ["state": "denied", "reason": "denied"]; return (204, nil)
        case .signUp:
            left.append((areas, connections)); areas = [:]; connections = []; numbers = [:]
            return (200, ["access_token": "neu", "refresh_token": "neu", "expires_in": 3600])
        case .refresh: return isRefreshRefused ? refuse(400, "invalid_grant") : (200, ["access_token": "b", "refresh_token": "s", "expires_in": 3600])
        case .deleteAccount: areas = [:]; connections = []; return (204, nil)
        case .chat, .meal: return (500, nil)
        }
    }
}

private func id(_ number: Int) -> String { "00000000-0000-4000-8000-00000000000\(number)" }
private func connection(_ number: Int, _ areas: JSONValue? = ["sleep"]) -> [String: JSONValue] {
    ["id": .string(id(number)), "client_id": .string(id(number + 4)), "areas": areas ?? [], "write_areas": [], "created_at": "2026-06-10T10:00:00Z", "last_used": .null,
     "label": "Claude", "client_name": "Claude", "address": "https://claude.ai/api/mcp/auth_callback"]
}
private let claimed: JSONValue = ["state": "claimed", "label": "Claude", "client_name": "Clau\u{202E}de\n", "address": "https://claude.ai/api/mcp/auth_callback"]

/// Ein iPhone mit Werten, Uhr und Speicher.
@MainActor private final class Phone {
    let server = CopyServer()
    var world = World.shared, isDemo = false, canRead = true, waits: [Duration] = []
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
        let clock = Clock()
        self.clock = clock
        session = ServerSession(transport: server, store: server, isAllowed: { [weak self] in await self?.hasAssistant ?? false }, mayCopy: { [weak self] call in await self?.engine.allows(call) ?? false })
        engine = SyncEngine(session: session, state: state, host: SyncHost(
            isBlocked: { [weak self] in self?.isDemo ?? true }, values: { [weak self] in self.flatMap { $0.canRead ? $0.world.read : nil } },
            save: { [weak self] in self?.saved = try? JSONEncoder().encode($0) }, readRemovals: { [weak self] in try self?.order.map { try JSONDecoder().decode(Removals.self, from: $0) } },
            saveRemovals: { [weak self] in try self?.write($0) }, accountDeleted: { [weak self] in self?.accountDeletions += 1 }, now: { clock.now }, sleep: { [weak self] time in
                await self?.note(time)
                // Die Pause vor einem neuen Durchgang läuft im Test nie ab, die kurzen zwischen drei Versuchen sofort.
                if time > .seconds(9) { try await Task.sleep(for: .seconds(3600)) }
            }))
    }
    private(set) var clock = Clock()
    private func note(_ time: Duration) { waits.append(time) }
    func share(_ areas: [ShareArea]) async { engine.agree(); try? await engine.setUp(areas); await engine.run() }
    /// Neuer Einladungscode für den Assistenten, wie in `ServerZugang`.
    func signUp() async throws { hasAssistant = true; try await session.signUp(InviteCode("ABCDEFGH23")!); try await engine.startOver(); await engine.run() }
    func offline(_ kind: ServerCall.Kind, _ times: Int = 3) { server.refusals[kind] = Array(repeating: (0, ""), count: times) }
}
private final class Clock: @unchecked Sendable { var now = at(lastDay, 19) }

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
        try await phone.engine.change(try #require(phone.engine.state.connections?.first), to: [.sleep, .journal])
        // Was die Einrichtung nicht nennt, verschwindet auch aus der alten Kopie.
        await phone.share([.sleep])
        #expect(Set(phone.server.areas.keys) == ["sleep"] && phone.server.areas["sleep"] != [:] && phone.engine.state.connections?.first?.areas == [.sleep])
        // Dasselbe bei gesperrtem Schlüsselbund: Der Stand bleibt, statt als fremd zu gelten.
        phone.server.isLocked = true; try phone.restart()
        await phone.engine.run()
        #expect(phone.engine.state.shared == [.sleep] && phone.engine.leftover == nil && phone.engine.problem?.code == .notSaved)
        #expect(await phone.session.access() == .unreadable)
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
        await #expect(throws: ServerProblem(.offline)) { try await phone.engine.change(first, to: [.sleep]) }
        #expect(phone.engine.state.connections?.first?.areas == [.sleep, .load], "Was der Server nicht bestätigt hat, zeigt die Seite nicht")
        try await phone.engine.change(first, to: [.sleep])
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
        func text(_ hours: Double) -> SyncText.Freshness { SyncText.freshness(now.addingTimeInterval(-hours * 3600), now: now, calendar: berlin) }
        #expect(text(0).text == "heute, 19:00" && text(20).text == "gestern, 23:00" && !text(23.9).isOld)
        #expect(text(24).text == "vor 1\u{A0}Tag" && text(50) == .init(text: "vor 2\u{A0}Tagen", hint: "Öffne Lichtstand öfter, damit deine KI neue Werte bekommt.", isOld: true))
        #expect(SyncText.freshness(nil, now: now).text == "Noch nichts übertragen")
        let texts = ShareArea.allCases.flatMap { [$0.title, $0.content, $0.caution ?? ""] } + [SyncText.schedule, SyncText.neverShared, SyncText.expiry] + ServerProblem.Code.allCases.map { ServerProblem($0).copyText() }
        for word in ["live", "Echtzeit", "Ende zu Ende", "Abo", "Pro "] { for text in texts { #expect(!text.contains(word), "\(text)") } }
        for code in ServerProblem.Code.allCases { #expect(ServerProblem(code).copyText(calendar: berlin).hasSuffix("."), "\(code)") }
    }

    @Test func gespeicherterStandNenntKeineWerte() async throws {
        let phone = Phone()
        await phone.share(ShareArea.allCases)
        let text = String(decoding: try JSONEncoder().encode(phone.engine.state), as: UTF8.self)
        #expect(!text.contains("asleep") && !text.contains("score") && text.count < 2500, "\(text)")
    }
}
