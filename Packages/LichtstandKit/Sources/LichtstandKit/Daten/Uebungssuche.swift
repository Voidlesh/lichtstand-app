import Foundation

/// Übungen mit demselben Anfangsbuchstaben, für die ungefilterte Liste.
public struct ExerciseSection: Identifiable, Sendable {
    public let id: String
    public let exercises: [Exercise]
}

/// Suche und Filter über Übungen. Der Suchtext jeder Übung wird nur einmal vorbereitet, damit Tippen nicht ruckelt.
public struct ExerciseSearch: Sendable {
    private struct Entry: Sendable {
        let exercise: Exercise
        /// Name, Haupt- und Nebenmuskeln, Gerät und englische Wörter aus der ID, siehe `ExerciseSearch.prepare`.
        let name: String, primary: String, secondary: String, equipment: String, english: String

        init(_ exercise: Exercise) {
            self.exercise = exercise
            name = ExerciseSearch.prepare(exercise.name)
            primary = ExerciseSearch.prepare(exercise.primary.map(\.name).joined(separator: " "))
            secondary = ExerciseSearch.prepare(exercise.secondary.map(\.name).joined(separator: " "))
            equipment = ExerciseSearch.prepare(exercise.equipment.name)
            // Eigene Übungen haben eine zufällige ID, die niemand sucht.
            english = exercise.id.hasPrefix("eigen-") ? "" : ExerciseSearch.prepare(exercise.id)
        }

        /// Je kleiner, desto besser: 1 Wortanfang im Namen, 2 Haupt-, 3 Nebenmuskel, 4 mitten im Namen,
        /// 5 Gerät, 6 englische Bezeichnung, 7 mitten in Muskel oder Bezeichnung, `nil` nirgends.
        func rank(_ spellings: [String]) -> Int? {
            if begins(name, spellings) { return 1 }
            if begins(primary, spellings) { return 2 }
            if begins(secondary, spellings) { return 3 }
            // Ein oder zwei Buchstaben (L-Sitz, SZ) gelten nur am Wortanfang, sonst trifft fast alles.
            let long = spellings.filter { $0.count > 2 }
            if contains(name, long) { return 4 }
            // Auch mitten im Wort: „band“ meint das Widerstandsband.
            if begins(equipment, spellings) || contains(equipment, long) { return 5 }
            if begins(english, spellings) { return 6 }
            if contains(primary, long) || contains(secondary, long) || contains(english, long) { return 7 }
            return nil
        }

        private func begins(_ text: String, _ spellings: [String]) -> Bool { contains(text, spellings.map { " " + $0 }) }
        private func contains(_ text: String, _ parts: [String]) -> Bool { parts.contains { text.range(of: $0, options: .literal) != nil } }
    }

    private static let library: [Entry] = ExerciseLibrary.all.map(Entry.init).sorted(by: alphabetical)

    private let entries: [Entry]

    public init(custom: [Exercise] = []) {
        var all = Self.library
        for entry in custom.map(Entry.init) {
            all.insert(entry, at: all.firstIndex { Self.alphabetical(entry, $0) } ?? all.endIndex)
        }
        entries = all
    }

    /// Alphabetisch; bei Suchbegriff zuerst Treffer am Namensanfang, danach nach `Entry.rank` des schwächsten Worts.
    public func matches(_ query: String = "", muscle: Muscle? = nil, equipment: Equipment? = nil) -> [Exercise] {
        let typed = Self.words(query)
        // Nur Zeichen wie „-“ oder ein Bildzeichen: das ist eine Suche ohne Treffer, keine leere Suche.
        if typed.isEmpty, !query.allSatisfy(\.isWhitespace) { return [] }
        let variants = Self.variants(typed).map { words in
            let spellings = words.map(Self.spellings)
            // Für den Namensanfang jede Kombination dieser Schreibweisen, sonst stünde „Klimmzüge“ nicht beim „Klimmzug“.
            let starts = words.isEmpty ? [] : spellings.reduce([" "]) { starts, next in starts.flatMap { start in next.map { start + $0 } } }
            return (spellings: spellings, starts: starts)
        }
        var ranked: [[Exercise]] = Array(repeating: [], count: 8)
        for entry in entries {
            let exercise = entry.exercise
            if let muscle, !exercise.primary.contains(muscle), !exercise.secondary.contains(muscle) { continue }
            if let equipment, exercise.equipment != equipment { continue }
            var best: Int?
            for variant in variants {
                var rank = 0
                var found = true
                for word in variant.spellings {
                    guard let next = entry.rank(word) else { found = false; break }
                    rank = max(rank, next)
                }
                guard found else { continue }
                if variant.starts.contains(where: { entry.name.hasPrefix($0) }) { rank = 0 }
                best = min(rank, best ?? rank)
            }
            if let best { ranked[best].append(exercise) }
        }
        return ranked.flatMap { $0 }
    }

