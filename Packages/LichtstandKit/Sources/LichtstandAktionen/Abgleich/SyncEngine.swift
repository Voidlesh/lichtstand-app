import Foundation
import LichtstandKit
import Observation

/// Was der Abgleich von der App braucht.
public struct SyncHost: Sendable {
    /// Beispieldaten oder noch nicht geladen: Dann geht nichts Eigenes hinaus. Verlangtes Löschen und Trennen läuft trotzdem, es braucht keine Werte.
    var isBlocked: @MainActor @Sendable () -> Bool
    /// Werte von jetzt, mit allem Eingetragenen. `nil`, wenn Apple Health sich nicht lesen ließ: Ein leerer Stand ersetzt nie einen guten.
    var values: @MainActor @Sendable () async throws -> ReadContext?
    var save: @MainActor @Sendable (SyncState) -> Void
    /// Der Löschauftrag hat eine eigene Datei. Beides wirft, wenn sie gerade nicht zugänglich ist.
    var readRemovals: @MainActor @Sendable () throws -> Removals?
    var saveRemovals: @MainActor @Sendable (Removals) throws -> Void
    /// Das Konto ist nach „Nur hier löschen“ jetzt auch auf dem Server weg.
    var accountDeleted: @MainActor @Sendable () -> Void
    /// Der Server nimmt die Anmeldung nicht mehr an. Das zeigt sich oft im Hintergrund, während eine ganz andere Seite offen ist.
    var signInLost: @MainActor @Sendable () -> Void
    /// Holt vor dem Übertragen, was eine verbundene KI ändern möchte. So enthält die neue Kopie es schon.
    var takeChanges: @MainActor @Sendable () async -> Void
    /// Eine KI wurde getrennt oder darf weniger. Wartende Karten dazu müssen sofort weg.
    var rightsShrank: @MainActor @Sendable () -> Void
    var now: @Sendable () -> Date, sleep: @Sendable (Duration) async throws -> Void

    public init(isBlocked: @escaping @MainActor @Sendable () -> Bool, values: @escaping @MainActor @Sendable () async throws -> ReadContext?, save: @escaping @MainActor @Sendable (SyncState) -> Void,
                readRemovals: @escaping @MainActor @Sendable () throws -> Removals?, saveRemovals: @escaping @MainActor @Sendable (Removals) throws -> Void,
                accountDeleted: @escaping @MainActor @Sendable () -> Void = {}, signInLost: @escaping @MainActor @Sendable () -> Void = {},
                takeChanges: @escaping @MainActor @Sendable () async -> Void = {}, rightsShrank: @escaping @MainActor @Sendable () -> Void = {},
                now: @escaping @Sendable () -> Date = { Date() }, sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }) {
        self.isBlocked = isBlocked; self.values = values; self.save = save; self.readRemovals = readRemovals; self.saveRemovals = saveRemovals
        self.accountDeleted = accountDeleted; self.signInLost = signInLost; self.takeChanges = takeChanges; self.rightsShrank = rightsShrank; self.now = now; self.sleep = sleep
    }
}

/// Hält die Kopie der freigegebenen Bereiche auf dem Server aktuell und löscht, was nicht mehr freigegeben ist.
/// Alles läuft nacheinander in `pass`: So kann kein verspätetes Löschen eine neue Freigabe treffen.
/// Verlangte Löschungen stehen in `removals`, nie in `state`: Kein neuer Stand vergisst, dass dort noch etwas liegt.
@MainActor @Observable
public final class SyncEngine {
    public private(set) var state: SyncState
    private var removals = Removals()
    /// Warum die letzte Übertragung oder Löschung nicht ging.
    public private(set) var problem: ServerProblem?
    public private(set) var isWorking = false
    /// Aus der letzten Antwort des Servers. `nil`: noch nicht gefragt.
    public private(set) var account: AccountState?
    public private(set) var connectionProblem: ServerProblem?
    /// Der Server hat bestätigt, dass Kopie und Verbindungen weg sind. Gilt, bis neu eingerichtet wird.
    public private(set) var hasConfirmedStop = false
    /// Der Server hat nach dem letzten Ablehnen mit offenem Ausgang bestätigt, dass daraus keine Verbindung besteht.
    public private(set) var hasWithdrawn = false

