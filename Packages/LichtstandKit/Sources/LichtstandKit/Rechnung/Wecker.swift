import Foundation

/// Bestätigter Termin und wann das iPhone die Bestätigung angenommen hat (Uhr des iPhones).
public struct AcceptedWake: Codable, Hashable, Sendable {
    public var occurrence: Date, accepted: Date
    public init(occurrence: Date, accepted: Date) { self.occurrence = occurrence; self.accepted = accepted }
}

/// Ein Wecker beim System. Aus `wanted` und `changes` folgt, was gestellt und was abgesagt wird.
public struct PhoneAlarm: Hashable, Sendable, Identifiable {
    public enum Rule: Hashable, Sendable { case weekly(Int), once(DayKey), fixed(Date) }
    /// `busy`: klingelt, schlummert oder angehalten.
    public enum State: Sendable { case scheduled, busy }
    public let hour: Int, minute: Int, snoozes: Bool, rule: Rule

    public init(hour: Int, minute: Int, snoozes: Bool, rule: Rule) { self.hour = hour; self.minute = minute; self.snoozes = snoozes; self.rule = rule }

    /// Liegt der erste Termin näher, könnte ein Wecker nach Ortszeit auf den nächsten Tag rutschen.
    static let nearSeconds = 300.0

    /// Fest aus dem Inhalt berechnet: gleicher Wecker, gleiche Kennung.
    public var id: UUID {
        let time = String(format: "%02d:%02d", hour, minute), end = snoozes ? "s" : "n"
        let text: String
        switch rule {
        case .weekly(let day): text = "weekly-\(day)-\(time)-\(end)"
        case .once(let day): text = "once-\(day)-\(time)-\(end)"
        case .fixed(let date): text = "fixed-\(Int(date.timeIntervalSince1970))-\(end)"
        }
        // FNV-1a, zweimal mit verschiedenem Startwert. `Hasher` wäre bei jedem Start anders.
        func hash(_ seed: UInt64) -> [UInt8] {
            var value = seed
            for byte in text.utf8 { value = (value ^ UInt64(byte)) &* 0x100000001b3 }
            return (0..<8).map { UInt8(truncatingIfNeeded: value >> UInt64(56 - 8 * $0)) }
        }
        let start: UInt64 = 0xcbf29ce484222325
        let b = hash(start), c = hash(start ^ 0x9e3779b97f4a7c15)
        return UUID(uuid: (b[0], b[1], b[2], b[3], b[4], b[5], b[6], b[7], c[0], c[1], c[2], c[3], c[4], c[5], c[6], c[7]))
    }

    /// Welche Wecker das iPhone haben soll.
    public static func wanted(_ alarm: WakeAlarm, confirmed: AcceptedWake?, now: Date, calendar: Calendar = .current) -> [PhoneAlarm] {
        guard alarm.isOn else { return [] }
        // Der bestätigte Termin und sein Tag, solange er bevorsteht.
        let done = confirmed.flatMap { $0.occurrence > now ? $0 : nil }
        let doneDay = done.flatMap { alarm.day(ringingAt: $0.occurrence, calendar: calendar) }
        func isDone(_ date: Date) -> Bool { done.map { abs($0.occurrence.timeIntervalSince(date)) <= 60 } ?? false }
        func make(_ rule: Rule) -> PhoneAlarm { PhoneAlarm(hour: alarm.hour, minute: alarm.minute, snoozes: alarm.snoozes, rule: rule) }

        var near: PhoneAlarm?
        if let first = alarm.next(after: alarm.changed, calendar: calendar), first > now, first.timeIntervalSince(alarm.changed) < nearSeconds, !isDone(first) {
            near = make(.fixed(first))
        }
        if alarm.weekdays.isEmpty {
            guard let day = alarm.onceDay, let next = alarm.next(after: now, calendar: calendar), !isDone(next) else { return [] }
            return [near ?? make(.once(day))]
        }
        var result = alarm.weekdays.map { day -> PhoneAlarm in
            guard let done, day == doneDay?.weekday else { return make(.weekly(day)) }
            // Ersatz: Diese Uhrzeit ist gerade vorbei, er klingelt also erst in einer Woche. So bleibt der Wochentag besetzt,
            // auch wenn die App nie wieder läuft.
            let earlier = done.accepted.addingTimeInterval(-120), time = calendar.dateComponents([.hour, .minute], from: earlier)
            return PhoneAlarm(hour: time.hour ?? alarm.hour, minute: time.minute ?? alarm.minute, snoozes: alarm.snoozes,
                              rule: .weekly(DayKey(earlier, calendar: calendar).weekday))
        }
        if let near { result.append(near) }
        return result
    }

