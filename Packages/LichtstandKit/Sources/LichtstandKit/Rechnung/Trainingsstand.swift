import Foundation

/// Fitness (42 Tage) gegen Ermüdung (7 Tage) aus den Trainingspunkten.
enum TrainingStatus {
    static let acute = 7.0, chronic = 42.0
    static let minimumDays = 14, minimumTrainings = 3, curveDays = 180

    /// Exponentiell gewichtete Mittel. Durch die Teilung durch die bisherige Gewichtssumme
    /// sind die ersten Wochen nicht künstlich niedrig.
    static func weighted(_ loads: [Double], days: Double) -> [Double] {
        let keep = exp(-1 / days)
        var sum = 0.0, weight = 0.0
        return loads.map { sum = sum * keep + $0; weight = weight * keep + 1; return sum / weight }
    }

    static func report(_ days: [DayContext], calendar: Calendar) -> TrainingStatusReport? {
        guard let first = days.first?.number, let last = days.last?.number, last - first + 1 >= minimumDays else { return nil }
        var loads = [Double](repeating: 0, count: last - first + 1)
        for d in days { loads[d.number - first] = d.load?.training ?? 0 }
        let trained = loads.indices.filter { loads[$0] > 0 }
        guard trained.count >= minimumTrainings, let latest = trained.last else { return nil }

        let short = weighted(loads, days: acute), long = weighted(loads, days: chronic)
        let fatigue = short[loads.count - 1], fitness = long[loads.count - 1]
        let ratio = fitness >= 3 ? fatigue / fitness : nil
        let peak = long.suffix(42).max() ?? fitness
        let phase = phase(ratio: ratio, fitness: fitness, peak: peak, daysSinceTraining: loads.count - 1 - latest)

        let from = max(0, loads.count - curveDays)
        var starts: [Date] = []
        for i in from..<loads.count { starts.append(DayKey(number: first + i).start(calendar)) }
        func samples(_ v: [Double]) -> [Sample] { zip(starts, v[from...]).map { Sample($0, $1) } }

        var focus = (0.0, 0.0, 0.0)
        for d in days where d.number > last - 28 { if let l = d.load { focus.0 += l.easy; focus.1 += l.hard; focus.2 += l.veryHard } }
        let total = focus.0 + focus.1 + focus.2
        let scale = total > 0 ? 1 / total : 0
        return TrainingStatusReport(fitness: fitness, fatigue: fatigue, form: fitness - fatigue, ratio: ratio, phase: phase, headline: headline(phase),
                                    fitnessCurve: samples(long), fatigueCurve: samples(short), dailyLoad: samples(loads),
                                    focusLow: focus.0 * scale, focusHigh: focus.1 * scale, focusAnaerobic: focus.2 * scale)
    }

    static func phase(ratio: Double?, fitness: Double, peak: Double, daysSinceTraining: Int) -> TrainingStatusReport.Phase {
        guard let ratio else { return .detraining }
        if ratio > 1.5 { return .overreaching }
        if ratio >= 1.1 { return .building }
        if ratio >= 0.8 { return .maintaining }
        if daysSinceTraining > 10 || ratio < 0.4 { return .detraining }
        // Weniger Last bei noch fast voller Fitness: frisch für einen Wettkampf.
        return ratio >= 0.5 && fitness >= 0.88 * peak ? .peaking : .recovering
    }

    static func headline(_ phase: TrainingStatusReport.Phase) -> String {
        switch phase {
        case .building: return "Du baust Fitness auf"
        case .maintaining: return "Du hältst dein Niveau"
        case .peaking: return "Frisch und in Form"
        case .recovering: return "Entlastung, dein Körper erholt sich"
        case .overreaching: return "Deutlich mehr als gewohnt"
        case .detraining: return "Die Trainingsreize fehlen"
        }
    }
}