    @ObservationIgnored let session: ServerSession
    @ObservationIgnored private let host: SyncHost
    /// In der Einrichtung zugestimmt, aber noch nicht angemeldet. Erlaubt nur das Anmelden, nie eine Übertragung.
    @ObservationIgnored private var hasAgreed = false
    @ObservationIgnored private var hasReadRemovals = false
    /// Der Löschauftrag ließ sich nicht sichern. Bis dahin sichert die App auch keinen Stand, der ihn voraussetzt.
    @ObservationIgnored private var isUnsaved = false
    @ObservationIgnored private var wanted = 0
    @ObservationIgnored private var finished = 0
    @ObservationIgnored private var waiting: [Int: AsyncStream<Void>.Continuation] = [:]
    @ObservationIgnored private var failures = 0
    /// Zählt jeden Wechsel der Anmeldung. Was davor begann, schreibt danach nichts mehr.
    @ObservationIgnored private var round = 0
    /// Zählt getrennte Verbindungen und gelöschte Bereiche.
    @ObservationIgnored private var cuts = 0
    @ObservationIgnored private var listsWanted = 0
    @ObservationIgnored private var telling: Task<Void, any Error>?
    @ObservationIgnored private var listing: Task<Void, Never>?
    @ObservationIgnored private var current: Task<Void, Never>?
    @ObservationIgnored private var pause: Task<Void, Never>?
    @ObservationIgnored private var upload: Task<Void, any Error>?
    /// Freigaben, mit denen der gerade gesendete Inhalt entstand. Ändern sie sich, geht er nicht mehr hinaus.
    @ObservationIgnored private var basis: [ShareArea] = []

    public init(session: ServerSession, state: SyncState = SyncState(), host: SyncHost) {
        self.session = session; self.state = state; self.host = host
        try? readRemovals()
    }

    // MARK: Was noch wegmuss

    /// Übertragung beendet, aber vom Server noch nicht bestätigt.
    public var isStopping: Bool { removals.order.map { $0.hasEverything || $0.hasAccount } ?? false }
    public var deleting: [ShareArea] { ShareArea.allCases.filter { removals.order?.areas.contains($0) == true } }
    /// Verbindungen, die gerade getrennt werden.
    public var leaving: Set<String> { (removals.order?.connections ?? []).union(unwanted.map(\.id)) }
    /// Abgelehnt, aber noch offen, ob daraus schon eine Verbindung wurde.
    public var isWithdrawing: Bool { removals.order?.known != nil }
    private var unwanted: [AIConnection] { removals.order?.known.map { known in (state.connections ?? []).filter { known[$0.id] != $0.created } } ?? [] }
    /// Was dort liegt und sich von hier nicht mehr löschen lässt.
    public var leftover: Removals.Leftover? { removals.leftover }
    public func dismissLeftover() { note { $0.dismissLeftover() } }

    /// Angemeldet, aber dieses iPhone weiß nicht, was dort noch besteht. Bis dahin heißt es „wird geprüft“ und nie „nicht verbunden“.
    public var isUnchecked: Bool { state.signIn != nil && !state.hasConsent && state.connections == nil && !isStopping }
    /// Dort besteht etwas, oder es könnte dort etwas bestehen.
    public var hasSomething: Bool { state.hasConsent || state.hasCopy || isStopping || isUnchecked }
    private var hasDeletions: Bool { removals.order != nil }
    private var hasWithdrawnRights: Bool { (state.connections ?? []).contains(where: \.isWaitingForServer) }
    /// Von früher liegt dort vielleicht eine Kopie, die niemand liest und zu der es hier keine Freigabe gibt. Sie geht von selbst weg.
    private var mayHoldOrphan: Bool { state.mayHoldOldCopy && !state.hasConsent && state.connections?.isEmpty == true && !isStopping }

    private func readRemovals() throws {
        guard !hasReadRemovals else { return }
        if let found = try host.readRemovals() { removals.take(found) }
        hasReadRemovals = true
    }

