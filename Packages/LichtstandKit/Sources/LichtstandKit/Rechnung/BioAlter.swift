import Foundation

/// Biologisches Alter: Gewohnheiten → veröffentlichte Hazard Ratios → Jahre über das Gompertz-Gesetz.
/// Schätzung aus Beobachtungsstudien, keine Diagnose. Quellen und Festlegungen: docs/BERECHNUNG.md.
enum BioAge {
    /// Sterberisiko verdoppelt sich etwa alle 8 Lebensjahre.
    static let gompertz = log(2.0) / 8
    static func years(hazardRatio: Double) -> Double { hazardRatio > 0 ? log(hazardRatio) / gompertz : 0 }

    typealias Marker = BioAgeReport.Marker

    /// Rohwert eines Markers in einem Vier-Wochen-Fenster.
    struct Reading { var id: String, group: Marker.Group, name: Marker.Name, value: String?, target: String, years: Double, cap: Double, coverage: Double, weight: Double }

    // MARK: Kurven (Hazard Ratio, geteilt durch den Wert am neutralen Punkt)

    static func relative(_ x: Double, _ points: [(x: Double, y: Double)], neutral: Double) -> Double {
        years(hazardRatio: Maths.curve(x, points) / Maths.curve(neutral, points))
    }
    static let sleepHours: [(x: Double, y: Double)] = [(4, 1.45), (5, 1.29), (6, 1.13), (7, 1), (7.5, 0.97), (8, 0.96), (8.5, 0.97), (9, 1), (9.5, 1.12), (10, 1.30)]
    static let regularity: [(x: Double, y: Double)] = [(41, 1.53), (60, 1), (75, 0.90)]
    static let steps: [(x: Double, y: Double)] = [(3553, 1), (5801, 0.60), (7842, 0.55), (10_901, 0.47)]
    static let moderate: [(x: Double, y: Double)] = [(0, 1), (75, 0.80), (225, 0.69), (375, 0.63), (600, 0.61)]
    static let vigorous: [(x: Double, y: Double)] = [(2.2, 1), (15, 0.82), (54, 0.64)]
    static let strength: [(x: Double, y: Double)] = [(0, 1), (30, 0.85), (60, 0.85), (140, 0.90)]
    static let smoking: [(x: Double, y: Double)] = [(0, 1), (0.5, 1.64), (5, 1.87), (20, 2.85)]
    /// Verlorene Lebensjahre je Gramm Alkohol pro Woche, direkt aus der Studie.
    static let alcohol: [(x: Double, y: Double)] = [(100, 0), (150, 0.5), (275, 1.5), (425, 4.5)]
    static let gramsPerDrink = 12.0

    /// Median der Ausdauerleistung (ml/kg/min) je Jahrzehnt, Stützpunkte in der Mitte des Jahrzehnts.
    static func medianVO2(age: Double, sex: Sex) -> Double {
        let ages = [25.0, 35, 45, 55, 65, 75]
        let men = Maths.curve(age, Array(zip(ages, [48.0, 42.4, 37.8, 32.6, 28.2, 24.4])).map { (x: $0.0, y: $0.1) })
        let women = Maths.curve(age, Array(zip(ages, [37.6, 30.2, 26.7, 23.4, 20.0, 18.3])).map { (x: $0.0, y: $0.1) })
        return sex == .male ? men : sex == .female ? women : (men + women) / 2
    }

    // MARK: Auswertung

    /// Schlafzustand je 5 Minuten für den Regelmäßigkeitsindex; `nil`, wenn eine der Nächte fehlt.
    private static func sleepMap(_ day: DayContext, next: DayContext?) -> [Bool]? {
        guard day.night != nil, let next, next.number == day.number + 1, next.night != nil else { return nil }
        var map = [Bool](repeating: false, count: 288)
        for s in ([day.record.sleep, next.record.sleep].compactMap { $0 } + day.record.naps).flatMap(\.segments) where s.stage.isAsleep {
            let from = Int((s.start.timeIntervalSince(day.start) / 300).rounded()), to = Int((s.end.timeIntervalSince(day.start) / 300).rounded())
            if max(0, from) < min(288, to) { for i in max(0, from)..<min(288, to) { map[i] = true } }
        }
        return map
    }

