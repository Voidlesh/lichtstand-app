import Foundation
import LichtstandAktionen
import Observation
import Security

/// Zugang im Schlüsselbund: nur auf diesem iPhone, nach dem ersten Entsperren auch im Hintergrund lesbar.
struct ZugangsTresor: TokenStore {
    struct Failure: Error { let status: OSStatus }

    private static let query: [String: any Sendable] = [
        kSecClass as String: kSecClassGenericPassword as String, kSecAttrService as String: "lichtstand.server", kSecAttrAccount as String: "zugang",
    ]

    func read() throws -> ServerToken? {
        var request: [String: Any] = Self.query
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = item as? Data else { throw Failure(status: status) }
        // Unlesbar gilt als nicht da: Dann hilft ein neuer Code.
        return try? JSONDecoder().decode(ServerToken.self, from: data)
    }

    /// Überschreibt an Ort und Stelle. Zwischen Löschen und Anlegen könnte der Zugang sonst verloren gehen.
    func save(_ token: ServerToken) throws {
        let data = try JSONEncoder().encode(token)
        let values: [String: Any] = [kSecValueData as String: data, kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        var status = SecItemUpdate(Self.query as CFDictionary, values as CFDictionary)
        if status == errSecItemNotFound {
            let item: [String: Any] = (Self.query as [String: Any]).merging(values) { _, new in new }
            status = SecItemAdd(item as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw Failure(status: status) }
    }

    func delete() throws { try Self.remove(Self.query) }

    /// Bis Fassung 1.0 lag hier der eigene Claude-Schlüssel des Nutzers. Ihn braucht nichts mehr.
    private static let oldKey: [String: any Sendable] = [
        kSecClass as String: kSecClassGenericPassword as String, kSecAttrService as String: "lichtstand.coach", kSecAttrAccount as String: "claude-api-key",
    ]

    /// `nil`, wenn der Schlüsselbund keine Auskunft gibt.
    static func hasOldKey() -> Bool? {
        #if DEBUG
        if NachgestellterServer.isOn { return NachgestellterServer.hasOldKey }
        #endif
        switch SecItemCopyMatching(oldKey as CFDictionary, nil) {
        case errSecSuccess: return true
        case errSecItemNotFound: return false
        default: return nil
        }
    }

    static func removeOldKey() { try? remove(oldKey) }

    private static func remove(_ query: [String: any Sendable]) throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw Failure(status: status) }
    }
}

/// Zustand der Verbindung zum Server für die Oberfläche: Zustimmung, Anmeldung, Kontingent. Gefragt wird immer über `session`.
@MainActor @Observable
final class ServerZugang {
    static let shared = ServerZugang()
    /// Ändert sich, was übertragen wird, bekommt der Schlüssel eine neue Nummer, und die App fragt erneut.
    private static let consentKey = "ki.server.zustimmung.3"
    private static let olderKeys = [1: "ki.server.zustimmung.1", 2: "ki.server.zustimmung.2"]

    /// `nil`, wenn die App ohne Server gebaut ist.
    @ObservationIgnored let session: ServerSession?
    /// Beispieldaten gehen nie an den Server.
    @ObservationIgnored private var isDemo: () -> Bool = { true }
    private(set) var hasConsent = false
    /// Nummer der letzten Zustimmung, wenn seitdem mehr hinausgeht. Die Seite sagt dann, was neu ist.
    private(set) var olderConsent: Int?
    private(set) var access = ServerSession.Access.none
    private(set) var account: AccountState?
    private(set) var quota: Quota?
    private(set) var problem: ServerProblem?
    private(set) var isLoading = false

    var isConfigured: Bool { session != nil }
    /// Alles da, um Claude zu fragen.
    var isReady: Bool { isConfigured && hasConsent && access == .ready }
    /// Die Taste zum Einladungscode, überall gleich benannt.
    var codeTitle: String { access == .expired ? "Neuen Code eingeben" : "Code eingeben" }
    /// Zustimmung und keine Beispieldaten. `ServerSession` fragt das direkt vor jeder Anfrage.
    private var mayAsk: Bool { hasConsent && !isDemo() }

    private init() {
        var store: any TokenStore = ZugangsTresor()
        #if DEBUG
        if NachgestellterServer.isOn { store = NachgestellterServer.store }
        #endif
        session = ServerAdresse.current.map { ServerSession(transport: ServerClient($0), store: store, isAllowed: { await ServerZugang.shared.mayAsk },
                                                              mayCopy: { await Abgleich.shared.engine?.allows($0) ?? false }) }
        hasConsent = UserDefaults.standard.bool(forKey: Self.consentKey)
        olderConsent = Self.olderKeys.filter { UserDefaults.standard.bool(forKey: $0.value) }.keys.max()
        #if DEBUG
        if NachgestellterServer.isOn {
            olderConsent = Pruefansicht.arguments.contains("-zustimmung-alt") ? 1 : Pruefansicht.arguments.contains("-zustimmung-ohne-fotos") ? 2 : nil
            // Eine ältere Zustimmung gilt nicht mehr, auch wenn die Anmeldung noch besteht.
            hasConsent = NachgestellterServer.isSignedIn && olderConsent == nil
        }
        #endif
    }

