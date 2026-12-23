import Foundation

/// Übungen mit demselben Anfangsbuchstaben, für die ungefilterte Liste.
public struct ExerciseSection: Identifiable, Sendable {
    public let id: String
    public let exercises: [Exercise]
}

/// Suche und Filter über Übungen. Der Suchtext jeder Übung wird nur einmal vorbereitet, damit Tippen nicht ruckelt.
public struct ExerciseSearch: Sendable {
    /// Ein Text in zwei Formen. `starts`: ab jedem Wort alle folgenden ohne Trennzeichen, so findet „ x“ jeden Wortanfang
    /// auch über Trennzeichen hinweg („situp“, „trapbar“). `spaced`: die Wörter getrennt, für Treffer mitten in einem Wort.
    private struct Text: Sendable {
        let words: [String], packed: String, starts: String, spaced: String

        init(_ text: String) {
            let words = ExerciseSearch.words(text)
            self.words = words
            packed = words.joined()
            // „Bizepscurl“ und „Hammercurl“ sind Curls: „curl“ zählt dort als Wortanfang.
            let parts = words.flatMap { word in word.hasSuffix("curl") && word.count >= 7 ? [String(word.dropLast(4)), "curl"] : [word] }
            starts = parts.indices.map { " " + parts[$0...].joined() }.joined()
            spaced = parts.joined(separator: " ")
        }

        func begins(_ spellings: [String]) -> Bool { spellings.contains { starts.range(of: " " + $0, options: .literal) != nil } }
        /// Mitten im Wort, erst ab `length` Buchstaben, sonst trifft ein Kürzel fast alles.
        func contains(_ spellings: [String], from length: Int) -> Bool { spellings.contains { $0.count >= length && spaced.range(of: $0, options: .literal) != nil } }
    }

    private struct Entry: Sendable {
        let exercise: Exercise
        let name: Text, primary: Text, secondary: Text, equipment: Text, english: Text
        let letter: String

        init(_ exercise: Exercise) {
            self.exercise = exercise
            name = Text(exercise.name)
            primary = Text(exercise.primary.map(\.name).joined(separator: " "))
            secondary = Text(exercise.secondary.map(\.name).joined(separator: " "))
            equipment = Text(exercise.equipment.name)
            // Eigene Übungen haben eine zufällige ID, die niemand sucht.
            english = Text(exercise.id.hasPrefix("eigen-") ? "" : exercise.id)
            letter = name.words.first?.first.map { $0.isLetter ? $0.uppercased() : "#" } ?? "#"
        }

        /// Je kleiner, desto besser: erst alle Wortanfänge (Name, Muskel, Gerät, ID), zuletzt Treffer mitten im Wort.
        func rank(_ spellings: [String]) -> Int? {
            if name.begins(spellings) { return 4 }
            if primary.begins(spellings) { return 5 }
            if secondary.begins(spellings) { return 6 }
            if equipment.begins(spellings) { return 7 }
            if english.begins(spellings) { return 8 }
            if name.contains(spellings, from: 3) { return 9 }
            if equipment.contains(spellings, from: 4) { return 10 }
            if primary.contains(spellings, from: 4) || secondary.contains(spellings, from: 4) || english.contains(spellings, from: 4) { return 11 }
            return nil
        }

        /// Rang für die ganze Eingabe: 0 genau der Name, 1 bis 3 Name oder ID am Stück, sonst das schwächste Wort.
        func rank(of query: Query) -> Int? {
            if query.words == name.words { return 0 }
            var worst = 4
            for word in query.spellings {
                guard let next = rank(word) else { return nil }
                worst = max(worst, next)
            }
            let ends = Self.ends(of: name.packed, query.spellings)
            if ends.contains(name.packed.utf8.count) { return 1 }
            if Self.ends(of: english.packed, query.spellings).contains(english.packed.utf8.count) { return 2 }
            return ends.isEmpty ? worst : 3
        }

        /// Stellen, an denen `text` steht, wenn er vorn mit den Wörtern der Eingabe in irgendeiner Schreibweise beginnt.
        private static func ends(of text: String, _ spellings: [[String]]) -> Set<Int> {
            let bytes = Array(text.utf8)
            var ends: Set<Int> = spellings.isEmpty ? [] : [0]
            for word in spellings {
                ends = Set(ends.flatMap { start in word.compactMap { bytes[start...].starts(with: $0.utf8) ? start + $0.utf8.count : nil } })
                if ends.isEmpty { break }
            }
            return ends
        }
    }

    private struct Query {
        let words: [String], spellings: [[String]]
        init(_ words: [String]) { self.words = words; spellings = words.map(ExerciseSearch.spellings) }
    }

    private static let library: [Entry] = ExerciseLibrary.all.map(Entry.init).sorted(by: alphabetical)
    private static let libraryLetters = letters(of: library)

    private static func letters(of entries: [Entry]) -> [String: String] {
        Dictionary(entries.map { ($0.exercise.id, $0.letter) }, uniquingKeysWith: { first, _ in first })
    }

