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
    private static let nameOnly = ["blutzucker", "glukose", "blutdruck", "cholesterin", "zwischenblut"]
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

    // Im Gedächtnis stehen ganze Sätze. „Alle zwei Tage“ und „als Regel“ sind dort harmlos, „meine Tage“ und „meine Regel“ nicht.
    private static let memoryExact: Set<String> = ["mens", "pille", "blutung", "blutungen"]
    private static let memoryStarts = nameOnly + ["weck", "geweckt", "klingel"]
    /// Ob das Gedächtnis des Assistenten diese Zeile nie aufnimmt und nie weitergibt.
    public static func hide(memory text: String) -> Bool {
        let words = QuestionTopic.words(text)
        let isOwnPeriod = zip(words, words.dropFirst()).contains { ["meine", "meiner", "meinen"].contains($0) && ["regel", "tage", "tagen"].contains($1) }
        return isOwnPeriod || mentionPeriod(words) || mentionReport(words)
            || words.contains { word in memoryExact.contains(word) || memoryStarts.contains { word.hasPrefix($0) } }
    }
}
