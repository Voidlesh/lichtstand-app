import Foundation

/// Wörter, die nach Zyklus oder Blutwerten klingen. Die eine Liste für den festen Coach und für eigene Journal-Einträge:
/// Ein Eintrag mit so einem Namen verlässt die App nie, auch nicht als Anzahl.
public enum PrivateWords {
    // Wortanfänge in der Schreibweise von `QuestionTopic.words`: ohne Umlaute, damit „Schlafzyklus“ nicht darunter fällt.
    private static let period = ["zyklus", "periode", "menstru", "fruchtbar", "eisprung", "verhut", "schwanger",
                                 "ovulation", "regelblut", "regelschmerz", "monatsblut", "schmierblut", "pms"]
    private static let report = ["blutwert", "blutbild", "blutbefund", "blutabnahme", "laborwert", "triglycerid", "triglyzerid", "ferritin",
                                 "kreatinin", "hamoglobin", "leberwert", "nierenwert", "entzundungswert", "leukozyt", "lymphozyt", "thrombozyt",
                                 "kaliumwert", "eisenwert", "phenoage"].flatMap(QuestionTopic.words)
    private static let reportExact: Set<String> = ["labor", "befund", "befunde", "befunds", "befundes", "ldl", "hdl", "hba1c", "crp", "tsh", "gpt"]
    // Nur für Namen von Einträgen: „Welche Regel gilt?“ und Fragen zum Blutzucker beantwortet der feste Coach weiter auf dem Gerät.
    private static let nameOnly = ["blutzucker", "glukose", "glucose", "blutdruck", "bluthochdruck", "hypertonie", "hypertension", "systol", "diastol", "cholester", "zwischenblut"]
    private static let nameOnlyExact: Set<String> = ["regel", "tage", "mens", "pille", "blutung", "blutungen"]

    static func mentionPeriod(_ words: [String]) -> Bool { words.contains { word in period.contains { word.hasPrefix($0) } } }
    static func mentionReport(_ words: [String]) -> Bool {
        words.contains { word in reportExact.contains(word) || report.contains { word.hasPrefix($0) } }
    }

    /// Ob ein Journal-Eintrag mit diesem Namen nie weitergegeben wird. Bei jeder Ausgabe neu fragen, Namen ändern sich.
    public static func hide(entryNamed name: String) -> Bool {
        let words = QuestionTopic.words(name)
        return mentionPeriod(words) || mentionReport(words)
            || words.contains { word in nameOnlyExact.contains(word) || nameOnly.contains { word.hasPrefix($0) } }
    }

    // MARK: Gedächtnis und Text aus einer anderen KI

