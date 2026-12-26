import Foundation

/// Ob eine Frage für die Suche im Netz nach einer persönlichen Angabe klingt. Ein Hinweis und keine Sperre: Lieber einmal zu oft. Die
/// Werte bleiben auf dem iPhone, verglichen wird nur hier.
public enum PersonalHint {
    /// Ein heutiger Wert mit Namen und Einheiten, an denen man ihn in einer Frage erkennt.
    public struct Value: Sendable, Equatable {
        let number: Double, words: [String]
        init(_ number: Double, _ words: [String] = []) { self.number = number; self.words = words }
    }

    public static func applies(to question: String, values: [Value]) -> Bool {
        if PrivateWords.hide(memory: question) { return true }
        let text = question.lowercased(), parts = Set(text.split { !$0.isLetter && $0 != "%" }.map(String.init))
        // Kurzes nur als eigenes Wort: „Vitamin“ ist keine Minute, und „wachsen“ hat nichts mit „wach“ zu tun.
        func names(_ value: Value) -> Bool { value.words.contains { $0.count <= 3 || $0 == "wach" ? parts.contains($0) : text.contains($0) } }
        // „10 km“ und „3 Tage“ sagen allein nichts, „52“ oder „7,2“ schon. Bei kleinen ganzen Zahlen zählt, was dabeisteht.
        return numbers(in: question).contains { number in values.contains { number.fits($0.number) && (number.isTelling || names($0)) } }
    }

    /// Heutige Werte aus Schlaf, Körper, Bewegung, Trainings und Ernährung, dazu die Punktzahlen.
    public static func values(_ record: DayRecord?, _ report: DayReport?) -> [Value] {
        var found: [Value] = []
        func add(_ number: Double?, _ words: String...) { if let number { found.append(Value(number, words)) } }
        /// Dieselbe Dauer in Minuten und in Stunden. Ohne Namen genügt die Einheit nur bei `isUsual`, sonst träfe fast jede Frage mit „Stunde“.
        func time(_ minutes: Double?, isUsual: Bool = false, _ words: String...) {
            guard let minutes else { return }
            found += [Value(minutes, words + (isUsual ? ["minute", "min"] : [])), Value(minutes / 60, words + (isUsual ? ["stunde", "std", "h"] : []))]
        }
        add(report?.sleep?.score, "schlaf", "punkt", "score"); add(report?.recovery?.score, "erhol", "punkt", "score"); add(report?.load?.score, "belast", "punkt", "score")
        add(report?.stress?.shown, "stress", "punkt", "score"); add(report?.energy?.current, "energie", "punkt", "score")
        if let sleep = report?.sleep {
            time(sleep.needMinutes, "bedarf"); time(sleep.debtMinutes, "schuld", "defizit"); time(sleep.latencyMinutes, "einschlaf", "eingeschlafen")
            add(Double(sleep.awakenings), "wach", "aufgewacht"); add(sleep.efficiency * 100, "effizienz", "%", "prozent")
        }
        if let food = report?.nutrition {
            let eaten = food.totals
            add(eaten.kcal, "kcal", "kalorie"); add(food.burnedKcal, "kcal", "kalorie"); add(food.qualityScore, "punkt", "score", "qualität")
            add(eaten.protein, "protein", "eiweiß"); add(eaten.carbs, "kohlenhydrat", "carbs"); add(eaten.fat, "fett"); add(eaten.fiber, "ballaststoff")
            add(eaten.sugar, "zucker"); add(eaten.saturatedFat, "fett"); add(eaten.salt, "salz")
        }
        if let record {
            for session in [record.sleep].compactMap({ $0 }) + record.naps {
                time(session.asleepMinutes, isUsual: !session.isNap, "schlaf", "geschlafen", "schläfchen"); time(session.inBedMinutes, isUsual: !session.isNap, "bett")
                time(session.minutes(.deep), "tief"); time(session.minutes(.rem), "rem"); time(session.minutes(.core), "leicht", "kern"); time(session.minutes(.awake), "wach")
            }
            for workout in record.workouts {
                time(workout.minutes, isUsual: true); add(workout.averageHeartRate, "puls", "herz", "bpm"); add(workout.maxHeartRate, "puls", "herz", "bpm")
                add(workout.heartRateRecovery, "puls", "herz", "bpm"); add(workout.energyKcal, "kcal", "kalorie"); add(workout.effort, "anstreng", "rpe")
                add(workout.distanceMeters.map { $0 / 1000 }, "gelaufen", "gefahren", "gegangen", "geschwommen", "strecke", "distanz")
            }
            time(record.exerciseMinutes, "beweg"); time(record.daylightMinutes, "tageslicht"); add(record.standHours, "steh", "gestanden")
            for rate in [record.restingHeartRate, record.overnightHeartRate, record.walkingHeartRate] { add(rate, "puls", "herz", "bpm", "schläge") }
            add(record.overnightHRV, "hrv", "variabilität", "ms"); add(record.respiratoryRate, "atem", "atmung"); add(record.oxygenSaturation.map { $0 * 100 }, "sauerstoff", "%", "prozent")
            add(record.wristTemperature, "temperatur", "grad"); add(record.steps, "schritt"); add(record.distanceMeters.map { $0 / 1000 }, "gelaufen", "gegangen", "strecke", "distanz")
            add(record.activeKcal, "kcal", "kalorie"); add(record.basalKcal, "kcal", "kalorie"); add(record.vo2Max, "vo2max", "vo2 ", "vo₂max", "vo₂ "); add(record.walkingSpeed.map { $0 * 3.6 }, "tempo", "geschwindigkeit", "km/h")
            add(record.weightKg, "gewicht", "wiege", "kg", "kilo"); add(record.bodyFat.map { $0 * 100 }, "fett", "%", "prozent"); add(record.leanMassKg, "masse", "kg", "kilo")
            add(record.systolic); add(record.diastolic); add(record.bloodGlucose)      // schon ihr Name löst den Hinweis aus
            add(record.waterMl, "wasser", "getrunken", "ml"); add(record.waterMl.map { $0 / 1000 }, "wasser", "getrunken", "liter"); add(record.caffeineMg, "koffein", "mg")
        }
        return found.filter { $0.number.isFinite && $0.number > 0 }
    }

