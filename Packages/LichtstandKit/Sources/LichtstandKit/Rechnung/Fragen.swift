import Foundation

/// Worum es in einer frei getippten Frage geht. Grundlage für Antworten ohne Sprachmodell.
public enum QuestionTopic: String, Sendable, CaseIterable {
    case sleep, stages, bedtime, recovery, hrv, restingHeartRate, vitals, load, training, form, stress, energy
    case nutrition, water, caffeine, weight, bodyFat, steps, vo2Max, bloodPressure, bloodGlucose, bioAge, insights, week, overview
    /// Beschwerden. Steht immer allein, damit niemand auf Brustschmerz ein Trainingsziel bekommt.
    case symptoms

    /// Bis zu zwei Themen in der Reihenfolge, in der sie im Text stehen. Leer, wenn nichts passt.
    /// Je Wort gewinnt der längste passende Stamm: „Tiefschlaf“ meint die Phasen, nicht den Schlaf allgemein.
    public static func topics(in text: String) -> [QuestionTopic] {
        // Der Pflichthinweis in unseren eigenen Texten ist keine Beschwerde des Nutzers.
        let words = Self.words(text.replacingOccurrences(of: Briefings.medicalNote, with: ""))
        var found: [QuestionTopic] = []
        for word in words {
            guard let topic = best(word, in: stems), !found.contains(topic) else { continue }
            found.append(topic)
        }
        let sentence = " " + words.joined(separator: " ") + " "
        if found.contains(.symptoms) || symptomPhrases.contains(where: { sentence.contains(" \($0) ") }) { return [.symptoms] }

        if asksForBedtime(words, sentence) {
            found.removeAll { $0 == .sleep || $0 == .bedtime }
            found.insert(.bedtime, at: 0)
        }
        // Allgemeine Wörter zählen nur, wenn nichts Genaueres da ist. Der Wochenvergleich ergänzt ein einzelnes Thema.
        if found.isEmpty, let weak = words.lazy.compactMap({ best($0, in: weakStems) }).first { found = [weak] }
        if found.count < 2, !found.contains(.week), words.contains(where: { best($0, in: weekStems) != nil }) { found.append(.week) }
        if found.isEmpty, overviewPhrases.contains(where: { sentence.contains(" \($0)") }) { found = [.overview] }
        return Array(found.prefix(2))
    }

    /// Tage zurück: „gestern“ 1, „vorgestern“ 2, sonst 0. Steht auch „heute“ da, geht es um heute.
    public static func daysBack(in text: String) -> Int {
        let words = Self.words(text)
        if words.contains("heute") { return 0 }
        return words.contains("vorgestern") ? 2 : words.contains("gestern") ? 1 : 0
    }

    /// Fragt nach Werten aus einem Blutbefund? Die deutet die App nicht.
    public static func mentionsBloodReport(_ text: String) -> Bool {
        let starts = ["blutwert", "blutbild", "blutbefund", "blutabnahme", "laborwert", "cholesterin", "triglycerid", "triglyzerid", "ferritin",
                      "kreatinin", "hamoglobin", "leberwert", "nierenwert", "entzundungswert", "leukozyt", "lymphozyt", "thrombozyt",
                      "kaliumwert", "eisenwert", "phenoage"].map(folded)
        let exact: Set<String> = ["labor", "befund", "befunde", "befunds", "befundes", "ldl", "hdl", "hba1c", "crp", "tsh", "gpt", "got", "kalium", "eisen"]
        let found = words(text)
        if zip(found, found.dropFirst()).contains(where: { $0 == "vitamin" && $1 == "d" }) { return true }
        return found.contains { word in exact.contains(word) || starts.contains { word.hasPrefix($0) } || word.hasSuffix("cholesterin") }
    }

    /// Gedanken an Suizid bekommen eine eigene Antwort.
    public static func mentionsSuicide(_ text: String) -> Bool {
        let found = words(text), sentence = " " + found.joined(separator: " ") + " "
        if found.contains(where: { word in ["suizid", "selbstmord"].contains { word.contains($0) } }) { return true }
        return ["nicht mehr leben", "mich umbringen", "das leben nehmen", "mein leben beenden", "mir etwas antun", "mir was antun"]
            .contains { sentence.contains(" \(words($0).joined(separator: " ")) ") }
    }

    // MARK: Text vereinheitlichen

    /// Kleinbuchstaben ohne Umlaute, zerlegt in Wörter. „Müde“, „mude“ und „muede“ werden gleich.
    static func words(_ text: String) -> [String] { folded(text).split { !$0.isLetter && !$0.isNumber }.map(String.init) }

    private static func folded(_ text: String) -> String {
        var plain = text.lowercased()
        for (from, to) in [("ä", "a"), ("ö", "o"), ("ü", "u"), ("a\u{308}", "a"), ("o\u{308}", "o"), ("u\u{308}", "u"), ("ß", "ss"), ("₂", "2"), ("ae", "a"), ("oe", "o"), ("ue", "u")] {
            plain = plain.replacingOccurrences(of: from, with: to)
        }
        return plain
    }

    private static func asksForBedtime(_ words: [String], _ sentence: String) -> Bool {
        // „Wie habe ich heute Nacht geschlafen?“ fragt nach der letzten Nacht.
        if words.contains(where: { $0.hasSuffix("geschlafen") || $0 == "war" }) { return false }
        if ["heute nacht", "kommende nacht", "nachste nacht", "schlafen gehen", "heute abend schlafen"].contains(where: { sentence.contains(" \($0) ") }) { return true }
        return words.contains { $0 == "wann" || $0 == "spatestens" } && words.contains { $0.hasPrefix("schlaf") }
    }

    // MARK: Wortstämme