    /// Fehlende zuerst stellen, erst danach Überzählige absagen. Was klingelt oder schlummert, bleibt, außer der Nutzer schaltet aus.
    public static func changes(wanted: [PhoneAlarm], existing: [UUID: State], includingBusy: Bool) -> (add: [PhoneAlarm], remove: [UUID]) {
        let ids = Set(wanted.map(\.id))
        let extra = existing.filter { !ids.contains($0.key) && (includingBusy || $0.value == .scheduled) }.map(\.key)
        return (wanted.filter { existing[$0.id] == nil }, extra.sorted { $0.uuidString < $1.uuidString })
    }
}

public enum WakeVerdict: Equatable, Sendable { case cancelNext(Date), stopRinging(Date), ignore }
public enum WakeStatus: Equatable, Sendable { case off, armed(next: Date), confirmed(Date, next: Date?), denied, notArmed }
public enum WatchStatus: Equatable, Sendable { case ready, notOpened, problem(WatchReadiness.Problem), noWatch, appMissing }

public enum WakeRules {
    /// Was eine Bestätigung der Uhr am iPhone bewirken darf.
    public static func verdict(_ c: WakeConfirmation, alarm: WakeAlarm, now: Date, calendar: Calendar = .current) -> WakeVerdict {
        guard alarm.isOn, c.at >= alarm.changed, alarm.day(ringingAt: c.occurrence, calendar: calendar) != nil else { return .ignore }
        let past = now.timeIntervalSince(c.occurrence)
        if past >= -1800, past < 0 { return .cancelNext(c.occurrence) }
        return past >= 0 && past <= 600 ? .stopRinging(c.occurrence) : .ignore
    }

    /// `next`: der Termin, für den die Uhr bereit sein soll.
    public static func watchStatus(readiness: WatchReadiness?, next: Date?, windowMinutes: Int) -> WatchStatus {
        guard let readiness, let next, abs(readiness.occurrence.timeIntervalSince(next)) <= 60 else { return .notOpened }
        if let problem = readiness.problem { return .problem(problem) }
        return readiness.windowMinutes == windowMinutes ? .ready : .notOpened
    }
}

// MARK: Bewegung

/// Beschleunigung (g, 50 Hz, Achse senkrecht zum Display) → Aktivität je 15 s. Verfahren und Quellen: docs/BERECHNUNG.md.
public struct MotionCounter: Sendable {
    /// Eine Stufe des Bandpasses von 3 bis 11 Hz.
    private struct Stage: Sendable {
        let a1: Double, a2: Double
        var x1 = 0.0, x2 = 0.0, y1 = 0.0, y2 = 0.0
        init(_ a1: Double, _ a2: Double) { self.a1 = a1; self.a2 = a2 }
        mutating func run(_ x: Double) -> Double {
            let y: Double = x - x2 - a1 * y1 - a2 * y2
            x2 = x1; x1 = x; y2 = y1; y1 = y
            return y
        }
    }
    private static let gain = 0.145323883877, step = 5.0 / 128
    private var first: Double?
    private var low = Stage(-0.421950388215, 0.376192359043), high = Stage(-1.520951632902, 0.670732991293)
    private var peak = 0.0, samples = 0, seconds = 0, sum = 0

    public init() {}

    /// Liefert alle 750 Werte die Aktivität der letzten 15 Sekunden.
    public mutating func add(_ z: Double) -> Double? {
        guard z.isFinite else { return nil }
        let rest = first ?? z      // sonst zählte die Erdanziehung als Ruck
        first = rest
        let filtered = high.run(low.run((z - rest) * Self.gain))
        peak = max(peak, abs(filtered))
        samples += 1
        guard samples == 50 else { return nil }
        sum += Int(min(peak / Self.step, 127)) + 1
        peak = 0; samples = 0; seconds += 1
        guard seconds == 15 else { return nil }
        let count = max(0, Double(sum - 18) * 3.07)
        sum = 0; seconds = 0
        return count
    }
}

