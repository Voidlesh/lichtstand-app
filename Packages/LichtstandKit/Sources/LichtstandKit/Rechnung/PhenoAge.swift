import Foundation

/// „Alter aus Blutwerten“ nach PhenoAge (Studie von 2018). Formel, Druckfehler und übliche Spanne: docs/BERECHNUNG.md.
/// Ein eigener Wert neben dem biologischen Alter, die beiden werden nie verrechnet.
public struct PhenoAgeReport: Sendable, Equatable {
    public var day: DayKey, value: Double, age: Double
    public var delta: Double { value - age }
    public var ageGroup: String
    /// 10. und 90. Perzentil von Wert minus Alter in dieser Altersgruppe.
    public var usualLow: Double, usualHigh: Double
    /// Jüngere Abnahme mit einem Teil der neun Werte, für die es kein Ergebnis gibt.
    public var newerDraw: DayKey?
}

public enum PhenoAgeState: Sendable, Equatable {
    /// Neueste zuerst, nie leer.
    case ready([PhenoAgeReport])
    /// Tag mit den meisten der neun Werte, bei Gleichstand der neueste.
    case missing(day: DayKey, names: [String], inexact: [String])
    /// Alle neun da, aber etwas liegt weit außerhalb dessen, wofür die Formel gedacht ist. Ohne `names`: erst das Ergebnis.
    case check(day: DayKey, names: [String])
    /// Nur, wenn sonst alle neun da sind.
    case noBirthDate, outOfAge
    /// Keiner der neun Werte vorhanden.
    case none
}

public enum PhenoAge {
    public static let markerIDs = ["albumin", "creatinine", "glucose", "crp", "lymphocytes", "mcv", "rdw", "alp", "leukocytes"]
    private static let units = ["albumin": "g/l", "creatinine": "µmol/l", "glucose": "mmol/l", "crp": "mg/dl", "lymphocytes": "%",
                                "mcv": "fl", "rdw": "%", "alp": "U/l", "leukocytes": "Tsd./µl"]

    /// Grenzen je Größe in der Einheit der Formel. Weiter außen liegt fast immer eine verwechselte Einheit oder Größe,
    /// und dort rechnet die Formel weit außerhalb ihrer Daten. Begründung: docs/BERECHNUNG.md.
    static let plausible: [String: ClosedRange<Double>] = [
        "albumin": 20...60, "creatinine": 20...900, "glucose": 2.5...30, "crp": 0.01...30, "lymphocytes": 3...80,
        "mcv": 60...130, "rdw": 10...25, "alp": 10...500, "leukocytes": 1...30,
    ]
    static let plausibleResult = 0.0...120.0

    static func value(albumin: Double, creatinine: Double, glucose: Double, crpMgPerDl: Double, lymphocytes: Double,
                      mcv: Double, rdw: Double, alp: Double, leukocytes: Double, age: Double) -> Double? {
        guard crpMgPerDl > 0 else { return nil }
        var xb: Double = -19.90667 - 0.03359355 * albumin + 0.009506491 * creatinine
        xb += 0.1953192 * glucose + 0.09536762 * log(crpMgPerDl)
        xb += -0.01199984 * lymphocytes + 0.02676401 * mcv + 0.3306156 * rdw
        xb += 0.001868778 * alp + 0.05542406 * leukocytes + 0.08035356 * age
        // Gleichwertig zur gedruckten Form über M, die bei Extremwerten auf 1 rundet.
        let scale: Double = log(0.0055305 * 1.51714 / 0.007692696)
        let result: Double = 141.50225 + (scale + xb) / 0.090165
        return result.isFinite ? result : nil
    }

    public static func state(_ results: [LabResult], birthDate: Date?, calendar: Calendar = .current) -> PhenoAgeState {
        let relevant = results.filter { markerIDs.contains($0.markerID) }
        if relevant.isEmpty { return .none }
        let days = Dictionary(grouping: relevant, by: \.day).sorted { $0.key > $1.key }
        var complete: [(day: DayKey, values: [Double])] = []
        var doubtful: (day: DayKey, names: [String])?
        var closest: (day: DayKey, count: Int, names: [String], inexact: [String])?
        for (day, list) in days {
            var values: [Double] = [], names: [String] = [], inexact: [String] = []
            for id in markerIDs {
                guard let marker = LabCatalog.find(id) else { continue }
                let result = list.first { $0.markerID == id }
                if let result, result.bound != .exact { inexact.append(marker.name) }
                else if let result, let value = marker.convert(result.value, from: result.unit, to: units[id] ?? ""), id != "crp" || value > 0 { values.append(value) }
                else { names.append(marker.name) }
            }
            if values.count == markerIDs.count {
                let off = zip(markerIDs, values).filter { id, value in !(plausible[id]?.contains(value) ?? true) }.compactMap { LabCatalog.find($0.0)?.name }
                if off.isEmpty { complete.append((day, values)) } else if doubtful == nil { doubtful = (day, off) }
            }
            if values.count > (closest?.count ?? -1) { closest = (day, values.count, names, inexact) }
        }
        // Ist der jüngste vollständige Befund fraglich, zeigt die App keine ältere Zahl an seiner Stelle.
        if let doubtful, complete.first.map({ doubtful.day > $0.day }) ?? true { return .check(day: doubtful.day, names: doubtful.names) }
        if complete.isEmpty {
            guard let closest else { return .none }
            return .missing(day: closest.day, names: closest.names, inexact: closest.inexact)
        }
        guard let birthDate else { return .noBirthDate }
        var reports = complete.compactMap { report($0.day, $0.values, birthDate: birthDate, calendar: calendar) }
        guard let first = reports.first else { return .outOfAge }
        if !plausibleResult.contains(first.value) { return .check(day: first.day, names: []) }
        reports.removeAll { !plausibleResult.contains($0.value) }
        reports[0].newerDraw = days.first.map(\.key).flatMap { $0 > first.day ? $0 : nil }
        return .ready(reports)
    }

    /// `v` in der Reihenfolge von `markerIDs`. Alter am Tag der Blutabnahme, 12 Uhr.
    private static func report(_ day: DayKey, _ v: [Double], birthDate: Date, calendar: Calendar) -> PhenoAgeReport? {
        var profile = UserProfile()
        profile.birthDate = birthDate
        let noon = day.start(calendar).addingTimeInterval(43_200)
        guard let age = profile.age(on: noon), age >= 20, age < 85,
              let result = value(albumin: v[0], creatinine: v[1], glucose: v[2], crpMgPerDl: v[3], lymphocytes: v[4],
                                 mcv: v[5], rdw: v[6], alp: v[7], leukocytes: v[8], age: age) else { return nil }
        let spread: (group: String, low: Double, high: Double) =
            age < 40 ? ("20 bis 39", -12.5, 1.6) : age < 65 ? ("40 bis 64", -12.3, 4.5) : ("65 bis 84", -11.5, 7.3)
        return PhenoAgeReport(day: day, value: result, age: age, ageGroup: spread.group, usualLow: spread.low, usualHigh: spread.high)
    }
}