    /// Sichert immer, auch wenn sich nichts geändert hat: Die Datei könnte inzwischen fehlen.
    private func note(_ change: (inout Removals) -> Void) {
        change(&removals)
        saveRemovals()
    }
    private func saveRemovals() {
        do {
            // Ohne den alten Auftrag zu kennen, überschriebe das ihn.
            try readRemovals()
            try host.saveRemovals(removals)
            if isUnsaved { isUnsaved = false; host.save(state) }
        } catch { isUnsaved = true }
    }
    private func ask(_ more: (inout Removals.Order) -> Void) {
        guard let id = state.signIn else { return }
        note { $0.ask(id, lastSent: state.lastSent, more) }
    }

    private func change(_ change: (inout SyncState) -> Void) {
        var next = state
        change(&next)
        guard next != state else { return }
        state = next
        if !isUnsaved { host.save(next) }
    }

    // MARK: Anmeldung

    /// Gleicht Stand und Auftrag mit der Anmeldung im Schlüsselbund ab. Beides gilt nur zusammen mit der, zu der es gehört: Kommt der Stand
    /// aus der Sicherung eines anderen iPhones oder ist die Anmeldung weg, geht damit nichts mehr hinaus.
    private func attach() async throws {
        try readRemovals()
        let found = try await session.signIn()
        // Mit abgelaufener Anmeldung lässt sich der Rest nicht mehr löschen.
        let isLost = found?.isExpired == true && isStopping
        let losesOrder = removals.order.map { $0.signIn != found?.id || isLost } ?? false, losesState = state.signIn.map { $0 != found?.id || isLost } ?? false
        if losesOrder || losesState { leaveBehind(found) }
        // Die Anmeldung gab es schon, der Stand fehlt: Was dort besteht, sagt nur der Server.
        if state.signIn == nil, let found, !found.isExpired { change { $0 = SyncState(signIn: found.id, mayHoldOldCopy: true) } }
        // Ist sie dazu abgelaufen, sagt es niemand mehr.
        if state.signIn == nil, let found, found.isExpired {
            note { $0.giveUp(until: host.now().addingTimeInterval(SyncText.keepingTime), isUnsure: $0.order == nil) }
            change { $0 = SyncState(signIn: found.id, connections: []) }
        }
    }

    /// Kopie und Verbindungen bestehen weiter, sind von hier aber nicht mehr zu erreichen. Das sagt die App, bis der Nutzer es gelesen hat.
    /// `found`: was jetzt im Schlüsselbund liegt. Ist es abgelaufen, gilt der Hinweis dafür schon als gegeben.
    private func leaveBehind(_ found: ServerSession.SignIn?) {
        let isKnown = state.hasCopy || removals.order?.hasCopy == true, isThere = isKnown || (state.mayHoldOldCopy && !state.hasConsent)
        let until = ([state.lastSent, removals.order?.lastSent].compactMap { $0 }.max() ?? host.now()).addingTimeInterval(SyncText.keepingTime)
        note { $0.giveUp(until: isThere && until > host.now() ? until : nil, isUnsure: !isKnown) }
        restart()
        change { $0 = found.map { $0.isExpired ? SyncState(signIn: $0.id, connections: []) : SyncState() } ?? SyncState() }
    }

    private func restart() {
        round += 1
        upload?.cancel(); pause?.cancel()
        problem = nil; connectionProblem = nil; account = nil; failures = 0
    }

    /// Nach einem neuen Einladungscode: ein neues, leeres Konto. Auswahl und Zustimmung von vorher gelten dafür nicht.
    public func startOver() async throws {
        try await attach()
        guard let id = state.signIn else { return }
        change { if !$0.hasConsent { $0 = SyncState(signIn: id, connections: []) } }
    }

    /// Nach dem Löschen des Kontos oder dem Vergessen der Anmeldung. `isDeleted`: Der Server hat bestätigt, dass dort nichts mehr liegt.
    public func forget(isDeleted: Bool) async {
        if isDeleted { restart(); note { $0.confirmAccount() }; change { $0 = SyncState() } }
        try? await attach()
    }

    // MARK: Freigeben

    public func agree() { hasAgreed = true }
    public func disagree() { hasAgreed = false }

