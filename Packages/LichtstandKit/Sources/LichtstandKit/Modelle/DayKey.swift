import Foundation

/// Kalendertag ohne Uhrzeit. Schlaf zählt zu dem Tag, an dem man aufwacht.
public struct DayKey: Hashable, Comparable, Codable, Sendable, CustomStringConvertible, Identifiable {
    public let year: Int, month: Int, day: Int

    public init(year: Int, month: Int, day: Int) { self.year = year; self.month = month; self.day = day }

    public init(_ date: Date, calendar: Calendar = .current) {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        self.init(year: c.year ?? 2000, month: c.month ?? 1, day: c.day ?? 1)
    }

    public static var today: DayKey { DayKey(Date()) }
    public var id: Int { year * 10_000 + month * 100 + day }
    public var description: String { String(format: "%04d-%02d-%02d", year, month, day) }

    /// Beginn des Tages in der Zeitzone des Kalenders.
    public func start(_ calendar: Calendar = .current) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day)) ?? Date(timeIntervalSince1970: 0)
    }

    public func adding(_ days: Int, calendar: Calendar = .current) -> DayKey {
        // Mittag statt Mitternacht: übersteht Tage mit Zeitumstellung.
        let noon = start(calendar).addingTimeInterval(43_200)
        return DayKey(calendar.date(byAdding: .day, value: days, to: noon) ?? noon, calendar: calendar)
    }

    public func days(since other: DayKey, calendar: Calendar = .current) -> Int {
        calendar.dateComponents([.day], from: other.start(calendar), to: start(calendar)).day ?? 0
    }

    /// Der gezeigte Tag nach einem Tageswechsel: „Heute“ wandert mit, ein bewusst gewählter Tag bleibt stehen.
    public func following(from previous: DayKey, to today: DayKey) -> DayKey { self == previous ? today : self }

    /// Sekunden bis zum nächsten Blick auf den Tag: gleich nach Mitternacht, sonst nach einer Stunde, falls Uhr oder Zeitzone verstellt wurden.
    public static func nextCheck(after now: Date, calendar: Calendar = .current) -> TimeInterval {
        let midnight = DayKey(now, calendar: calendar).adding(1, calendar: calendar).start(calendar)
        return min(max(midnight.timeIntervalSince(now), 0) + 1, 3600)
    }

    /// Vorgeschlagener Beginn eines Trainings, das gerade zu Ende ist. `self` ist der Tag, an dem das Blatt aufging:
    /// Liegt Mitternacht dazwischen, bleibt der alte Beginn, sonst rutschte das Training mit der Dauer auf den neuen Tag.
    public func trainingStart(minutes: Int, now: Date, keeping old: Date, calendar: Calendar = .current) -> Date {
        DayKey(now, calendar: calendar) == self ? now.addingTimeInterval(-Double(minutes) * 60) : old
    }

    public static func < (a: DayKey, b: DayKey) -> Bool { a.id < b.id }
}

/// Der laufende und der gezeigte Tag, die einzige Stelle, an der die App sich beide merkt.
/// Ein zweiter gemerkter Tag wäre beim Start im Hintergrund am Vorabend schon neu, und der gezeigte bliebe stehen.
public struct ShownDays: Equatable, Sendable {
    public private(set) var today: DayKey
    public var selected: DayKey

    public init(today: DayKey) { self.today = today; selected = today }

    /// `true`, wenn ein neuer Tag begonnen hat.
    public mutating func move(to day: DayKey) -> Bool {
        guard day != today else { return false }
        selected = selected.following(from: today, to: day)
        today = day
        return true
    }
}
