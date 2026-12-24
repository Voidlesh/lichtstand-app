import Foundation

public enum WakeSessionState: Sendable { case new, scheduled, running, invalid }
public enum WakeSessionEnd: Sendable, Equatable {
    case ended
    /// watchOS führt schon eine andere Sitzung.
    case inProgress
    case refused(WatchReadiness.Problem)
}

/// Eine Sitzung von watchOS. Das Ende meldet das Gerät über `WatchWaker.didEnd`.
@MainActor
public protocol WakeSession: AnyObject {
    var condition: WakeSessionState { get }
    func start(at date: Date)
    func invalidate()
    /// Vibriert, bis jemand reagiert.
    func ring()
    /// Eine kurze Vibration. Ohne sie meldet watchOS die Sitzung als unnötig.
    func chirp()
}

public enum WakeAnswer: Equatable, Sendable {
    case reply(WakeReply)
    /// Die Nachricht ging sicher nicht hinaus.
    case notSent
    /// Hinausgegangen, aber ohne lesbare Antwort.
    case silent
}

/// Alles, was `WatchWaker` von der Uhr braucht.
@MainActor
public protocol WatchDevice: AnyObject {
    var now: Date { get }
    var isActive: Bool { get }
    func wait(_ seconds: Double) async
    func makeSession() -> any WakeSession
    func startSensor(_ onMovement: @escaping @MainActor () -> Void)
    func stopSensor()
    func save(_ record: WatchWakeRecord)
    func report(_ readiness: WatchReadiness)
    func ask(_ confirmation: WakeConfirmation) async -> WakeAnswer
}

public struct WatchWakeRecord: Codable, Equatable, Sendable {
    public var wake: PhoneWake?, machine = WakeMachine(), outcome: WakeOutcome?
    /// Letzte Meldung ans iPhone.
    public var reported: WatchReadiness?
    public init() {}
}

/// Der Wecker auf der Uhr: führt aus, was `WakeMachine` sagt. Fällt hier etwas aus, klingelt das iPhone trotzdem.
@MainActor
public final class WatchWaker {
    static let answerSeconds = 10.0

    public private(set) var record: WatchWakeRecord
    public var onChange: @MainActor () -> Void = {}
    public var phase: WakeMachine.Phase { record.machine.phase }

    private weak var device: (any WatchDevice)?
    private let calendar: @MainActor () -> Calendar
    private var session: (any WakeSession)?
    private var hasStarted = false
    /// Beendete Sitzungen, deren Ende watchOS noch nicht gemeldet hat. Es kann nur eine zur Zeit geben.
    private var closing: [ObjectIdentifier: any WakeSession] = [:]
    /// Zählt jedes Stellen und Beenden, damit ein überholter Versuch nichts mehr tut.
    private var attempt = 0
    private var isOpening = false
    private var clock: Task<Void, Never>?

    public init(_ record: WatchWakeRecord?, device: any WatchDevice, calendar: @escaping @MainActor () -> Calendar = { .current }) {
        self.record = record ?? WatchWakeRecord(); self.device = device; self.calendar = calendar
        // Die App wurde beendet, bevor eine Antwort kam.
        if self.record.outcome?.result == .sending { self.record.outcome?.result = .unclear }
    }

    // MARK: Eingänge

    /// Neuer Stand vom iPhone. Ältere können verspätet ankommen und zählen nicht.
    public func receive(_ new: PhoneWake) {
        guard new != record.wake, new.at >= record.wake?.at ?? .distantPast else { return }
        let isChanged = new.alarm != record.wake?.alarm
        record.wake = new
        // Die Absage kam an, nur die Antwort nicht.
        if let skipped = new.skipped, let outcome = record.outcome, outcome.result != .morning, abs(outcome.occurrence.timeIntervalSince(skipped)) <= 60 { record.outcome?.result = .off }
        if isChanged { record.reported = nil; process(.alarmChanged) } else { save() }
    }

    /// Die App ist im Vordergrund. Nur dann darf watchOS eine Sitzung stellen.
    public func activate() {
        switch phase {
        case .listening, .ringing:
            guard session == nil else { return }
            // Nach einem Neustart reicht watchOS eine laufende Sitzung gleich nach. Kommt keine, ist sie vorbei.
            Task {
                await device?.wait(3)
                if session == nil, isWaking { process(.sessionEnded) }
            }
        case .idle, .planned:
            process(.appActive, isActive: true)
            // Geplant, aber ohne Sitzung in der Hand: Die App war beendet. Neu stellen zeigt, ob die alte noch lebt.
            if case .planned(let ticket) = phase, session == nil, !isOpening, let device { open(at: ticket.start(now: device.now)) }
        }
    }
    private var isWaking: Bool { switch phase { case .listening, .ringing: true; case .idle, .planned: false } }

    /// watchOS hat die App für eine Sitzung gestartet. Endete die App gleich nach einer Sitzung, kommt hier beim nächsten Start noch die alte.
    public func take(_ new: any WakeSession) {
        if new.condition == .invalid {
            if session == nil, isWaking { process(.sessionEnded) }
            return
        }
        attempt += 1; isOpening = false
        session = new; hasStarted = false
        if new.condition == .running { didStart(ObjectIdentifier(new)) }
    }

