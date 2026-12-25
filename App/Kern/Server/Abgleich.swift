import Foundation
import LichtstandAktionen
import LichtstandKit
import Observation

/// Die eigene KI des Nutzers: verbindet `SyncEngine` mit den Werten der App und merkt sich den Stand auf diesem iPhone.
@MainActor @Observable
final class Abgleich {
    static let shared = Abgleich()
    /// Ändert sich, was die Zustimmung sagt, bekommt der Schlüssel eine neue Nummer, und die App fragt erneut.
    private static let key = "ki.abgleich.1"

    /// `nil`, wenn die App ohne Server gebaut ist. Dann ist von der Funktion nichts zu sehen.
    @ObservationIgnored let engine: SyncEngine?
    @ObservationIgnored let pairing: PairingFlow?
    /// Was verbundene KIs ändern möchten. Gibt es, sobald die eigenen Daten da sind.
    private(set) var inbox: ChangeInbox?
    @ObservationIgnored private weak var model: AppModel?

    private init() {
        guard let session = ServerZugang.shared.session else { engine = nil; pairing = nil; return }
        var state = UserDefaults.standard.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(SyncState.self, from: $0) } ?? SyncState()
        #if DEBUG
        if NachgestellterServer.isOn { state = NachgestellterServer.copy }
        #endif
        let engine = SyncEngine(session: session, state: state, host: SyncHost(
            isBlocked: { Abgleich.shared.isBlocked }, values: { try await Abgleich.shared.values() }, save: { Abgleich.save($0) },
            readRemovals: { try Abgleich.readRemovals() }, saveRemovals: { try Abgleich.saveRemovals($0) }, accountDeleted: { Task { await ServerZugang.shared.accountIsGone() } },
            signInLost: { Task { await ServerZugang.shared.refreshAccess() } },
            takeChanges: { await Abgleich.shared.inbox?.run() }, rightsShrank: { Task { await Abgleich.shared.inbox?.sweep() } }))
        self.engine = engine
        pairing = PairingFlow(engine: engine, page: Self.page)
    }

    /// Adresse für die KI. Sie steht nicht im Repo, sondern kommt aus der Bau-Einstellung.
    static let address = ServerAdresse.current.map { $0.base.absoluteString + "/functions/v1/mcp" }
    /// Dort gibt man den Code ein und liest die Zahl ab. `nil`, wenn die Bau-Einstellung `SERVER_PAGE` fehlt.
    static let page: String? = {
        #if DEBUG
        if NachgestellterServer.isOn { return "seite.invalid" }
        #endif
        let name = (Bundle.main.object(forInfoDictionaryKey: "LSServerPage") as? String ?? "").trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? nil : name
    }()

    private var isBlocked: Bool { model.map { $0.isServerBlocked || !$0.isFullyLoaded } ?? true }

    /// Ließ sich Apple Health nicht lesen, bleibt auf dem Server der letzte gute Stand.
    private func values() async throws -> ReadContext? {
        guard let model else { return nil }
        var values = try await model.readContext()
        values.valuesFrom = model.lastRefresh
        return model.phase == .ready ? values : nil
    }

    private static func save(_ state: SyncState) {
        #if DEBUG
        if NachgestellterServer.isOn { return }      // Kein Test hinterlässt eine Freigabe.
        #endif
        if state == SyncState() { UserDefaults.standard.removeObject(forKey: key) } else if let data = try? JSONEncoder().encode(state) { UserDefaults.standard.set(data, forKey: key) }
    }

    /// Der Löschauftrag liegt bewusst nicht bei den eigenen Daten: „Alle eigenen Daten löschen“ leert deren Ordner und alle Einstellungen,
    /// dieser Auftrag muss das überstehen. Er nennt nur Bereiche und Kennungen des Servers.
    private static let removalsFile = URL.applicationSupportDirectory.appending(path: "Loeschauftrag/auftrag.json")

    private static func readRemovals() throws -> Removals? {
        #if DEBUG
        if NachgestellterServer.isOn { return NachgestellterServer.removals }
        #endif
        // Fehlt sie, gibt es keinen Auftrag. Ist sie nur gesperrt, wirft das Lesen.
        guard FileManager.default.fileExists(atPath: removalsFile.path(percentEncoded: false)) else { return nil }
        let data = try Data(contentsOf: removalsFile)
        return try? JSONDecoder().decode(Removals.self, from: data)
    }
    private static func saveRemovals(_ removals: Removals) throws {
        #if DEBUG
        if NachgestellterServer.isOn { return }
        #endif
        try FileManager.default.createDirectory(at: removalsFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        // Auch im Hintergrund lesbar, sobald das iPhone einmal entsperrt war.
        try JSONEncoder().encode(removals).write(to: removalsFile, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    // MARK: Anlässe

    func connect(_ model: AppModel) {
        self.model = model
        if inbox == nil, let engine { inbox = ChangeInbox(engine: engine, runner: model.actions, host: model) { Abgleich.shared.tell($0) } }
        engine?.changed(after: .seconds(2))
    }
    /// Neue Werte oder eigene Einträge.
    func changed() { engine?.changed() }
    /// Wartet, bis übertragen ist, was offen war.
    func run() async { await engine?.run() }

    // MARK: Änderungen der eigenen KI

    /// Bei offener App alle 20 Sekunden, aber nur, solange eine verbundene KI etwas ändern darf. Endet mit dem Aufrufer.
    func watch() async {
        Reminders.clearOwnAI()
        while !Task.isCancelled {
            if engine?.hasWriters == true { await inbox?.run() }
            do { try await Task.sleep(for: .seconds(20)) } catch { return }
        }
    }
    /// Holt und meldet gleich, ohne dass jemand darauf wartet.
    func takeChanges() { Task { await inbox?.run() } }
    func clearance() async -> String? { await inbox?.clearance() }
    private func tell(_ arrivals: ChangeInbox.Arrivals) {
        guard model?.data.settings.notifyOwnAI == true else { return }
        let waiting = waitingCount
        Task { await Reminders.tellOwnAI(arrivals, waiting: waiting) }
    }
    /// Vorschläge vom Server, die auf den Nutzer warten.
    private var waitingCount: Int { model?.data.changes.filter { $0.state == .waiting && $0.outside != nil }.count ?? 0 }

    /// Ob die Einstellungen die Zeile zeigen. Ohne bekannte Seite lässt sich nichts verbinden, aber was schon besteht, bleibt trennbar.
    var isOffered: Bool {
        guard let engine else { return false }
        return Self.page != nil || engine.leftover != nil || (engine.hasSomething && !engine.isUnchecked)
    }

    /// Zweite Zeile in den Einstellungen. Behauptet nie „nicht verbunden“, solange es niemand geprüft hat.
    var summary: String {
        guard let engine else { return "" }
        if engine.isStopping { return "Kopie wird gelöscht" }
        if engine.leftover != nil { return "Hinweis zu deiner früheren Kopie" }
        if isBlocked { return "Pausiert, Demo-Modus ist an" }
        if ServerZugang.shared.access == .expired { return "Anmeldung abgelaufen" }
        if engine.isUnchecked { return engine.connectionProblem == nil ? "Wird geprüft" : "Noch nicht geprüft" }
        if engine.isWithdrawing || engine.isApprovalOpen { return "Verbindung wird geprüft" }
        let waiting = waitingCount
        if waiting > 0 { return waiting == 1 ? "1\u{A0}Änderung wartet auf dich" : "\(waiting)\u{A0}Änderungen warten auf dich" }
        // Noch nie geladen: Dann steht hier nur, was das iPhone selbst weiß.
        guard let known = engine.state.connections else {
            guard engine.state.hasConsent else { return "Nicht verbunden" }
            let count = engine.state.shared.count
            return count == 1 ? "1\u{A0}Bereich freigegeben" : count == 0 ? "Kein Bereich freigegeben" : "\(count)\u{A0}Bereiche freigegeben"
        }
        let list = known.filter { !engine.leaving.contains($0.id) }
        if list.isEmpty { return "Nicht verbunden" }
        let names = Set(list.map(\.who.title))
        return names.count == 1 && list.count == 1 && list[0].who.kind != .computer ? "\(list[0].who.title) verbunden" : list.count == 1 ? "1\u{A0}Programm verbunden" : "\(list.count)\u{A0}Verbindungen"
    }
}