    /// Beim Start der App.
    func connect(isDemo: @escaping () -> Bool) async {
        self.isDemo = isDemo
        await refreshAccess()
    }

    /// `nil`, solange der Schlüsselbund gesperrt ist. Ohne Server gibt es keinen Zugang.
    func knownAccess() async -> ServerSession.Access? {
        guard let session else { return ServerSession.Access.none }
        let known = await session.knownAccess()
        // Sonst zeigte die Oberfläche weiter den Stand vom Start, etwa aus der Zeit vor dem ersten Entsperren.
        if let known, known != access { access = known }
        return known
    }

    func refreshAccess() async { access = await session?.access() ?? ServerSession.Access.none }

    func setConsent(_ isGiven: Bool) {
        hasConsent = isGiven; olderConsent = nil
        // Wer wieder zustimmt, will das Konto behalten, das nach „Nur hier löschen“ noch zu löschen war.
        if isGiven { Abgleich.shared.engine?.keepAccount() } else {
            // Ohne Claude liest niemand mehr im Kalender. Wer später wieder zustimmt, wählt dort neu.
            KalenderZugang.shared.withdraw()
            Kartenvorrat.shared.clear(keepsCount: true); CheckInMitteilungen.removeAll()
        }
        #if DEBUG
        if NachgestellterServer.isOn { return }      // Kein Test hinterlässt eine Zustimmung.
        #endif
        for key in Self.olderKeys.values { UserDefaults.standard.removeObject(forKey: key) }
        if isGiven { UserDefaults.standard.set(true, forKey: Self.consentKey) } else { UserDefaults.standard.removeObject(forKey: Self.consentKey) }
    }

    func signUp(_ code: InviteCode) async throws {
        guard let session else { throw ServerProblem(.unavailable) }
        // Ein Code von vorhin gehört zum alten Konto.
        Abgleich.shared.pairing?.reset()
        try await session.signUp(code)
        await refreshAccess()
        // Freigaben und Zustimmung gelten nur für das alte Konto. Geht es jetzt nicht, holt der nächste Abgleich es nach.
        try? await Abgleich.shared.engine?.startOver()
        await loadAccount()
    }

    /// Kontingent und Fotos von heute. Ohne Zustimmung fragt es nicht.
    func loadAccount() async {
        guard let session, isReady, !isLoading else { return }
        isLoading = true; defer { isLoading = false }
        do {
            let state = try await session.account()
            account = state; quota = state.quota; problem = nil
        } catch { problem = error as? ServerProblem }
        await refreshAccess()
    }

    /// Stand aus der letzten Antwort.
    func note(_ new: Quota?) { if let new { quota = new } }

    /// Mit abgelaufener Anmeldung lässt sich das Konto nicht löschen, nur hier vergessen. Die Frist steht im Nachtlauf des Servers.
    static let accountRemains = "Weil deine Anmeldung abgelaufen ist, besteht dein Zugang auf dem Server noch. Er wird dort gelöscht, wenn er 180\u{A0}Tage nicht benutzt wurde."

    /// Nach „Nur hier löschen“ hat der Abgleich das Konto nachträglich gelöscht.
    func accountIsGone() async { account = nil; quota = nil; problem = nil; await refreshAccess() }

    /// Löscht das Konto. Ohne Netz bleibt die Verbindung bestehen. `false`: Nur dieses iPhone hat den Zugang vergessen.
    func deleteAccount() async throws -> Bool {
        guard let session else { return true }
        await refreshAccess()
        let engine = Abgleich.shared.engine
        // Gesperrter Schlüsselbund heißt nicht „kein Konto“.
        guard access != .unreadable else { throw ServerProblem(.notSaved) }
        guard access != .none else { await engine?.forget(isDeleted: false); return true }
        var isDeleted = false
        if access != .expired {
            do { try await session.deleteAccount(); isDeleted = true } catch {
                // Dass die Anmeldung abgelaufen ist, zeigt sich manchmal erst jetzt.
                await refreshAccess()
                guard access == .expired else { throw error }
            }
        }
        if !isDeleted { try await session.forget() }
        // Mit dem Konto sind auch die Kopie und alle Verbindungen gelöscht. Sonst bleibt ein Hinweis, was dort noch liegt.
        await engine?.forget(isDeleted: isDeleted); Abgleich.shared.pairing?.reset()
        await accountIsGone()
        return isDeleted
    }
}