    /// „=x“ ist genau dieses Wort, „*x“ steckt irgendwo im Wort, sonst zählt der Wortanfang. `list` bringt sie in dieselbe Schreibweise wie `words`: Auch „Ausdauer“ enthält ein „ue“.
    struct Stem { let text: String, topic: QuestionTopic, isExact: Bool, isAnywhere: Bool }

    static func best(_ word: String, in stems: [Stem]) -> QuestionTopic? {
        let hits = stems.filter { $0.isExact ? word == $0.text : $0.isAnywhere ? word.contains($0.text) : word.hasPrefix($0.text) }
        return hits.max { $0.text.count < $1.text.count }?.topic
    }

    private static func list(_ entries: [(QuestionTopic, String)]) -> [Stem] {
        entries.flatMap { topic, stems in
            stems.split(separator: " ").map { raw in
                Stem(text: folded(String(raw.drop { $0 == "=" || $0 == "*" })), topic: topic, isExact: raw.hasPrefix("="), isAnywhere: raw.hasPrefix("*"))
            }
        }
    }

    static let stems = list([
        (.symptoms, "*schmerz =weh atemnot luftnot kurzatmig *ohnmacht *ohnmachtig bewusstlos schwindel schwindlig schwindelig herzrasen herzklopfen herzinfarkt herzanfall schlaganfall *stolper engegefuhl brustenge lahmung gelahmt fieber =krank erkaltet erkaltung verletzt notarzt notruf =taub *taubheit taubheitsgefuhl umgekippt"),
        (.stages, "schlafphase *tiefschlaf =rem *kernschlaf *leichtschlaf *traumschlaf"),
        (.sleep, "*schlaf nacht aufgewacht wachgelegen nickerchen"),
        (.bedtime, "zubett bett schlafenszeit einschlafzeit"),
        (.recovery, "erhol *regenerier regeneration =fit ausgeruht"),
        (.hrv, "=hrv herzfrequenzvariabilitat herzratenvariabilitat variabilitat"),
        (.restingHeartRate, "*ruhepuls puls herzfrequenz herzschlag herz"),
        (.vitals, "vital atemfrequenz atmung atemzug *sauerstoff sattigung *temperatur"),
        (.load, "*belast zielbereich anstrengung angestrengt"),
        (.training, "*training trainier workout sport lauf jogg radfahr krafttraining =kraft plan einheit ubung muskel"),
        (.form, "fitness =form trainingsstand trainingsform ermudung kondition *fortschritt"),
        (.stress, "*stress anspann angespannt entspann nervos unruhig"),
        (.energy, "energie =mude mudigkeit schlapp erschopf akku"),
        (.nutrition, "ernahr essen esse gegessen *kalorie kcal *eiweiss *protein *kohlenhydrat fett ballaststoff zucker salz *mahlzeit fruhstuck mittagessen abendessen nahrwert nachtisch diat hunger"),
        (.water, "*wasser *flussigkeit durst"),
        (.caffeine, "koffein *kaffee espresso cappuccino cola =tee energydrink"),
        (.weight, "*gewicht wiege abnehm abgenommen zunehm zugenommen =bmi"),
        (.bodyFat, "korperfett"),
        (.steps, "schritt"),
        (.vo2Max, "vo2 ausdauer"),
        (.bloodPressure, "*blutdruck"),
        (.bloodGlucose, "*blutzucker"),
        (.bioAge, "*biologisch bioalter =alter =alt korperalter verjung =junger"),
        (.insights, "journal tagebuch einblick alkohol =wein =bier zusammenhang gewohnheit rauch"),
    ])
    /// „Brust“ allein wäre auch Brusttraining.
    private static let symptomPhrases = ["auf der brust", "in der brust", "auf meiner brust", "in meiner brust", "keine luft", "kaum luft", "schlecht luft",
                                         "kaum atmen", "nicht atmen", "schwer atmen", "richtig atmen", "schwarz vor augen", "schwarz vor den augen",
                                         "blut im stuhl", "blut im urin", "blut gespuckt", "blut gehustet", "gesicht hangt", "hangt schief",
                                         "nicht sprechen", "nicht mehr sprechen", "blute stark", "blutet stark", "stark geblutet", "starke blutung"]
    /// Zählen nur ohne genaueres Thema: „Kalorienziel“ und „Kaffee trinken“ sollen nicht zusätzlich Belastung und Wasser bringen.
    private static let weakStems = list([(.load, "ziel"), (.water, "trink getrunken")])
    private static let weekStems = list([(.week, "woche verandert veranderung vergleich trend")])
    private static let overviewPhrases = ["geht es mir", "geht s mir", "gehts mir", "mein tag", "mein heutiger tag", "uberblick", "ubersicht", "zusammenfass", "steh ich", "stehe ich", "sieht es aus", "mein stand", "guten morgen", "soll ich heute", "kann ich heute", "wichtig"]
}

/// Was bei Laborwerten vor allen anderen Antworten kommt.
public enum BloodPriority: Sendable, Equatable { case suicide, symptoms, report }

public extension QuestionTopic {
    /// Beschwerden gehen jedem anderen Thema vor. `nil`: wie ohne Blutwerte weiterfragen.
    static func bloodPriority(_ text: String) -> BloodPriority? {
        if mentionsSuicide(text) { return .suicide }
        if topics(in: text) == [.symptoms] { return .symptoms }
        return mentionsBloodReport(text) ? .report : nil
    }
}

public extension Briefing.Topic {
    /// Thema, zu dem eine Rückfrage zu diesem Hinweis beantwortet wird.
    var question: QuestionTopic {
        switch self {
        case .morning: .overview
        case .sleep: .sleep
        case .recovery: .recovery
        case .load: .load
        case .stress: .stress
        case .vitals: .vitals
        case .training: .form
        case .journal: .insights
        }
    }
}
