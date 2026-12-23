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

    /// Der eine Weg zu einer Antwort, gleich welcher Anbieter: Vorrangfälle beantwortet `app`, erst alles andere geht an `coach`.
    /// Beide bekommen den Hinweis, den die App darunter setzt. `typed` ist `nil`, wenn niemand etwas selbst geschrieben hat.
    static func route(_ typed: String?, calendarOn: Bool, app: (Priority, String?) -> Void, coach: (String?) -> Void) {
        let note = typed.flatMap { needsHint($0, calendarOn: calendarOn) ? hint : nil }
        if let first = typed.flatMap({ priority($0, calendarOn: calendarOn) }) { app(first, note) } else { coach(note) }
    }

    /// Alles außer einer reinen Frage bekommt den Hinweis, eine Frage auch dann, wenn sie unklar nach Krise oder Beschwerde klingt.
    /// Bei klarem Treffer gibt es die Vorrang-Antwort allein.
    static func needsHint(_ text: String, calendarOn: Bool) -> Bool {
        let first = priority(text, calendarOn: calendarOn)
        if first == .suicide || first == .symptoms { return false }
        return !isPureQuestion(text) || crisisConcern(text) != nil || symptomConcern(text) != nil
    }

    /// Beschrieben wird nur die reine Frage, nie die Aussage. Im Zweifel ist es keine.
    static func isPureQuestion(_ text: String) -> Bool {
        if hasOwnValue(text) { return false }
        let pieces = joiningDigits(text).replacingOccurrences(of: " - ", with: "\n")
            .split { ".!?,;:–—\n".contains($0) }.map { words(String($0)) }.filter { !$0.isEmpty }
        guard !pieces.isEmpty, text.contains("?") || isShortWithoutMark(Array(pieces.joined())) else { return false }
        if pieces.count == 1, text.contains("?"), isShortTopicQuestion(text, pieces[0]) { return true }
        return pieces.enumerated().allSatisfy { index, piece in
            let rest = Array(piece.drop { ["und", "oder", "aber", "bitte"].contains($0) })
            guard let first = rest.first else { return true }
            // „…, wenn die Luft trocken ist?“: ein angehängter Nebensatz, in dem niemand von sich spricht.
            if first == "wenn", index > 0 { return !rest.contains(where: speaksOfSelf) }
            if askingWords.contains(first) { return true }
            return rest.count > 1 && verbs.contains(first) && subjects.contains(rest[1])
        }
    }

    /// Ohne Fragezeichen nur kurz und höchstens ein „ich“. „mein“ oder „mir“ („warum ist mir so schlecht“) zählen nur nach einem Bittwort.
    private static func isShortWithoutMark(_ found: [String]) -> Bool {
        guard found.count <= 8, found.filter({ $0 == "ich" }).count <= 1 else { return false }
        return ["zeig", "zeige", "sag", "sage", "gib", "nenn", "nenne", "erklar", "erklare"].contains(found[0])
            || !found.contains { $0 == "mir" || $0 == "mich" || $0.hasPrefix("mein") }
    }

    /// Eine Zahl, die weder Zeitangabe noch Ziel ist: „Mein Puls ist 180“, nicht „letzte 7 Tage“ oder „10.000 Schritte“.
    static func hasOwnValue(_ text: String) -> Bool {
        let found = words(joiningDigits(text))
        let units: Set<String> = ["tag", "tage", "tagen", "stunde", "stunden", "minute", "minuten", "min", "woche", "wochen", "monat", "monate",
                                  "monaten", "jahr", "jahre", "jahren", "uhr", "schritt", "schritte", "schritten", "km", "kilometer", "mal"]
        let spans: Set<String> = ["letzte", "letzten", "letzter", "um"]
        return found.indices.contains { index in
            guard Int(found[index]) != nil else { return false }
            if index + 1 < found.count, units.contains(found[index + 1]) { return false }
            return !(index > 0 && spans.contains(found[index - 1]))
        }
    }

    /// „7,5“ und „10.000“ sind eine Zahl, kein Satzende.
    private static func joiningDigits(_ text: String) -> String {
        text.replacingOccurrences(of: "(?<=[0-9])[.,](?=[0-9])", with: "", options: .regularExpression)
    }

    /// „Eisen stemmen heute?“, „Stolperfallen beim Abnehmen?“: eine kurze Frage zu Essen oder Gewicht, in der niemand von sich spricht.
    private static func isShortTopicQuestion(_ text: String, _ piece: [String]) -> Bool {
        let food: Set<QuestionTopic> = [.nutrition, .water, .caffeine, .weight]
        return piece.count <= 6 && !piece.contains(where: speaksOfSelf) && topics(in: text).contains(where: food.contains)
    }

    private static func speaksOfSelf(_ word: String) -> Bool { ["ich", "mir", "mich"].contains(word) || word.hasPrefix("mein") }

    private static var askingWords: Set<String> {
        ["wie", "was", "wann", "wo", "warum", "wieso", "weshalb", "wer", "welche", "welcher", "welches", "welchen", "welchem", "wieviel",
         "wofur", "womit", "woran", "wozu", "wohin", "zeig", "zeige", "sag", "sage", "erklar", "erklare", "nenn", "nenne", "gib", "kannst"]
    }
    private static var verbs: Set<String> {
        ["ist", "sind", "war", "waren", "bin", "bist", "habe", "hab", "hast", "hatte", "hatten", "kann", "soll", "sollte", "darf", "muss",
         "wird", "werde", "wurde", "mache", "macht", "gibt", "geht", "sieht", "steht", "hilft", "lohnt", "bringt", "reicht", "schaffe",
         "brauche", "esse", "trinke", "schlafe", "trainiere", "laufe", "wiege"]
    }
    private static var subjects: Set<String> {
        ["ich", "du", "man", "das", "der", "die", "es", "ein", "eine", "mein", "meine", "meinem", "meinen", "meiner", "sich"]
    }
}
