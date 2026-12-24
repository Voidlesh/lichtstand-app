import CoreMotion
import Foundation
import LichtstandKit
import Observation
import OSLog
import WatchKit

/// Der Wecker auf der Uhr. Verbindet den Ablauf im Rechenkern (`WatchWaker`) mit Sitzung, Sensor, Datei und iPhone.
@MainActor @Observable
final class WeckerUhr: NSObject {
    private(set) var record = WatchWakeRecord()
    /// Nach „Ich bin wach“, bis der Nutzer die Rückmeldung schließt.
    private(set) var showsOutcome = false
    /// Feste Werte für Bilder.
    private(set) var frozen: Date?
    private(set) var frozenBattery: Int?

    var now: Date { frozen ?? Date() }
    var phase: WakeMachine.Phase { record.machine.phase }
    var display: WatchWakeDisplay { WatchWakeDisplay(wake: record.wake, machine: record.machine, outcome: record.outcome) }

    @ObservationIgnored var onEvent: @MainActor (WatchEvent) -> Void = { _ in }
    @ObservationIgnored var onAsk: @MainActor (WatchEvent) async -> WakeAnswer = { _ in .notSent }
    @ObservationIgnored private var waker: WatchWaker?
    @ObservationIgnored private let motion = Bewegungsmesser()
    @ObservationIgnored private let file = LocalFile<WatchWakeRecord>(name: "watch-wecker.json")
    @ObservationIgnored private let log = Logger(subsystem: "Lichtstand", category: "Wecker")

    func load() {
        guard waker == nil, frozen == nil else { return }
        let new = WatchWaker(file.load(), device: self)
        new.onChange = { [weak self, weak new] in if let new { self?.record = new.record } }
        waker = new; record = new.record
    }

    /// Neuer Stand vom iPhone.
    func receive(_ new: PhoneWake) { load(); waker?.receive(new) }
    /// Die App ist im Vordergrund. Nur dann darf watchOS eine Sitzung stellen.
    func activate() { load(); waker?.activate() }
    /// watchOS hat die App für eine Sitzung gestartet. Ohne `delegate` würde es sie sofort beenden.
    func take(_ session: WKExtendedRuntimeSession) {
        session.delegate = self
        load()
        log.info("Sitzung übernommen, Zustand \(session.state.rawValue)")
        waker?.take(session)
    }

    func confirm() { showsOutcome = waker != nil; waker?.confirm() }
    func sleepOn() { waker?.sleepOn() }
    func closeOutcome() { showsOutcome = false }
}

extension WeckerUhr: WatchDevice {
    var isActive: Bool { WKApplication.shared().applicationState == .active }
    func wait(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }
    func makeSession() -> any WakeSession {
        let session = WKExtendedRuntimeSession()
        session.delegate = self
        return session
    }
    func startSensor(_ onMovement: @escaping @MainActor () -> Void) {
        motion.start(onMovement: onMovement) { [log] text in log.error("Bewegungssensor: \(text, privacy: .public)") }
    }
    func stopSensor() { motion.stop() }
    func save(_ record: WatchWakeRecord) {
        do { try file.save(record) } catch { log.error("Stand nicht gesichert: \(error.localizedDescription, privacy: .public)") }
    }
    func report(_ readiness: WatchReadiness) { onEvent(.wakeReadiness(readiness)) }
    func ask(_ confirmation: WakeConfirmation) async -> WakeAnswer { await onAsk(.wakeConfirmed(confirmation)) }
}

extension WKExtendedRuntimeSession: @retroactive WakeSession {
    public var condition: WakeSessionState {
        switch state {
        case .notStarted: .new
        case .scheduled: .scheduled
        case .running: .running
        case .invalid: .invalid
        @unknown default: .invalid
        }
    }
    /// Alle fünf Sekunden, bis jemand reagiert oder die Sitzung endet.
    public func ring() { notifyUser(hapticType: .notification) { _ in 5 } }
    public func chirp() { notifyUser(hapticType: .success, repeatHandler: nil) }
}

extension WeckerUhr: WKExtendedRuntimeSessionDelegate {
    nonisolated func extendedRuntimeSessionDidStart(_ session: WKExtendedRuntimeSession) {
        let id = ObjectIdentifier(session)
        Task { @MainActor in self.waker?.didStart(id) }
    }
    /// Kurz vor dem Ende der 30 Minuten. Bis dahin klingelt das iPhone schon.
    nonisolated func extendedRuntimeSessionWillExpire(_ session: WKExtendedRuntimeSession) {}
    nonisolated func extendedRuntimeSession(_ session: WKExtendedRuntimeSession, didInvalidateWith reason: WKExtendedRuntimeSessionInvalidationReason, error: (any Error)?) {
        let id = ObjectIdentifier(session), code = error.map { ($0 as NSError).code }
        Task { @MainActor in self.didEnd(id, reason: reason, code: code) }
    }

