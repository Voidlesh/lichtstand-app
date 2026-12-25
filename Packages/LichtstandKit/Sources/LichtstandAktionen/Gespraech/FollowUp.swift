import Foundation
import LichtstandKit

/// Anschlussfragen nach einer Antwort: eine feste Tabelle nach der zuletzt benutzten Aktion, ohne Anfrage an ein Modell.
/// Nur harmlose Wörter, sonst stünde unter der eigenen Frage der App der Hinweis mit den Notrufnummern.
public enum FollowUp {
    public static let most = 3

    /// `asked`: was in diesem Gespräch schon gefragt wurde.
    public static func questions(after reply: ChatReply, changes: [ChangeRecord], asked: [String]) -> [String] {
        guard reply.state == .done else { return [] }
        let used = reply.parts.compactMap { part -> String? in
            switch part {
            case .read(let read): read.isFailed ? nil : read.actionID
            case .change(let id): changes.first { $0.id == id }?.actionID
            case .chart: "show_chart"
            case .text, .research: nil
            }
        }
        return used.last.map { Array(questions(after: $0).filter { !asked.contains($0) }.prefix(most)) } ?? []
    }

    static func questions(after actionID: String) -> [String] {
        switch actionID {
        case "get_overview": ["Was soll ich heute trainieren?", "Was hat sich diese Woche verbessert?", "Wie fit bin ich aktuell?"]
        case "get_sleep": ["Zeige den Verlauf als Diagramm", "Was verbessert meinen Schlaf?", "Wie viel Schlaf ist normal?"]
        case "get_recovery": ["Was beeinflusst meine Erholung?", "Zeige meine HRV als Diagramm", "Was soll ich heute trainieren?"]
        case "get_load": ["Zeige meine Belastung als Diagramm", "Wie fit bin ich aktuell?", "Was soll ich morgen trainieren?"]
        case "get_stress": ["Zeige den Verlauf als Diagramm", "Wie war das gestern?", "Was gibt Energie?"]
        case "get_vitals": ["Sind meine Werte normal?", "Zeige den Ruhepuls als Diagramm", "Womit steht das im Zusammenhang?"]
        case "get_nutrition", "log_meal": ["Wie viel Protein soll ich heute essen?", "Was soll ich heute Abend essen?", "Wie war das diese Woche?"]
        case "get_body_age": ["Was verbessert die Werte?", "Was beeinflusst die Werte?"]
        case "get_workouts", "log_workout": ["Was soll ich morgen trainieren?", "Wie fit bin ich aktuell?", "Zeige meine Fortschritte"]
        case "get_strength": ["Welche Übung hat sich verbessert?", "Was soll ich heute trainieren?"]
        case "get_plans", "save_routine", "create_plan", "change_plan", "set_plan_status": ["Was steht diese Woche an?", "Was steht heute an?"]
        case "search_exercises": ["Welche Übung ist für heute gut?"]
        case "get_journal": ["Was verbessert meine Erholung?", "Was verbessert meinen Schlaf?"]
        case "show_chart": ["Wie war das diese Woche?", "Was beeinflusst die Werte?"]
        case "get_calendar": ["Was steht diese Woche an?", "Was soll ich morgen trainieren?"]
        case "get_check_ins": ["Wie war das diese Woche?"]
        case "log_drink": ["Wie viel Wasser soll ich heute trinken?"]
        // Nach Journal, Rücknahme und Gedächtnis gibt es nichts, was naheliegt, nach einem Vorschlag zur Suche liegt die Karte vor.
        default: []
        }
    }
}
