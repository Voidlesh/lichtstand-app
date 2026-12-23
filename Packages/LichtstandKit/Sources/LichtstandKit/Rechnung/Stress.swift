import Foundation

/// Stress im Wachzustand: wie weit Puls und HRV vom persönlichen Ruhewert abweichen.
struct StressModel {
    private var quietHeartRate = Baseline(), quietSpread = Baseline()
    /// Alle einzelnen ruhigen HRV-Messungen als ln(ms) und die Tage, an denen es welche gab.
    private var singleHRV = Baseline(), hrvDays = Baseline()
    private var nights = Baseline()
    static let medium = StressReport.mediumStart, high = StressReport.highStart

    /// Ruhige Messungen eines Tages, vorbereitet für Basis und Auswertung.
    struct Quiet { var pulse: [(date: Date, value: Double, damping: Double)], hrv: [Sample] }

    static func quiet(_ day: DayContext, previous: DayContext?, nextSleep: SleepSession?, resting: Double, maximum: Double) -> Quiet {
        let blocked = day.occupied(tail: 1800, previous: previous, nextSleep: nextSleep)
        func free(_ d: Date) -> Bool { !blocked.contains { $0.contains(d) } }
        var steps: [Int: Double]?
        if let samples = day.record.stepSamples {
            steps = [:]
            for s in samples { steps?[day.bin(s.date), default: 0] += s.value }
        }
        let reserve = HeartZones.reserve(resting: resting, maximum: maximum)
        var pulse: [(date: Date, value: Double, damping: Double)] = []
        for s in day.record.heartRate where free(s.date) {
            // Bewegung ist kein Stress: ab 600 Schritten je Viertelstunde oder 40 % der Pulsreserve fällt der Wert weg,
            // davor wird er schrittweise gedämpft.
            let fraction = (s.value - resting) / reserve
            guard fraction < 0.4 else { continue }
            var damping = Maths.curve(fraction, [(0.28, 1), (0.4, 0.7)])
            if let steps {
                let n = steps[day.bin(s.date)] ?? 0
                guard n < 600 else { continue }
                damping = min(damping, Maths.curve(n, [(150, 1), (600, 0.6)]))
            }
            pulse.append((s.date, s.value, damping))
        }
        return Quiet(pulse: pulse, hrv: day.record.hrv.filter { free($0.date) })
    }

    /// Volle Nacht: mindestens drei Stunden Schlaf mit Puls.
    mutating func add(night day: DayContext) {
        if let n = day.night, n.asleep >= 180, n.heartRate != nil { nights.add(day.number, n.asleep) }
    }

    mutating func add(_ day: DayContext, quiet: Quiet) {
        let values = quiet.pulse.map(\.value)
        if values.count >= 24 {
            quietHeartRate.add(day.number, Maths.mean(values))
            quietSpread.add(day.number, Maths.deviation(values))
        }
        for s in quiet.hrv { singleHRV.add(day.number, log(s.value)) }
        if !quiet.hrv.isEmpty { hrvDays.add(day.number, 1) }
    }

    /// Stresswert aus der Abweichung vom Ruhewert in Standardabweichungen. 0 ergibt 32, +1 ergibt 58, +2 ergibt 81.
    static func value(z: Double) -> Double { 100 / (1 + exp(-1.1 * (Maths.clamp(z, -6, 6) - 0.7))) }

    /// Kurve je Viertelstunde. `nil` ohne zwei volle Nächte und zwei Tage Vergleich.
    func bins(_ day: DayContext, quiet: Quiet) -> [Double?]? {
        guard nights.stats(before: day.number + 1, minimum: 2) != nil, let base = quietHeartRate.stats(before: day.number, minimum: 2),
              let spread = quietSpread.stats(before: day.number) else { return nil }
        let deviation = max(4, (spread.mean * Double(spread.count) + 7 * 3) / Double(spread.count + 3))
        // Einzelne Messungen schwanken viel stärker als Tagesmittel, deshalb zählt hier ihre eigene Streuung.
        let variability = hrvDays.stats(before: day.number, minimum: 2).flatMap { _ in singleHRV.stats(before: day.number) }
        var sums = [Double](repeating: 0, count: day.binCount), counts = sums
        for s in quiet.pulse {
            let b = day.bin(s.date)
            sums[b] += (s.value - base.mean) / deviation * (s.value > base.mean ? s.damping : 1); counts[b] += 1
        }
        return sums.indices.map { b in
            guard counts[b] > 0 else { return nil }
            var z = sums[b] / counts[b]
            if let variability {
                let middle = day.start.addingTimeInterval((Double(b) + 0.5) * DayContext.binSeconds)
                let near = quiet.hrv.min { abs($0.date.timeIntervalSince(middle)) < abs($1.date.timeIntervalSince(middle)) }
                if let near, abs(near.date.timeIntervalSince(middle)) <= 3600 {
                    z = 0.7 * z - 0.3 * Maths.clamp(variability.z(log(near.value), prior: 0.3), -3, 3)
                }
            }
            return Self.value(z: z)
        }
    }

    static func report(_ day: DayContext, now: Date, isToday: Bool) -> StressReport? {
        let points = day.stressBins.enumerated().compactMap { i, v in v.map { (i, $0) } }
        guard points.count >= 2, let average = Maths.mean(points.map(\.1)) else { return nil }
        let curve = points.map { Sample(day.start.addingTimeInterval(Double($0.0) * DayContext.binSeconds), $0.1) }
        let updated = curve.last.map { min(day.limit, $0.date.addingTimeInterval(DayContext.binSeconds)) }
        let isFresh = isToday && updated.map { now.timeIntervalSince($0) <= 5400 } == true
        func minutes(_ test: (Double) -> Bool) -> Double { Double(points.filter { test($0.1) }.count) * 15 }
        let highMinutes = minutes { $0 >= high }
        let headline = average >= 60 ? "Dein Körper stand unter Spannung" : average >= medium ? "Mittlere Anspannung" : highMinutes >= 60 ? "Meist ruhig, mit Spitzen" : "Überwiegend ruhig"
        return StressReport(current: isFresh ? curve.last?.value : nil, average: average, highest: points.map(\.1).max() ?? average, lowest: points.map(\.1).min() ?? average,
                            standing: average < medium ? .good : average < 60 ? .okay : .attention, headline: headline, updated: updated, curve: curve,
                            minutesLow: minutes { $0 < medium }, minutesMedium: minutes { $0 >= medium && $0 < high }, minutesHigh: highMinutes)
    }
}
