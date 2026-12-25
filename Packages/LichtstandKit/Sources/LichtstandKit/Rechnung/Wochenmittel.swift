/// Mittel über sieben Kalendertage als Linie. Sie steht nur, wo genug echte Werte darunter liegen, sonst reißt sie ab.
public enum WeeklyMean {
    public static let days = 7, fewest = 4
    public struct Point: Sendable, Equatable {
        public let day: DayKey, value: Double
        /// Zählt hoch, sobald dazwischen ein Tag ohne Linie liegt.
        public let part: Int
    }

    /// `values` darf Tage vor `first` enthalten, sie zählen am Anfang mit.
    public static func line(_ values: [DayKey: Double], from first: DayKey, to last: DayKey) -> [Point] {
        guard first <= last else { return [] }
        var result: [Point] = [], part = 0, isOpen = false
        for offset in 0...last.days(since: first) {
            let day = first.adding(offset), window = (0..<days).compactMap { values[day.adding(-$0)] }
            guard window.count >= fewest, let mean = Maths.mean(window) else { isOpen = false; continue }
            if !isOpen, !result.isEmpty { part += 1 }
            isOpen = true
            result.append(Point(day: day, value: mean, part: part))
        }
        return result
    }
}
