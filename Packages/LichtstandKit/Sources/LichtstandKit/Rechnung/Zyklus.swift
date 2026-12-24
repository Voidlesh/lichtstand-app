import Foundation

// Zyklus: Perioden aus den Einträgen, Spanne für die nächste und Vergleich beider Hälften. Formeln in docs/BERECHNUNG.md.
// Gerechnet wird nur mit Kalendertagen (`DayKey.number`), nie mit Sekunden.

public enum CyclePhase: String, Sendable { case period, first, middle, second }

public struct CycleEstimate: Sendable, Equatable {
    public var length: Int                                   // Mitte
    public var earliest: DayKey, likely: DayKey, latest: DayKey
}

public struct CycleReport: Sendable, Equatable {
    public enum State: Sendable, Equatable {
        case off, empty, paused, stale(day: Int), collecting(missing: Int)
        case irregular(shortest: Int, longest: Int), late(CycleEstimate), estimated(CycleEstimate)
    }
    public enum Use: Sendable { case counted, older, running, tooLong, gap, paused }
    public struct Cycle: Sendable, Equatable, Identifiable {
        public var start: DayKey, length: Int?, periodDays: Int, use: Use    // length nil = läuft
        public var id: DayKey { start }
    }
    public struct Comparison: Sendable, Equatable, Identifiable {
        public var kind: VitalReport.Kind, difference: Double, cycles: Int    // zweite minus erste Hälfte
        public var id: VitalReport.Kind { kind }
        public init(kind: VitalReport.Kind, difference: Double, cycles: Int) { self.kind = kind; self.difference = difference; self.cycles = cycles }
    }

    public var today: DayKey, state: State, marks: [DayKey: CycleMark], foreignOnly: Set<DayKey>
    public var cycles: [Cycle]                               // älteste zuerst
    public var comparison: [Comparison]
    var pauses: [CyclePause] = []

    /// Spanne und Mitte, solange es eine gibt.
    public var estimate: CycleEstimate? {
        switch state { case .estimated(let e), .late(let e): e; default: nil }
    }

    private func cycle(of day: DayKey) -> (index: Int, cycle: Cycle)? {
        guard let index = cycles.lastIndex(where: { $0.start <= day }) else { return nil }
        return (index, cycles[index])
    }

    private func isPaused(_ day: DayKey) -> Bool { pauses.contains { $0.contains(day) } }

    public func cycleDay(_ day: DayKey) -> Int? {
        guard day <= today, !isPaused(day), let found = cycle(of: day) else { return nil }
        let number = day.number - found.cycle.start.number + 1
        return number <= CycleModel.longest ? number : nil
    }

    public func phase(_ day: DayKey) -> CyclePhase? {
        guard let found = cycle(of: day) else { return nil }
        if day.number - found.cycle.start.number < found.cycle.periodDays { return .period }
        // An einem Tag mit eingetragener Blutung nennt keine Stelle eine Hälfte.
        if marks[day]?.isPeriod == true { return nil }
        guard state != .off, !isPaused(day), ![.tooLong, .gap, .paused].contains(found.cycle.use) else { return nil }
        let next: DayKey
        if found.index + 1 < cycles.count { next = cycles[found.index + 1].start }
        else if case .estimated(let estimate) = state { next = estimate.likely }
        else { return nil }
        let away = next.number - day.number
        if away <= 0 { return nil }
        if away >= CycleModel.firstHalf { return .first }
        return away <= CycleModel.secondHalf ? .second : .middle
    }
}

public struct CycleWrite: Sendable, Hashable {
    public var day: DayKey, mark: CycleMark?, startsPeriod: Bool
    public init(day: DayKey, mark: CycleMark?, startsPeriod: Bool) { self.day = day; self.mark = mark; self.startsPeriod = startsPeriod }
}

public enum CycleModel {
    // Eigene Festlegungen, die Herleitung steht in docs/BERECHNUNG.md.
    static let bridged = 2, closest = 15, longest = 60, oldest = 365, fewest = 3, most = 6, spread = 9
    static let gapFactor = 1.7
    /// Ab so vielen Tagen vor der nächsten Periode gilt die erste Hälfte, bis zu so vielen die zweite.
    static let firstHalf = 18, secondHalf = 10

