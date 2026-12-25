import Foundation

/// Vorschläge unter einem angehängten Foto: kurz auf dem Knopf, ganz in der Frage. Jeder Satz steht auch in `QuestionTopic.harmlessPhrases`.
public enum PhotoQuestion: String, Sendable, CaseIterable {
    case meal = "Essen schätzen", menu = "Von der Karte wählen", fridge = "Daraus kochen", plan = "Trainingsplan übernehmen"

    public var text: String {
        switch self {
        case .meal: "Schätz dieses Essen und leg es mir zum Prüfen vor."
        case .menu: "Was passt von dieser Speisekarte heute zu mir?"
        case .fridge: "Was kann ich aus diesen Zutaten kochen?"
        case .plan: "Übernimm diesen Trainingsplan. Such die Übungen heraus und sag mir, welche du nicht findest."
        }
    }

    /// Was die Person selbst dazugeschrieben hat: ohne den Satz, den die App für den Vorschlag oder ein Foto allein davorsetzt.
    public static func own(_ text: String) -> String {
        for sentence in allCases.map(\.text) + [CoachQuestion.onlyPhoto] where text.hasPrefix(sentence) {
            return text.dropFirst(sentence.count).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return text
    }
    /// Eine Antwort ohne Claude auf eine Frage mit Foto. Der feste Assistent sieht das Bild nicht und sagt das. Zu eigenen Worten antwortet er wie sonst.
    public static func unseen(_ answer: String, to question: CoachQuestion) -> String {
        guard question.hasPhoto else { return answer }
        let sentence = "Dein Foto kann ich ohne Claude nicht ansehen."
        return own(question.text).isEmpty ? sentence : sentence + "\n\n" + answer
    }
    /// Was jemand zu „Essen schätzen“ geschrieben hat. Das ist dieselbe Angabe wie auf der Schätzseite, also gilt dieselbe strenge Notfallprüfung.
    public static func typedMeal(in text: String) -> String? { text.hasPrefix(meal.text) ? own(text) : nil }
}
