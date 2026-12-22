import LichtstandKit
import LichtstandUI
import SwiftUI

/// Alle Werte, die es als Verlauf gibt. Liest nur aus Berichten und Tagesdaten.
enum TrendMetric: String, CaseIterable, Identifiable, Hashable {
    case sleepScore, recovery, load, energy, stress, hrv, restingHeartRate, sleepDuration, steps, vo2Max, weight, bodyFat, respiratoryRate, oxygenSaturation, wristTemperature

    /// Welche Richtung günstig ist. `none`: Die Zahl allein ist weder gut noch schlecht.
    enum Direction { case higher, lower, none }

    var id: String { rawValue }

    var name: String {
        switch self {
        case .sleepScore: "Schlaf"
        case .recovery: "Erholung"
        case .load: "Belastung"
        case .energy: "Energie beim Aufwachen"
        case .stress: "Stress"
        case .hrv: "Herzfrequenzvariabilität"
        case .restingHeartRate: "Ruhepuls"
        case .sleepDuration: "Schlafdauer"
        case .steps: "Schritte"
        case .vo2Max: "VO₂max"
        case .weight: "Gewicht"
        case .bodyFat: "Körperfett"
        case .respiratoryRate: "Atemfrequenz"
        case .oxygenSaturation: "Sauerstoffsättigung"
        case .wristTemperature: "Handgelenktemperatur"
        }
    }

    /// Kurzform für Listen und Seitentitel, wo der volle Name abgeschnitten würde.
    var shortName: String {
        switch self {
        case .hrv: "Variabilität (HRV)"
        case .oxygenSaturation: "Sauerstoff"
        case .wristTemperature: "Temperatur"
        default: name
        }
    }

    var symbol: String {
        switch self {
        case .sleepScore: "moon.stars.fill"
        case .recovery: "sun.max.fill"
        case .load: "flame.fill"
        case .energy: "bolt.fill"
        case .stress: "waveform.path"
        case .hrv: "waveform.path.ecg"
        case .restingHeartRate: "heart.fill"
        case .sleepDuration: "bed.double.fill"
        case .steps: "figure.walk"
        case .vo2Max: "lungs.fill"
        case .weight: "scalemass.fill"
        case .bodyFat: "percent"
        case .respiratoryRate: "wind"
        case .oxygenSaturation: "drop.fill"
        case .wristTemperature: "thermometer.medium"
        }
    }

    var color: Color {
        switch self {
        case .sleepScore, .sleepDuration, .respiratoryRate, .oxygenSaturation, .wristTemperature: Theme.sleep
        case .recovery, .energy, .hrv, .restingHeartRate: Theme.recovery
        case .load, .stress, .steps, .vo2Max, .weight, .bodyFat: Theme.load
        }
    }

    var direction: Direction {
        switch self {
        case .sleepScore, .recovery, .energy, .hrv, .steps, .vo2Max, .oxygenSaturation: .higher
        case .stress, .restingHeartRate: .lower
        case .load, .sleepDuration, .weight, .bodyFat, .respiratoryRate, .wristTemperature: .none
        }
    }

    /// Diese Werte wachsen oder schwanken im Tagesverlauf. Der laufende Tag würde Mittelwerte verfälschen.
    var needsFullDay: Bool { self == .load || self == .steps || self == .stress }

