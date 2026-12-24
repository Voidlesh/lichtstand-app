import Foundation

/// Übungen aus dem Katalog zählen in einer Frage als harmlos: „Wie mache ich Kniebeugen?“ braucht keine Notrufnummern.
/// Es zählt nur der ganze Name oder sein Anfang („Kniebeuge“ aus „Kniebeuge mit Langhantel“), nie ein einzelnes Wort daraus.
enum HarmlessExercises {
    /// Allein könnten diese Namen eine Beschwerde oder Krise meinen.
    private static let ambiguous: Set<String> = Set(QuestionTopic.words("""
        aushängen bein beinschlagen beine brücke drücken fallout fass fliegende reißen schlitten schwung sprung sprünge stange stoßen tiefsprung tragen
        """))
    /// „Brustdrücken“ ist eine Übung und ein Warnzeichen.
    private static let bodyParts = QuestionTopic.words("brust kopf stirn schulter nacken hals bauch rücken arm bein waden trizeps bizeps hüfte knie")

    private static let phrases: [String: [[String]]] = {
        let links = Set(QuestionTopic.words("mit am im an auf in vom von zum zur unter über aus nach für ohne gegen durch zwischen als hinter vor"))
        var found: Set<[String]> = []
        for exercise in ExerciseLibrary.all {
            let name = QuestionTopic.words(exercise.name)
            for phrase in [name, Array(name.prefix { !links.contains($0) })] where isClear(phrase) { found.insert(phrase) }
        }
        return Dictionary(grouping: found) { $0[0] }.mapValues { $0.sorted { $0.count > $1.count } }
    }()

    private static func isClear(_ phrase: [String]) -> Bool {
        guard let first = phrase.first else { return false }
        if phrase.contains(where: { word in word.hasSuffix("drucken") && bodyParts.contains { word.hasPrefix($0) } }) { return false }
        guard phrase.count == 1 else { return !phrase.allSatisfy { ambiguous.contains($0) || bodyParts.contains($0) } }
        return !ambiguous.contains(first) && !bodyParts.contains(first)
    }

    /// Ohne die genannten Übungen. Am letzten Wort darf eine Mehrzahlendung stehen.
    static func removed(from words: [String]) -> [String] {
        var rest: [String] = [], at = 0
        while at < words.count {
            guard let length = match(words, at) else { rest.append(words[at]); at += 1; continue }
            at += length
        }
        // „mache“ allein trägt auch „Ich mache Schluss“, die ganze Frage nach einer Übung nicht.
        if rest.count < words.count, rest.starts(with: ["wie", "mache", "ich"]) { rest.removeFirst(3) }
        return rest
    }

    private static let endings = ["", "n", "s", "e", "en", "es"]

    private static func match(_ words: [String], _ at: Int) -> Int? {
        // Bei einem Namen aus einem Wort steht die Endung schon am ersten Wort.
        let starts = endings.filter { words[at].hasSuffix($0) }.compactMap { phrases[String(words[at].dropLast($0.count))] }
        return starts.joined().filter { fits($0, words, at) }.map(\.count).max()
    }

    private static func fits(_ phrase: [String], _ words: [String], _ at: Int) -> Bool {
        guard at + phrase.count <= words.count, words[at..<at + phrase.count - 1].elementsEqual(phrase.dropLast()) else { return false }
        let last = words[at + phrase.count - 1], end = phrase[phrase.count - 1]
        return endings.contains { last == end + $0 }
    }
}
