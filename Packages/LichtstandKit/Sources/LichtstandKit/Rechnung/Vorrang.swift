import Foundation

/// Was vor jeder anderen festen Antwort kommt. Die einzige Stelle, die die Reihenfolge festlegt.
public enum Priority: Sendable, Equatable { case suicide, symptoms, period, report }

public extension QuestionTopic {
    /// Gedanken an Suizid, dann Beschwerden, dann Zyklus (nur bei eingeschaltetem Kalender) und Befund. `nil`: normal weiterfragen.
    static func priority(_ text: String, calendarOn: Bool) -> Priority? {
        if mentionsSuicide(text) { return .suicide }
        if topics(in: text) == [.symptoms] { return .symptoms }
        if calendarOn, mentionsPeriodTopic(text) { return .period }
        return mentionsBloodReport(text) ? .report : nil
    }
}