/// Oakley-Summe über die Nachbarn. Alle Gewichte sind positiv: Fehlen spätere Werte noch, ist die Summe eine untere Grenze.
public struct WakeDetector: Sendable {
    public static let threshold = 40.0
    private var counts: [Double] = []
    public init() {}

    /// `true`, sobald eine Epoche sicher als wach zählt.
    public mutating func add(_ count: Double) -> Bool {
        counts.append(count)
        if counts.count > 17 { counts.removeFirst() }
        return counts.indices.suffix(9).contains { total(at: $0) > Self.threshold }
    }

    private func total(at i: Int) -> Double {
        var sum = 0.0
        for j in counts.indices {
            switch abs(i - j) {
            case 0: sum += 4 * counts[j]
            case 1...4: sum += 0.2 * counts[j]
            case 5...8: sum += 0.04 * counts[j]
            default: break
            }
        }
        return sum
    }
}

// MARK: Zustände der Uhr

/// Termin, für den sich die Uhr stellt.
public struct WakeTicket: Codable, Hashable, Sendable {
    /// `windowMinutes` 0 = nur noch zur eingestellten Zeit.
    public var occurrence: Date, windowMinutes: Int
    public init(occurrence: Date, windowMinutes: Int) { self.occurrence = occurrence; self.windowMinutes = windowMinutes }
    /// Ab hier weckt Bewegung.
    public var opens: Date { occurrence.addingTimeInterval(-Double(windowMinutes) * 60) }
    /// Spätestens hier vibriert die Uhr, auch ohne Bewegung.
    public var deadline: Date { occurrence.addingTimeInterval(-60) }
    /// Beginn der Sitzung. Liegt das Fenster schon offen, geht es in zehn Sekunden los.
    public func start(now: Date) -> Date { max(opens, now.addingTimeInterval(10)) }
}

/// Ablauf des Weckers auf der Uhr. Kennt weder Sitzung noch Sensor, sondern sagt nur, was zu tun ist.
public struct WakeMachine: Codable, Equatable, Sendable {
    public enum Phase: Codable, Equatable, Sendable { case idle, planned(WakeTicket), listening(WakeTicket), ringing(WakeTicket) }
    public enum Event: Sendable {
        case alarmChanged, appActive
        /// Ergebnis des Stellens.
        case scheduled, refused(WatchReadiness.Problem)
        case sessionStarted, movement, tick
        case confirm, sleepOn, sessionEnded
    }
    public enum Command: Equatable, Sendable {
        case schedule(at: Date), cancelSession, startSensor, stopSensor, ring, chirp, report(WatchReadiness), confirm(WakeConfirmation)
    }

    /// So weit voraus nimmt watchOS eine Sitzung an.
    static let reach = 36 * 3600.0
    /// Höchstens so weit darf der Termin beim Start entfernt sein, damit ihn die 30 Minuten der Sitzung noch erreichen.
    static let sessionReach = 29 * 60.0
    static let lead = 120.0

    public private(set) var phase = Phase.idle
    public private(set) var problem: WatchReadiness.Problem?
    public private(set) var confirmed: WakeConfirmation?
    public init() {}

    /// Nächster unbestätigter Termin ab `now + 120 s`.
    public func target(_ alarm: WakeAlarm?, now: Date, calendar: Calendar = .current) -> WakeTicket? {
        ticket(alarm, after: now.addingTimeInterval(Self.lead - 0.001), calendar: calendar)
    }

    private func ticket(_ alarm: WakeAlarm?, after date: Date, calendar: Calendar) -> WakeTicket? {
        guard let alarm, var next = alarm.next(after: date, calendar: calendar) else { return nil }
        // Eine Bestätigung vor der letzten Änderung des Weckers zählt nicht mehr.
        if let confirmed, confirmed.at >= alarm.changed, abs(confirmed.occurrence.timeIntervalSince(next)) <= 60 {
            guard let later = alarm.next(after: next, calendar: calendar) else { return nil }
            next = later
        }
        return WakeTicket(occurrence: next, windowMinutes: alarm.windowMinutes)
    }