    /// Letzte Frage vor dem Senden, siehe `ServerSession`.
    public func allows(_ call: ServerCall) -> Bool {
        guard !host.isBlocked() else { return false }
        switch call.kind {
        case .signUp: return hasAgreed || state.hasConsent
        // Nur Namen von Bereichen, vom Nutzer gerade umgeschaltet. Geht auch bei einer Verbindung, die er hier erst wiederfindet.
        case .changeConnection: return state.signIn != nil && !isStopping
        // Hinaus geht dabei nichts. Gefragt wird nur, wenn eine KI ändern darf.
        case .changes: return hasWriters
        default:
            guard state.hasConsent, !isStopping else { return false }
            guard let area = call.area else { return true }
            return state[area]?.phase == .on && state.shared == basis
        }
    }

    /// Schließt die Einrichtung ab. Setzt Zustimmung und Auswahl für genau diese Anmeldung und ergänzt nie eine frühere.
    public func setUp(_ areas: [ShareArea]) async throws {
        try await attach()
        guard hasAgreed, let id = state.signIn, !isStopping, !areas.isEmpty else { throw ServerProblem(.noConsent) }
        let old = ShareArea.allCases.filter { !areas.contains($0) && (state.mayHoldOldCopy || state[$0] != nil) }
        if !old.isEmpty { ask { $0.areas.formUnion(old) } }
        change { state in
            let before = state
            state = SyncState(signIn: id, connections: before.connections); state.hasConsent = true
            for area in areas { state[area] = before[area]?.phase == .on ? before[area] : SyncState.Area() }
        }
        hasAgreed = false; hasConfirmedStop = false
        upload?.cancel()
        start()
    }

    /// Ein Bereich, dessen Kopie gerade gelöscht wird, lässt sich erst danach wieder freigeben.
    public func mayShare(_ area: ShareArea) -> Bool { !isStopping && !deleting.contains(area) }

    public func share(_ areas: [ShareArea]) {
        guard state.hasConsent else { return }
        change { for area in areas where mayShare(area) && $0[area]?.phase != .on { $0[area] = SyncState.Area() } }
        start()
    }

    /// Wirkt hier sofort. Auf dem Server gilt es, sobald `deleting` den Bereich nicht mehr nennt.
    public func stopSharing(_ area: ShareArea) {
        guard state[area] != nil else { return }
        // Was der Server selbst beendet hat, liegt dort nicht mehr. Doch dann stimmt vielleicht sein Stand nicht mit unserem überein: lieber einmal zu viel löschen.
        ask { $0.areas.insert(area) }
        change { $0[area] = nil }
        host.rightsShrank()
        upload?.cancel()
        start()
    }

    /// Beendet alles: Kopie löschen, jede Verbindung trennen, Zustimmung vergessen. `deletesAccount`: danach auch das Konto.
    /// Ist der Auftrag gesichert, übersteht er alles, was die App hier löscht. Sonst wirft es.
    public func stopEverything(deletesAccount: Bool = false) async throws {
        try await attach()
        guard let id = state.signIn else { return }
        let mayHoldCopy = state.hasCopy || state.hasConsent || (state.mayHoldOldCopy && state.connections == nil)
        let before = removals, wasUnsaved = isUnsaved
        ask {
            if deletesAccount { $0.hasAccount = true }
            if !deletesAccount || mayHoldCopy { $0.hasEverything = true }
        }
        // Die Seite sagt dann, es sei nichts gelöscht. Also darf es auch nicht später geschehen.
        guard !isUnsaved else { removals = before; isUnsaved = wasUnsaved; throw ServerProblem(.notSaved) }
        hasAgreed = false
        change { $0 = SyncState(signIn: id, connections: $0.connections, mayHoldOldCopy: true) }
        host.rightsShrank()
        upload?.cancel(); pause?.cancel()
        start()
    }

    /// Der Nutzer benutzt sein Konto wieder, bevor es nach „Nur hier löschen“ gelöscht war. Kopie und Verbindungen gehen trotzdem weg.
    public func keepAccount() { if removals.order?.hasAccount == true { note { $0.keepAccount() }; start() } }

    // MARK: Verbindungen

    /// Lädt schon jemand, folgt danach noch einmal: Dessen Liste könnte von vorher sein.
    public func loadConnections() async {
        guard !host.isBlocked() else { return }
        listsWanted += 1
        if listing == nil {
            listing = Task {
                var seen: Int
                repeat {
                    seen = listsWanted
                    do { try await attach(); try await fetchConnections(); connectionProblem = nil } catch { if let problem = error as? ServerProblem { connectionProblem = problem; if problem.code == .unauthorized { host.signInLost() } } }
                } while seen != listsWanted
                listing = nil
            }
        }
        await listing?.value
    }