    static func report(_ days: [DayContext], input: EngineInput, today: DayKey, now: Date, calendar: Calendar) -> BioAgeReport? {
        guard let birth = input.profile.birthDate, let first = days.first?.number else { return nil }
        let maps = days.indices.map { sleepMap(days[$0], next: $0 + 1 < days.count ? days[$0 + 1] : nil) }
        var habits: [String: [(day: Int, value: Double)]] = [:]
        for e in input.journal where (e.tagID == "alcohol" || e.tagID == "smoking") && e.value.isFinite { habits[e.tagID, default: []].append((e.day.number, max(0, e.value))) }

        let lastMonday = today.monday.number
        var history: [(monday: Int, value: Double)] = []
        var latest: (age: Double, delta: Double, readings: [Reading])?
        var low = 0, high = 0
        // Erster Montag, vor dem 20 Messtage liegen können.
        var monday = DayKey(number: first + 26).monday.number
        monday = min(monday, lastMonday)
        while monday <= lastMonday {
            while low < days.count, days[low].number < monday - 28 { low += 1 }
            high = max(high, low)
            while high < days.count, days[high].number < monday { high += 1 }
            let age = DayKey(number: monday).start(calendar).timeIntervalSince(birth) / (365.2425 * 86_400)
            latest = nil
            if age >= 18, age < 120, let readings = readings(days, range: low..<high, maps: maps, habits: habits, monday: monday, age: age, profile: input.profile) {
                let damped = damp(readings, age: age)
                let delta = damped.reduce(0) { $0 + $1.years }
                history.append((monday, age + delta))
                latest = (age, delta, damped)
            }
            monday += 7
        }
        // Nur zeigen, wenn die aktuelle Woche genug Daten hat.
        guard let latest else { return nil }
        let confidence = latest.readings.reduce(0) { $0 + $1.weight * $1.coverage } / latest.readings.reduce(0) { $0 + $1.weight }
        let missing = latest.readings.filter { $0.value == nil }.map(\.name.rawValue)
        let change = history.count > 1 && history[history.count - 2].monday == lastMonday - 7 ? history[history.count - 1].value - history[history.count - 2].value : nil
        let level = confidence >= 0.8 ? "Gute Datenlage" : confidence >= 0.55 ? "Mittlere Datenlage" : "Dünne Datenlage"
        return BioAgeReport(
            chronological: latest.age, biological: latest.age + latest.delta, confidence: Maths.clamp(confidence, 0, 1),
            confidenceNote: missing.isEmpty ? "\(level), alle Werte sind vorhanden." : "\(level). Es fehlen: \(missing.joined(separator: ", ")).",
            markers: latest.readings.map { Marker(id: $0.id, group: $0.group, name: $0.name.rawValue, valueText: $0.value ?? "nicht gemessen", targetText: $0.target, years: $0.years, isMeasured: $0.value != nil) },
            weekChange: change, history: history.map { Sample(DayKey(number: $0.monday).start(calendar), $0.value) },
            asOf: DayKey(number: lastMonday), nextUpdate: DayKey(number: lastMonday + 7))
    }

