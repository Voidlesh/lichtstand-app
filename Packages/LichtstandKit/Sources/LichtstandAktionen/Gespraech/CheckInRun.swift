import Foundation
import LichtstandKit

/// Der Lauf eines Check-ins: ein eigenes Gespräch, dessen erste Frage die Aufgabe ist. Danach gelten die normalen Regeln.
enum CheckInRun {
    /// Steht vor der Aufgabe, wörtlich wie in `Vertrag/beispiele/anfrage-check-in.json`.
    static let lead = "[Check-in: Diese Aufgabe hat sich die Person für jetzt vorgenommen. In dieser Antwort ändert die App nichts. Passt eine Änderung, schlag sie in Worten vor und frag, ob du sie machen sollst.]"
    /// Später geöffnet: „Mein Tag“ und „meine Woche“ meinen dann den Termin, der Stand davor ist aber der von heute.
    static func lead(_ term: CheckIn.Term, today: DayKey) -> String {
        guard term.day < today else { return lead }
        let day = term.day, date = Format.weekday(day.weekday) + String(format: ", %02d.%02d.%04d, %02d:%02d Uhr", day.day, day.month, day.year, term.hour, term.minute)
        return "\(late)\(date) vorgenommen und öffnet sie erst jetzt. Bezieh sie auf diesen Termin: „Heute“, „diese Woche“ und „dieser Monat“ in der Aufgabe meinen dessen Tag, Woche und Monat. "
            + "Der Stand und die Übersicht davor sind von heute, lies die Werte für den Termin zuerst nach. \(rules)"
    }
    private static let late = "[Check-in: Diese Aufgabe hat sich die Person für ", rules = String(lead.drop { $0 != "." }.dropFirst(2))
    /// Einer der beiden Sätze davor.
    static func isLead(_ text: String) -> Bool { text == lead || text.hasPrefix(late) && text.hasSuffix(rules) }
    static let changesNothing = ActionFailure.conflict(.init("In einem Check-in ändert die App nichts, schlag es in Worten vor und frag, ob du es machen sollst.", user: "In einem Check-in ändert die App von sich aus nichts. Möchtest du es, schreib es darunter."))
    /// In vertraulichen Gesprächen: Was dort entsteht, bliebe sonst dauerhaft.
    static let isClosed = ActionFailure.conflict(.init("Dieses Gespräch ist vertraulich, hier legt die App keine Check-ins an und löscht keine. Sag das kurz.", user: "In vertraulichen Gesprächen ändere ich keine Check-ins. Das geht in den Einstellungen unter „Check-ins“."))
}
