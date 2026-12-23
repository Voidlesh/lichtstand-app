import Foundation
import LichtstandKit
import OSLog
import WatchConnectivity

/// Verbindung zur Uhr: schickt den neuesten Stand und nimmt Ereignisse an.
/// Ereignisse liegen bis zur Übergabe auf der Platte, denn iOS weckt die App dafür auch ohne Oberfläche und beendet sie wieder.
@MainActor
final class PhoneLink: NSObject {
    static let shared = PhoneLink()

    /// Empfänger der Uhr-Ereignisse. Beim Setzen wird alles nachgeliefert, was vorher ankam.
    var onEvent: (@MainActor (WatchEvent) -> Void)? { didSet { deliver() } }

    private struct Content: Equatable { var snapshot: Snapshot, routines: [Routine], exercises: [Exercise], maxHeartRate: Double }
    private var latest: Content?, sent: Content?
    private var isActivated = false
    private var lastUrgent = Date.distantPast
    private let log = Logger(subsystem: "Lichtstand", category: "Uhr")
    /// Ein `applicationContext` darf nur klein sein.
    private static let maxBytes = 60_000
    private static var pendingURL: URL { SharedContainer.directory.appendingPathComponent("uhr-eingang.json") }

    /// Früh beim App-Start aufrufen, damit auch im Hintergrund gelieferte Ereignisse ankommen.
    func activate() {
        guard !isActivated, WCSession.isSupported() else { return }
        isActivated = true
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    // MARK: Senden

    func send(snapshot: Snapshot, routines: [Routine], exercises: [Exercise], maxHeartRate: Double) {
        activate()
        let used = Set(routines.flatMap(\.blocks).map(\.exerciseID))
        latest = Content(snapshot: snapshot, routines: routines, exercises: exercises.filter { used.contains($0.id) }, maxHeartRate: maxHeartRate)
        push()
    }

    private func push() {
        guard isActivated, let content = latest else { return }
        let session = WCSession.default
        guard session.activationState == .activated, session.isPaired, session.isWatchAppInstalled else { return }
        var comparable = content; comparable.snapshot.updated = .distantPast
        guard comparable != sent else { return }
        do {
            let message = try Self.message(for: content)
            try session.updateApplicationContext(message)
            sent = comparable
            pushToComplication(message, over: session)
        } catch { log.error("Stand nicht an die Uhr übertragen: \(error.localizedDescription, privacy: .public)") }
    }

    /// Der normale Weg weckt die Uhr nicht sofort. Für Komplikationen gibt es 50 dringende Sendungen am Tag, also höchstens alle 30 Minuten eine.
    private func pushToComplication(_ message: [String: Any], over session: WCSession) {
        guard session.isComplicationEnabled, session.remainingComplicationUserInfoTransfers > 0,
              Date().timeIntervalSince(lastUrgent) > 30 * 60 else { return }
        session.transferCurrentComplicationUserInfo(message)
        lastUrgent = Date()
    }

    /// Kürzt bei Bedarf in der Reihenfolge, in der es auf der Uhr am wenigsten fehlt.
    private static func message(for content: Content) throws -> [String: Any] {
        var state = PhoneState(snapshot: content.snapshot, routines: content.routines, exercises: content.exercises, maxHeartRate: content.maxHeartRate)
        func encoded() throws -> (message: [String: Any], bytes: Int) {
            let message = try WireFormat.encode(state)
            return (message, (message[WireFormat.key] as? Data)?.count ?? 0)
        }
        var result = try encoded()
        if result.bytes > maxBytes {
            for i in state.exercises.indices { state.exercises[i].hint = "" }
            result = try encoded()
        }
        if result.bytes > maxBytes {
            state.snapshot.energyCurve = []; state.snapshot.stressCurve = []
            result = try encoded()
        }
        while result.bytes > maxBytes, !state.routines.isEmpty {
            state.routines.removeLast()
            let used = Set(state.routines.flatMap(\.blocks).map(\.exerciseID))
            state.exercises.removeAll { !used.contains($0.id) }
            result = try encoded()
        }
        return result.message
    }

    // MARK: Empfangen

    private func receive(_ event: WatchEvent) {
        postpone(event)
        deliver()
    }

    /// Legt ein Ereignis zurück; es kommt beim nächsten Setzen von `onEvent` wieder.
    func postpone(_ event: WatchEvent) { store(pending() + [event]) }

    func forgetPending() { try? FileManager.default.removeItem(at: Self.pendingURL) }

    private func deliver() {
        guard let onEvent else { return }
        let events = pending()
        guard !events.isEmpty else { return }
        forgetPending()
        for event in events { onEvent(event) }
    }

    private func pending() -> [WatchEvent] {
        (try? Data(contentsOf: Self.pendingURL)).flatMap { try? JSONDecoder().decode([WatchEvent].self, from: $0) } ?? []
    }

    private func store(_ events: [WatchEvent]) {
        do { try JSONEncoder().encode(events).write(to: Self.pendingURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]) }
        catch { log.error("Ereignis der Uhr nicht gesichert: \(error.localizedDescription, privacy: .public)") }
    }
}

extension PhoneLink: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: (any Error)?) {
        Task { @MainActor in self.push() }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    /// Wechsel auf eine andere Uhr: neu verbinden und den Stand noch einmal schicken.
    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
        Task { @MainActor in self.sent = nil }
    }

    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in self.sent = nil; self.push() }
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        guard let event = try? WireFormat.decode(WatchEvent.self, from: userInfo) else { return }
        Task { @MainActor in self.receive(event) }
    }
}

extension AppModel {
    /// Übernimmt ein Ereignis der Uhr. Das Training steht dann schon in Apple Health und wird nicht noch einmal geschrieben.
    func receive(_ event: WatchEvent) {
        // Beispieldaten nicht mit echten Einträgen mischen: warten, bis der Demo-Modus aus ist.
        guard !data.settings.demoMode else { PhoneLink.shared.postpone(event); return }
        switch event {
        case .finishedStrength(let session):
            var done = session
            if done.end == nil { done.end = Date() }
            update(\.sessions) { list in list.removeAll { $0.id == done.id }; list.append(done) }
        case .effort(let workoutID, let value):
            update(\.efforts) { $0[workoutID] = value }
        case .strengthEffort(let sessionID, let value):
            update(\.sessions) { list in if let i = list.firstIndex(where: { $0.id == sessionID }) { list[i].effort = value } }
        }
    }
}
