import Foundation
import LichtstandKit

/// Alles, was der Nutzer selbst einträgt. Liegt als eine JSON-Datei je Sammlung in der App Group.
struct UserCollections: Sendable {
    var profile = UserProfile()
    var settings = AppSettings()
    var tags = DefaultTags.all
    var journal: [JournalEntry] = []
    var meals: [MealEntry] = []
    var foods: [Food] = []                 // eigene und zuletzt benutzte
    var routines = StarterRoutines.all
    var customExercises: [Exercise] = []
    var sessions: [StrengthSession] = []
    var plans: [TrainingPlan] = []
    var manualWorkouts: [Workout] = []     // nachgetragen, z. B. Training ohne Uhr
    var efforts: [UUID: Double] = [:]      // Anstrengung zu Trainings aus Apple Health
    var localValues: [LocalValue] = []     // noch nicht in Apple Health, weil der Zugriff fehlt
}

/// Getränk oder Gewicht, das nur in der App liegt. Sobald Apple Health es annimmt, zieht es dorthin um.
struct LocalValue: Codable, Sendable, Identifiable, Hashable {
    enum Kind: String, Codable, Sendable { case water, caffeine, weight }
    var id = UUID()
    var kind: Kind, amount: Double, date: Date

    var drink: Drink? { switch kind { case .water: .water; case .caffeine: .caffeine; case .weight: nil } }
}

struct AppSettings: Codable, Sendable, Equatable {
    var onboardingDone = false
    var demoMode = false
    var historyDays = 365
    var notifyMorning = false
    var notifyBedtime = false
    var weatherEnabled = false
    var coach: CoachProvider = .rules
    var claudeModel = "claude-opus-5-6"

    enum CoachProvider: String, Codable, Sendable, CaseIterable { case rules, onDevice, claude }

    init() {}
    // Fehlende Schlüssel dürfen ältere Dateien nicht unlesbar machen.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self); let d = AppSettings()
        onboardingDone = try c.decodeIfPresent(Bool.self, forKey: .onboardingDone) ?? d.onboardingDone
        demoMode = try c.decodeIfPresent(Bool.self, forKey: .demoMode) ?? d.demoMode
        historyDays = try c.decodeIfPresent(Int.self, forKey: .historyDays) ?? d.historyDays
        notifyMorning = try c.decodeIfPresent(Bool.self, forKey: .notifyMorning) ?? d.notifyMorning
        notifyBedtime = try c.decodeIfPresent(Bool.self, forKey: .notifyBedtime) ?? d.notifyBedtime
        weatherEnabled = try c.decodeIfPresent(Bool.self, forKey: .weatherEnabled) ?? d.weatherEnabled
        coach = (try? c.decodeIfPresent(CoachProvider.self, forKey: .coach)) ?? d.coach
        claudeModel = try c.decodeIfPresent(String.self, forKey: .claudeModel) ?? d.claudeModel
    }
}
