import Foundation

/// Was an Claude geht, in den Worten der Zustimmung. Ein Test ordnet jeden Block einer fertigen Anfrage einem dieser Fälle zu.
/// Kommt etwas dazu, braucht es hier einen Satz und in `ServerZugang` eine neue Nummer für die Zustimmung.
public enum SharedWithClaude: Sendable, CaseIterable {
    private static let period = "in der Regel nach 30 Tagen"
    /// Wie lange Anthropic etwas behält. Die einzige Quelle dafür, damit sich zwei Seiten nie widersprechen.
    public static let deletion = "Anthropic löscht die Nachrichten \(period)."
    /// Für die Zustimmung, mit der Ausnahme.
    public static let deletionInFull = "Anthropic löscht sie \(period), nur bei einem Verstoß gegen die Nutzungsregeln später."

    case talk, day, page, reads, person, memory, photo, food, research, checkIns, cards

    public var text: String {
        switch self {
        case .talk: "deine Frage und das laufende Gespräch, auch ob du einen Vorschlag übernimmst"
        case .day: "eine Übersicht deines heutigen Tages mit Uhrzeit, z. B. Schlaf mit Beginn und Ende, Erholung, Training und Journal"
        case .page: "welche Seite du zuletzt offen hattest"
        case .reads: "weitere Werte, auch von früheren Tagen, die der Assistent für deine Frage liest, und wie viele Journal-Einträge du nicht freigegeben hast"
        case .person: "dein Alter und Geschlecht"
        case .memory: "was der Assistent sich über dich merkt, und dein Wunsch, wie er mit dir reden soll"
        case .photo: "Fotos, die du im Gespräch anhängst, z. B. von Essen, einer Speisekarte oder einem Trainingsplan"
        case .food: "Beschreibungen und Fotos von Essen, die du schätzen lässt"
        case .research: "Fragen für die Suche im Netz, jede erst, wenn du „Suchen“ antippst"
        case .checkIns: "die Aufgabe eines Check-ins, bei jedem Öffnen neu, zusammen mit denselben Angaben wie bei einer Frage, und Namen, Zeiten und Aufgaben aller Check-ins, wenn der Assistent sie nachliest"
        case .cards: "falls du „Karten vom Assistenten“ einschaltest: höchstens zweimal am Tag dein heutiger Tag und Mittelwerte der letzten Wochen, auch ohne dass du etwas fragst"
        }
    }
}
