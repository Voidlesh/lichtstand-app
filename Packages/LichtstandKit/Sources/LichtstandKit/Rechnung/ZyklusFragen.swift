import Foundation

/// Feste Antwort zu Fragen rund um den Zyklus. Die Reihenfolge regelt `QuestionTopic.priority`.
public enum PeriodQuestion {
    /// Endet mit dem Notruf: Keine Wortliste kennt jede Beschwerde.
    public static let answer = "Zyklusdaten bekomme ich nicht. Schau dafür in den Zykluskalender in der App. Zu Fruchtbarkeit, Verhütung oder Schwangerschaft sage ich nichts und nenne keine sicheren Tage, frag dazu in einer Arztpraxis. Bei starken Beschwerden ruf die 112."
}

extension QuestionTopic {
    static func mentionsPeriodTopic(_ text: String) -> Bool {
        // Wortanfänge, damit z. B. „Schlafzyklus“ nicht darunter fällt. `words` schreibt „ü“ als „u“.
        let starts = ["zyklus", "periode", "menstru", "fruchtbar", "eisprung", "verhut", "schwanger"]
        return words(text).contains { word in starts.contains { word.hasPrefix($0) } }
    }
}