    private let entries: [Entry]
    private let letters: [String: String]

    public init(custom: [Exercise] = []) {
        var all = Self.library
        for entry in custom.map(Entry.init) {
            all.insert(entry, at: all.firstIndex { Self.alphabetical(entry, $0) } ?? all.endIndex)
        }
        entries = all
        // Ohne eigene Übungen nichts neu bauen: Die Ansicht legt bei jedem Aufbau einen Startwert an.
        letters = custom.isEmpty ? Self.libraryLetters : Self.letters(of: all)
    }

    /// Alphabetisch; bei Suchbegriff der genaue Name zuerst, dann Wortanfänge, Treffer mitten im Wort zuletzt.
    public func matches(_ query: String = "", muscle: Muscle? = nil, equipment: Equipment? = nil) -> [Exercise] {
        let typed = Self.words(query)
        let pool = entries.filter { entry in
            (muscle.map { entry.exercise.primary.contains($0) || entry.exercise.secondary.contains($0) } ?? true)
                && (equipment.map { entry.exercise.equipment == $0 } ?? true)
        }
        // Nur Zeichen wie „-“ oder ein Bildzeichen: das ist eine Suche ohne Treffer, keine leere Suche.
        if typed.isEmpty { return query.allSatisfy(\.isWhitespace) ? pool.map(\.exercise) : [] }
        let variants = Self.variants(typed).map(Query.init)
        // Meint die ganze Eingabe eine Muskelgruppe, stehen deren Übungen oben („Bauch“ ist nicht „bäuchlings“).
        let group = Self.muscleGroups[typed.joined(separator: " ")] ?? []
        var ranked: [(rank: Int, index: Int)] = []
        for (index, entry) in pool.enumerated() {
            // Die Eingabe selbst geht bei gleichem Rang vor ihren Zweitnamen.
            var best = variants.enumerated().compactMap { number, variant in entry.rank(of: variant).map { $0 * 2 + min(number, 1) } }.min()
            if !group.isEmpty, best != 0 {
                if entry.exercise.primary.contains(where: group.contains) { best = variants.contains { entry.name.begins($0.spellings.first ?? []) } ? 1 : 2 }
                else if entry.exercise.secondary.contains(where: group.contains) { best = 3 }
                else { best = best.map { $0 + 4 } }
            }
            if let best { ranked.append((best, index)) }
        }
        if ranked.isEmpty { return Self.similar(typed, in: pool) }
        return ranked.sorted { ($0.rank, $0.index) < ($1.rank, $1.index) }.map { pool[$0.index].exercise }
    }

    /// Nur wenn sonst nichts passt: ein Tippfehler je langem Wort („Bankdrüken“), Treffer am Namensanfang zuerst.
    private static func similar(_ words: [String], in pool: [Entry]) -> [Exercise] {
        guard words.contains(where: { $0.count >= 6 }) else { return [] }
        let found = pool.filter { entry in
            let starts = entry.name.starts.split(separator: " ")
            return words.allSatisfy { word in word.count >= 6 ? starts.contains { nearly(word, $0) } : entry.name.begins([word]) }
        }
        let first = found.filter { entry in words.first.map { nearly($0, entry.name.packed[...]) } ?? false }
        let rest = found.filter { entry in !first.contains { $0.exercise.id == entry.exercise.id } }
        return (first + rest).map(\.exercise)
    }

    /// Beginnt `text` wie `word`, mit gleichem ersten Buchstaben und höchstens einem falschen, fehlenden oder zusätzlichen?
    private static func nearly(_ word: String, _ text: Substring) -> Bool {
        let pattern = Array(word.utf8)
        guard text.utf8.first == pattern.first else { return false }
        var column = Array(0...pattern.count)
        for byte in text.utf8.prefix(pattern.count + 1) {
            var corner = column[0]
            column[0] += 1
            for i in 1...pattern.count {
                let next = min(corner + (pattern[i - 1] == byte ? 0 : 1), column[i] + 1, column[i - 1] + 1)
                corner = column[i]; column[i] = next
            }
            if column[pattern.count] <= 1 { return true }
        }
        return false
    }

    /// Teilt eine alphabetische Liste nach Anfangsbuchstaben; Umlaute zählen zum Grundbuchstaben.
    public func sections(_ exercises: [Exercise]) -> [ExerciseSection] {
        var order: [String] = [], groups: [String: [Exercise]] = [:]
        for exercise in exercises {
            let letter = letters[exercise.id] ?? "#"
            if groups[letter] == nil { order.append(letter) }
            groups[letter, default: []].append(exercise)
        }
        return order.map { ExerciseSection(id: $0, exercises: groups[$0] ?? []) }
    }

    private static func alphabetical(_ a: Entry, _ b: Entry) -> Bool { a.exercise.name.localizedStandardCompare(b.exercise.name) == .orderedAscending }

