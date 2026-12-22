import Foundation

/// Eingaben für den Rechenkern.
public struct EngineInput: Sendable {
    public var records: [DayKey: DayRecord]
    public var profile: UserProfile
    public var strength: [StrengthSession]
    public var journal: [JournalEntry]
    public var tags: [JournalTag]
    public var meals: [MealEntry]
    public init(records: [DayKey: DayRecord], profile: UserProfile, strength: [StrengthSession] = [], journal: [JournalEntry] = [], tags: [JournalTag] = [], meals: [MealEntry] = []) {
        self.records = records; self.profile = profile; self.strength = strength; self.journal = journal; self.tags = tags; self.meals = meals
    }
}

/// Gesamtergebnis über alle Tage.
public struct EngineOutput: Sendable {
    public var days: [DayKey: DayReport] = [:]
    public var training: TrainingStatusReport?
    public var bioAge: BioAgeReport?
    public var insights: [JournalInsight] = []
    public var strength: StrengthReport?
    public init() {}
}