    private func fetchConnections() async throws {
        let started = round
        guard state.signIn != nil else { return }
        var list: [JSONValue]?, before = 0
        // Eine Liste von vor dem Trennen nennt die getrennte Verbindung noch.
        repeat { before = cuts; list = try await session.perform(.connections)?["connections"]?.items } while before != cuts && started == round
        guard started == round else { return }
        guard let list else { throw ServerProblem(.unavailable) }
        var found = list.compactMap(AIConnection.init)
        for i in found.indices { found[i].keep(from: state.connections?.first { $0.id == found[i].id }) }
        change { $0.connections = found }
        // Mit demselben Programm neu verbunden: Dessen Zustimmung gilt wieder.
        let again = Set(found.map(\.clientID)).intersection(removals.order?.clients ?? [])
        if !again.isEmpty { note { $0.confirm(clients: again) } }
    }

    private func edit(_ id: String, _ change: (inout AIConnection) -> Void) {
        self.change { state in if let i = state.connections?.firstIndex(where: { $0.id == id }) { change(&state.connections![i]) } }
    }

    /// Ändert die Rechte. Schlägt es fehl, bleibt der alte Stand sichtbar, bis auf entzogene Rechte zum Ändern: Ausgeführt wird nur auf
    /// diesem iPhone, also gilt ein Entzug hier sofort und auch ohne Netz. Den Server fragt dann der nächste Durchgang.
    public func change(_ connection: AIConnection, to areas: [ShareArea], writing: [ShareArea]) async throws {
        guard !host.isBlocked() else { throw ServerProblem(.noConsent) }
        guard !areas.isEmpty else { throw ServerProblem(.invalidRequest) }
        let writing = ShareArea.changeable.filter { writing.contains($0) && areas.contains($0) }
        let lost = connection.writeAreas.filter { !writing.contains($0) }
        if !lost.isEmpty {
            edit(connection.id) { $0.withdrawn = ShareArea.changeable.filter(Set($0.withdrawn + lost).contains) }
            host.rightsShrank()
        }
        try await tell(connection) { _ in (areas, writing) }
    }

    /// Nacheinander, damit beim Server zuletzt ankommt, was zuletzt gewählt wurde. `rights` rechnet mit dem Stand, wenn sie an der Reihe ist.
    private func tell(_ connection: AIConnection, _ rights: @escaping @MainActor (AIConnection) -> (areas: [ShareArea], writing: [ShareArea])) async throws {
        let before = telling
        let task = Task {
            _ = await before?.result
            guard let now = state.connections?.first(where: { $0.id == connection.id }) else { throw ServerProblem(.notFound) }
            let (areas, writing) = rights(now)
            try await tell(now, areas, writing)
        }
        telling = task
        try await task.value
    }

    private func tell(_ connection: AIConnection, _ areas: [ShareArea], _ writing: [ShareArea]) async throws {
        let started = round
        do { try await session.perform(.changeConnection(connection, areas, writing: writing)) } catch let problem as ServerProblem where problem.code == .notFound {
            change { $0.connections?.removeAll { $0.id == connection.id } }
            host.rightsShrank()
            throw problem
        }
        guard started == round else { return }
        // Eine Liste, die gerade unterwegs ist, nennt noch die alten Rechte.
        cuts += 1
        edit(connection.id) { $0.areas = areas; $0.writeAreas = writing; 
            // Nur was während der Anfrage dazukam, ist noch offen.
            $0.withdrawn = $0.withdrawn.filter { writing.contains($0) && !connection.withdrawn.contains($0) }
        }
    }

    /// Rechte, die hier schon weg sind, auch auf dem Server beenden. Bis dahin lehnt dieses iPhone ab, was noch kommt.
    private func tellWithdrawn() async throws {
        for connection in state.connections ?? [] where connection.isWaitingForServer && !leaving.contains(connection.id) {
            do { try await tell(connection) { ($0.areas, $0.mayChange) } } catch let problem as ServerProblem where problem.code == .notFound {}
        }
    }