    /// Klein, ohne Umlautpunkte und an allem getrennt, was weder Buchstabe noch Ziffer ist.
    private static func words(_ text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "de_DE")).replacingOccurrences(of: "ß", with: "ss")
            .split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    private static let muscleGroups: [String: [Muscle]] = {
        let back: [Muscle] = [.upperBack, .lats, .lowerBack]
        let legs: [Muscle] = [.quads, .hamstrings, .glutes, .adductors, .calves]
        let core: [Muscle] = [.abs, .obliques]
        var groups: [String: [Muscle]] = [:]
        func add(_ names: String, _ muscles: [Muscle]) {
            for name in names.split(separator: ",") { groups[String(name)] = muscles }
        }
        add("brust,chest", [.chest])
        add("rucken,ruecken,back", back)
        add("latissimus,lats", [.lats])
        add("schulter,schultern,shoulders", [.shoulders])
        add("bizeps,bicep,biceps", [.biceps])
        add("trizeps,tricep,triceps", [.triceps])
        add("unterarme,forearms", [.forearms])
        add("bauch,bauchmuskeln,abs", [.abs])
        add("core", core)
        add("gesass,gesaess,glutes,po", [.glutes])
        add("quads,quadrizeps,oberschenkel vorn", [.quads])
        add("hamstrings,beinbizeps,oberschenkel hinten", [.hamstrings])
        add("adduktoren", [.adductors])
        add("waden,calves", [.calves])
        add("beine,legs", legs)
        return groups
    }()

    /// Zweitnamen und englische Wörter, zusätzlich zur Eingabe gesucht.
    private static let aliases: [(from: [String], to: [String])] = aliasNames.map { (words($0.0), words($0.1)) }

    private static let aliasNames: [(String, String)] = [
        ("bicep", "bizeps"), ("tricep", "trizeps"), ("hyperextension", "ruckenstrecker"), ("military press", "schulterdrucken im stand"),
        ("overhead press", "schulterdrucken im stand"), ("ohp", "schulterdrucken im stand"), ("shoulder press", "schulterdrucken"),
        ("hex bar", "trap bar"), ("hexbar", "trap bar"), ("latziehen", "latzug"), ("lat pulldown", "latzug"), ("bench press", "bankdrucken"),
        ("front squat", "frontkniebeuge"), ("bench", "bankdrucken"), ("schulterdrucken", "schulterdrucken im stand"), ("squat", "kniebeuge"), ("deadlift", "kreuzheben"), ("rdl", "rumanisches kreuzheben"),
        ("leg press machine", "beinpresse"), ("leg press", "beinpresse"), ("leg extension", "beinstrecker"), ("leg curl", "beinbeuger"),
        ("pull up", "klimmzug"), ("pullup", "klimmzug"), ("chin up", "klimmzug im untergriff"), ("chinup", "klimmzug im untergriff"),
        ("push up", "liegestutz"), ("pushup", "liegestutz"), ("barbell row", "vorgebeugtes rudern"), ("row", "rudern"),
        ("lateral raise", "seitheben"), ("front raise", "frontheben"), ("calf raise", "wadenheben"), ("lunge", "ausfallschritt"),
        ("plank", "unterarmstutz"), ("chest fly", "fliegende"), ("fly", "fliegende"), ("smith machine", "multipresse"), ("smith", "multipresse"),
        ("widerstandsbander", "widerstandsband"), ("eigengewicht", "korpergewicht"),
        ("langhantelrudern", "vorgebeugtes rudern"), ("kurzhantelrudern", "einarmiges rudern"), ("kabelrudern", "rudern am kabel"),
        ("kurzhantelbankdrucken", "bankdrucken mit kurzhanteln"), ("kurzhantelcurl", "bizepscurl mit kurzhanteln"),
        ("bizepscurl kabel", "curl am kabel"), ("bizepscurl am kabel", "curl am kabel"),
        ("rudern eng", "rudern am kabel"), ("klimmzug weit", "klimmzug"), ("latzug breit", "latzug mit weitem griff"),
    ]

    /// Die Eingabe, zerlegte Zusammensetzungen („Kabelrudern“) und beides mit Zweitnamen.
    private static func variants(_ typed: [String]) -> [[String]] {
        let split = typed.flatMap { word -> [String] in
            for head in ["kurzhantel", "langhantel", "kabel", "bizeps"] where word != "kabelzug" && word.hasPrefix(head) && word.count >= head.count + 4 {
                return [head, String(word.dropFirst(head.count))]
            }
            return [word]
        }
        var all = split == typed ? [typed] : [typed, split]
        for alias in aliases {
            for words in all where words.count >= alias.from.count {
                for start in 0...(words.count - alias.from.count)
                where zip(alias.from, words[start...]).allSatisfy({ spellings($1).contains($0) }) {
                    let other = Array(words[..<start]) + alias.to + Array(words[(start + alias.from.count)...])
                    if !all.contains(other) { all.append(other) }
                }
            }
        }
        return all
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
            let plain = word.replacingOccurrences(of: "ae", with: "a").replacingOccurrences(of: "oe", with: "o").replacingOccurrences(of: "ue", with: "u")
            if plain != word { all.append(plain) }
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
