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

    enum WatchLink { case none, appMissing, ok }

    private struct Content: Equatable { var snapshot: Snapshot, routines: [Routine], exercises: [Exercise], maxHeartRate: Double, wake: PhoneWake? }
    private var latest: Content?, sent: Content?
    /// Zuletzt ohne vollen Stand geschickter Wecker.
    private var sentWake: PhoneWake?
    /// Der echte Wecker. Er kann schon da sein, bevor es einen Stand zum Senden gibt.
    private var wake: PhoneWake?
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
        latest = Content(snapshot: snapshot, routines: routines, exercises: exercises.filter { used.contains($0.id) }, maxHeartRate: maxHeartRate, wake: wake)
        push()
    }

    func setWake(_ new: PhoneWake) {
        guard wake.map({ !new.says($0) }) ?? true else { return }
        wake = new; latest?.wake = new
        push()
    }

    /// Beim Löschen aller Daten: Die Uhr soll den alten Wecker ausdrücklich vergessen.
    func forget() {
        latest = nil; sent = nil; sentWake = nil
        // Ohne Verbindung holt es der nächste Kontakt nach, auch nach einem Neustart der App.
        UserDefaults.standard.set(true, forKey: Self.forgetKey)
        wake = Self.noWake
        push()
    }
    private static let forgetKey = "uhr.vergessen"
    private static var noWake: PhoneWake { PhoneWake(alarm: WakeAlarm().turnedOff(at: Date()), isArmed: false, at: Date()) }

    var watch: WatchLink {
        guard isActivated, WCSession.default.activationState == .activated, WCSession.default.isPaired else { return .none }
        return WCSession.default.isWatchAppInstalled ? .ok : .appMissing
    }

    private func push() {
        guard isActivated else { return }
        let session = WCSession.default
        guard session.activationState == .activated, session.isPaired, session.isWatchAppInstalled else { return }
        if wake == nil, UserDefaults.standard.bool(forKey: Self.forgetKey) { wake = Self.noWake; latest?.wake = wake }
        guard let content = latest else { pushWake(over: session); return }
        var comparable = content; comparable.snapshot.updated = .distantPast
        guard comparable != sent else { return }
        do {
            let message = try Self.message(for: content)
            try session.updateApplicationContext(message)
            sent = comparable
            if content.wake != nil { UserDefaults.standard.removeObject(forKey: Self.forgetKey) }
            pushToComplication(message, over: session)
        } catch { log.error("Stand nicht an die Uhr übertragen: \(error.localizedDescription, privacy: .public)") }
    }

    /// Solange es keinen vollen Stand gibt, etwa bei gesperrtem iPhone, geht wenigstens der Wecker hinaus.
    private func pushWake(over session: WCSession) {
        guard let wake, wake != sentWake else { return }
        do {
            try session.updateApplicationContext(try WireFormat.encode(wake))
            sentWake = wake
            UserDefaults.standard.removeObject(forKey: Self.forgetKey)
        } catch { log.error("Wecker nicht an die Uhr übertragen: \(error.localizedDescription, privacy: .public)") }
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
        var state = PhoneState(snapshot: content.snapshot, routines: content.routines, exercises: content.exercises, maxHeartRate: content.maxHeartRate, wake: content.wake)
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
        switch event {
        // Der Wecker wartet nicht auf die Oberfläche und nicht auf das Ende des Demo-Modus.
        case .wakeReadiness(let readiness): Task { await Wecker.shared.report(readiness) }; return
        // „Ich bin wach“ zählt nur als direkte Nachricht mit Antwort. Nachgereicht käme es zu spät.
        case .wakeConfirmed: return
        case .finishedStrength, .effort, .strengthEffort: break
        }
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
        Task { @MainActor in self.push(); Wecker.shared.watchChanged() }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    /// Wechsel auf eine andere Uhr: neu verbinden und den Stand noch einmal schicken.
    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
        Task { @MainActor in self.sent = nil; self.sentWake = nil }
    }

    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in self.sent = nil; self.sentWake = nil; self.push(); Wecker.shared.watchChanged() }
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        guard let event = try? WireFormat.decode(WatchEvent.self, from: userInfo) else { return }
        Task { @MainActor in self.receive(event) }
    }

    /// „Ich bin wach“ mit Antwort. iOS weckt die App dafür auch im Hintergrund.
    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any], replyHandler: @escaping ([String: Any]) -> Void) {
        let answer = Answer(send: replyHandler)
        guard case .wakeConfirmed(let confirmation)? = try? WireFormat.decode(WatchEvent.self, from: message) else { answer.give(WakeReply(isOff: false)); return }
        Task { @MainActor in answer.give(await Wecker.shared.confirm(confirmation)) }
    }
}

/// Trägt den Antwort-Rückruf auf den Hauptthread. Er ist im SDK nicht als `Sendable` markiert, wird hier aber genau einmal aufgerufen.
private struct Answer: @unchecked Sendable {
    let send: ([String: Any]) -> Void
    func give(_ reply: WakeReply) { send((try? WireFormat.encode(reply)) ?? [:]) }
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
        // Gehen in `PhoneLink` direkt an den Wecker.
        case .wakeReadiness, .wakeConfirmed: break
        }
    }
}
