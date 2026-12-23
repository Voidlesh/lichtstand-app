import Foundation

/// Beispielzyklen. Ohne Zufall und ohne `DemoMaker`, sonst änderten sich alle anderen Beispielwerte.
public enum DemoCycle {
    static let lengths = [29, 27, 30, 28, 31, 28]
    static let flow: [CycleMark] = [.medium, .heavy, .medium, .light, .light]
    static let dayToday = 21

    public static func entries(today: DayKey) -> [CycleEntry] {
        var starts = [today.number - (dayToday - 1)]
        for length in lengths.reversed() { starts.insert(starts[0] - length, at: 0) }
        var entries: [CycleEntry] = []
        for start in starts {
            for (offset, mark) in flow.enumerated() { entries.append(CycleEntry(day: DayKey(number: start + offset), mark: mark)) }
        }
        entries.append(CycleEntry(day: DayKey(number: starts[2] + 13), mark: .spotting))
        return entries.filter { $0.day <= today }
    }
}