    private func didEnd(_ id: ObjectIdentifier, reason: WKExtendedRuntimeSessionInvalidationReason, code: Int?) {
        log.info("Sitzung beendet: Grund \(reason.rawValue), Fehler \(code ?? 0)")
        waker?.didEnd(id, reason == .sessionInProgress ? .inProgress : reason == .error ? .refused(Self.problem(code)) : .ended)
    }

    private static func problem(_ code: Int?) -> WatchReadiness.Problem {
        switch code.flatMap(WKExtendedRuntimeSessionErrorCode.init(rawValue:)) {
        case .barDisabled: .backgroundOff
        case .notApprovedToSchedule, .notApprovedToStartSession: .notApproved
        case .scheduledTooFarInAdvance: .tooFar
        default: .other
        }
    }
}

/// Liest die Beschleunigung mit 50 Hz. Zähler und Erkennung laufen nur auf der eigenen Warteschlange.
private final class Bewegungsmesser: @unchecked Sendable {
    private let manager = CMMotionManager()
    private let queue: OperationQueue = { let queue = OperationQueue(); queue.maxConcurrentOperationCount = 1; return queue }()
    private var counter = MotionCounter(), detector = WakeDetector()

    @MainActor func start(onMovement: @escaping @MainActor () -> Void, onError: @escaping @Sendable (String) -> Void) {
        guard !manager.isAccelerometerActive else { return }
        guard manager.isAccelerometerAvailable else { onError("nicht vorhanden"); return }
        queue.addOperation { [self] in counter = MotionCounter(); detector = WakeDetector() }
        manager.accelerometerUpdateInterval = 0.02
        manager.startAccelerometerUpdates(to: queue) { [weak self] data, error in
            if let error { onError(error.localizedDescription) }
            guard let self, let data, let count = counter.add(data.acceleration.z), detector.add(count) else { return }
            Task { @MainActor in onMovement() }
        }
    }

    @MainActor func stop() { manager.stopAccelerometerUpdates() }
}

#if DEBUG
extension WeckerUhr {
    /// Zustand für ein Bild, ohne Sitzung und ohne Sensor. `nil`: andere Prüfansicht, der Wecker bleibt aus.
    func preview(_ state: Pruefansicht.Wecker?) {
        frozen = Date()
        var alarm = WakeAlarm(); alarm.weekdays = Array(1...7)
        let set = Date().addingTimeInterval(-2 * 86_400)
        switch state {
        case .weckerweit: alarm.weekdays = [2, 3, 5, 6]
        case .weckereinmal: alarm.weekdays = []
        default: break
        }
        alarm = alarm.armed(at: state == .weckereinmal ? Date() : set)
        // Der einmalige Tag kommt von heute, gestellt gilt er vor der Bestätigung.
        alarm.changed = set
        guard let state, state != .weckerleer, let first = alarm.next(after: Date()) else { return }
        record.wake = PhoneWake(alarm: alarm, isArmed: state != .weckerstumm, at: set)
        func step(_ event: WakeMachine.Event, _ minutes: Double) {
            let time = first.addingTimeInterval(minutes * 60)
            _ = record.machine.handle(event, alarm: alarm, isActive: true, now: time)
            frozen = time
        }
        func done(_ result: WakeOutcome.Result, _ minutes: Double = -12, shows: Bool = true) {
            step(.confirm, minutes)
            record.outcome = WakeOutcome(WakeConfirmation(occurrence: first, at: first.addingTimeInterval(minutes * 60)), result)
            step(.scheduled, minutes)
            showsOutcome = shows
        }
        // Samstagabend, der nächste Termin ist Dienstag: weiter weg, als sich die Uhr stellen kann.
        if state == .weckerweit {
            let saturday = (0...6).map { DayKey.today.adding($0) }.first { $0.weekday == 6 } ?? .today
            let evening = Calendar.current.date(bySettingHour: 20, minute: 0, second: 0, of: saturday.start()) ?? Date()
            _ = record.machine.handle(.appActive, alarm: alarm, isActive: true, now: evening)
            frozen = evening
            return
        }
        step(.appActive, -500)
        if state == .weckerstellt { return }
        if state == .weckerproblem { step(.refused(.backgroundOff), -500); return }
        step(.scheduled, -500)
        if state == .weckerakku { frozenBattery = 18 }
        guard ![.wecker, .weckerstumm, .weckerakku].contains(state) else { return }
        step(.sessionStarted, -20)
        guard state != .weckerlauscht else { step(.tick, -15); return }
        if state == .weckerstopp { step(.tick, -1); return }
        if state == .weckermorgen { step(.tick, -1); done(.morning, 1); return }
        step(.movement, -12)
        switch state {
        case .weckersendet: done(.sending)
        case .weckeraus: done(.off)
        case .weckeroffline: done(.notSent)
        case .weckernoch: done(.stays(first))
        case .weckerunklar: done(.unclear)
        case .weckereinmal: done(.off, shows: false)
        default: break
        }
    }
}
#endif
