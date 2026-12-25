import Foundation

/// Wörter, die nach Zyklus, Blutwerten oder Wecker klingen. Die eine Liste für den festen Coach, für selbst vergebene Namen und fürs Gedächtnis.
/// Ein Eintrag mit so einem Namen verlässt die App nie, auch nicht als Anzahl.
public enum PrivateWords {
    // Wortanfänge in der Schreibweise von `QuestionTopic.words`: ohne Umlaute, damit „Schlafzyklus“ nicht darunter fällt.
    private static let period = ["zyklus", "periode", "menstru", "fruchtbar", "eisprung", "verhut", "schwanger",
                                 "ovulation", "regelblut", "regelschmerz", "regelbeschwerd", "regelkrampf", "regelstark", "monatsblut", "schmierblut", "pms"]
    private static let report = ["blutwert", "blutbild", "blutbefund", "blutabnahme", "laborwert", "triglycerid", "triglyzerid", "ferritin",
                                 "kreatinin", "hamoglobin", "leberwert", "nierenwert", "entzundungswert", "leukozyt", "lymphozyt", "thrombozyt",
                                 "kaliumwert", "eisenwert", "phenoage"].flatMap(QuestionTopic.words)
    private static let reportExact: Set<String> = ["labor", "befund", "befunde", "befunds", "befundes", "ldl", "hdl", "hba1c", "crp", "tsh", "gpt"]
    /// Harmlos, solange sie nicht allein oder hinter „meine“ stehen: „5 Tage Split“, „Regel Nummer 1“.
    private static let ambiguous: Set<String> = ["regel", "tage"]
    private static let units = ["mmhg", "mg/dl", "mg/l", "g/dl", "g/l", "ng/ml", "ng/dl", "ng/l", "pg/ml", "µg/l", "μg/l", "ug/l", "µg/dl", "μg/dl", "ug/dl", "µg/ml", "mmol", "µmol", "μmol", "umol", "nmol", "pmol", "u/l", "/nl", "/pl"]

    static func mentionPeriod(_ words: [String]) -> Bool { words.contains { word in period.contains { word.hasPrefix($0) } } }
    static func mentionReport(_ words: [String]) -> Bool {
        words.contains { word in reportExact.contains(word) || report.contains { word.hasPrefix($0) } }
    }

    /// Ob ein selbst vergebener Name oder Text etwas Geschütztes nennt: Plan, Einheit, Routine, Übung, Mahlzeit, Training.
    public static func hide(text: String) -> Bool {
        let words = QuestionTopic.words(text)
        return isPrivate(text, words) || (words.count == 1 && ambiguous.contains(words[0]))
    }

    /// Ob ein Journal-Eintrag mit diesem Namen nie weitergegeben wird. Bei jeder Ausgabe neu fragen, Namen ändern sich.
    /// Strenger als bei anderen Namen: „Regel stark“ ist hier fast immer der Zyklus.
    public static func hide(entryNamed name: String) -> Bool {
        let words = QuestionTopic.words(name)
        return isPrivate(name, words) || words.contains(where: ambiguous.contains)
    }

    /// Ob ein Journal-Eintrag wegen Name oder Einheit nie weitergegeben wird. „mmHg“ verrät auch hinter einem harmlosen Namen, worum es geht.
    public static func hide(_ tag: JournalTag) -> Bool {
        if hide(entryNamed: tag.name) { return true }
        guard case .amount(let unit, _) = tag.input else { return false }
        return hide(entryNamed: unit) || hide(unit: unit)
    }
    static func hide(unit: String) -> Bool {
        let plain = unit.lowercased().filter { !$0.isWhitespace }
        return units.contains { plain.contains($0) }
    }

    /// „95 mg/dl“ und „95mg/dl“ sind ein Blutwert, auch ohne ein Wort davor.
    private static func mentionUnit(_ text: String) -> Bool {
        text.lowercased().split(whereSeparator: \.isWhitespace).contains { part in
            let unit = part.drop { !$0.isLetter && $0 != "/" }.prefix { $0.isLetter || $0 == "/" }
            return units.contains { $0.contains("/") ? $0 == unit : unit.hasPrefix($0) }
        }
    }

    // MARK: Die gemeinsame Liste für Namen und Gedächtnis

