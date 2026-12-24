import LichtstandKit

// Feste Antworten bei eingeschaltetem Zykluskalender. Bekommt nur den Text und „an oder aus“, nie das Datenmodell.
extension RegelCoach {
    /// Kommt vor jeder anderen festen Antwort: erst Beschwerden, dann Fragen zum Zyklus. `nil`: wie ohne Zyklus.
    static func priorityAnswer(_ typed: String, isOn: Bool) -> RegelAntwort? {
        guard isOn else { return nil }
        switch QuestionTopic.cyclePriority(typed) {
        case .symptoms: return RegelAntwort(text: symptoms)
        case .period: return RegelAntwort(text: CyclePriority.periodAnswer)
        case nil: return nil
        }
    }
}