    public static func report(_ data: CycleData, records: [DayKey: DayRecord], today: DayKey, estimates: Bool) -> CycleReport {
        let marks = data.marks
        let periods = periods(marks, until: today)
        let cycles = cycles(periods, pauses: data.pauses, today: today)
        let state = state(cycles, pauses: data.pauses, today: today, estimates: estimates)
        let foreign = Set(data.other.keys.filter { data.own[$0] == nil })
        return CycleReport(today: today, state: state, marks: marks, foreignOnly: foreign, cycles: cycles,
                           comparison: state == .off ? [] : comparison(cycles, records: records), pauses: data.pauses)
    }

    static func periodStarts(_ marks: [DayKey: CycleMark]) -> [DayKey] {
        periods(marks, until: DayKey(year: 9999, month: 12, day: 31)).map(\.start)
    }

    /// Blutungstage mit höchstens zwei leeren Tagen dazwischen. Zu kurz nach dem letzten Beginn startet keine neue Periode.
    private static func periods(_ marks: [DayKey: CycleMark], until today: DayKey) -> [(start: DayKey, end: DayKey)] {
        let days = marks.filter { $0.value.isPeriod && $0.key <= today }.keys.sorted()
        var groups: [(start: DayKey, end: DayKey)] = []
        for day in days {
            if let last = groups.last, day.number - last.end.number <= bridged + 1 { groups[groups.count - 1].end = day }
            else { groups.append((day, day)) }
        }
        var periods: [(start: DayKey, end: DayKey)] = []
        for group in groups where periods.last.map({ group.start.number - $0.start.number >= closest }) ?? true { periods.append(group) }
        return periods
    }

    private static func cycles(_ periods: [(start: DayKey, end: DayKey)], pauses: [CyclePause], today: DayKey) -> [CycleReport.Cycle] {
        let ended = pauses.compactMap(\.end).max()
        var cycles = periods.indices.map { index -> CycleReport.Cycle in
            let period = periods[index], days = period.end.number - period.start.number + 1
            guard index + 1 < periods.count else { return .init(start: period.start, length: nil, periodDays: days, use: .running) }
            let length = periods[index + 1].start.number - period.start.number
            let last = DayKey(number: period.start.number + length - 1)
            let use: CycleReport.Use
            if length > longest { use = .tooLong }
            else if ended.map({ period.start <= $0 }) ?? false || pauses.contains(where: { $0.start <= last && $0.end.map { $0 >= period.start } ?? true }) { use = .paused }
            else if today.number - period.start.number > oldest { use = .older }
            else { use = .counted }
            return .init(start: period.start, length: length, periodDays: days, use: use)
        }
        var usable = cycles.indices.filter { cycles[$0].use == .counted }
        // Ein Zyklus weit über dem Mittel ist eher ein vergessener Eintrag.
        if usable.count > fewest {
            let limit = gapFactor * Double(median(usable.compactMap { cycles[$0].length }))
            let gaps = usable.filter { Double(cycles[$0].length ?? 0) >= limit }
            if usable.count - gaps.count >= fewest {
                for index in gaps { cycles[index].use = .gap }
                usable.removeAll { gaps.contains($0) }
            }
        }
        for index in usable.dropLast(most) { cycles[index].use = .older }
        return cycles
    }

    /// Bei gerader Anzahl die Mitte der beiden mittleren, ,5 aufgerundet.
    static func median(_ values: [Int]) -> Int {
        let sorted = values.sorted(), half = sorted.count / 2
        guard !sorted.isEmpty else { return 0 }
        return sorted.count % 2 == 1 ? sorted[half] : (sorted[half - 1] + sorted[half] + 1) / 2
    }

    private static func estimate(_ lengths: [Int], start: DayKey) -> CycleEstimate? {
        guard lengths.count >= fewest, let shortest = lengths.min(), let longest = lengths.max() else { return nil }
        let middle = median(lengths), width = lengths.count == 3 ? 4 : lengths.count < most ? 3 : 2
        return CycleEstimate(length: middle, earliest: DayKey(number: start.number + min(shortest, middle - width)),
                             likely: DayKey(number: start.number + middle), latest: DayKey(number: start.number + max(longest, middle + width)))
    }

