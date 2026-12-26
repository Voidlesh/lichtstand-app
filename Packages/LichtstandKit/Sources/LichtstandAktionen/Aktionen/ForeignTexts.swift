import Foundation
import LichtstandKit

/// Texte, die eine verbundene KI geschrieben hat und die noch in eigenen Einträgen stehen. Sie könnten eine Anweisung enthalten.
/// Liest der Assistent einen davon, gilt das Gespräch als fremd. In allem, was ungefragt mitgeht, steht stattdessen nur, dass er von ihr ist.
/// Verglichen wird der Text mit `TextKey`, nicht das Feld: So fällt er auch in einer Zusammenfassung oder einer Fehlermeldung auf.
public struct ForeignTexts: Sendable, Equatable {
    static let plan = "Plan von einer verbundenen KI", unit = "Einheit von einer verbundenen KI", workout = "Training von einer verbundenen KI", entry = "Eintrag von einer verbundenen KI"
    /// Felder, die nur einen Namen tragen. Dort zählt der ganze Text, sonst träfe „Lauf“ auch „Lauf am See“.
    private static let names: Set<String> = ["name", "title", "goal", "active_plan"]
    /// `inSentences`: dieselben für ganze Sätze.
    private let keys: Set<TextKey>, inSentences: Set<TextKey>
    /// Titel aus anderen Apps und was in einem Hinweis stattdessen steht. Sie machen kein Gespräch fremd.
    private let outside: [TextKey: String]

    static let none = ForeignTexts([])
    /// `outside`: Trainings anderer Apps mit eigenem Titel.
    public init(_ raw: Set<String>, outside: [Workout] = []) {
        let forms = raw.flatMap(Self.forms)
        keys = Set(forms.compactMap(TextKey.init)); inSentences = Set(forms.compactMap(TextKey.init(inSentence:)))
        self.outside = Dictionary(outside.compactMap { workout in workout.title.flatMap(TextKey.init).map { ($0, workout.kind.name) } }) { first, _ in first }
    }

    /// Jede Form, in der ein Text hinausgeht und dabei Buchstaben verliert: gekürzt in einem Feld oder mit einem gestrichenen Zitat in einem Satz.
    private static func forms(_ text: String) -> [String] {
        let sentence = [text, "„\(text)“"].map(Format.withoutPrivateNames).filter { TextKey($0) != TextKey(Format.nameless) }
        return [text] + Format.lengths.compactMap { Format.outgoing(text, max: $0) } + sentence
    }

    func contains(_ text: String) -> Bool { keys.holds(text) }

    /// Steht einer davon irgendwo in einer Antwort?
    func isIn(_ value: JSONValue, under key: String = "") -> Bool {
        if keys.isEmpty { return false }
        if let fields = value.fields { return fields.contains { isIn($0.value, under: $0.key) } }
        if let items = value.items { return items.contains { isIn($0, under: key) } }
        guard let text = value.text else { return false }
        if Self.names.contains(key) { return contains(text) }
        let isCut = text.hasSuffix(Format.cut), line = KeyedLine(isCut ? String(text.dropLast(Format.cut.count)) : text)
        return inSentences.contains { line.holds($0) || isCut && line.ends(in: $0) }
    }

    // MARK: Neutral

    func neutral(_ text: String, _ stand: String) -> String { contains(text) ? stand : text }

    func neutral(_ plan: TrainingPlan) -> TrainingPlan {
        var copy = plan
        copy.name = neutral(plan.name, Self.plan); copy.goal = neutral(plan.goal, "")
        for week in copy.weeks.indices { for unit in copy.weeks[week].indices { copy.weeks[week][unit].title = neutral(copy.weeks[week][unit].title, Self.unit) } }
        return copy
    }

    /// Hinweise nennen Pläne, Einheiten und Trainings immer in „…“.
    public func neutral(_ briefing: Briefing) -> Briefing {
        guard !keys.isEmpty || !outside.isEmpty else { return briefing }
        var copy = briefing
        copy.title = replacingNames(in: briefing.title); copy.text = replacingNames(in: briefing.text)
        return copy
    }
    /// Ein Name kann selbst Anführungszeichen enthalten, deshalb zählt das längste passende Stück.
    private func replacingNames(in text: String) -> String {
        var result = "", rest = Substring(text)
        while let open = rest.firstIndex(of: "„") {
            let after = rest.index(after: open)
            result += rest[..<after]; rest = rest[after...]
            for end in rest.indices.reversed() where rest[end] == "“" {
                let name = String(rest[..<end])
                guard !AppWords.contains(name), let stand = contains(name) ? Self.entry : TextKey(name).flatMap({ outside[$0] }) else { continue }
                result += stand; rest = rest[end...]
                break
            }
        }
        return result + rest
    }
}

extension ActionOutcome {
    /// Jede Änderung geht hier durch, bevor sie jemand sieht oder ausführt. `typed`: was im Aufruf stand, falls die Person ihn danach berichtigt hat.
    func markingOrigin(in context: EditContext, typed: [String]? = nil) -> ActionOutcome {
        // Eine Rücknahme bringt den alten Stand zurück, samt seinem Vermerk.
        guard target == nil else { return self }
        let isForeign: (String) -> Bool
        switch context.source {
        case .connection:
            let own = Set(context.ownFoods.filter(\.foreignTexts.isEmpty).map(\.name)), kept = typed.map { Set($0.compactMap(TextKey.init)) }
            isForeign = { text in
                guard !AppWords.contains(text), !own.contains(text) else { return false }
                return kept.map { kept in TextKey(text).map(kept.contains) == true } ?? true
            }
        // Der Assistent schreibt mit, was er bei einer verbundenen KI gelesen hat.
        case .assistant: let foreign = context.foreign; isForeign = { foreign.contains($0) }
        case .rules: return self
        }
        var copy = self
        copy.edits = edits.map { $0.marked(where: isForeign) }
        return copy
    }
}