    /// `alarm` ist `nil`, wenn die Uhr keinen kennt oder ihn nicht lesen konnte.
    public mutating func handle(_ event: Event, alarm: WakeAlarm?, isActive: Bool, now: Date, calendar: Calendar = .current) -> [Command] {
        switch phase {
        case .idle:
            switch event {
            case .alarmChanged, .appActive: return isActive ? plan(alarm, now: now, calendar: calendar) : []
            case .sessionStarted: return listen(stored: nil, alarm, now: now, calendar: calendar)
            default: return []
            }

        case .planned(let ticket):
            switch event {
            case .alarmChanged, .appActive: return isActive ? plan(alarm, now: now, calendar: calendar) : []
            case .scheduled:
                problem = nil
                return ticket.windowMinutes == 0 ? [] : [.report(WatchReadiness(occurrence: ticket.occurrence, windowMinutes: ticket.windowMinutes, at: now))]
            case .refused(let reason):
                phase = .idle; problem = reason
                return [report(ticket, reason, now)]
            case .sessionStarted:
                guard ticket.windowMinutes == 0 else { return listen(stored: ticket, alarm, now: now, calendar: calendar) }
                phase = .ringing(ticket)
                return [.ring]
            default: return []
            }

        case .listening(let ticket):
            switch event {
            case .movement where now >= ticket.opens, .tick where now >= ticket.deadline:
                phase = .ringing(ticket)
                return [.stopSensor, .ring]
            // Die App wurde mitten in der Sitzung beendet und neu gestartet.
            case .sessionStarted: return listen(stored: ticket, alarm, now: now, calendar: calendar)
            case .alarmChanged:
                let commands = listen(stored: ticket, alarm, now: now, calendar: calendar)
                return phase == .idle ? [.stopSensor] : phase == .listening(ticket) ? [] : commands
            case .confirm: return [.stopSensor, .chirp] + confirm(ticket, alarm, isActive: isActive, now: now, calendar: calendar)
            case .sessionEnded: return end(alarm, isActive: isActive, now: now, calendar: calendar)
            default: return []
            }

        case .ringing(let ticket):
            switch event {
            case .sessionStarted: return [.ring]
            case .confirm: return confirm(ticket, alarm, isActive: isActive, now: now, calendar: calendar)
            case .sleepOn:
                guard ticket.occurrence.timeIntervalSince(now) >= Self.lead else { phase = .idle; return [.cancelSession] }
                phase = .planned(WakeTicket(occurrence: ticket.occurrence, windowMinutes: 0))
                return [.cancelSession, .schedule(at: ticket.occurrence)]
            case .sessionEnded: return end(alarm, isActive: isActive, now: now, calendar: calendar)
            default: return []
            }
        }
    }

    /// Nur aus `idle` und `planned`, bei aktiver App.
    private mutating func plan(_ alarm: WakeAlarm?, now: Date, calendar: Calendar) -> [Command] {
        var old: WakeTicket?
        if case .planned(let ticket) = phase { old = ticket }
        let cancel: [Command] = old == nil ? [] : [.cancelSession]
        guard let goal = target(alarm, now: now, calendar: calendar) else { phase = .idle; problem = nil; return cancel }
        if let old, old == goal || (old.windowMinutes == 0 && abs(old.occurrence.timeIntervalSince(goal.occurrence)) <= 60) { return [] }
        guard goal.occurrence.timeIntervalSince(now) <= Self.reach else {
            phase = .idle; problem = .tooFar
            return cancel + [report(goal, .tooFar, now)]
        }
        phase = .planned(goal)
        return cancel + [.schedule(at: goal.start(now: now))]
    }

    /// Die Sitzung läuft: Gilt der Termin noch, wird auf Bewegung geachtet. Rechnet neu, denn der Wecker kann inzwischen geändert sein.
    private mutating func listen(stored: WakeTicket?, _ alarm: WakeAlarm?, now: Date, calendar: Calendar) -> [Command] {
        let goal = alarm == nil ? stored : ticket(alarm, after: now, calendar: calendar)
        guard let goal, goal.occurrence.timeIntervalSince(now) <= Self.sessionReach else { phase = .idle; return [] }
        phase = .listening(goal)
        return [.startSensor]
    }

    private mutating func confirm(_ ticket: WakeTicket, _ alarm: WakeAlarm?, isActive: Bool, now: Date, calendar: Calendar) -> [Command] {
        let done = WakeConfirmation(occurrence: ticket.occurrence, at: now)
        phase = .idle; confirmed = done
        return [.cancelSession, .confirm(done)] + (isActive ? plan(alarm, now: now, calendar: calendar) : [])
    }