    // Dort stehen ganze Sätze, deutsch oder englisch, und die andere KI schreibt „du“. „Alle zwei Tage“ und „als Regel“ sind harmlos,
    // „deine Tage“ und „meine Regel“ nicht. Die Liste ist nie vollständig, deshalb verspricht die App das auch nicht. Im Zweifel bleibt etwas zu viel hier.
    private static let memoryStarts = nameOnly + [
        "blut", "labor", "urin", "eisenmangel", "eisenspeicher", "schilddrus", "thyroid", "cortisol", "kortisol", "testosteron", "ostrogen", "estrogen", "progesteron",
        "creatinin", "hemoglobin", "leukocyt", "lymphocyt", "thrombocyt", "platelet", "folsaure",
        "diabet", "insulin", "zuckerwert", "zuckerspiegel", "zuckerkrank", "zuckermess", "zuckertest", "zuckerkurve", "zuckerbelast",
        "ovulat", "pregnan", "menopaus", "fertil", "contracept", "wechseljahr", "endometrio", "pmdd",
        "weck", "geweckt", "klingel"]
    private static let memoryExact: Set<String> = ["mens", "pille", "pill", "pills", "blutung", "blutungen", "period", "periods", "blood", "lab", "labs", "rr", "mmhg", "a1c", "b12", "ft3", "ft4", "mcv",
                                                   "alarm", "alarms", "alarme"]
    /// Auch mitten im Wort: „Handywecker“, „Laborbefund“, „Arztbefund“.
    private static let memoryInside = ["wecker", "befund", "glucose", "glukose"]
    private static let harmlessStarts = ["blutorange", "blutwurst", "bluterguss", "blutsbruder", "laborant"]
    private static let harmlessExact: Set<String> = ["befunden"]
    /// „Nüchternzucker“ und „Langzeitzucker“ sind Messwerte, „Rohrzucker“ ist Essen. Vorn im Wort ist Zucker harmlos: „zuckerfrei“, „Zuckerrübe“.
    private static let sugarFoods = ["rohr", "rohrohr", "trauben", "frucht", "milch", "puder", "vanille", "vanillin", "haushalts", "kristall", "wurfel", "malz", "kandis", "ruben", "roh", "kokos", "birken",
                                     "staub", "gelier", "hagel", "industrie", "ahorn", "palm"]
    private static let owners = ["mein", "dein", "ihr", "euer", "eur", "my", "your", "his", "her", "their"]
    private static let owned: Set<String> = ["regel", "tage", "tagen", "zucker", "sugar", "cycle", "cycles"]
    /// Zwei Wörter hintereinander.
    private static let pairs: [(Set<String>, Set<String>)] = [
        (["vitamin"], ["d", "d2", "d3", "b", "b6", "b9", "b12"]), (["iron"], ["deficiency", "level", "levels", "stores"]), (["birth"], ["control"]),
        (["menstrual"], ["cycle", "cycles"]), (["cycle"], ["day", "days", "length", "tracking", "starts", "started", "lasts"]),
        (["sugar"], ["level", "levels", "reading", "readings"]), (["wake"], ["me"]), (["hb"], ["wert", "werte"]), (["test"], ["results"])]

    /// Ob das Gedächtnis des Assistenten diese Zeile nie aufnimmt und nie weitergibt.
    public static func hide(memory text: String) -> Bool {
        let words = QuestionTopic.words(text)
        if mentionPeriod(words) || mentionReport(words) || words.contains(where: isPrivate) || hasPressure(text) { return true }
        // Als Überschrift allein meint es den Zyklus, im Satz auch das Radfahren.
        if words == ["cycle"] || words == ["cycles"] { return true }
        let line = " " + words.joined(separator: " ") + " "
        if [" wake up time ", " get up time "].contains(where: line.contains) { return true }
        return zip(words, words.dropFirst()).contains { first, second in
            owned.contains(second) && owners.contains { first.hasPrefix($0) && first.count <= $0.count + 2 }
                || pairs.contains { $0.0.contains(first) && $0.1.contains(second) }
        }
    }

    private static func isPrivate(_ word: String) -> Bool {
        if harmlessExact.contains(word) || harmlessStarts.contains(where: word.hasPrefix) { return false }
        if memoryExact.contains(word) || memoryStarts.contains(where: word.hasPrefix) || memoryInside.contains(where: { word.contains($0) }) { return true }
        guard let sugar = word.range(of: "zucker"), sugar.lowerBound > word.startIndex else { return false }
        return !sugarFoods.contains(String(word[..<sugar.lowerBound]))
    }

    /// „140/90“ und „140 zu 90“ sind ein Blutdruck, auch ohne ein Wort davor. „120/80 g“ ist eine Menge, „180/110 mg/dl“ nicht.
    static func hasPressure(_ text: String) -> Bool {
        let plain = text.lowercased().replacingOccurrences(of: " zu ", with: "/").replacingOccurrences(of: " over ", with: "/").replacingOccurrences(of: " / ", with: "/")
        let amount = "[0-9]+/[0-9]+\\s*(g|gramm|kg|mg|ml|cl|l|km|m|cm|min|minuten|kcal|watt|euro|wdh|wiederholungen)(?!\\p{L}|/)"
        let parts = plain.replacingOccurrences(of: amount, with: " ", options: .regularExpression).split { !$0.isNumber && $0 != "/" }
        return parts.contains { part in
            let numbers = part.split(separator: "/", omittingEmptySubsequences: false).compactMap { Int($0) }
            guard numbers.count == 2, part.filter({ $0 == "/" }).count == 1 else { return false }
            return (80...250).contains(numbers[0]) && (40...150).contains(numbers[1]) && numbers[0] > numbers[1]
        }
    }
}
