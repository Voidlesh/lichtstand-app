import LichtstandKit

// Was der Assistent bei eingeschaltetem Zykluskalender zusätzlich beachtet. Ist er aus, antwortet er wie ohne.
// Liegt hier, weil außerhalb des Zyklusbereichs nichts davon stehen darf (`Scripts/pruefe.sh`). Gibt nur feste Sätze heraus.
extension RegelCoach {
    /// Kommt vor jeder anderen festen Antwort: erst Beschwerden, dann Fragen zum Zyklus.
    static func priorityAnswer(_ text: String, model: AppModel) -> RegelAntwort? {
        guard model.data.settings.cycle.isOn else { return nil }
        // Unsere eigenen Hinweistexte in einer Rückfrage sind nichts, was die Nutzerin selbst geschrieben hat.
        var typed = text
        let hints = model.output.days.values.flatMap(\.briefings) + [model.todayTrainingHint].compactMap { $0 }
        for hint in hints { typed = typed.replacingOccurrences(of: hint.title, with: "").replacingOccurrences(of: hint.text, with: "") }
        switch QuestionTopic.cyclePriority(typed) {
        case .symptoms: return RegelAntwort(text: symptoms)
        case .period: return RegelAntwort(text: "Zyklusdaten bekomme ich nicht. Schau dafür in den Zykluskalender in der App. Zu Fruchtbarkeit, Verhütung oder Schwangerschaft sage ich nichts und nenne keine sicheren Tage, frag dazu in einer Arztpraxis.")
        case nil: return nil
        }
    }

    /// Zeile für das Sprachmodell, `nil` bei ausgeschaltetem Zyklus.
    static func extraRule(_ model: AppModel) -> String? {
        model.data.settings.cycle.isOn ? "Zusätzliche Regel: Zyklusdaten bekommst du nicht. Fragt jemand danach, sag das und verweise auf den Zykluskalender in der App. Sag nichts zu Fruchtbarkeit, Verhütung oder Schwangerschaft und nenne keine sicheren Tage, rate dafür zur Arztpraxis. Bei Beschwerden geht der Rat zu ärztlicher Hilfe oder zum Notruf 112 allem anderen vor." : nil
    }
}
