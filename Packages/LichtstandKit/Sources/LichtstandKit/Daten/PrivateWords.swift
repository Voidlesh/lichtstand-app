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
    // Nur für Namen und eigene Texte: Fragen zum Blutzucker beantwortet der feste Coach weiter auf dem Gerät.
    private static let nameOnly = ["blutzucker", "glukose", "blutdruck", "cholesterin", "zwischenblut", "blutung"]
    private static let nameOnlyExact: Set<String> = ["mens", "pille"]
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
        return isPrivate(words) || (words.count == 1 && ambiguous.contains(words[0])) || zip(words, words.dropFirst()).contains { $0 == "meine" && ambiguous.contains($1) }
    }

    /// Ob ein Journal-Eintrag mit diesem Namen nie weitergegeben wird. Bei jeder Ausgabe neu fragen, Namen ändern sich.
    /// Strenger als bei anderen Namen: „Regel stark“ ist hier fast immer der Zyklus.
    public static func hide(entryNamed name: String) -> Bool {
        let words = QuestionTopic.words(name)
        return isPrivate(words) || words.contains(where: ambiguous.contains)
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

    private static func isPrivate(_ words: [String]) -> Bool {
        mentionPeriod(words) || mentionReport(words) || words.contains { word in nameOnlyExact.contains(word) || nameOnly.contains { word.hasPrefix($0) } }
    }
}
