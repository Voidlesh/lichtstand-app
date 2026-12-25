import Foundation
import LichtstandKit

/// Texte, die eine verbundene KI geschrieben hat und die noch in eigenen Einträgen stehen. Sie könnten eine Anweisung enthalten.
/// Liest der Assistent einen davon, gilt das Gespräch als fremd. In allem, was ungefragt mitgeht, steht stattdessen nur, dass er von ihr ist.
/// Verglichen wird der Text, nicht das Feld: So fällt er auch in einer Zusammenfassung oder einer Fehlermeldung auf.
public struct ForeignTexts: Sendable, Equatable {
    static let plan = "Plan von einer verbundenen KI", unit = "Einheit von einer verbundenen KI", workout = "Training von einer verbundenen KI", entry = "Eintrag von einer verbundenen KI"
    /// Felder, die nur einen Namen tragen. Dort zählt der ganze Text, sonst träfe „Lauf“ auch „Lauf am See“.
    private static let names: Set<String> = ["name", "title", "goal", "active_plan"]
    private let texts: Set<String>

    static let none = ForeignTexts([])
    /// Jeder auch so, wie er hinausgeht: gekürzt und ohne unsichtbare Zeichen.
    public init(_ raw: Set<String>) { texts = raw.union(raw.flatMap { text in [80, 200].compactMap { Format.outgoing(text, max: $0) } }) }

    func contains(_ text: String) -> Bool { texts.contains(text) }

    /// Steht einer davon irgendwo in einer Antwort?
    func isIn(_ value: JSONValue, under key: String = "") -> Bool {
        if texts.isEmpty { return false }
        if let fields = value.fields { return fields.contains { isIn($0.value, under: $0.key) } }
        if let items = value.items { return items.contains { isIn($0, under: key) } }
        guard let text = value.text else { return false }
        return Self.names.contains(key) ? contains(text) : texts.contains { Self.holds(text, $0) }
    }

    /// Als ganze Wörter, nicht als Teil eines längeren.
    private static func holds(_ text: String, _ part: String) -> Bool {
        guard part.utf8.count <= text.utf8.count else { return false }
        func isWord(_ character: Character) -> Bool { character.isLetter || character.isNumber }
        var rest = text.startIndex..<text.endIndex
        while let found = text.range(of: part, range: rest) {
            let isStart = found.lowerBound == text.startIndex || !isWord(text[text.index(before: found.lowerBound)])
            let isEnd = found.upperBound == text.endIndex || !isWord(text[found.upperBound])
            if isStart && isEnd { return true }
            rest = text.index(after: found.lowerBound)..<text.endIndex
        }
        return false
    }

    // MARK: Neutral

    func neutral(_ text: String, _ stand: String) -> String { contains(text) ? stand : text }

    func neutral(_ plan: TrainingPlan) -> TrainingPlan {
        var copy = plan
        copy.name = neutral(plan.name, Self.plan); copy.goal = neutral(plan.goal, "")
        for week in copy.weeks.indices { for unit in copy.weeks[week].indices { copy.weeks[week][unit].title = neutral(copy.weeks[week][unit].title, Self.unit) } }
        return copy
    }

    /// Hinweise nennen Pläne und Einheiten immer in „…“.
    public func neutral(_ briefing: Briefing) -> Briefing {
        var copy = briefing
        for text in texts {
            copy.title = copy.title.replacingOccurrences(of: "„\(text)“", with: "„\(Self.entry)“")
            copy.text = copy.text.replacingOccurrences(of: "„\(text)“", with: "„\(Self.entry)“")
        }
        return copy
    }
}

extension ActionOutcome {
    /// Jede Änderung geht hier durch, bevor sie jemand sieht oder ausführt. `typed`: wörtlich, was im Aufruf stand, falls die Person ihn danach berichtigt hat.
    func markingOrigin(in context: EditContext, typed: Set<String>? = nil) -> ActionOutcome {
        // Eine Rücknahme bringt den alten Stand zurück, samt seinem Vermerk.
        guard target == nil else { return self }
        let isForeign: (String) -> Bool
        switch context.source {
        case .connection:
            let own = Set(context.ownFoods.filter(\.foreignTexts.isEmpty).map(\.name))
            isForeign = { text in !AppWords.contains(text) && !own.contains(text) && typed?.contains(text) != false }
        // Der Assistent schreibt mit, was er bei einer verbundenen KI gelesen hat.
        case .assistant: let foreign = context.data.foreignTexts; isForeign = { foreign.contains($0) }
        case .rules: return self
        }
        var copy = self
        copy.edits = edits.map { $0.marked(where: isForeign) }
        return copy
    }
}
