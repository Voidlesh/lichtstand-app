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
    @ObservationIgnored private weak var model: AppModel?

    private init() {
        guard let session = ServerZugang.shared.session else { engine = nil; pairing = nil; return }
        var state = UserDefaults.standard.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(SyncState.self, from: $0) } ?? SyncState()
        #if DEBUG
        if NachgestellterServer.isOn { state = NachgestellterServer.copy }
        #endif
        let engine = SyncEngine(session: session, state: state, host: SyncHost(
            isBlocked: { Abgleich.shared.isBlocked }, values: { try await Abgleich.shared.values() }, save: { Abgleich.save($0) }))
        self.engine = engine
        pairing = PairingFlow(engine: engine)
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
        let values = try await model.readContext()
        return model.phase == .ready ? values : nil
    }

    private static func save(_ state: SyncState) {
        #if DEBUG
        if NachgestellterServer.isOn { return }      // Kein Test hinterlässt eine Freigabe.
        #endif
        if state == SyncState() { UserDefaults.standard.removeObject(forKey: key) } else if let data = try? JSONEncoder().encode(state) { UserDefaults.standard.set(data, forKey: key) }
    }

    // MARK: Anlässe

    func connect(_ model: AppModel) {
        self.model = model
        engine?.changed(after: .seconds(2))
    }
    /// Neue Werte oder eigene Einträge.
    func changed() { engine?.changed() }
    /// Wartet, bis übertragen ist, was offen war.
    func run() async { await engine?.run() }

    /// Zweite Zeile in den Einstellungen.
    var summary: String {
        guard let engine else { return "" }
        if isBlocked { return "Pausiert, Demo-Modus ist an" }
        if engine.state.isStopping { return "Kopie wird gelöscht" }
        guard engine.state.hasConsent else { return "Nicht verbunden" }
        // Noch nie geladen: Dann steht hier nur, was das iPhone selbst weiß.
        guard let known = engine.state.connections else { let count = engine.state.shared.count; return count == 1 ? "1\u{A0}Bereich freigegeben" : count == 0 ? "Kein Bereich freigegeben" : "\(count)\u{A0}Bereiche freigegeben" }
        let list = known.filter { !engine.state.leaving.contains($0.id) }
        if list.isEmpty { return "Nicht verbunden" }
        let names = Set(list.map(\.who.title))
        return names.count == 1 && list.count == 1 && list[0].who.kind != .computer ? "\(list[0].who.title) verbunden" : list.count == 1 ? "1\u{A0}Programm verbunden" : "\(list.count)\u{A0}Verbindungen"
    }
}
