import Foundation

// Freiwillige Zyklusdaten. Sie laufen getrennt von `DayRecord` und gehen nie an Widgets, Uhr, Mitteilungen oder den Coach.

/// Eintrag eines Tages. Zwischenblutung zählt nie als Periode.
public enum CycleMark: String, Codable, Sendable, CaseIterable {
    case unspecified, light, medium, heavy, spotting
    public var isPeriod: Bool { self != .spotting }
}

/// Eigener Eintrag, den Apple Health noch nicht hat. `mark == nil`: dort noch zu löschen.
public struct CycleEntry: Codable, Sendable, Identifiable, Hashable {
    public var day: DayKey, mark: CycleMark?
    public var id: DayKey { day }
    public init(day: DayKey, mark: CycleMark?) { self.day = day; self.mark = mark }
}

/// Schwangerschaft, Stillzeit oder hormonelle Verhütung aus Apple Health. Welche davon, merkt sich die App nicht.
public struct CyclePause: Sendable, Hashable {
    public var start: DayKey, end: DayKey?
    public init(start: DayKey, end: DayKey?) { self.start = start; self.end = end }

    public func contains(_ day: DayKey) -> Bool { day >= start && end.map { day <= $0 } ?? true }
}

public struct CycleData: Sendable, Equatable {
    public var own: [DayKey: CycleMark], other: [DayKey: CycleMark], pauses: [CyclePause]
    /// Das „erster Tag“-Merkmal, wie es an eigenen Einträgen in Apple Health wirklich steht.
    public var ownStarts: [DayKey: Bool]
    public init(own: [DayKey: CycleMark] = [:], other: [DayKey: CycleMark] = [:], pauses: [CyclePause] = [], ownStarts: [DayKey: Bool] = [:]) {
        self.own = own; self.other = other; self.pauses = pauses; self.ownStarts = ownStarts
    }

    /// Eigenes geht vor.
    public var marks: [DayKey: CycleMark] { other.merging(own) { _, mine in mine } }

    public mutating func apply(_ entry: CycleEntry) { own[entry.day] = entry.mark; ownStarts[entry.day] = nil }

    public func applying(_ entries: [CycleEntry]) -> CycleData {
        var copy = self
        for entry in entries { copy.apply(entry) }
        return copy
    }
}

public struct CycleSettings: Codable, Sendable, Equatable {
    public var isOn = false, estimates = true, onToday = true
    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self); let d = CycleSettings()
        isOn = try c.decodeIfPresent(Bool.self, forKey: .isOn) ?? d.isOn
        estimates = try c.decodeIfPresent(Bool.self, forKey: .estimates) ?? d.estimates
        onToday = try c.decodeIfPresent(Bool.self, forKey: .onToday) ?? d.onToday
    }
}

public extension [CycleEntry] {
    /// Höchstens ein Eintrag je Tag. Ohne `keepsDeletion` verschwindet ein gelöschter Tag ganz.
    mutating func set(_ mark: CycleMark?, on day: DayKey, keepsDeletion: Bool) {
        removeAll { $0.day == day }
        if mark != nil || keepsDeletion { append(CycleEntry(day: day, mark: mark)) }
    }
}