    /// Gilt nur für Kommendes: Was schon wartet, wartet weiter auf den Nutzer.
    public func setSkipsAsking(_ connection: AIConnection, _ isOn: Bool) { edit(connection.id) { $0.skipsAsking = isOn } }

    public func disconnect(_ connection: AIConnection) {
        ask { $0.connections.insert(connection.id) }
        host.rightsShrank()
        start()
    }

    // MARK: Ändern

    var isBlocked: Bool { host.isBlocked() }
    /// Mindestens eine KI darf etwas ändern. Sonst fragt die App nie nach Änderungen.
    public var hasWriters: Bool { !isStopping && state.signIn != nil && (state.connections ?? []).contains { !rights($0).isEmpty } }
    /// Was hier gilt, auch wenn der Server ein Trennen oder Löschen noch nicht bestätigt hat.
    private func rights(_ connection: AIConnection) -> [ShareArea] {
        isStopping || leaving.contains(connection.id) ? [] : connection.mayChange.filter { !deleting.contains($0) }
    }
    func connection(_ id: UUID) -> AIConnection? { state.connections?.first { $0.id == id.uuidString.lowercased() } }
    public func rights(of id: UUID) -> ConnectionRights? {
        guard let connection = connection(id) else { return nil }
        let areas = rights(connection)
        return areas.isEmpty ? nil : ConnectionRights(areas: Set(areas), skipsAsking: connection.skipsAsking && areas.contains(.training), seen: state.seen)
    }
    /// Frisch vom Server. Danach gilt, was er sagt, und was hier schon entzogen ist.
    func refreshConnections() async throws { try await attach(); try await fetchConnections() }

    /// Frisch vom Server, direkt vor dem Erlauben: Kennung und Beginn jeder Verbindung.
    func knownConnections() async throws -> [String: Date] {
        try await fetchConnections()
        guard let list = state.connections else { throw ServerProblem(.unavailable) }
        return Dictionary(list.map { ($0.id, $0.created) }, uniquingKeysWith: { $1 })
    }

    /// Abgelehnt, nachdem ein Erlauben ohne Antwort geblieben war: trennt, was seit `known` dazugekommen ist, notfalls nach einem Neustart.
    func withdraw(known: [String: Date]) async {
        hasWithdrawn = false
        ask { $0.known = $0.known ?? known }
        await run()
    }

    // MARK: Ablauf

    /// Es gibt vielleicht neue Werte. Schnelle Änderungen hintereinander werden zusammengefasst.
    public func changed(after delay: Duration = .seconds(10)) {
        pause?.cancel()
        pause = Task { [weak self, host] in
            try? await host.sleep(delay)
            if !Task.isCancelled { self?.start() }
        }
    }

    private func start() { Task { await run() } }

    /// Löscht und überträgt, was offen ist, und kehrt danach zurück. Läuft schon etwas, folgt danach genau ein weiterer Durchgang.
    /// Wird der Wartende abgebrochen, etwa weil iOS die Laufzeit im Hintergrund zurücknimmt, kehrt es sofort zurück.
    public func run() async {
        wanted += 1
        let goal = wanted, (done, end) = AsyncStream<Void>.makeStream()
        waiting[goal] = end
        begin()
        for await _ in done {}
        guard waiting.removeValue(forKey: goal) != nil else { return }
        // Abgebrochen. Wartet sonst niemand, endet auch der Durchgang. Was offen ist, bleibt offen.
        if waiting.isEmpty { current?.cancel() }
    }

    private func begin() {
        guard current == nil else { return }
        pause?.cancel()
        current = Task {
            while finished < wanted, !Task.isCancelled {
                let goal = wanted
                await pass()
                finished = goal
                for number in waiting.keys where number <= goal { waiting.removeValue(forKey: number)?.finish() }
            }
            current = nil
            if finished < wanted { begin() }
        }
    }