    public func didStart(_ id: ObjectIdentifier) {
        guard let session, ObjectIdentifier(session) == id, !hasStarted else { return }
        hasStarted = true
        process(.sessionStarted)
    }

    public func didEnd(_ id: ObjectIdentifier, _ end: WakeSessionEnd) {
        if closing.removeValue(forKey: id) != nil { return }
        guard let session, ObjectIdentifier(session) == id else { return }
        let wasRunning = hasStarted || isWaking
        self.session = nil; hasStarted = false; isOpening = false
        if wasRunning { process(.sessionEnded); return }
        switch end {
        // Die alte Sitzung lebt noch. Steht sie für denselben Termin, ist alles gut.
        case .inProgress: process(record.machine.isReady ? .scheduled : .refused(.stuck))
        case .refused(let problem): process(.refused(problem))
        case .ended: process(.refused(.other))
        }
    }

    public func confirm() { process(.confirm) }
    public func sleepOn() { process(.sleepOn) }

    // MARK: Ablauf

    private func process(_ event: WakeMachine.Event, isActive: Bool? = nil) {
        guard let device else { return }
        let commands = record.machine.handle(event, alarm: record.wake?.alarm, isActive: isActive ?? device.isActive, now: device.now, calendar: calendar())
        save()
        commands.forEach(run)
        watchClock()
    }

    private func run(_ command: WakeMachine.Command) {
        switch command {
        case .schedule(let date): open(at: date)
        case .cancelSession: attempt += 1; isOpening = false; close()
        case .startSensor: device?.startSensor { [weak self] in self?.process(.movement) }
        case .stopSensor: device?.stopSensor()
        case .ring: session?.ring()
        case .chirp: session?.chirp()
        case .report(let readiness): report(readiness)
        case .confirm(let confirmation): tell(confirmation)
        }
    }

    /// Weckt spätestens zum Ende des Fensters, auch wenn der Sensor nichts liefert.
    private func watchClock() {
        clock?.cancel(); clock = nil
        guard case .listening(let ticket) = phase, let device else { return }
        clock = Task { [weak self, weak device] in
            guard let left = device.map({ ticket.deadline.timeIntervalSince($0.now) }) else { return }
            await device?.wait(max(0.2, left))
            guard !Task.isCancelled else { return }
            self?.process(.tick)
        }
    }

    private func save() { device?.save(record); onChange() }

    // MARK: Sitzung

    private func open(at date: Date) {
        attempt += 1; isOpening = true
        let mine = attempt
        close()
        Task {
            for _ in 0..<20 where !closing.isEmpty { await device?.wait(0.1) }
            guard mine == attempt, let device else { return }
            closing = [:]
            let new = device.makeSession()
            session = new; hasStarted = false
            new.start(at: date)
            // Fehler meldet watchOS über `didEnd`, eine Zusage nur über den Zustand.
            for seconds in [1.0, 4.0] {
                await device.wait(seconds)
                guard mine == attempt, session === new else { return }
                if new.condition == .scheduled || new.condition == .running {
                    isOpening = false
                    if case .planned = phase { process(.scheduled) }
                    return
                }
            }
            isOpening = false
            close()
            process(.refused(.other))
        }
    }

    private func close() {
        guard let old = session else { return }
        closing[ObjectIdentifier(old)] = old
        session = nil; hasStarted = false
        old.invalidate()
    }

    // MARK: Meldungen ans iPhone

    private func report(_ new: WatchReadiness) {
        if let old = record.reported, old.occurrence == new.occurrence, old.windowMinutes == new.windowMinutes, old.problem == new.problem { return }
        record.reported = new
        save()
        device?.report(new)
    }

    /// Fragt genau einmal. Nachgereicht wird nichts: Antwortet das iPhone nicht, schläft der Nutzer vielleicht im Vertrauen auf dessen Klingeln weiter.
    private func tell(_ confirmation: WakeConfirmation) {
        let isEarly = confirmation.at < confirmation.occurrence
        record.outcome = WakeOutcome(confirmation, isEarly ? .sending : .morning)
        save()
        Task {
            await device?.wait(Self.answerSeconds)
            if record.outcome == WakeOutcome(confirmation, .sending) { finish(confirmation, .unclear) }
        }
        Task {
            guard let answer = await device?.ask(confirmation), isEarly else { return }
            switch answer {
            // Auch eine späte Antwort zählt.
            case .reply(let reply): finish(confirmation, reply.isOff ? .off : .stays(reply.next))
            case .notSent: finish(confirmation, .notSent)
            case .silent: finish(confirmation, .unclear)
            }
        }
    }

    private func finish(_ confirmation: WakeConfirmation, _ result: WakeOutcome.Result) {
        guard let outcome = record.outcome, outcome.confirmation == confirmation, outcome.result != .off else { return }
        record.outcome?.result = result
        save()
    }
}