    // Fragen zum Blutzucker beantwortet der feste Coach weiter auf dem Gerät, deshalb stehen diese Wörter nicht oben.
    // Texte sind deutsch oder englisch, und eine andere KI schreibt „du“. „Alle zwei Tage“ und „als Regel“ sind harmlos,
    // „deine Tage“ und „meine Regel“ nicht. Die Liste ist nie vollständig, deshalb verspricht die App das auch nicht. Im Zweifel bleibt etwas zu viel hier.
    private static let starts = [
        "blut", "glukose", "glucose", "hypertonie", "hypertension", "systol", "diastol", "cholester", "zwischenblut", "labor", "urin", "eisenmangel", "eisenspeicher", "schilddrus", "thyroid", "cortisol", "kortisol", "testosteron", "ostrogen", "estrogen", "progesteron",
        "creatinin", "hemoglobin", "leukocyt", "lymphocyt", "thrombocyt", "platelet",
        "diabet", "insulin", "zuckerwert", "zuckerspiegel", "zuckerkrank", "zuckermess", "zuckertest", "zuckerkurve", "zuckerbelast",
        "ovulat", "pregnan", "menopaus", "fertil", "contracept", "wechseljahr", "endometrio", "pmdd", "hormonspiral", "kupferspiral",
        "weck", "geweckt", "klingel"]
    private static let exact: Set<String> = ["mens", "pille", "pill", "pills", "period", "periods", "blood", "lab", "labs", "rr", "mmhg", "a1c", "ft3", "ft4", "mcv",
                                                   "alarm", "alarms", "alarme"]
    /// Auch mitten im Wort: „Handywecker“, „Arztbefund“, „Antibabypille“. „pille“ allein träfe auch „Pupille“.
    private static let inside = ["wecker", "befund", "glucose", "glukose", "babypille", "minipille", "hormonpille"]
    /// Blutsauerstoff („ue“ wird beim Zerlegen zu „u“) gehört zu den Vitalwerten, die sich freigeben lassen.
    /// Nur Anfänge, hinter denen nichts Geschütztes mehr folgen kann. Sie heben allein `starts` auf: „Blutsauerstoffbefund“ bleibt hier.
    private static let harmlessStarts = ["blutorange", "blutwurst", "bluterguss", "blutsbruder", "blutsaurstoff"]
    /// Nur als ganzes Wort: „Weckleuchte“ und „Laborantwort“ beginnen genauso.
    private static let harmlessExact: Set<String> = ["befunden", "laborant", "laboranten", "laborantin", "laborantinnen", "weckle", "weckmann", "weckmanner", "weckmannern", "weckglas", "weckglaser", "weckglasern"]
    /// „Nüchternzucker“ und „Langzeitzucker“ sind Messwerte, „Rohrzucker“ ist Essen. Vorn im Wort ist Zucker harmlos: „zuckerfrei“, „Zuckerrübe“.
    private static let sugarFoods = ["rohr", "rohrohr", "trauben", "frucht", "milch", "puder", "vanille", "vanillin", "haushalts", "kristall", "wurfel", "malz", "kandis", "ruben", "roh", "kokos", "birken",
                                     "staub", "gelier", "hagel", "industrie", "ahorn", "palm", "zimt", "braun", "perl", "dattel", "block", "back", "orangen", "zitronen"]
    private static let owners = ["mein", "dein", "ihr", "euer", "eur", "my", "your", "his", "her", "their"]
    private static let owned: Set<String> = ["regel", "tage", "tagen", "zucker", "sugar", "cycle", "cycles"]
    /// Zwei Wörter hintereinander.
    private static let pairs: [(Set<String>, Set<String>)] = [
        (["iron"], ["deficiency", "level", "levels", "stores"]), (["birth"], ["control"]),
        (["menstrual"], ["cycle", "cycles"]), (["cycle"], ["day", "days", "length", "tracking", "starts", "started", "lasts"]),
        (["sugar"], ["level", "levels", "reading", "readings"]), (["wake"], ["me"]), (["hb"], ["wert", "werte"]), (["test"], ["results"])]

    private static func isPrivate(_ text: String, _ words: [String]) -> Bool {
        if mentionPeriod(words) || mentionReport(words) || words.contains(where: isPrivate) || hasPressure(text) || mentionUnit(text) { return true }
        let line = " " + words.joined(separator: " ") + " "
        if [" wake up time ", " get up time "].contains(where: line.contains) { return true }
        return zip(words, words.dropFirst()).contains { first, second in
            owned.contains(second) && owners.contains { first.hasPrefix($0) && first.count <= $0.count + 2 }
                || pairs.contains { $0.0.contains(first) && $0.1.contains(second) }
        }
    }

    private static func isPrivate(_ word: String) -> Bool {
        if harmlessExact.contains(word) { return false }
        if exact.contains(word) || inside.contains(where: { word.contains($0) }) { return true }
        if starts.contains(where: word.hasPrefix), !harmlessStarts.contains(where: word.hasPrefix) { return true }
        guard let sugar = word.range(of: "zucker"), sugar.lowerBound > word.startIndex else { return false }
        return !sugarFoods.contains(String(word[..<sugar.lowerBound]))
    }

    /// Ob das Gedächtnis des Assistenten diese Zeile nie aufnimmt und nie weitergibt. In einem Satz geht es bei Vitaminen meist um den Blutwert,
    /// als Name eines Eintrags („Vitamin D“) um das Mittel. „Cycle“ allein ist dort die Überschrift zum Zyklus, als Name eines Trainings das Radfahren.
    public static func hide(memory text: String) -> Bool {
        let words = QuestionTopic.words(text)
        return isPrivate(text, words) || words == ["cycle"] || words == ["cycles"] || words.contains { $0 == "b12" || $0.hasPrefix("folsaure") }
            || zip(words, words.dropFirst()).contains { $0 == "vitamin" && vitamins.contains($1) }
    }
    private static let vitamins: Set<String> = ["d", "d2", "d3", "b", "b6", "b9", "b12"]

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