    private func pass() async {
        do {
            if isUnsaved { saveRemovals() }
            try await attach()
        } catch { problem = error as? ServerProblem ?? ServerProblem(.notSaved); return }
        let mayCopy = !host.isBlocked()
        guard state.signIn != nil, hasDeletions || (mayCopy && (isUnchecked || mayHoldOrphan || !state.shared.isEmpty || hasWriters || hasWithdrawnRights)) else { problem = nil; return }
        var started = round
        isWorking = true; defer { isWorking = false }
        do {
            // Immer zuerst: Reicht die Zeit im Hintergrund nicht, ist wenigstens das Zugesagte erledigt.
            try await delete()
            started = round
            var left: ServerProblem?
            if !host.isBlocked() {
                if isUnchecked { await loadConnections(); left = connectionProblem }
                if mayHoldOrphan, started == round {
                    try await trying { try await session.perform(.deleteCopy) }
                    guard started == round else { return }
                    change { $0.mayHoldOldCopy = false }
                }
                try await tellWithdrawn()
                await host.takeChanges()
                guard started == round else { return }
                if !host.isBlocked(), !state.shared.isEmpty { left = try await transfer() }
            }
            guard started == round else { return }
            settle(left)
        } catch let found as ServerProblem {
            // Zurückgezogen, während etwas unterwegs war. Der nächste Durchgang räumt auf.
            guard started == round, found.code != .noConsent else { return }
            settle(found)
            // Ist die Anmeldung weg, wird aus dem Auftrag ein Hinweis.
            if found.code == .unauthorized { try? await attach(); host.signInLost() }
        } catch {}      // abgebrochen
    }

    private func settle(_ found: ServerProblem?) {
        problem = found
        guard let found, found.isPassing else { failures = 0; return }
        failures += 1
        changed(after: .seconds(min(60 << min(failures - 1, 4), 900)))
    }

    /// Drei Versuche mit wachsendem Abstand. `isShort`: nur einer, weil es vorhin schon nicht ging.
    @discardableResult private func trying<Value: Sendable>(isShort: Bool = false, _ work: () async throws -> Value) async throws -> Value {
        for wait in isShort ? [] : [2, 8] {
            do { return try await work() } catch let problem as ServerProblem where problem.isPassing { try await host.sleep(.seconds(wait)) }
        }
        return try await work()
    }

    // MARK: Löschen

    private func delete() async throws {
        let started = round
        if removals.order?.hasAccount == true {
            try await trying { try await session.deleteAccount() }
            guard started == round else { return }
            restart()
            note { $0.confirmAccount() }
            change { $0 = SyncState() }
            hasConfirmedStop = true
            host.accountDeleted()
            return
        }
        if removals.order?.hasEverything == true {
            // Die Liste nennt die Programme, deren Zustimmung danach zu widerrufen ist. Fehlt sie, zählt der letzte bekannte Stand.
            try? await fetchConnections()
            let clients = Set((state.connections ?? []).map(\.clientID))
            try await trying { try await session.perform(.deleteCopy) }
            guard started == round, let id = state.signIn else { return }
            cuts += 1
            note { $0.confirmEverything(clients: clients) }
            change { $0 = SyncState(signIn: id, connections: []) }
            hasConfirmedStop = true; hasWithdrawn = true
        }
        try await findUnwanted()
        guard started == round else { return }
        while let area = deleting.first {
            try await trying { do { try await session.perform(.deleteArea(area)) } catch let problem as ServerProblem where problem.code == .notFound {} }
            guard started == round else { return }
            cuts += 1
            note { $0.confirm(area) }
            change { state in
                // Inzwischen wieder freigegeben: Der Server vergibt dafür eine neue Nummer.
                if state[area] != nil { state[area] = SyncState.Area() }
                // Er nimmt den Bereich auch aus den Rechten jeder Verbindung.
                for i in (state.connections ?? []).indices { state.connections?[i].areas.removeAll { $0 == area }; state.connections?[i].writeAreas.removeAll { $0 == area } }
            }
        }
        while let id = removals.order?.connections.min() {
            if let call = ServerCall.deleteConnection(id) {
                try await trying { do { try await session.perform(call) } catch let problem as ServerProblem where problem.code == .notFound {} }
            }
            guard started == round else { return }
            cuts += 1
            let client = state.connections?.first { $0.id == id }?.clientID
            let isUsed = state.connections?.contains { $0.id != id && $0.clientID == client } == true
            note { $0.confirm(connection: id, client: isUsed ? nil : client) }
            change { $0.connections?.removeAll { $0.id == id } }
        }
        if isWithdrawing { note { $0.confirmWithdrawal() }; hasWithdrawn = true }
        // Getrennt ist die KI schon. Der Widerruf räumt nur auf und hält deshalb nichts auf.
        for client in (removals.order?.clients ?? []).sorted() {
            guard let call = ServerCall.revokeClient(client) else { note { $0.confirm(clients: [client]) }; continue }
            guard let (status, _) = try? await session.authorized(call) else { return }
            guard started == round else { return }
            if status < 500, status != 401, status != 429 { note { $0.confirm(clients: [client]) } }
        }
    }

