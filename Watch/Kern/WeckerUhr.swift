import CoreMotion
import Foundation
import LichtstandKit
import Observation
import OSLog
import WatchKit

/// Der Wecker auf der Uhr. Führt nur aus, was `WakeMachine` sagt: Sitzung stellen, auf Bewegung achten, vibrieren, dem iPhone Bescheid geben.
/// Fällt hier etwas aus, klingelt das iPhone trotzdem.
@MainActor @Observable
final class WeckerUhr: NSObject {
    /// Was nach „Ich bin wach“ zu sehen ist, bis der Nutzer es schließt.
    enum Outcome: Equatable { case sending(Date), off, stays(Date, reached: Bool), morning }

    private struct Stand: Codable {
        var wake: PhoneWake?, machine = WakeMachine()
        /// Letzte Meldung ans iPhone und der Termin, den watchOS zuletzt angenommen hat.
        var reported: WatchReadiness?, booked: WakeTicket?
    }

    private var stand = Stand()
    private(set) var outcome: Outcome?
    /// Feste Uhrzeit für Bilder.
    private(set) var frozen: Date?
    var now: Date { frozen ?? Date() }

    var alarm: WakeAlarm? { stand.wake?.alarm }
    var phase: WakeMachine.Phase { stand.machine.phase }
    var problem: WatchReadiness.Problem? { stand.machine.problem }
    /// Der Wecker ist an, aber iOS hat ihn nicht angenommen.
    var phoneIsSilent: Bool { stand.wake.map { $0.alarm.isOn && !$0.isArmed } ?? false }
    /// watchOS hat genau diesen Termin angenommen.
    func isBooked(_ ticket: WakeTicket) -> Bool { stand.booked == ticket }

    @ObservationIgnored var onEvent: @MainActor (WatchEvent) -> Void = { _ in }
    @ObservationIgnored var ask: @MainActor (WatchEvent, @escaping @MainActor (WakeReply?) -> Void) -> Void = { _, reply in reply(nil) }
    @ObservationIgnored private var isLoaded = false
    @ObservationIgnored private var session: WKExtendedRuntimeSession?
    @ObservationIgnored private var hasStarted = false
    /// Beendete Sitzungen, deren Ende watchOS noch nicht gemeldet hat. Es kann nur eine zur Zeit geben.
    @ObservationIgnored private var closing: [WKExtendedRuntimeSession] = []
    /// Zählt jedes Stellen und Beenden, damit ein überholter Versuch nichts mehr tut.
    @ObservationIgnored private var attempt = 0
    @ObservationIgnored private var isOpening = false
    @ObservationIgnored private let motion = Bewegungsmesser()
    @ObservationIgnored private var clock: Task<Void, Never>?
    @ObservationIgnored private var asking: WakeConfirmation?
    @ObservationIgnored private let file = LocalFile<Stand>(name: "watch-wecker.json")
    @ObservationIgnored private let log = Logger(subsystem: "Lichtstand", category: "Wecker")
    private static let ringSeconds = 5.0, answerSeconds = 10.0

    // MARK: Eingänge

    func load() {
        guard !isLoaded else { return }
        isLoaded = true
        stand = file.load() ?? Stand()
    }

    /// Neuer Wecker vom iPhone. Ältere Stände können verspätet ankommen und zählen nicht.
    func receive(_ new: PhoneWake) {
        load()
        guard frozen == nil, new != stand.wake, new.alarm.changed >= stand.wake?.alarm.changed ?? .distantPast else { return }
        let isChanged = new.alarm != stand.wake?.alarm
        stand.wake = new
        if isChanged { stand.reported = nil; process(.alarmChanged) } else { save() }
    }

    /// Die App ist im Vordergrund. Nur dann darf watchOS eine Sitzung stellen.
    func activate() {
        load()
        guard frozen == nil else { return }
        switch phase {
        case .listening, .ringing:
            guard session == nil else { return }
            // Nach einem Neustart reicht watchOS eine laufende Sitzung gleich nach. Kommt keine, ist sie vorbei.
            Task {
                try? await Task.sleep(for: .seconds(3))
                guard session == nil else { return }
                switch phase { case .listening, .ringing: process(.sessionEnded); case .idle, .planned: break }
            }
        case .idle, .planned:
            process(.appActive, isActive: true)
            // Geplant, aber ohne Sitzung in der Hand: Die App war beendet. Neu stellen zeigt, ob die alte noch lebt.
            if case .planned(let ticket) = phase, session == nil, !isOpening { open(at: ticket.start(now: Date())) }
        }
    }