    var explanation: String {
        switch self {
        case .sleepScore: "Dein Schlafwert von 0 bis 100 für die Nacht, die an diesem Tag endete."
        case .recovery: "Wie gut dein Körper am Morgen erholt war, von 0 bis 100, gemessen an deinen eigenen üblichen Werten."
        case .load: "Wie stark ein ganzer Tag deinen Körper gefordert hat, von 0 bis 100. Mehr ist nicht automatisch besser."
        case .energy: "Wie voll dein Energievorrat am Morgen war, von 0 bis 100. Schlaf füllt ihn, Belastung und Stress des Vortags leeren ihn."
        case .stress: "Der Tagesdurchschnitt deiner körperlichen Anspannung aus Puls und Herzfrequenzvariabilität. Trainings zählen nicht mit."
        case .hrv: "Wie unterschiedlich lang die Abstände zwischen deinen Herzschlägen sind (SDNN). Vergleiche den Wert nur mit dir selbst."
        case .restingHeartRate: "Dein Puls in Ruhe, in Schlägen pro Minute (S/min). Sinkt er über Wochen, ist das oft ein Zeichen besserer Ausdauer."
        case .sleepDuration: "Die Zeit, die du im Hauptschlaf wirklich geschlafen hast, ohne Wachphasen."
        case .steps: "Schritte pro Tag von iPhone und Apple Watch."
        case .vo2Max: "Schätzung deiner Ausdauer durch die Apple Watch. Sie entsteht bei Läufen, Wanderungen und zügigem Gehen im Freien."
        case .weight: "Dein Gewicht aus Apple Health. Einzelne Tage schwanken durch Wasser und Essen, achte auf die Linie."
        case .bodyFat: "Körperfettanteil aus Apple Health, meist von einer Waage gemessen."
        case .respiratoryRate: "Atemzüge pro Minute im Schlaf. Der Wert ist normalerweise sehr stabil."
        case .oxygenSaturation: "Wie viel Prozent deines roten Blutfarbstoffs im Schlaf Sauerstoff tragen."
        case .wristTemperature: "Temperatur am Handgelenk im Schlaf. Aussagekräftig ist die Abweichung von deinen üblichen Nächten."
        }
    }

    /// Was nötig ist, damit Werte entstehen.
    var missingHint: String {
        switch self {
        case .weight, .bodyFat: "Trage den Wert in Apple Health ein oder verbinde eine Waage, dann erscheint er hier."
        case .vo2Max: "Die Apple Watch schätzt den Wert bei Läufen, Wanderungen und zügigem Gehen im Freien."
        case .steps: "Schritte kommen vom iPhone oder der Apple Watch. Prüfe, ob Lichtstand sie in Apple Health lesen darf."
        case .load, .stress: "Dafür braucht Lichtstand Pulswerte. Trage die Apple Watch tagsüber und beim Training."
        case .sleepScore, .recovery, .energy, .hrv, .restingHeartRate, .sleepDuration, .respiratoryRate, .oxygenSaturation, .wristTemperature:
            "Trage die Apple Watch nachts mit eingeschaltetem Schlaftracking, dann erscheint der Wert hier."
        }
    }

    // MARK: Wert je Tag

    func value(report: DayReport?, record: DayRecord?) -> Double? {
        func vital(_ kind: VitalReport.Kind) -> Double? { report?.vitals.first { $0.kind == kind }?.value }
        switch self {
        case .sleepScore: return report?.sleep?.score
        case .recovery: return report?.recovery?.score
        case .load: return report?.load?.score
        case .energy: return report?.energy?.atWake
        case .stress: return report?.stress?.average
        case .hrv: return vital(.hrv) ?? record?.overnightHRV
        case .restingHeartRate: return vital(.restingHeartRate) ?? record?.restingHeartRate
        case .sleepDuration: return report?.sleep.map { $0.asleepMinutes / 60 }
        case .steps: return record?.steps
        case .vo2Max: return record?.vo2Max
        case .weight: return record?.weightKg
        case .bodyFat: return record?.bodyFat.map { $0 * 100 }
        case .respiratoryRate: return record?.respiratoryRate
        case .oxygenSaturation: return record?.oxygenSaturation.map { $0 * 100 }
        case .wristTemperature: return record?.wristTemperature
        }
    }

    // MARK: Text

    private var digits: Int {
        switch self {
        case .weight, .bodyFat, .respiratoryRate, .vo2Max, .oxygenSaturation: 1
        case .wristTemperature: 2
        default: 0
        }
    }

    private var unit: String {
        switch self {
        case .sleepScore, .recovery, .load, .energy, .stress, .sleepDuration, .steps: ""
        case .hrv: " ms"
        case .restingHeartRate: " S/min"
        case .vo2Max: " ml/kg/min"
        case .weight: " kg"
        case .bodyFat, .oxygenSaturation: " %"
        case .respiratoryRate: " /min"
        case .wristTemperature: " °C"
        }
    }

    func text(_ value: Double) -> String {
        if self == .sleepDuration { return Format.duration(value * 60) }
        return Format.number(value, digits: digits) + unit
    }

    func axisText(_ value: Double) -> String {
        if self == .sleepDuration { return Format.number(value, digits: 1) + " Std." }
        return Format.number(value, digits: self == .wristTemperature ? 1 : 0)
    }

