import Foundation

/// Nur bei eingeschaltetem Zykluskalender: Was vor allen anderen Antworten kommt.
public enum CyclePriority: Sendable, Equatable {
    case symptoms, period

    /// Endet mit dem Notruf: Keine Wortliste kennt jede Beschwerde.
    public static let periodAnswer = "Zyklusdaten bekomme ich nicht. Schau dafür in den Zykluskalender in der App. Zu Fruchtbarkeit, Verhütung oder Schwangerschaft sage ich nichts und nenne keine sicheren Tage, frag dazu in einer Arztpraxis. Bei starken Beschwerden ruf die 112."
}

public extension QuestionTopic {
    /// Beschwerden gehen jedem anderen Thema vor. `nil`: wie ohne Zyklus weiterfragen.
    static func cyclePriority(_ text: String) -> CyclePriority? {
        let words = words(text), sentence = " " + words.joined(separator: " ") + " "
        if topics(in: text) == [.symptoms] || words.contains(where: isEmergency)
            || emergencyPhrases.contains(where: { sentence.contains(" \($0) ") }) { return .symptoms }
        // Wortanfänge, damit z. B. „Schlafzyklus“ nicht darunter fällt. `words` schreibt „ü“ als „u“.
        let starts = ["zyklus", "periode", "menstru", "fruchtbar", "eisprung", "verhut", "schwanger"]
        return words.contains { word in starts.contains { word.hasPrefix($0) } } ? .period : nil
    }

    private static func isEmergency(_ word: String) -> Bool {
        word == "taub" || emergencyParts.contains { word.contains($0) }
    }

    /// Zusätzlich zu `topics`, in der Schreibweise von `words`. Nicht in `topics`: Ohne Zyklus bleibt alles wie es ist.
    internal static let emergencyParts = ["krampf", "kollab", "umgekippt", "umkipp", "taubheit"]
    internal static let emergencyPhrases = [
        "kaum atmen", "nicht atmen", "schwer atmen", "schwer luft", "schwarz vor augen", "schwarz vor den augen",
        "blute stark", "blute sehr stark", "blute ganz stark", "blutet stark", "stark blute", "starke blutung", "starke blutungen",
        "nicht sprechen", "nicht mehr sprechen",
    ]
}
