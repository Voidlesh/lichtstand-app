import Foundation

/// Persönliche Vergleichswerte der Nächte.
struct RecoveryModel {
    var hrv = Baseline()              // ln(ms)
    var sleepingHeartRate = Baseline(), restingHeartRate = Baseline()
    var respiration = Baseline(), temperature = Baseline()

    /// Typische Nacht-zu-Nacht-Streuung, stützt die Rechnung, solange wenige Nächte vorliegen (eigene Annahme).
    enum Prior { static let hrv = 0.18, heartRate = 3.0, respiration = 0.6, temperature = 0.25 }

    mutating func add(_ day: DayContext) {
        guard let night = day.night else { return }
        hrv.add(day.number, night.hrv.map { log($0) })
        sleepingHeartRate.add(day.number, night.heartRate)
        restingHeartRate.add(day.number, day.record.restingHeartRate)
        respiration.add(day.number, day.record.respiratoryRate)
        temperature.add(day.number, day.record.wristTemperature)
    }

    /// Punkte für einen Wert, bei dem „höher“ besser ist. Ein ganz normaler Tag liegt bei 58.
    static func points(z: Double) -> Double {
        Maths.curve(z, [(-2.5, 2), (-1.5, 17), (-0.75, 37), (0, 58), (0.75, 79), (1.5, 94), (2.25, 100)])
    }

    /// Einordnung gegenüber den eigenen Nächten. Weil ein normaler Tag bei 58 Punkten liegt, zählt erst eine deutliche Abweichung als auffällig.
    static func standing(_ points: Double, isUsual: Bool) -> Standing { points >= 80 ? .good : isUsual || points >= 45 ? .okay : .attention }

    func report(_ day: DayContext, sleepScore: Double) -> RecoveryReport? {
        guard let night = day.night else { return nil }
        var parts: [ScorePart] = [], basis = 0

        if let value = night.hrv, let s = hrv.stats(before: day.number, minimum: 2) {
            basis = max(basis, s.count)
            let usual = exp(s.mean), change = (value / usual - 1) * 100, points = Self.points(z: s.z(log(value), prior: Prior.hrv))
            parts.append(ScorePart("hrv", RecoveryReport.PartName.hrv.rawValue, points: points, weight: 0.40, value: "\(Text.number(value)) ms",
                                   comparison: Self.compare(change, usual: "\(Text.number(usual)) ms", unit: "%", threshold: 3), standing: Self.standing(points, isUsual: abs(change) < 3)))
        }
        // Der Schlafpuls steht am Morgen fest. Der Ruhepuls aus Health ändert sich tagsüber und dient nur als Ersatz.
        let pulse: (value: Double, stats: Stats, name: RecoveryReport.PartName)? = {
            if let v = night.heartRate, let s = sleepingHeartRate.stats(before: day.number, minimum: 2) { return (v, s, .sleepingHeartRate) }
            if let v = day.record.restingHeartRate, let s = restingHeartRate.stats(before: day.number, minimum: 2) { return (v, s, .restingHeartRate) }
            return nil
        }()
        if let pulse {
            basis = max(basis, pulse.stats.count)
            let change = pulse.value - pulse.stats.mean, points = Self.points(z: -pulse.stats.z(pulse.value, prior: Prior.heartRate))
            parts.append(ScorePart("heartRate", pulse.name.rawValue, points: points, weight: 0.20, value: "\(Text.number(pulse.value)) S/min",
                                   comparison: Self.compare(change, usual: "\(Text.number(pulse.stats.mean)) S/min", unit: "S/min", threshold: 1), standing: Self.standing(points, isUsual: abs(change) < 1)))
        }
        guard !parts.isEmpty else { return nil }

        parts.append(ScorePart("sleep", RecoveryReport.PartName.sleep.rawValue, points: sleepScore, weight: 0.25, value: "\(Text.number(sleepScore)) %", standing: SleepScore.standing(sleepScore)))
        if let value = day.record.respiratoryRate, let s = respiration.stats(before: day.number, minimum: 2) {
            let points = Maths.curve(s.z(value, prior: Prior.respiration), [(0, 95), (0.5, 90), (1, 75), (2, 40), (3, 10)])
            parts.append(ScorePart("respiration", RecoveryReport.PartName.respiration.rawValue, points: points, weight: 0.07, value: "\(Text.number(value, 1))/min",
                                   comparison: "üblich \(Text.number(s.mean, 1))/min"))
        }
        if let value = day.record.wristTemperature, let s = temperature.stats(before: day.number, minimum: 5) {
            let z = s.z(value, prior: Prior.temperature)
            // Wärmer als sonst zählt voll, kühler halb: Eine erhöhte Temperatur ist das deutlichere Zeichen.
            let points = Maths.curve(z >= 0 ? z : -z / 2, [(0, 95), (1, 80), (2, 45), (3, 10)])
            parts.append(ScorePart("temperature", RecoveryReport.PartName.temperature.rawValue, points: points, weight: 0.05, value: "\(Text.signed(value - s.mean, 1)) °C",
                                   comparison: "gegenüber deinem Mittel"))
        }
        if let value = day.record.oxygenSaturation {
            let points = Maths.curve(value, [(0.88, 5), (0.93, 45), (0.95, 80), (0.97, 100)])
            parts.append(ScorePart("oxygen", RecoveryReport.PartName.oxygen.rawValue, points: points, weight: 0.03, value: Text.percent(value), comparison: "üblich ab 95 %"))
        }
        parts = parts.balanced()
        let score = parts.score
        return RecoveryReport(score: score, standing: score >= 70 ? .good : score >= 45 ? .okay : .attention,
                              headline: score >= 85 ? "Bereit für einen starken Tag" : score >= 70 ? "Gut erholt" : score >= 45 ? "Teilweise erholt" : "Dein Körper braucht Ruhe",
                              parts: parts, baselineCoverage: min(1, Double(basis) / 30))
    }

    private static func compare(_ change: Double, usual: String, unit: String, threshold: Double) -> String {
        abs(change) < threshold ? "wie üblich (\(usual))" : "\(Text.signed(change)) \(unit) gegenüber üblich (\(usual))"
    }
}