    func differenceText(_ value: Double) -> String {
        if self == .sleepDuration { return (value > 0 ? "+" : "−") + Format.duration(abs(value) * 60) }
        let shownDigits = max(digits, self == .steps ? 0 : 1)
        let suffix: String = (self == .bodyFat || self == .oxygenSaturation) ? " Prozentpunkte" : unit
        return Format.signed(value, digits: shownDigits) + suffix
    }

    /// Kleinster Unterschied, der als Veränderung gilt.
    var noticeableDifference: Double {
        switch self {
        case .sleepScore, .recovery, .load, .energy, .stress: 1
        case .hrv: 1
        case .restingHeartRate: 0.5
        case .sleepDuration: 5.0 / 60
        case .steps: 200
        case .vo2Max, .weight, .bodyFat, .respiratoryRate, .oxygenSaturation: 0.2
        case .wristTemperature: 0.05
        }
    }
}

struct TrendPoint: Identifiable, Hashable {
    let day: DayKey, value: Double
    /// Mittel der letzten sieben Kalendertage bis zu diesem Tag.
    var average: Double
    var id: DayKey { day }
    /// Mittag, damit Punkte mittig über ihrem Tag stehen.
    var date: Date { day.start().addingTimeInterval(43_200) }
}

/// Aufbereiteter Zeitraum eines Werts samt Vergleich mit dem Zeitraum davor.
struct TrendSeries {
    let points: [TrendPoint]
    let mean: Double?, previousMean: Double?
    let highest: TrendPoint?, lowest: TrendPoint?

    /// Mindestzahl an Werten, damit ein Vergleich etwas aussagt.
    static let minimumForComparison = 3

    @MainActor init(_ metric: TrendMetric, days: Int, model: AppModel) {
        let last = metric.needsFullDay ? DayKey.today.adding(-1) : DayKey.today
        var raw: [(day: DayKey, value: Double)] = []
        for offset in (0..<(days + 6)).reversed() {
            let day = last.adding(-offset)
            if let value = metric.value(report: model.report(day), record: model.record(day)) { raw.append((day, value)) }
        }
        let first = last.adding(-(days - 1))
        var result: [TrendPoint] = []
        for item in raw where item.day >= first {
            let from = item.day.adding(-6)
            let window: [Double] = raw.filter { $0.day >= from && $0.day <= item.day }.map { $0.value }
            result.append(TrendPoint(day: item.day, value: item.value, average: window.reduce(0, +) / Double(window.count)))
        }
        points = result
        mean = result.isEmpty ? nil : result.map(\.value).reduce(0, +) / Double(result.count)
        highest = result.max { $0.value < $1.value }
        lowest = result.min { $0.value < $1.value }

        var before: [Double] = []
        for offset in days..<(days * 2) {
            let day = last.adding(-offset)
            if let value = metric.value(report: model.report(day), record: model.record(day)) { before.append(value) }
        }
        previousMean = before.count >= Self.minimumForComparison ? before.reduce(0, +) / Double(before.count) : nil
    }

    var change: Double? {
        guard points.count >= Self.minimumForComparison, let mean, let previousMean else { return nil }
        return mean - previousMean
    }
}

enum KoerperText {
    static let german = Locale(identifier: "de_DE")
    static func date(_ day: DayKey) -> String { day.start().formatted(Date.FormatStyle(locale: german).day().month(.wide)) }
    static func shortDate(_ day: DayKey) -> String { day.start().formatted(Date.FormatStyle(locale: german).day().month(.abbreviated)) }
    static func weekdayDate(_ day: DayKey) -> String { day.start().formatted(Date.FormatStyle(locale: german).weekday(.wide).day().month(.wide)) }
    /// Überschriften der Berichte haben keinen Schlusspunkt, im Fließtext brauchen sie einen.
    static func sentence(_ text: String) -> String { text.isEmpty || ".!?".contains(text.suffix(1)) ? text : text + "." }
    /// „1 Jahr“, „2,3 Jahre“
    static func years(_ value: Double) -> String {
        let text = Format.number(abs(value), digits: 1)
        return text == "1,0" ? "1 Jahr" : "\(text) Jahre"
    }
}
