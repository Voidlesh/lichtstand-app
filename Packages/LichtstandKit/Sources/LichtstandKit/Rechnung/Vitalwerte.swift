import Foundation

/// Persönliche Bereiche aus den 60 Tagen davor.
struct VitalsModel {
    private var baselines: [VitalReport.Kind: Baseline] = [:]
    private var history: [VitalReport.Kind: [(day: Int, sample: Sample)]] = [:]
    static let minimumNights = 5
    /// Breite des Normalbereichs in Standardabweichungen (eigene Festlegung, deckt rund 87 % normaler Tage ab).
    static let width = 1.5

    static func describe(_ kind: VitalReport.Kind) -> (name: String, unit: String, prior: Double, digits: Int) {
        switch kind {
        case .restingHeartRate: return ("Ruhepuls", "S/min", 3, 0)
        case .hrv: return ("Herzfrequenzvariabilität", "ms", 0.18, 0)      // Streuung auf ln-Skala
        case .respiratoryRate: return ("Atemfrequenz", "/min", 0.6, 1)
        case .oxygenSaturation: return ("Sauerstoffsättigung", "%", 0.8, 0)
        case .wristTemperature: return ("Handgelenktemperatur", "°C", 0.25, 1)
        case .sleepDuration: return ("Schlafdauer", "Min.", 45, 0)
        }
    }

    static func value(_ kind: VitalReport.Kind, _ day: DayContext) -> Double? {
        switch kind {
        case .restingHeartRate: return day.record.restingHeartRate
        case .hrv: return day.night?.hrv ?? day.record.overnightHRV
        case .respiratoryRate: return day.record.respiratoryRate
        case .oxygenSaturation: return day.record.oxygenSaturation.map { $0 * 100 }
        case .wristTemperature: return day.record.wristTemperature
        case .sleepDuration: return day.night?.asleep
        }
    }

    /// Trägt den Tag ein und liefert seine Berichte. Leer, wenn es in 60 Tagen gar keinen Vitalwert gab.
    mutating func report(_ day: DayContext) -> [VitalReport] {
        var any = false
        let reports = VitalReport.Kind.allCases.map { kind -> VitalReport in
            let info = Self.describe(kind), value = Self.value(kind, day), log = kind == .hrv
            let stats = baselines[kind, default: Baseline()].stats(before: day.number)
            var low: Double?, high: Double?
            if let stats, stats.count >= Self.minimumNights {
                let spread = Self.width * stats.shrunkDeviation(prior: info.prior)
                low = stats.mean - spread; high = stats.mean + spread
                if log { low = low.map { Foundation.exp($0) }; high = high.map { Foundation.exp($0) } }
                if kind == .oxygenSaturation { high = high.map { min($0, 100) } }
            }
            if let value {
                baselines[kind, default: Baseline()].add(day.number, log ? Foundation.log(value) : value)
                history[kind, default: []].append((day.number, Sample(day.start, value)))
            }
            any = any || value != nil || stats != nil
            let recent = (history[kind] ?? []).suffix(30).filter { $0.day > day.number - 30 }.map(\.sample)
            return VitalReport(kind: kind, name: info.name, unit: info.unit, value: value, low: low, high: high,
                               standing: Self.standing(kind, value: value, low: low, high: high), history: recent)
        }
        return any ? reports : []
    }

    static func standing(_ kind: VitalReport.Kind, value: Double?, low: Double?, high: Double?) -> Standing {
        guard let value else { return .unknown }
        // Sehr niedrige Sättigung ist unabhängig vom eigenen Bereich auffällig.
        if kind == .oxygenSaturation, value < 92 { return .attention }
        guard let low, let high else { return .unknown }
        if value >= low && value <= high { return .good }
        switch kind {
        case .restingHeartRate, .respiratoryRate: return value > high ? .attention : .okay
        case .hrv, .sleepDuration: return value < low ? .attention : .okay
        case .oxygenSaturation: return value < low && value < 95 ? .attention : .okay
        case .wristTemperature: return value > high ? .attention : .okay
        }
    }
}

public extension VitalReport.Kind {
    /// Einstufung eines Werts gegen einen Bereich, dieselbe wie im Tagesbericht. Einheiten wie in `VitalReport`.
    func standing(_ value: Double, in range: ClosedRange<Double>) -> Standing {
        VitalsModel.standing(self, value: value, low: range.lowerBound, high: range.upperBound)
    }
}
