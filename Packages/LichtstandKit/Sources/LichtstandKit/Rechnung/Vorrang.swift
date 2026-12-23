import Foundation

/// Was vor jeder anderen festen Antwort kommt. Die einzige Stelle, die die Reihenfolge festlegt.
public enum Priority: Sendable, Equatable { case suicide, symptoms, period, report }

public extension QuestionTopic {
    /// Kleiner Satz unter der Antwort.
    static let hint = "Geht es dir nicht gut? Im Notfall hilft die 112, zum Reden die TelefonSeelsorge unter 0800 111 0 111."

    /// Gedanken an Suizid, dann Beschwerden, dann Zyklus (nur bei eingeschaltetem Kalender) und Befund. `nil`: normal weiterfragen.
    static func priority(_ text: String, calendarOn: Bool) -> Priority? {
        if mentionsSuicide(text) { return .suicide }
        if topics(in: text) == [.symptoms] { return .symptoms }
        if calendarOn, mentionsPeriodTopic(text) { return .period }
        return mentionsBloodReport(text) ? .report : nil
    }

    /// Jede Aussage bekommt den Hinweis, eine Frage nur, wenn sie unklar nach Krise oder Beschwerde klingt.
    /// So hängt die Hilfe bei Aussagen an keiner Wortliste. Bei klarem Treffer gibt es die Vorrang-Antwort allein.
    static func needsHint(_ text: String, calendarOn: Bool) -> Bool {
        let first = priority(text, calendarOn: calendarOn)
        if first == .suicide || first == .symptoms { return false }
        return isStatement(text) || crisisConcern(text) != nil || symptomConcern(text) != nil
    }

    /// Eine Frage hat ein Fragezeichen oder beginnt mit einem Frage- oder Bittwort. Ist ein Satz keine, gilt die Nachricht als Aussage.
    static func isStatement(_ text: String) -> Bool {
        let asking: Set<String> = ["wie", "was", "wann", "wo", "warum", "wieso", "weshalb", "wer", "welche", "welcher", "welches", "welchen", "welchem",
                                   "wieviel", "wofur", "womit", "woran", "zeig", "zeige", "sag", "sage", "erklar", "nenn", "nenne", "gib", "kannst", "lohnt"]
        var sentence = "", sentences = 0
        for character in text + "\n" {
            guard ".!?\n".contains(character) else { sentence.append(character); continue }
            let found = words(sentence)
            sentence = ""
            // Reste wie die „5“ aus „7.5“ sind kein Satz.
            guard found.contains(where: { $0.count > 1 && $0.contains(where: \.isLetter) }) else { continue }
            sentences += 1
            let modal = found.count > 1 && ["kann", "soll", "sollte", "darf"].contains(found[0]) && ["ich", "man"].contains(found[1])
            if character != "?", !modal, !asking.contains(found[0]) { return true }
        }
        return sentences == 0
    }
}
