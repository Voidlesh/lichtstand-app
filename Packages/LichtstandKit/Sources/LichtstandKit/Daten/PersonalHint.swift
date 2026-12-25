import Foundation

/// Ob eine Frage für die Suche im Netz nach einer persönlichen Angabe klingt. Ein Hinweis und keine Sperre: Lieber einmal zu oft. Die
/// Werte bleiben auf dem iPhone, verglichen wird nur hier.
public enum PersonalHint {
    /// `values`: heutige Werte, Dauern in Minuten und in Stunden.
    public static func applies(to question: String, values: [Double]) -> Bool {
        PrivateWords.hide(memory: question) || numbers(in: question).contains { number in values.contains(where: number.fits) }
    }

    /// Alles, was die App für diesen Tag als Zahl zeigt.
    public static func values(_ record: DayRecord?, _ report: DayReport?) -> [Double] {
        var found: [Double?] = [report?.sleep?.score, report?.recovery?.score, report?.load?.score, report?.stress?.shown, report?.energy?.current]
        if let record {
            let minutes = [record.sleep?.asleepMinutes, record.sleep?.inBedMinutes, record.exerciseMinutes, record.daylightMinutes]
            found += minutes + minutes.map { $0.map { $0 / 60 } }
            found += [record.restingHeartRate, record.overnightHeartRate, record.overnightHRV, record.walkingHeartRate, record.respiratoryRate, record.oxygenSaturation.map { $0 * 100 }, record.wristTemperature,
                      record.steps, record.distanceMeters.map { $0 / 1000 }, record.activeKcal, record.basalKcal, record.vo2Max, record.walkingSpeed.map { $0 * 3.6 },
                      record.weightKg, record.bodyFat.map { $0 * 100 }, record.leanMassKg, record.systolic, record.diastolic, record.bloodGlucose, record.waterMl, record.waterMl.map { $0 / 1000 }, record.caffeineMg]
        }
        return found.compactMap { $0 }.filter { $0.isFinite && $0 > 0 }
    }

    /// Eine Zahl, wie sie dasteht, mit ihren Stellen hinter dem Komma.
    struct Number: Equatable {
        let value: Double, digits: Int
        func fits(_ real: Double) -> Bool {
            // „10 km“ und „3 Tage“ sagen nichts, „52“ oder „7,2“ schon.
            guard digits > 0 || value >= 20 else { return false }
            let step = pow(10, Double(digits))
            return (real * step).rounded() == (value * step).rounded() || (real * step).rounded(.down) == (value * step).rounded()
        }
    }

    static func numbers(in text: String) -> [Number] {
        var found: [Number] = []
        // „7 Std. 12 Min.“, „7h12“ und „7:12“ sind auch eine Dauer in Minuten.
        for match in text.lowercased().matches(of: #/(\d{1,2})\s*(?::|h|std\.?|stunden?)\s*(?:und\s*)?(\d{1,2})(?!\d)/#) {
            if let hours = Double(match.1), let minutes = Double(match.2) { found.append(Number(value: hours * 60 + minutes, digits: 0)) }
        }
        for match in text.matches(of: #/\d+(?:[.,]\d+)*/#) {
            let raw = String(match.0)
            if raw.wholeMatch(of: #/\d{1,3}(?:[.]\d{3})+/#) != nil, let value = Double(raw.filter(\.isNumber)) { found.append(Number(value: value, digits: 0)); continue }
            let parts = raw.replacingOccurrences(of: ",", with: ".").split(separator: ".")
            if parts.count <= 2, let value = Double(parts.joined(separator: ".")) { found.append(Number(value: value, digits: parts.count == 2 ? parts[1].count : 0)) } else { found += parts.compactMap { Double($0).map { Number(value: $0, digits: 0) } } }
        }
        return found
    }
}

public extension QuestionTopic {
    /// Ob über der Suche im Netz die Hilfe steht: klare Fälle und jedes eingenommene Mittel.
    static func needsHelpFirst(_ question: String) -> Bool { Intake.concern(question) != nil || priority(question, calendarOn: false)?.isEmergency == true }
}
