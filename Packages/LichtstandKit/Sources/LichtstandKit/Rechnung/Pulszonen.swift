import Foundation

/// Einzige Regel für Maximalpuls und Pulszonen. Rechenkern, iPhone und Uhr benutzen dieselbe.
/// Zonen 1 bis 5 beginnen bei 50, 60, 70, 80 und 90 % des Maximalpulses.
public enum HeartZones {
    /// Tanaka: 208 − 0,7 × Alter. Ohne Alter wird 30 angenommen.
    public static func estimatedMaximum(age: Double?) -> Double { 208 - 0.7 * Maths.clamp(age ?? 30, 10, 100) }

    /// Maximalpuls am Tag von `date`: eigener Wert, sonst Schätzung nach Alter oder der höhere sicher gemessene Wert
    /// aus Trainings bis zu diesem Tag.
    public static func maxHeartRate(profile: UserProfile, workouts: [Workout], on date: Date, calendar: Calendar = .current) -> Double {
        let day = DayKey(date, calendar: calendar), end = day.adding(1, calendar: calendar).start(calendar)
        let observed = workouts.filter { $0.start < end }.compactMap(observedPeak).max()
        return maximum(profile: profile, age: plausibleAge(profile, on: day.start(calendar), calendar: calendar), observed: observed)
    }

    /// 0 = unter Zone 1, sonst 1…5.
    public static func zone(_ bpm: Double, maximum: Double) -> Int {
        guard maximum > 0, bpm.isFinite else { return 0 }
        return Int(Maths.clamp((bpm / maximum * 10 + 1e-9).rounded(.down) - 4, 0, 5))
    }

    /// Untergrenze einer Zone (1…5) in Schlägen pro Minute.
    public static func lowerBound(zone: Int, maximum: Double) -> Double { maximum * (0.4 + 0.1 * Double(min(max(zone, 1), 5))) }

    /// Minuten je Zone eines Trainings, Index 0 = Zone 1 … 4 = Zone 5, so wie sie in die Belastung eingehen.
    /// Eine Messung gilt bis zur nächsten, höchstens 5 Minuten. Ist mindestens die Hälfte gemessen, gelten Lücken als gleich intensiv.
    public static func minutes(in workout: Workout, maximum: Double) -> [Double] { Array(measure(workout, maximum: maximum).minutes[1...]) }

    // MARK: Für den Rechenkern

    /// Minuten für „unter Zone 1“ (Index 0) und die Zonen 1 bis 5, dazu der gemessene Anteil der Dauer.
    static func measure(_ w: Workout, maximum: Double) -> (minutes: [Double], coverage: Double) {
        var minutes = [Double](repeating: 0, count: 6), covered = 0.0
        for (i, s) in w.heartRate.enumerated() {
            let lead = i == 0 ? s.date.timeIntervalSince(w.start) : 0
            let next = i + 1 < w.heartRate.count ? w.heartRate[i + 1].date : w.end
            let seconds = Maths.clamp(next.timeIntervalSince(s.date), 0, 300) + (lead > 0 && lead <= 300 ? lead : 0)
            minutes[zone(s.value, maximum: maximum)] += seconds / 60; covered += seconds / 60
        }
        let coverage = w.minutes > 0 ? min(1, covered / w.minutes) : 0
        if coverage >= 0.5 { for k in minutes.indices { minutes[k] /= coverage } }
        return (minutes, coverage)
    }

    /// Dritthöchster Wert eines Trainings, damit ein einzelner Ausreißer nicht zählt.
    static func observedPeak(_ w: Workout) -> Double? {
        let plausible: ClosedRange<Double> = 25...240
        let values: [Double] = w.heartRate.map(\.value).filter(plausible.contains).sorted(by: >)
        return values.count >= 3 && values[2] <= 225 ? values[2] : nil
    }

    static func maximum(profile: UserProfile, age: Double?, observed: Double?) -> Double {
        if let own = profile.maxHeartRateOverride, (100...230).contains(own) { return own }
        return max(estimatedMaximum(age: age), observed ?? 0)
    }

    static func plausibleAge(_ profile: UserProfile, on date: Date, calendar: Calendar) -> Double? {
        profile.age(on: date, calendar: calendar).flatMap { $0 >= 0 && $0 < 130 ? $0 : nil }
    }
}
