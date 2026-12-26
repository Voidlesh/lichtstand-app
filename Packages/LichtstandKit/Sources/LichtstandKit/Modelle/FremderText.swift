import Foundation

/// Ein Eintrag mit frei geschriebenem Text, den auch eine verbundene KI schreiben kann. Er weiß selbst, was davon von ihr stammt.
public protocol TextOrigin {
    /// Was eine verbundene KI geschrieben hat. Verglichen wird mit `TextKey`: Erst wenn die Person andere Buchstaben oder Ziffern schreibt,
    /// gilt der Text als ihrer. Ein Leerzeichen, ein Satzzeichen oder Bestätigen allein ändert daran nichts. Fehlt in Daten aus älteren Fassungen.
    var textsFromAI: [String]? { get set }
    /// Jedes Feld mit freiem Text.
    var freeTexts: [String] { get }
    /// `old`: der Stand vor der Änderung. Was dort schon stand, behält seine Herkunft, Neues ist fremd, wenn `isForeign` es sagt.
    mutating func mark(since old: Self?, where isForeign: (String) -> Bool)
}

public extension TextOrigin {
    /// Was davon jetzt noch von einer verbundenen KI dasteht.
    var foreignTexts: [String] {
        let known = keysFromAI
        return known.isEmpty ? [] : freeTexts.filter(known.holds)
    }
    private var keysFromAI: Set<TextKey> { Set((textsFromAI ?? []).compactMap(TextKey.init)) }

    mutating func mark(since old: Self?, where isForeign: (String) -> Bool) { markOwnTexts(since: old, where: isForeign) }

    fileprivate mutating func markOwnTexts(since old: Self?, where isForeign: (String) -> Bool) {
        // Was vorher von der KI war, bleibt es, auch wenn der neue Stand seinen Vermerk verloren hat. Als Text der Person zählt nur, was wörtlich dastand.
        let known = keysFromAI.union((old?.foreignTexts ?? []).compactMap(TextKey.init)), before = old?.freeTexts ?? []
        let texts = freeTexts.filter { text in known.holds(text) || TextKey(text) != nil && !before.contains(text) && isForeign(text) }
        textsFromAI = texts.isEmpty ? nil : Set(texts).sorted()
    }

    /// Für einen Titel, den die App aus einem anderen Eintrag übernimmt, etwa aus einer Planeinheit in ein Training.
    /// `foreign`: was von einer verbundenen KI gerade in eigenen Einträgen steht.
    func keepingOrigin(from foreign: Set<String>) -> Self {
        var copy = self
        let keys = Set(foreign.compactMap(TextKey.init))
        copy.mark(since: nil, where: keys.holds)
        return copy
    }
}

extension Routine: TextOrigin { public var freeTexts: [String] { [name, note] } }
extension StrengthSession: TextOrigin { public var freeTexts: [String] { [title, note] } }
extension PlannedWorkout: TextOrigin { public var freeTexts: [String] { [title] } }
extension Workout: TextOrigin { public var freeTexts: [String] { [title].compactMap { $0 } } }
extension Food: TextOrigin { public var freeTexts: [String] { [name] } }
extension MealEntry: TextOrigin {
    public var textsFromAI: [String]? { get { food.textsFromAI } set { food.textsFromAI = newValue } }
    public var freeTexts: [String] { food.freeTexts }
}
extension TrainingPlan: TextOrigin {
    /// Die Titel der Einheiten tragen ihre Herkunft selbst.
    public var freeTexts: [String] { [name, goal] }
    public mutating func mark(since old: TrainingPlan?, where isForeign: (String) -> Bool) {
        markOwnTexts(since: old, where: isForeign)
        let before = Dictionary((old?.trainingUnits ?? []).map { ($0.id, $0) }) { first, _ in first }
        for week in weeks.indices { for unit in weeks[week].indices { weeks[week][unit].mark(since: before[weeks[week][unit].id], where: isForeign) } }
    }
}

public extension PlannedWorkout {
    /// Dieselbe Einheit noch einmal, offen und mit eigener Kennung. Die Herkunft des Titels geht mit.
    var openCopy: PlannedWorkout { var copy = self; copy.id = UUID(); copy.isDone = false; return copy }
}
public extension Routine {
    /// Die App selbst hängt etwas an den Namen, das macht ihn nicht zum Text der Person.
    mutating func rename(byApp name: String) {
        if foreignTexts.contains(self.name) { textsFromAI = (textsFromAI ?? []) + [name] }
        self.name = name
    }
}

public extension Edit {
    /// Ohne `default`: Wer eine Art von Änderung ergänzt, muss hier entscheiden, ob darin Text einer verbundenen KI stehen kann.
    func marked(where isForeign: @escaping (String) -> Bool) -> Edit {
        func mark<Item: TextOrigin>(_ item: Item?, since old: Item?) -> Item? { var copy = item; copy?.mark(since: old, where: isForeign); return copy }
        switch self {
        case .meal(let before, let after): return .meal(before: before, after: mark(after, since: before))
        case .workout(let before, let after): return .workout(before: before, after: mark(after, since: before))
        case .routine(let before, let after): return .routine(before: before, after: mark(after, since: before))
        case .plan(let before, let after): return .plan(before: before, after: mark(after, since: before))
        // Journal und Getränke haben keinen freien Text. Gedächtnis und Check-ins kennt eine verbundene KI nicht.
        case .journal, .drink, .memory, .checkIn: return self
        }
    }
}

public extension EditableData {
    var foreignTexts: Set<String> {
        var texts: [String] = meals.flatMap(\.foreignTexts) + workouts.flatMap(\.foreignTexts) + routines.flatMap(\.foreignTexts)
        texts += plans.flatMap(\.foreignTexts) + plans.flatMap { $0.weeks.joined().flatMap(\.foreignTexts) }
        return Set(texts)
    }
}

/// Wörter, die aus der App selbst kommen: Übungen, Lebensmittel, fertige Pläne, Einträge im Journal, Sportarten.
/// Nennt eine verbundene KI eine Einheit „Laufen“, ist das keine Anweisung.
public enum AppWords {
    /// Bis auf Groß und Klein und Leerzeichen wörtlich, nicht mit `TextKey`: Neben „Laufen“ könnte sonst etwas in Bildzeichen stehen.
    public static func contains(_ text: String) -> Bool { all.contains(plain(text)) }
    /// Für Texte, die einem davon nur ähneln.
    static let keys = Set(all.compactMap(TextKey.init))
    private static func plain(_ text: String) -> String { text.split(whereSeparator: \.isWhitespace).joined(separator: " ").lowercased() }
    private static let all: Set<String> = {
        let plans = StarterPlans.all(start: DayKey(year: 2026, month: 1, day: 5))
        var words: [String] = ExerciseLibrary.all.map(\.name) + BasicFoods.all.map(\.name) + DefaultTags.all.map(\.name) + StarterRoutines.all.map(\.name)
        words += plans.flatMap { [$0.name, $0.goal] } + plans.flatMap { $0.weeks.joined().map(\.title) }
        words += Muscle.allCases.flatMap { [$0.name, $0.rawValue] } + WorkoutKind.allCases.flatMap { [$0.name, $0.rawValue] }
        words += MealSlot.allCases.flatMap { [$0.name, $0.rawValue] } + TrainingPlan.Status.allCases.map(\.rawValue) + NamedSport.allCases.map(\.rawValue)
        return Set(words.map(plain))
    }()
}
