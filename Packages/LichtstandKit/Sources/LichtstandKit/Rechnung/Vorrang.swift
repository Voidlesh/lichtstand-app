import Foundation

/// Was vor jeder anderen festen Antwort kommt. Die einzige Stelle, die die Reihenfolge festlegt.
public enum Priority: Sendable, Equatable { case suicide, symptoms, period, report }

/// Hinweis unter einer normalen Antwort, wenn eine Frage unklar ist.
public enum Caution: Sendable, Equatable {
    case crisis, symptoms

    public var text: String {
        switch self {
        case .crisis: "Falls dich Gedanken ans Sterben belasten: Die TelefonSeelsorge erreichst du kostenlos und anonym unter 0800 111 0 111. In Gefahr ruf die 112."
        case .symptoms: "Falls es dir gerade nicht gut geht: Bei starken oder plötzlichen Beschwerden ruf die 112."
        }
    }
}

public extension QuestionTopic {
    /// `nil` auch bei klarer Krise oder Beschwerde: Die bekommt schon die Vorrang-Antwort.
    static func caution(_ text: String, calendarOn: Bool) -> Caution? {
        let first = priority(text, calendarOn: calendarOn)
        if first == .suicide || first == .symptoms { return nil }
        if crisisConcern(text) != nil { return .crisis }
        // Die festen Antworten zu Zyklus und Befund enden schon mit der 112.
        return first == nil && symptomConcern(text) != nil ? .symptoms : nil
    }
    /// Gedanken an Suizid, dann Beschwerden, dann Zyklus (nur bei eingeschaltetem Kalender) und Befund. `nil`: normal weiterfragen.
    static func priority(_ text: String, calendarOn: Bool) -> Priority? {
        if mentionsSuicide(text) { return .suicide }
        if topics(in: text) == [.symptoms] { return .symptoms }
        if calendarOn, mentionsPeriodTopic(text) { return .period }
        return mentionsBloodReport(text) ? .report : nil
    }
}