    /// watchOS hat die App für eine gestellte Sitzung gestartet. Ohne `delegate` würde es sie sofort beenden.
    func take(_ session: WKExtendedRuntimeSession) {
        session.delegate = self
        load()
        attempt += 1; isOpening = false
        self.session = session; hasStarted = false
        log.info("Sitzung übernommen, Zustand \(session.state.rawValue)")
        if session.state == .running { didStart(ObjectIdentifier(session)) }
    }

    func confirm() { process(.confirm) }
    func sleepOn() { process(.sleepOn) }
    func closeOutcome() { outcome = nil }

    // MARK: Ablauf

    private func process(_ event: WakeMachine.Event, isActive: Bool? = nil) {
        guard frozen == nil else { return }
        let active = isActive ?? (WKApplication.shared().applicationState == .active)
        let commands = stand.machine.handle(event, alarm: alarm, isActive: active, now: Date())
        save()
        commands.forEach(run)
        watchClock()
    }

    private func run(_ command: WakeMachine.Command) {
        switch command {
        case .schedule(let date): open(at: date)
        case .cancelSession: attempt += 1; isOpening = false; close()
        case .startSensor:
            motion.start { [weak self] in self?.process(.movement) } onError: { [log] text in log.error("Bewegungssensor: \(text, privacy: .public)") }
        case .stopSensor: motion.stop()
        case .ring: session?.notifyUser(hapticType: .notification) { _ in Self.ringSeconds }
        // Ohne eine Vibration meldet watchOS die Sitzung als unnötig.
        case .chirp: session?.notifyUser(hapticType: .success, repeatHandler: nil)
        case .report(let readiness): report(readiness)
        case .confirm(let confirmation): tell(confirmation)
        }
    }

    /// Weckt spätestens zum Ende des Fensters, auch wenn der Sensor nichts liefert.
    private func watchClock() {
        clock?.cancel(); clock = nil
        guard case .listening(let ticket) = phase else { return }
        clock = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(0.2, ticket.deadline.timeIntervalSinceNow)))
            guard !Task.isCancelled else { return }
            self?.process(.tick)
        }
    }

    private func save() {
        do { try file.save(stand) } catch { log.error("Stand nicht gesichert: \(error.localizedDescription, privacy: .public)") }
    }

    // MARK: Sitzung

    private func open(at date: Date) {
        attempt += 1; isOpening = true
        let mine = attempt
        close()
        Task {
            for _ in 0..<20 where !closing.isEmpty { try? await Task.sleep(for: .milliseconds(100)) }
            guard mine == attempt else { return }
            closing = []
            let new = WKExtendedRuntimeSession()
            new.delegate = self
            session = new; hasStarted = false
            new.start(at: date)
            // Fehler meldet watchOS über `didInvalidateWith`, eine Zusage nur über den Zustand.
            for seconds in [1.0, 4.0] {
                try? await Task.sleep(for: .seconds(seconds))
                guard mine == attempt, session === new else { return }
                if new.state == .scheduled || new.state == .running { isOpening = false; accept(); return }
            }
            isOpening = false
            close()
            process(.refused(.other))
        }
    }

    private func accept() {
        guard case .planned(let ticket) = phase else { return }
        stand.booked = ticket
        process(.scheduled)
    }

    private func close() {
        guard let old = session else { return }
        closing.append(old)
        session = nil; hasStarted = false; stand.booked = nil
        old.invalidate()
        save()
    }

    private func didStart(_ id: ObjectIdentifier) {
        guard let session, ObjectIdentifier(session) == id, !hasStarted else { return }
        hasStarted = true
        log.info("Sitzung läuft")
        process(.sessionStarted)
    }

    private func didEnd(_ id: ObjectIdentifier, reason: WKExtendedRuntimeSessionInvalidationReason, code: Int?) {
        log.info("Sitzung beendet: Grund \(reason.rawValue), Fehler \(code ?? 0)")
        if let index = closing.firstIndex(where: { ObjectIdentifier($0) == id }) { closing.remove(at: index); return }
        guard let session, ObjectIdentifier(session) == id else { return }
        let wasRunning = hasStarted
        self.session = nil; hasStarted = false; isOpening = false
        if wasRunning {
            stand.booked = nil
            process(.sessionEnded)
        } else if reason == .sessionInProgress {
            // Die alte Sitzung lebt noch. Steht sie für denselben Termin, ist alles gut.
            if case .planned(let ticket) = phase, stand.booked == ticket { process(.scheduled) } else { process(.refused(.stuck)) }
        } else {
            stand.booked = nil
            process(.refused(Self.problem(code)))
        }
    }

    private static func problem(_ code: Int?) -> WatchReadiness.Problem {
        switch code.flatMap(WKExtendedRuntimeSessionErrorCode.init(rawValue:)) {
        case .barDisabled: .backgroundOff
        case .notApprovedToSchedule, .notApprovedToStartSession: .notApproved
        case .scheduledTooFarInAdvance: .tooFar
        default: .other
        }
    }

    // MARK: Meldungen ans iPhone

    private func report(_ new: WatchReadiness) {
        if let old = stand.reported, old.occurrence == new.occurrence, old.windowMinutes == new.windowMinutes, old.problem == new.problem { return }
        stand.reported = new
        save()
        onEvent(.wakeReadiness(new))
    }

    private func tell(_ confirmation: WakeConfirmation) {
        outcome = confirmation.at < confirmation.occurrence ? .sending(confirmation.occurrence) : .morning
        asking = confirmation
        Task {
            try? await Task.sleep(for: .seconds(Self.answerSeconds))
            giveUp(confirmation, reached: false)
        }
        ask(.wakeConfirmed(confirmation)) { [weak self] reply in
            guard let self else { return }
            guard let reply, reply.isOff else { giveUp(confirmation, reached: reply != nil); return }
            // Auch eine späte Zusage zählt.
            if asking == confirmation { asking = nil }
            switch outcome {
            case .sending(confirmation.occurrence), .stays(confirmation.occurrence, _): outcome = .off
            default: break
            }
        }
    }

    /// Keine Zusage. Ohne Verbindung wartet die Bestätigung im Ausgang.
    private func giveUp(_ confirmation: WakeConfirmation, reached: Bool) {
        guard asking == confirmation else { return }
        asking = nil
        if !reached { onEvent(.wakeConfirmed(confirmation)) }
        if case .sending = outcome { outcome = .stays(confirmation.occurrence, reached: reached) }
    }
}

