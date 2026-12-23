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

    /// Gemessene Minuten je Zone eines Trainings, Index 0 = Zone 1 … 4 = Zone 5.
    /// Eine Messung gilt bis zur nächsten, höchstens 5 Minuten. Ist mindestens die Hälfte gemessen, gelten Lücken als gleich intensiv.
    public static func minutes(in workout: Workout, maximum: Double) -> [Double] { Array(measure(workout, maximum: maximum).minutes[1...]) }

    // MARK: Für den Rechenkern

    /// Ab diesem Anteil der Pulsreserve (Abstand von Ruhe- zu Maximalpuls) gilt der Puls als Belastung.
    /// Der Anteil am Maximalpuls allein reicht nicht: Bei niedrigem Maximalpuls liegt schon ruhiges Sitzen über 50 %.
    static let effortReserve = 0.3
    /// Angenommene Streuung des Pulses in einem Training, wenn nur der Durchschnitt bekannt ist.
    static let assumedSpread = 10.0

    static func reserve(resting: Double, maximum: Double) -> Double { max(40, maximum - resting) }

    /// Stufe im Alltag nach Pulsreserve: 0 = ruhig, sonst 1…5 ab 30, 40, 55, 70 und 85 %.
    static func everydayZone(_ bpm: Double, resting: Double, maximum: Double) -> Int {
        let share = (bpm - resting) / reserve(resting: resting, maximum: maximum)
        return [effortReserve, 0.4, 0.55, 0.7, 0.85].filter { share >= $0 }.count
    }

    /// `minutes` sind die gemessenen Minuten für „unter Zone 1“ (Index 0) und die Zonen 1 bis 5, `counted` die für die Belastung:
    /// Dort zählt Puls unter 30 % der Pulsreserve als Ruhe. Ist nur der Durchschnittspuls bekannt, ist `counted` geschätzt und `minutes` leer.
    struct Measurement { var minutes = [Double](repeating: 0, count: 6), counted = [Double](repeating: 0, count: 6), coverage = 0.0 }

    static func measure(_ w: Workout, maximum: Double, resting: Double? = nil) -> Measurement {
        let floor = resting.map { $0 + effortReserve * reserve(resting: $0, maximum: maximum) } ?? 0
        if w.heartRate.isEmpty, let average = w.recordedAverageHeartRate {
            return Measurement(counted: estimate(average: average, minutes: w.minutes, maximum: maximum, floor: floor), coverage: 1)
        }
        var minutes = [Double](repeating: 0, count: 6), counted = minutes, covered = 0.0
        for (i, s) in w.heartRate.enumerated() {
            let lead = i == 0 ? s.date.timeIntervalSince(w.start) : 0
            let next = i + 1 < w.heartRate.count ? w.heartRate[i + 1].date : w.end
            let seconds = Maths.clamp(next.timeIntervalSince(s.date), 0, 300) + (lead > 0 && lead <= 300 ? lead : 0)
            let zone = zone(s.value, maximum: maximum)
            minutes[zone] += seconds / 60; counted[s.value >= floor ? zone : 0] += seconds / 60; covered += seconds / 60
        }
        let coverage = w.minutes > 0 ? min(1, covered / w.minutes) : 0
        if coverage >= 0.5 { for k in minutes.indices { minutes[k] /= coverage; counted[k] /= coverage } }
        return Measurement(minutes: minutes, counted: counted, coverage: coverage)
    }

    /// Verteilt die Dauer auf die Zonen, als wäre der Puls um den Durchschnitt normalverteilt.
    private static func estimate(average: Double, minutes: Double, maximum: Double, floor: Double) -> [Double] {
        var result: [Double] = [], above = 1.0
        for zone in 1...5 {
            let limit = max(floor, lowerBound(zone: zone, maximum: maximum))
            let share: Double = 0.5 * erfc((limit - average) / (assumedSpread * 2.0.squareRoot()))
            result.append(minutes * (above - share)); above = share
        }
        return result + [minutes * above]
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
