import Foundation

/// Der eine Wecker des Nutzers. Wochentage: 1 = Montag … 7 = Sonntag, immer sortiert. Leer = einmalig.
public struct WakeAlarm: Codable, Sendable, Hashable {
    public static let windows = [10, 15, 20, 25]
    public var isOn = false
    public var hour = 7, minute = 0
    public var weekdays = [1, 2, 3, 4, 5]
    /// Nur einmalig: der Tag, an dem er klingelt. Danach ist er von selbst abgelaufen.
    public var onceDay: DayKey?
    public var windowMinutes = 20
    public var snoozes = true
    /// Letzte Änderung durch den Nutzer. Bei zwei Ständen gilt der neuere.
    public var changed = Date.distantPast

    public init() {}
    // Fehlende Schlüssel dürfen ältere Dateien nicht unlesbar machen.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self); let d = WakeAlarm()
        isOn = try c.decodeIfPresent(Bool.self, forKey: .isOn) ?? d.isOn
        hour = try c.decodeIfPresent(Int.self, forKey: .hour) ?? d.hour
        minute = try c.decodeIfPresent(Int.self, forKey: .minute) ?? d.minute
        weekdays = try c.decodeIfPresent([Int].self, forKey: .weekdays) ?? d.weekdays
        onceDay = try c.decodeIfPresent(DayKey.self, forKey: .onceDay)
        windowMinutes = try c.decodeIfPresent(Int.self, forKey: .windowMinutes) ?? d.windowMinutes
        snoozes = try c.decodeIfPresent(Bool.self, forKey: .snoozes) ?? d.snoozes
        changed = try c.decodeIfPresent(Date.self, forKey: .changed) ?? d.changed
    }

    /// Noch nie vom Nutzer angefasst.
    public var isUntouched: Bool { changed == .distantPast }

    /// Termin an diesem Tag, `nil` wenn aus oder an dem Tag nicht gestellt.
    public func occurrence(on day: DayKey, calendar: Calendar = .current) -> Date? {
        guard isOn, weekdays.isEmpty ? day == onceDay : weekdays.contains(day.weekday) else { return nil }
        // Fehlt die Uhrzeit bei der Zeitumstellung, gilt die nächste; gibt es sie zweimal, die erste.
        return calendar.nextDate(after: day.start(calendar).addingTimeInterval(-1), matching: DateComponents(hour: hour, minute: minute, second: 0),
                                 matchingPolicy: .nextTime, repeatedTimePolicy: .first)
    }

    /// Erster Termin echt nach `date`. Einmalig nach Ablauf: `nil`.
    public func next(after date: Date, calendar: Calendar = .current) -> Date? {
        guard isOn else { return nil }
        if weekdays.isEmpty { return onceDay.flatMap { occurrence(on: $0, calendar: calendar) }.flatMap { $0 > date ? $0 : nil } }
        let first = DayKey(date, calendar: calendar)
        for offset in 0...8 {
            if let found = occurrence(on: first.adding(offset, calendar: calendar), calendar: calendar), found > date { return found }
        }
        return nil
    }

    /// Tag, dessen Termin `date` auf eine Minute genau trifft. Um Mitternacht kann das der Nachbartag sein.
    public func day(ringingAt date: Date, calendar: Calendar = .current) -> DayKey? {
        let day = DayKey(date, calendar: calendar)
        return [0, 1, -1].map { day.adding($0, calendar: calendar) }.first { candidate in
            occurrence(on: candidate, calendar: calendar).map { abs($0.timeIntervalSince(date)) <= 60 } ?? false
        }
    }

    /// Vom Nutzer gestellt. Einmalig bekommt den Tag des nächsten Termins.
    public func armed(at now: Date, calendar: Calendar = .current) -> WakeAlarm {
        var copy = self
        copy.isOn = true; copy.changed = now; copy.onceDay = nil
        copy.weekdays = Set(weekdays).filter { (1...7).contains($0) }.sorted()
        if copy.weekdays.isEmpty {
            var daily = copy; daily.weekdays = Array(1...7)
            copy.onceDay = daily.next(after: now, calendar: calendar).map { DayKey($0, calendar: calendar) }
        }
        return copy
    }

    public func turnedOff(at now: Date) -> WakeAlarm { var copy = self; copy.isOn = false; copy.changed = now; return copy }

    public static func newer(_ a: WakeAlarm, _ b: WakeAlarm) -> WakeAlarm { b.changed > a.changed ? b : a }
}

/// iPhone → Uhr. `isArmed`: AlarmKit führt den Wecker wirklich, und die App läuft vorher nicht ab.
public struct PhoneWake: Codable, Sendable, Hashable {
    public var alarm: WakeAlarm, isArmed: Bool
    /// Termin, den das iPhone nach „Ich bin wach“ abgesagt hat.
    public var skipped: Date?
    /// Wann das iPhone das festgestellt hat.
    public var at: Date
    public init(alarm: WakeAlarm, isArmed: Bool, skipped: Date? = nil, at: Date) { self.alarm = alarm; self.isArmed = isArmed; self.skipped = skipped; self.at = at }
    /// Gleiche Aussage, egal von wann.
    public func says(_ other: PhoneWake) -> Bool { var copy = other; copy.at = at; return copy == self }
}

/// Uhr → iPhone: für welchen Termin sie bereit ist oder was fehlt.
public struct WatchReadiness: Codable, Sendable, Hashable {
    public enum Problem: String, Codable, Sendable { case tooFar, backgroundOff, notApproved, stuck, other }
    public var occurrence: Date, windowMinutes: Int, problem: Problem?, at: Date
    public init(occurrence: Date, windowMinutes: Int, problem: Problem? = nil, at: Date) {
        self.occurrence = occurrence; self.windowMinutes = windowMinutes; self.problem = problem; self.at = at
    }
}

/// Uhr → iPhone: „Ich bin wach“.
public struct WakeConfirmation: Codable, Sendable, Hashable {
    public var occurrence: Date, at: Date
    public init(occurrence: Date, at: Date) { self.occurrence = occurrence; self.at = at }
}

/// Antwort des iPhones darauf. `isOff`: Der Termin klingelt sicher nicht mehr. Sonst sagt `next`, wann es das nächste Mal klingelt.
public struct WakeReply: Codable, Sendable, Hashable {
    public var isOff: Bool, next: Date?
    public init(isOff: Bool, next: Date? = nil) { self.isOff = isOff; self.next = next }
}