    /// Teilt eine alphabetische Liste nach Anfangsbuchstaben; Umlaute zählen zum Grundbuchstaben.
    public static func sections(_ exercises: [Exercise]) -> [ExerciseSection] {
        var letters: [String] = [], groups: [String: [Exercise]] = [:]
        for exercise in exercises {
            let first = words(exercise.name).first?.first
            let letter = first.map { $0.isLetter ? $0.uppercased() : "#" } ?? "#"
            if groups[letter] == nil { letters.append(letter) }
            groups[letter, default: []].append(exercise)
        }
        return letters.map { ExerciseSection(id: $0, exercises: groups[$0] ?? []) }
    }

    private static func alphabetical(_ a: Entry, _ b: Entry) -> Bool { a.exercise.name.localizedStandardCompare(b.exercise.name) == .orderedAscending }

    /// Klein, ohne Umlautpunkte und an allem getrennt, was weder Buchstabe noch Ziffer ist.
    private static func words(_ text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "de_DE")).replacingOccurrences(of: "ß", with: "ss")
            .split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    /// Ab jedem Wort alle folgenden ohne Trennzeichen: „Sit-up mit Ball“ → „ situpmitball upmitball mitball ball“.
    /// So findet „ x“ jeden Wortanfang, auch über Trennzeichen hinweg („situp“, „pullup“, „trapbar“).
    private static func prepare(_ text: String) -> String {
        let words = words(text)
        return words.indices.map { " " + words[$0...].joined() }.joined()
    }

    /// Gängige Zweitnamen, zusätzlich zur Eingabe gesucht.
    private static let aliases = [
        (["hyperextension"], ["ruckenstrecker"]), (["hyperextensions"], ["ruckenstrecker"]),
        (["military", "press"], ["schulterdrucken", "im", "stand"]), (["hex", "bar"], ["trap", "bar"]),
        (["quadrizeps"], ["oberschenkel", "vorn"]), (["latziehen"], ["latzug"]),
    ]

    private static func variants(_ words: [String]) -> [[String]] {
        var all = [words]
        for (name, other) in aliases where words.count >= name.count {
            for start in 0...(words.count - name.count) where Array(words[start..<start + name.count]) == name {
                all.append(Array(words[..<start]) + other + Array(words[(start + name.count)...]))
            }
        }
        return all
    }

    /// Auch ohne Umlauttaste (`ruecken`).
    private static func plain(_ word: String) -> String {
        word.replacingOccurrences(of: "ae", with: "a").replacingOccurrences(of: "oe", with: "o").replacingOccurrences(of: "ue", with: "u")
    }

    /// Umlaut-Schreibweise, Studiokürzel für die Hanteln und die Einzahl zu üblichen Mehrzahlen.
    private static func spellings(_ word: String) -> [String] {
        switch word {
        case "kh": return [word, "kurzhantel"]
        case "lh": return [word, "langhantel"]
        // Aus „Sit-ups“ wird das Wort „ups“, zu kurz für die Regel unten.
        case "ups": return [word, "up"]
        default:
            var all = [word]
            if plain(word) != word { all.append(plain(word)) }
            for base in all {
                // Zwei Buchstaben fallen nur bei langen Stämmen weg: aus „Rücken“ darf nicht „ruck“ (rückwärts) werden.
                for (ending, rest) in [("en", 5), ("es", 5), ("e", 4), ("n", 4), ("s", 3)] where base.hasSuffix(ending) && base.count - ending.count >= rest {
                    all.append(String(base.dropLast(ending.count)))
                }
            }
            return all
        }
    }
}