    private mutating func end(_ alarm: WakeAlarm?, isActive: Bool, now: Date, calendar: Calendar) -> [Command] {
        phase = .idle
        return [.stopSensor] + (isActive ? plan(alarm, now: now, calendar: calendar) : [])
    }

    private func report(_ ticket: WakeTicket, _ problem: WatchReadiness.Problem, _ now: Date) -> Command {
        .report(WatchReadiness(occurrence: ticket.occurrence, windowMinutes: ticket.windowMinutes, problem: problem, at: now))
    }
}

// MARK: Texte

public enum WakeText {
    private static let short = ["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"]
    public static let dayNames = ["Montag", "Dienstag", "Mittwoch", "Donnerstag", "Freitag", "Samstag", "Sonntag"]
    private static let months = ["Januar", "Februar", "März", "April", "Mai", "Juni", "Juli", "August", "September", "Oktober", "November", "Dezember"]

    /// Uhrzeit des Weckers, zweistellig: „07:00“.
    public static func time(_ alarm: WakeAlarm) -> String { String(format: "%02d:%02d", alarm.hour, alarm.minute) }
    public static func shortDay(_ weekday: Int) -> String { short[min(max(weekday, 1), 7) - 1] }

    public static func days(_ weekdays: [Int]) -> String {
        let list = Set(weekdays).filter { (1...7).contains($0) }.sorted()
        switch list {
        case []: return "Einmalig"
        case [1, 2, 3, 4, 5, 6, 7]: return "Jeden Tag"
        case [1, 2, 3, 4, 5]: return "Mo bis Fr"
        case [6, 7]: return "Sa und So"
        default: return list.map(shortDay).joined(separator: ", ")
        }
    }

    /// „Heute um 07:00“, „Montag um 07:00“, ab einer Woche mit Datum.
    public static func moment(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
        "\(day(date, now: now, calendar: calendar)) um \(Text.time(date, calendar))"
    }

    public static func day(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
        let day = DayKey(date, calendar: calendar)
        switch day.days(since: DayKey(now, calendar: calendar), calendar: calendar) {
        case 0: return "Heute"
        case 1: return "Morgen"
        case 2...6: return dayNames[day.weekday - 1]
        default: return "\(shortDay(day.weekday))., \(fullDate(day))"
        }
    }

    /// Abend vor dem Termin: „Morgen Abend“, „Sonntagabend“. Gedacht für Termine, die weiter weg sind als ein Tag.
    public static func evening(before date: Date, now: Date, calendar: Calendar = .current) -> String {
        let day = DayKey(date, calendar: calendar).adding(-1, calendar: calendar)
        switch day.days(since: DayKey(now, calendar: calendar), calendar: calendar) {
        case ...0: return "Heute Abend"
        case 1: return "Morgen Abend"
        case 2...6: return "\(dayNames[day.weekday - 1])abend"
        default: return "Am Abend des \(fullDate(day))"
        }
    }

    /// „30. Dezember“
    public static func fullDate(_ day: DayKey) -> String { "\(day.day). \(months[min(max(day.month, 1), 12) - 1])" }

    /// „in 8 Std. 20 Min.“, angebrochene Minuten zählen voll.
    public static func distance(to date: Date, now: Date) -> String {
        let minutes = Int((max(0, date.timeIntervalSince(now)) / 60).rounded(.up))
        guard minutes >= 1440 else { return "in " + Text.duration(Double(minutes)) }
        let hours = minutes % 1440 / 60
        return "in " + Text.count(minutes / 1440, "Tag", "Tagen") + (hours > 0 ? " \(hours) Std." : "")
    }
}

/// Ablauf einer selbst installierten App, aus dem mitgelieferten Profil gelesen.
public enum ProfileExpiry {
    public static func date(in data: Data) -> Date? {
        guard let key = data.range(of: Data("<key>ExpirationDate</key>".utf8)),
              let open = data.range(of: Data("<date>".utf8), in: key.upperBound..<data.endIndex),
              // Das Datum muss direkt folgen, sonst gehört es zu einem anderen Schlüssel.
              data[key.upperBound..<open.lowerBound].allSatisfy({ [0x20, 0x09, 0x0A, 0x0D].contains($0) }),
              let close = data.range(of: Data("</date>".utf8), in: open.upperBound..<data.endIndex),
              let text = String(data: data[open.upperBound..<close.lowerBound], encoding: .utf8) else { return nil }
        return ISO8601DateFormatter().date(from: text)
    }
}
