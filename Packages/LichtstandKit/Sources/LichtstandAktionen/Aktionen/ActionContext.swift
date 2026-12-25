import Foundation
import LichtstandKit

// Was Aktionen sehen. Eine Positivliste: Laborwerte, Zyklus, Blutzucker, Blutdruck, Name, Geburtsdatum und Ort haben hier kein Feld,
// ein Zugriff darauf übersetzt also nicht. Gefüllt wird nur in `Fuellung.swift`.

/// Ein Tag. Jeder Wert ist einzeln übernommen, ein später ergänzter Messwert bleibt draußen, bis ihn jemand hier einträgt.
struct ShareableDay: Sendable {
    let day: DayKey
    var sleep: ShareableSleep?, recovery: RecoveryReport?, load: LoadReport?, stress: StressReport?, energy: EnergyReport?
    var vitals: [VitalReport] = []
    /// Zeitzone, in der geschlafen wurde.
    var sleepZone: String?
    var steps: Double?, activeKcal: Double?, exerciseMinutes: Double?
    var vo2Max: Double?, weightKg: Double?, bodyFat: Double?
    var waterMl: Double?, caffeineMg: Double?
    var goal: Nutrients?, waterGoalMl: Double?
    var fitness: Double?, fatigue: Double?
}

/// Eine Nacht aus `SleepReport`, dazu die kommende.
public struct ShareableSleep: Sendable {
    public struct Tonight: Sendable {
        public let needMinutes: Double
        /// `nil`: Diese Zeiten bleiben in der App. Wer sie liest, muss auch ohne sie auskommen.
        public let times: (bedtime: Date, wakeTime: Date)?
    }
    public let score: Double, headline: String, parts: [ScorePart]
    public let asleepMinutes: Double, inBedMinutes: Double, needMinutes: Double, debtMinutes: Double, napMinutes: Double
    public let efficiency: Double, awakenings: Int, stageMinutes: [SleepStage: Double]
    public let bedtime: Date, wakeTime: Date
    public let tonight: Tonight
}

struct ShareableBodyAge: Sendable {
    /// Ganze Jahre. Ein genaueres Alter verriete das Geburtsdatum.
    let ageYears: Int, biological: Double, confidence: Double, weekChange: Double?
    let markers: [BioAgeReport.Marker], asOf: DayKey, nextUpdate: DayKey
}

extension ShareableBodyAge {
    /// Diese Einflüsse stammen aus Antworten im Journal.
    static let journalMarkers: Set<String> = ["alcohol", "smoking"]
    var withoutJournal: ShareableBodyAge {
        ShareableBodyAge(ageYears: ageYears, biological: biological, confidence: confidence, weekChange: weekChange,
                         markers: markers.filter { !Self.journalMarkers.contains($0.id) }, asOf: asOf, nextUpdate: nextUpdate)
    }
}

struct ShareableWorkout: Sendable, Equatable {
    let id: UUID, kind: WorkoutKind
    var title: String?
    let start: Date, minutes: Double
    let energyKcal: Double?, distanceMeters: Double?, averageHeartRate: Double?, maxHeartRate: Double?, effort: Double?, isManual: Bool
    /// `false`: Den Titel hat eine andere App geschrieben. In der Übersicht steht dann nur die Art.
    let hasOwnTitle: Bool
}

/// Alles, was lesende Aktionen und der Export kennen.
public struct ReadContext: Sendable {
    public let now: Date, calendar: Calendar, isDemo: Bool
    /// Bereiche, die der Kanal sehen darf.
    public var shared: Set<ShareArea> = Set(ShareArea.allCases)
    /// Wann Apple Health zuletzt gelesen wurde. Die Kopie darf nicht frischer aussehen als ihre Werte.
    public var valuesFrom: Date?
    /// Kennungen dessen, was der Nutzer je Bereich zurückgenommen hat. Gehen nie hinaus.
    var undone: [ShareArea: Set<UUID>] = [:]
    var days: [DayKey: ShareableDay] = [:]
    var bodyAge: ShareableBodyAge?
    var phase: String?
    var workouts: [ShareableWorkout] = []
    var meals: [MealEntry] = []
    var journal = ShareableJournal(tags: [], entries: [], insights: [])
    var plans: [TrainingPlan] = [], routines: [Routine] = [], completed: Set<UUID> = []
    /// An welchen Tagen es einen Wert für ein Diagramm gibt, ohne den Wert.
    var chartDays: [ChartMetric: Set<DayKey>] = [:]
    var customExercises: [Exercise] = [], sessions: [StrengthSession] = [], strength: StrengthReport?
    /// Termine für genau einen Aufruf von `get_calendar`. Ohne diesen Aufruf bleibt der Kalender ungelesen.
    var appointments = CalendarAnswer.off
    var checkIns: [CheckIn] = []
    /// Was davon eine verbundene KI geschrieben hat. Geht nie als Liste hinaus.
    var foreign = ForeignTexts.none

    init(now: Date, calendar: Calendar, isDemo: Bool) { self.now = now; self.calendar = calendar; self.isDemo = isDemo }

    var today: DayKey { DayKey(now, calendar: calendar) }
    func exercise(_ id: String) -> Exercise? { ExerciseLibrary.find(id) ?? customExercises.first { $0.id == id } }
}

/// Alles, was ändernde Aktionen kennen. `data` enthält nur Journal-Einträge, die der Kanal kennen darf.
public struct EditContext: Sendable {
    /// Kennung der entstehenden Änderung. Neue Objekte leiten ihre davon ab.
    public let changeID: UUID
    public let source: ChangeRecord.Source
    public let now: Date, calendar: Calendar
    var data = EditableData()
    var tags: [JournalTag] = []
    var completed: Set<UUID> = []
    var customExercises: [Exercise] = [], ownFoods: [Food] = []
    var changes: [ChangeRecord] = []
    var usesMemory = true
    /// Im Gespräch steht fremder Text. Der könnte versuchen, selbst etwas zu ändern.
    var asksFirst = false
    /// Was in eigenen Einträgen von einer verbundenen KI stammt.
    var foreign = ForeignTexts.none
    /// Wann trainiert wurde, aufgezeichnet oder nachgetragen. Mehr als „da war schon etwas“ erfährt niemand.
    var recorded: [DateInterval] = []

    init(changeID: UUID, source: ChangeRecord.Source, now: Date, calendar: Calendar) {
        self.changeID = changeID; self.source = source; self.now = now; self.calendar = calendar
    }

    var today: DayKey { DayKey(now, calendar: calendar) }
    func exercise(_ id: String) -> Exercise? { ExerciseLibrary.find(id) ?? customExercises.first { $0.id == id } }
}
