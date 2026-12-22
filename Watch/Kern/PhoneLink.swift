import Foundation
import LichtstandKit
import WatchConnectivity

/// Verbindung zum iPhone. Rückrufe kommen immer auf dem Hauptthread an.
final class PhoneLink: NSObject, WCSessionDelegate, @unchecked Sendable {
    private let onState: @MainActor (PhoneState) -> Void
    private let onActive: @MainActor () -> Void

    init(onState: @escaping @MainActor (PhoneState) -> Void, onActive: @escaping @MainActor () -> Void) {
        self.onState = onState; self.onActive = onActive
        super.init()
    }

    var isActive: Bool { WCSession.default.activationState == .activated }
    var hasContentPending: Bool { WCSession.default.hasContentPending }

    func activate() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func transfer(_ event: WatchEvent) throws { _ = WCSession.default.transferUserInfo(try WireFormat.encode(event)) }

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        guard activationState == .activated else { return }
        receive(session.receivedApplicationContext)
        let done = onActive
        Task { @MainActor in done() }
    }
    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) { receive(applicationContext) }
    /// Dringende Stände für Komplikationen schickt das iPhone auf diesem Weg.
    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) { receive(userInfo) }

    private func receive(_ message: [String: Any]) {
        guard let decoded = try? WireFormat.decode(PhoneState.self, from: message) else { return }
        let state: PhoneState = decoded
        let deliver = onState
        Task { @MainActor in deliver(state) }
    }
}