    private static func readings(_ days: [DayContext], range: Range<Int>, maps: [[Bool]?], habits: [String: [(day: Int, value: Double)]], monday: Int, age: Double, profile: UserProfile) -> [Reading]? {
        let window = days[range]
        // Mindestens 20 Tage mit Schlaf, Schritten oder Puls.
        guard window.filter({ $0.night != nil || $0.record.steps != nil || !$0.record.heartRate.isEmpty }).count >= 20 else { return nil }
        func cover(_ n: Int) -> Double { min(1, Double(n) / 20) }
        var result: [Reading] = []
        func add(_ id: String, _ group: Marker.Group, _ name: Marker.Name, _ value: String?, target: String, years: Double, cap: Double, coverage: Double, weight: Double) {
            result.append(Reading(id: id, group: group, name: name, value: value, target: target, years: value == nil ? 0 : Maths.clamp(years, -cap, cap),
                                  cap: cap, coverage: value == nil ? 0 : coverage, weight: weight))
        }

        let nights = window.compactMap { d in d.night.map { $0.asleep + d.napMinutes } }
        let sleep = nights.count >= 7 ? Maths.mean(nights) : nil
        add("sleepDuration", .sleep, .sleepDuration, sleep.map(Text.duration), target: "7 bis 9 Std.",
            years: sleep.map { relative($0 / 60, sleepHours, neutral: 7) } ?? 0, cap: 2.5, coverage: cover(nights.count), weight: 0.15)

        var same = 0, pairs = 0
        for i in range where range.contains(i + 1) && days[i + 1].number == days[i].number + 1 {
            guard let a = maps[i], let b = maps[i + 1] else { continue }
            pairs += 1
            for k in 0..<288 where a[k] == b[k] { same += 1 }
        }
        let index = pairs >= 7 ? Maths.clamp(-100 + 200 * Double(same) / Double(pairs * 288), 0, 100) : nil
        add("sleepRegularity", .sleep, .sleepRegularity, index.map { "\(Text.number($0)) von 100" }, target: "über 60",
            years: index.map { relative($0, regularity, neutral: 60) } ?? 0, cap: 3, coverage: cover(pairs), weight: 0.12)

        let stepDays = window.compactMap(\.record.steps), stepMean = stepDays.count >= 7 ? Maths.mean(stepDays) : nil
        let stepTarget = age < 60 ? 8000.0 : 6000
        add("steps", .activity, .steps, stepMean.map { "\(Text.number($0)) am Tag" }, target: "ab \(Text.number(stepTarget)) am Tag",
            years: stepMean.map { relative($0, steps, neutral: stepTarget) } ?? 0, cap: 2.5, coverage: cover(stepDays.count), weight: 0.15)

        let active = window.filter { !$0.record.heartRate.isEmpty || $0.record.steps != nil || !$0.workouts.isEmpty }, weeks = Double(max(active.count, 1)) / 7
        let known = active.count >= 7 && active.contains { !$0.record.heartRate.isEmpty || !$0.workouts.isEmpty }
        let moderateMinutes = known ? active.reduce(0) { $0 + ($1.load?.moderate ?? 0) } / weeks : nil
        let vigorousMinutes = known ? active.reduce(0) { $0 + ($1.load?.vigorous ?? 0) } / weeks : nil
        add("moderateMinutes", .activity, .moderateMinutes, moderateMinutes.map { "\(Text.number($0)) Min. je Woche" }, target: "ab 150 Min. je Woche",
            years: moderateMinutes.map { relative($0, moderate, neutral: 150) } ?? 0, cap: 2, coverage: cover(active.count), weight: 0.10)
        add("vigorousMinutes", .activity, .vigorousMinutes, vigorousMinutes.map { "\(Text.number($0)) Min. je Woche" }, target: "ab 15 Min. je Woche",
            years: vigorousMinutes.map { relative($0, vigorous, neutral: 15) } ?? 0, cap: 2, coverage: cover(active.count), weight: 0.08)

        // Ganz ohne eingetragene Trainings ist unklar, ob Kraft nur nicht erfasst wird.
        let logs = window.contains { !$0.workouts.isEmpty || !$0.sessions.isEmpty }
        let strengthMinutes = logs ? window.reduce(0) { $0 + ($1.load?.strengthMinutes ?? 0) } / 4 : nil
        add("strengthTraining", .activity, .strengthTraining, strengthMinutes.map { "\(Text.number($0)) Min. je Woche" }, target: "30 bis 60 Min. je Woche",
            years: strengthMinutes.map { relative($0, strength, neutral: 10) } ?? 0, cap: 1.5, coverage: cover(window.count), weight: 0.06)

        func recent(_ value: (DayRecord) -> Double?) -> (value: Double, inWindow: Bool)? {
            let own = window.compactMap { value($0.record) }
            if let m = Maths.mean(own) { return (m, true) }
            // Seltene Messungen gelten bis zu 90 Tage weiter, aber mit halber Sicherheit.
            for i in stride(from: range.lowerBound - 1, through: 0, by: -1) {
                if days[i].number < monday - 90 { break }
                if let v = value(days[i].record) { return (v, false) }
            }
            return nil
        }
        let vo2 = recent(\.vo2Max), median = medianVO2(age: age, sex: profile.sex)
        add("vo2Max", .fitness, .vo2Max, vo2.map { "\(Text.number($0.value, 1)) ml/kg/min" }, target: "über \(Text.number(median)) ml/kg/min",
            years: vo2.map { years(hazardRatio: pow(0.87, ($0.value - median) / 3.5)) } ?? 0, cap: 4, coverage: vo2?.inWindow == true ? 1 : 0.5, weight: 0.14)
        let pulses = window.compactMap(\.record.restingHeartRate), pulse = pulses.count >= 7 ? Maths.mean(pulses) : nil
        add("restingHeartRate", .fitness, .restingHeartRate, pulse.map { "\(Text.number($0)) S/min" }, target: "unter 62 S/min",
            years: pulse.map { years(hazardRatio: pow(1.09, ($0 - 62) / 10)) } ?? 0, cap: 2.5, coverage: cover(pulses.count), weight: 0.10)

        addBody(recent: recent, profile: profile) { id, group, name, value, target, years, cap, coverage, weight in
            add(id, group, name, value, target: target, years: years, cap: cap, coverage: coverage, weight: weight)
        }

        for (id, name, target) in [("alcohol", Marker.Name.alcohol, "höchstens 8 Gläser je Woche"), ("smoking", .smoking, "rauchfrei")] {
            let entries = (habits[id] ?? []).filter { $0.day >= monday - 28 && $0.day < monday }
            // Unter 14 beantworteten Tagen ist das Bild zu lückenhaft.
            let daily = entries.count >= 14 ? Maths.mean(entries.map(\.value)) : nil
            if id == "alcohol" {
                add(id, .habits, name, daily.map { "\(Text.number($0 * 7, 1)) Gläser je Woche" }, target: target,
                    years: daily.map { Maths.curve($0 * 7 * gramsPerDrink, alcohol) } ?? 0, cap: 4.5, coverage: cover(entries.count), weight: 0.03)
            } else {
                add(id, .habits, name, daily.map { $0 == 0 ? "rauchfrei" : "\(Text.number($0, 1)) Zigaretten am Tag" }, target: target,
                    years: daily.map { years(hazardRatio: Maths.curve($0, smoking)) } ?? 0, cap: 6, coverage: cover(entries.count), weight: 0.03)
            }
        }
        return result.filter { $0.value != nil }.count >= 4 ? result : nil
    }