    /// Eine Zahl, wie sie dasteht, mit ihren Stellen hinter dem Komma.
    struct Number: Equatable {
        let value: Double, digits: Int
        var isTelling: Bool { digits > 0 || value >= 20 }
        func fits(_ real: Double) -> Bool {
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
    /// Ob über der Suche im Netz die Hilfe steht: klare und unklare Fälle, nicht schon jedes unbekannte Wort wie bei `needsHint`.
    static func needsHelpFirst(_ question: String) -> Bool {
        Intake.concern(question) != nil || symptomConcern(question) != nil || crisisConcern(question) != nil || priority(question, calendarOn: false)?.isEmergency == true
    }

    /// Eine allgemeine Frage nach gewöhnlichen Schmerzen, etwa bei der Periode. Jedes Wort muss bekannt sein: „in der Brust“, „starke“ oder „ich habe“
    /// machen daraus sofort wieder einen klaren Notfall. Gilt nur für die Größe der Knöpfe auf der Karte, im Gespräch bleibt die Antwort dieselbe.
    static func asksAboutOrdinaryPain(_ question: String) -> Bool {
        let found = words(question)
        // Über Krämpfe entscheidet dieselbe Regel wie bei jeder Frage: „Was tun bei Krampf?“ kann einen Anfall meinen.
        func isPain(_ word: String) -> Bool { ordinaryPains.contains(word) || crampEndings.contains(where: word.hasSuffix) && isOrdinaryCramp(word, in: found) }
        return found.contains(where: isPain) && found.contains { askingWords.contains($0) || periodWords.contains($0) }
            && found.allSatisfy { isPain($0) || askingWords.contains($0) || periodWords.contains($0) || plainWords.contains($0) }
    }

    private static let ordinaryPains: Set<String> = {
        let places = ["", "kopf", "rücken", "hals", "zahn", "ohren", "gelenk", "knie", "schulter", "nacken", "bauch", "magen", "unterleibs", "regel", "perioden", "menstruations", "muskel", "waden"]
        return Set(places.flatMap { place in ["schmerz", "schmerzen"].map { folded(place + $0) } })
    }()
    private static let crampEndings = ["krampf", "krämpfe", "krämpfen"].map(folded)
    private static let periodWords = Set(["periode", "regel", "regelblutung", "menstruation"].map(folded))
    private static let askingWords = Set(["was", "wie", "welche", "welches", "warum", "woher", "hilft", "helfen"].map(folded))
    private static let plainWords = Set(["gegen", "bei", "beim", "nach", "von", "vom", "der", "die", "das", "den", "dem", "und", "oder", "man", "kann", "tun", "am", "besten", "gut", "kommen", "entstehen",
                                         "mittel", "hausmittel", "übungen", "wärme", "sport", "sitzen", "training"].map(folded))
}