    private static func state(_ cycles: [CycleReport.Cycle], pauses: [CyclePause], today: DayKey, estimates: Bool) -> CycleReport.State {
        guard estimates else { return .off }
        guard let start = cycles.last?.start else { return .empty }
        if pauses.contains(where: { $0.contains(today) }) { return .paused }
        if let ended = pauses.compactMap(\.end).max(), start <= ended { return .collecting(missing: fewest) }
        let lengths = cycles.filter { $0.use == .counted }.compactMap(\.length)
        let shortest = lengths.min() ?? 0, longestLength = lengths.max() ?? 0
        let found = longestLength - shortest > spread ? nil : estimate(lengths, start: start)
        let day = today.number - start.number + 1
        if day > max(longest, (found.map { $0.latest.number - start.number } ?? 0) + 14) { return .stale(day: day) }
        if lengths.count < fewest { return .collecting(missing: fewest - lengths.count) }
        guard let found else { return .irregular(shortest: shortest, longest: longestLength) }
        return today > found.latest ? .late(found) : .estimated(found)
    }

    /// Je abgeschlossenem gezählten Zyklus: Mittel der zweiten minus Mittel der ersten Hälfte, ab zwei Zyklen.
    private static func comparison(_ cycles: [CycleReport.Cycle], records: [DayKey: DayRecord]) -> [CycleReport.Comparison] {
        let sources: [(VitalReport.Kind, (DayRecord) -> Double?)] = [
            (.wristTemperature, { $0.wristTemperature }), (.restingHeartRate, { $0.restingHeartRate }), (.hrv, { $0.overnightHRV }),
        ]
        return sources.compactMap { kind, value in
            var differences: [Double] = []
            for cycle in cycles where cycle.use == .counted {
                guard let length = cycle.length else { continue }
                var early: [Double] = [], late: [Double] = []
                for offset in 0..<length {
                    guard let found = records[DayKey(number: cycle.start.number + offset)].flatMap(value) else { continue }
                    let away = length - offset
                    if away >= firstHalf { early.append(found) } else if away <= secondHalf { late.append(found) }
                }
                guard early.count >= 4, late.count >= 4, let low = Maths.mean(early), let high = Maths.mean(late) else { continue }
                differences.append(high - low)
            }
            guard differences.count >= 2, let mean = Maths.mean(differences) else { return nil }
            return .init(kind: kind, difference: mean, cycles: differences.count)
        }
    }

    /// Welche Tage in Apple Health neu zu schreiben sind: der Eintrag selbst und eigene Tage, deren „erster Tag“ sich ändert.
    public static func writes(_ entry: CycleEntry, in data: CycleData, today: DayKey = .today) -> [CycleWrite] {
        let changed = data.applying([entry])
        let before = Set(periodStarts(data.marks)), after = Set(periodStarts(changed.marks))
        // Am Rand des Ladefensters bleibt ein gespeichertes Merkmal, wie es ist.
        let own = isSettled(entry.day, today: today) ? after.contains(entry.day) : data.ownStarts[entry.day] ?? after.contains(entry.day)
        var writes = [CycleWrite(day: entry.day, mark: entry.mark, startsPeriod: own)]
        // Verglichen wird mit dem, was in Apple Health steht, sonst mit dem Stand vor diesem Eintrag.
        for (day, mark) in changed.own where day != entry.day && mark.isPeriod && isSettled(day, today: today) && (data.ownStarts[day] ?? before.contains(day)) != after.contains(day) {
            writes.append(CycleWrite(day: day, mark: mark, startsPeriod: after.contains(day)))
        }
        return writes.sorted { $0.day < $1.day }
    }

    /// Werte der zweiten Hälfte, die zum Zyklus passen können: Temperatur und Ruhepuls darüber, Variabilität darunter.
    public static func explained(_ vitals: [VitalReport], phase: CyclePhase?) -> [VitalReport.Kind] {
        guard phase == .second else { return [] }
        return [VitalReport.Kind.wristTemperature, .restingHeartRate, .hrv].filter { kind in
            guard let vital = vitals.first(where: { $0.kind == kind }), let value = vital.value else { return false }
            if kind == .hrv { return vital.low.map { value < $0 } ?? false }
            return vital.high.map { value > $0 } ?? false
        }
    }

    /// Kalendertage eines Eintrags aus Apple Health. Endet er genau um Mitternacht, zählt der Tag danach nicht.
    public static func days(from start: Date, to end: Date, timeZone: TimeZone?, calendar: Calendar = .current) -> [DayKey] {
        var local = calendar
        local.timeZone = timeZone ?? calendar.timeZone
        var last = max(start, end)
        if last > start, local.startOfDay(for: last) == last { last.addTimeInterval(-1) }
        let first = DayKey(start, calendar: local).number
        let count = min(max(DayKey(last, calendar: local).number - first + 1, 1), 30)
        return (0..<count).map { DayKey(number: first + $0) }
    }
}