    static func bodyFatRange(_ sex: Sex) -> (low: Double, high: Double) { sex == .male ? (0.10, 0.20) : sex == .female ? (0.20, 0.28) : (0.15, 0.24) }

    /// +11 % Risiko je 10 Prozentpunkte, neutral am oberen Ende des Bereichs. Unter dem Bereich schwindet der Bonus
    /// und ist 5 Prozentpunkte tiefer ganz weg: Sehr wenig Körperfett ist kein Vorteil.
    static func bodyFatYears(_ fat: Double, range: (low: Double, high: Double)) -> Double {
        let result = years(hazardRatio: pow(1.11, (max(fat, range.low) - range.high) / 0.10))
        return result * Maths.curve(fat, [(range.low - 0.05, 0), (range.low, 1)])
    }

    /// Körperfett, wenn vorhanden, sonst Magermasse je Körpergröße (FFMI).
    private static func addBody(recent: ((DayRecord) -> Double?) -> (value: Double, inWindow: Bool)?, profile: UserProfile,
                                add: (String, Marker.Group, Marker.Name, String?, String, Double, Double, Double, Double) -> Void) {
        let isMale = profile.sex == .male, isFemale = profile.sex == .female
        let range = bodyFatRange(profile.sex), fatTarget = "\(Text.number(range.low * 100)) bis \(Text.percent(range.high))"
        if let fat = recent(\.bodyFat) {
            add("bodyFat", .body, .bodyFat, "\(Text.number(fat.value * 100, 1)) %", fatTarget, bodyFatYears(fat.value, range: range), 2, fat.inWindow ? 1 : 0.5, 0.04)
        } else if let lean = recent(\.leanMassKg), let height = profile.heightCm, height > 100 {
            // Nur deutlich zu wenig Magermasse zählt (Grenze 17 bzw. 15 kg/m²), mehr Muskeln geben keinen Bonus.
            let index = lean.value / pow(height / 100, 2), limit = isMale ? 17.0 : isFemale ? 15 : 16
            add("leanMass", .body, .leanMass, "\(Text.number(index, 1)) kg/m²", "ab \(Text.number(limit)) kg/m²", max(0, limit - index), 2, lean.inWindow ? 1 : 0.5, 0.04)
        } else {
            add("bodyFat", .body, .bodyFat, nil, fatTarget, 0, 2, 0, 0.04)
        }
    }

    /// Verwandte Marker messen teils dasselbe. In jedem Verbund zählt der größte voll, jeder weitere halb so viel wie der davor.
    /// Danach begrenzt eine Gesamtgrenze die Summe. Die Jahre der Marker ergeben zusammen genau den Unterschied.
    static func damp(_ readings: [Reading], age: Double) -> [Reading] {
        var result = readings
        let clusters: [[Marker.Group]] = [[.sleep], [.activity, .fitness, .body], [.habits]]
        for groups in clusters {
            let order = result.indices.filter { groups.contains(result[$0].group) }.sorted { abs(result[$0].years) > abs(result[$1].years) }
            for (rank, i) in order.enumerated() { result[i].years *= max(0.2, pow(0.5, Double(rank))) * result[i].coverage }
        }
        let sum = result.reduce(0) { $0 + $1.years }, limit = sum < 0 ? limits(age: age).younger : limits(age: age).older
        // Weiche Grenze: nahe 0 unverändert, darüber nähert sich die Summe dem Limit, ohne es zu überschreiten.
        if abs(sum) > 1e-9 { for i in result.indices { result[i].years *= limit * tanh(abs(sum) / limit) / abs(sum) } }
        return result
    }

    /// Höchstens 15 % des Alters jünger und 25 % älter, nie mehr als 10 bzw. 15 Jahre.
    static func limits(age: Double) -> (younger: Double, older: Double) { (min(10, age * 0.15), min(15, age * 0.25)) }
}