extension WeckerUhr: WKExtendedRuntimeSessionDelegate {
    nonisolated func extendedRuntimeSessionDidStart(_ session: WKExtendedRuntimeSession) {
        let id = ObjectIdentifier(session)
        Task { @MainActor in self.didStart(id) }
    }
    /// Kurz vor dem Ende der 30 Minuten. Bis dahin klingelt das iPhone schon.
    nonisolated func extendedRuntimeSessionWillExpire(_ session: WKExtendedRuntimeSession) {}
    nonisolated func extendedRuntimeSession(_ session: WKExtendedRuntimeSession, didInvalidateWith reason: WKExtendedRuntimeSessionInvalidationReason, error: (any Error)?) {
        let id = ObjectIdentifier(session), code = error.map { ($0 as NSError).code }
        Task { @MainActor in self.didEnd(id, reason: reason, code: code) }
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
    /// Zustand für ein Bild: 07:00 täglich, ohne Sitzung und ohne Sensor. `nil`: andere Prüfansicht, der Wecker bleibt aus.
    func preview(_ state: Pruefansicht.Wecker?) {
        isLoaded = true
        var alarm = WakeAlarm(); alarm.weekdays = Array(1...7)
        let set = Date().addingTimeInterval(-2 * 86_400)
        alarm = alarm.armed(at: set)
        guard let state, state != .weckerleer, let first = alarm.next(after: Date()) else { frozen = Date(); return }
        stand.wake = PhoneWake(alarm: alarm, isArmed: true)
        func step(_ event: WakeMachine.Event, _ minutes: Double) {
            let time = first.addingTimeInterval(minutes * 60)
            _ = stand.machine.handle(event, alarm: alarm, isActive: true, now: time)
            frozen = time
        }
        step(.appActive, -500)
        if case .planned(let ticket) = phase { stand.booked = ticket }
        if state == .weckerproblem { step(.refused(.backgroundOff), -500); return }
        step(.scheduled, -500)
        guard state != .wecker else { return }
        step(.sessionStarted, -20)
        guard state != .weckerlauscht else { step(.tick, -15); return }
        step(.movement, -12)
        switch state {
        case .weckeraus: step(.confirm, -12); outcome = .off
        case .weckeroffline: step(.confirm, -12); outcome = .stays(first, reached: false)
        default: break
        }
    }
}
#endif