    /// Erst ablehnen, dann nachsehen: Danach kann aus dem Vorgang keine Verbindung mehr werden.
    private func findUnwanted() async throws {
        guard isWithdrawing else { return }
        let started = round
        try await trying { try await session.perform(.denyPairing) }
        try await trying { try await fetchConnections() }
        guard started == round else { return }
        let found = Set(unwanted.map(\.id))
        if !found.isEmpty { ask { $0.connections.formUnion(found) } }
    }

    // MARK: Übertragen

    /// Überträgt auch, was sich nicht geändert hat: Der Nutzer will sehen, dass es geht.
    public func uploadNow() async {
        change { for area in $0.shared { $0[area]?.sent = nil; $0[area]?.refused = nil; $0[area]?.refusal = nil } }
        await run()
    }

    /// Kehrt mit dem Grund zurück, wenn einzelne Bereiche nicht gingen. Einer hält die übrigen nie auf.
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
        // Beispieldaten inzwischen: Dann ist nichts zu übertragen. Sonst ließen sich die Werte nicht lesen, und das darf nicht wie ein Erfolg aussehen.
        guard var values = try await host.values() else { return host.isBlocked() ? nil : ServerProblem(.notLoaded) }
        guard started == round, state.shared == areas else { return nil }
        values.shared = Set(areas)
        basis = areas
        let context = values
        let contents = await Task.detached(priority: .utility) { areas.map { area in (area: area, data: try? AreaExport.content(area, in: context)) } }.value
        var left: ServerProblem?
        // Das biologische Alter zuerst: Endet das Journal, stehen dort sonst noch Alkohol und Rauchen.
        for (area, content) in contents.sorted(by: { $0.area == .body && $1.area != .body }) {
            guard started == round, state.shared == areas else { return left }
            // Ließ sich nicht lesen: Auf dem Server bleibt der letzte gute Stand.
            guard let data = content else { left = ServerProblem(.notLoaded); continue }
            let mark = SyncState.mark(data)
            guard state.needsUpload(area, mark, now: host.now()) else {
                if state[area]?.refused == mark { left = state[area]?.problem ?? left }
                continue
            }
            guard let sharing = state[area]?.sharing, let call = ServerCall.putArea(area, data, sharing: sharing) else { left = ServerProblem(.unavailable); continue }
            do {
                try await trying(isShort: left?.isPassing == true) {
                    let task = Task { [session] in _ = try await session.perform(call) }
                    upload = task; defer { upload = nil }
                    try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
                }
                guard started == round else { return nil }
                change { state in
                    state[area]?.sent = mark; state[area]?.sentAt = host.now(); state[area]?.refused = nil; state[area]?.refusal = nil
                    if area == .training, let time = data["as_of"]?.text.flatMap(Date.init(serverText:)) { state.seen.note(SeenObjects.marks(plans: context.plans, routines: context.routines), asOf: time) }
                }
            } catch let problem as ServerProblem {
                guard started == round else { return nil }
                left = problem
                switch problem.code {
                case .sharingStopped:
                    change { if $0[area]?.phase == .on { $0[area]?.phase = .ended } }
                    // Der Rest entstand noch mit dieser Freigabe. Ein neuer Durchgang rechnet ohne sie.
                    start()
                    return left
                // Derselbe Inhalt käme wieder zurück. Erst ein anderer oder „Jetzt übertragen“ versucht es neu.
                case .areaTooLarge, .invalidRequest, .notFound: change { $0[area]?.refused = mark; $0[area]?.refusal = problem.code.rawValue }
                case .internal, .unavailable: break
                default: throw problem
                }
            }
        }
        return left
    }
}
