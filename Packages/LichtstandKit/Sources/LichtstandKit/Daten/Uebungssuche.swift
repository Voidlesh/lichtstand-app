import Foundation

/// Suche und Filter über Übungen. Der Suchtext jeder Übung wird nur einmal vorbereitet, damit Tippen nicht ruckelt.
public struct ExerciseSearch: Sendable {
    private struct Entry: Sendable {
        let exercise: Exercise
        /// Name, Muskeln, Gerät und englische Wörter aus der ID, alles klein und ohne Umlautpunkte.
        let name: String, muscles: String, equipment: String, english: String

        init(_ exercise: Exercise) {
            self.exercise = exercise
            name = ExerciseSearch.fold(exercise.name)
            muscles = ExerciseSearch.fold((exercise.primary + exercise.secondary).map(\.name).joined(separator: " "))
            equipment = ExerciseSearch.fold(exercise.equipment.name)
            // Eigene Übungen haben eine zufällige ID, die niemand sucht.
            english = exercise.id.hasPrefix("eigen-") ? "" : exercise.id.replacingOccurrences(of: "-", with: " ")
        }

        /// 1 im Namen, 2 bei den Muskeln, 3 beim Gerät, 4 in der englischen Bezeichnung, `nil` nirgends.
        func field(_ spellings: [String]) -> Int? {
            for (number, text) in [name, muscles, equipment, english].enumerated() where spellings.contains(where: { text.contains($0) }) { return number + 1 }
            return nil
        }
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

    /// Alphabetisch; bei Suchbegriff zuerst Treffer am Namensanfang, dann im Namen, dann in Muskel, Gerät und englischer Bezeichnung.
    public func matches(_ query: String = "", muscle: Muscle? = nil, equipment: Equipment? = nil) -> [Exercise] {
        let words = Self.fold(query).split { !$0.isLetter && !$0.isNumber }.map(String.init)
        let spellings = words.map(Self.spellings)
        // Für den Namensanfang dieselben Schreibweisen wie für die einzelnen Wörter.
        let starts = words.isEmpty ? [] : [words.joined(separator: " "), spellings.compactMap(\.last).joined(separator: " ")]
        var ranked: [[Exercise]] = Array(repeating: [], count: 5)
        for entry in entries {
            let exercise = entry.exercise
            if let muscle, !exercise.primary.contains(muscle), !exercise.secondary.contains(muscle) { continue }
            if let equipment, exercise.equipment != equipment { continue }
            var rank = 0
            var found = true
            for word in spellings {
                guard let field = entry.field(word) else { found = false; break }
                rank = max(rank, field)
            }
            guard found else { continue }
            if starts.contains(where: { entry.name.hasPrefix($0) }) { rank = 0 }
            ranked[rank].append(exercise)
        }
        return ranked.flatMap { $0 }
    }

    private static func alphabetical(_ a: Entry, _ b: Entry) -> Bool { a.exercise.name.localizedStandardCompare(b.exercise.name) == .orderedAscending }

    private static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "de_DE")).replacingOccurrences(of: "ß", with: "ss")
    }

    /// Auch ohne Umlauttaste (`ruecken`) und mit den Studiokürzeln für die Hanteln.
    private static func spellings(_ word: String) -> [String] {
        switch word {
        case "kh": return [word, "kurzhantel"]
        case "lh": return [word, "langhantel"]
        default:
            let plain = word.replacingOccurrences(of: "ae", with: "a").replacingOccurrences(of: "oe", with: "o").replacingOccurrences(of: "ue", with: "u")
            return plain == word ? [word] : [word, plain]
        }
    }
}
