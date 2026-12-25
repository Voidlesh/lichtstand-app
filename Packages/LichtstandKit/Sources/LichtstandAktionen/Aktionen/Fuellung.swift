import Foundation
import LichtstandKit

// Die einzige Stelle, an der aus den eigenen Daten und den Berichten die Sicht der Aktionen wird.
// Jede Zeile ist eine bewusste Freigabe. Laborwerte, Zyklus, Blutzucker, Blutdruck, Name und Geburtsdatum werden hier nie gelesen.
// Die Weckzeit steckt auch in Berichten (Plan für die Nacht, Energie danach). Hier fällt sie heraus.

public extension ReadContext {
    /// `workouts`: alle Trainings samt der Krafteinheiten, die nur in der App liegen. `completed`: erledigte Einheiten aller Pläne.
    /// Der Beleg `Settled` heißt: Alles Eingetragene ist eingerechnet.
    init(_ own: UserCollections, _: Settled, records: [DayKey: DayRecord], output: EngineOutput, workouts: [Workout]? = nil, completed: Set<UUID>,
         now: Date, calendar: Calendar = .current, isDemo: Bool) {
        self.init(now: now, calendar: calendar, isDemo: isDemo)
        for (key, report) in output.days { days[key] = Self.day(key, report, records[key]) }
        for sample in output.training?.fitnessCurve ?? [] { days[DayKey(sample.date, calendar: calendar)]?.fitness = sample.value }
        for sample in output.training?.fatigueCurve ?? [] { days[DayKey(sample.date, calendar: calendar)]?.fatigue = sample.value }
        phase = output.training?.phase.rawValue
        bodyAge = output.bioAge.map { age in
            ShareableBodyAge(ageYears: Int(age.chronological), biological: age.biological, confidence: age.confidence, weekChange: age.weekChange,
                             markers: age.markers, asOf: age.asOf, nextUpdate: age.nextUpdate)
        }
        // Selbst vergebene Namen, die etwas Geschütztes nennen, fallen schon hier heraus. Danach kennt sie kein Weg nach außen mehr.
        self.workouts = (workouts ?? records.values.flatMap(\.workouts)).map { Self.workout($0, own) }.sorted { ($0.start, $0.id.uuidString) < ($1.start, $1.id.uuidString) }
        meals = own.meals.filter { $0.grams.isFinite && $0.nutrients.kcal.isFinite }.map(\.shareable).sorted { ($0.date, $0.id.uuidString) < ($1.date, $1.id.uuidString) }
        journal = ShareableJournal(tags: own.tags, entries: own.journal, insights: output.insights)
        plans = own.plans.map(\.shareable); routines = own.routines.map(\.shareable); self.completed = completed
        checkIns = own.checkIns; foreign = ForeignTexts(own.foreignTexts)
        customExercises = own.customExercises.map(\.shareable); sessions = own.sessions.filter { $0.end != nil }; strength = output.strength
        for area in ShareArea.changeable { undone[area] = Set(Inbox.undone(in: area, own.changes, tags: own.tags).map(\.id)) }
        for metric in ChartMetric.allCases {
            chartDays[metric] = Set(Set(records.keys).union(output.days.keys).filter { Self.hasValue(metric, output.days[$0], records[$0]) })
        }
    }

    /// Nur ob es einen Wert gibt. Die Zahlen liest das Diagramm in der App.
    private static func hasValue(_ metric: ChartMetric, _ report: DayReport?, _ record: DayRecord?) -> Bool {
        func vital(_ kind: VitalReport.Kind) -> Double? { report?.vitals.first { $0.kind == kind }?.value }
        let value: Double? = switch metric {
        case .sleepScore: report?.sleep?.score
        case .recovery: report?.recovery?.score
        case .load: report?.load?.score
        case .energy: report?.energy?.atWake
        case .stress: report?.stress?.average
        case .restingHeartRate: vital(.restingHeartRate) ?? record?.restingHeartRate
        case .hrv: vital(.hrv) ?? record?.overnightHRV
        case .walkingHeartRate: record?.walkingHeartRate
        case .vo2Max: record?.vo2Max
        case .sleepDuration: report?.sleep?.asleepMinutes
        case .respiratoryRate: record?.respiratoryRate
        case .oxygenSaturation: record?.oxygenSaturation
        case .wristTemperature: record?.wristTemperature
        case .steps: record?.steps
        case .distance: record?.distanceMeters
        case .walkingSpeed: record?.walkingSpeed
        case .exerciseMinutes: record?.exerciseMinutes
        case .activeEnergy: record?.activeKcal
        case .standHours: record?.standHours
        case .daylight: record?.daylightMinutes
        case .weight: record?.weightKg
        case .bodyFat: record?.bodyFat
        case .leanMass: record?.leanMassKg
        }
        return value?.isFinite == true
    }

    private static func day(_ key: DayKey, _ report: DayReport, _ record: DayRecord?) -> ShareableDay {
        var day = ShareableDay(day: key)
        day.sleep = report.sleep.map { ShareableSleep($0) }; day.recovery = report.recovery; day.load = report.load; day.stress = report.stress; day.energy = report.energy?.withoutAlarm
        day.vitals = report.vitals
        day.sleepZone = record?.sleep?.timeZoneID
        day.steps = record?.steps; day.activeKcal = record?.activeKcal; day.exerciseMinutes = record?.exerciseMinutes
        day.vo2Max = record?.vo2Max; day.weightKg = record?.weightKg; day.bodyFat = record?.bodyFat
        day.waterMl = record?.waterMl; day.caffeineMg = record?.caffeineMg
        day.goal = report.nutrition?.goal; day.waterGoalMl = report.nutrition?.waterGoalMl
        return day
    }

    private static func workout(_ workout: Workout, _ own: UserCollections) -> ShareableWorkout {
        ShareableWorkout(id: workout.id, kind: workout.kind, title: workout.title?.shareable, start: workout.start, minutes: workout.minutes,
                         energyKcal: workout.energyKcal, distanceMeters: workout.distanceMeters, averageHeartRate: workout.averageHeartRate,
                         maxHeartRate: workout.maxHeartRate, effort: workout.effort, isManual: workout.isManual, hasOwnTitle: own.hasOwnTitle(workout))
    }
}

public extension ForeignTexts {
    /// Für Hinweise. `workouts`: alle Trainings, auch die anderer Apps.
    init(_ own: UserCollections, workouts: [Workout]) { self.init(own.foreignTexts, outside: workouts.filter { !own.hasOwnTitle($0) }) }
}
private extension UserCollections {
    /// Ob der Titel aus Lichtstand stammt: selbst eingetragen, ein Krafttraining der App oder ein Wort der App wie „Laufen“.
    func hasOwnTitle(_ workout: Workout) -> Bool {
        guard let title = workout.title, !workout.isManual, !AppWords.contains(title) else { return true }
        return sessions.contains { $0.id == workout.strengthSessionID && TextKey($0.title) == TextKey(title) }
    }
}

public extension ChatFacts {
    /// Vom Profil nur das Alter in ganzen Jahren und das Geschlecht.
    /// `usesMemory`: ob dieses Gespräch Gemerktes kennt. Ausgeschaltet ist es immer leer.
    init(_ own: UserCollections, page: ShownPage?, valuesFrom: Date?, gap: HealthGap? = nil, usesMemory: Bool = true, isConfidential: Bool = false) {
        let sex: String? = switch own.profile.sex { case .female: "weiblich"; case .male: "männlich"; case .unspecified: nil }
        self.init(ageYears: own.profile.age().map { Int($0) }, sex: sex, page: page, valuesFrom: valuesFrom, gap: gap)
        let isOn = usesMemory && own.settings.usesMemory
        memories = isOn ? own.memories.shareable : []; remembers = isOn && !isConfidential
        self.isConfidential = isConfidential; foreign = ForeignTexts(own.foreignTexts)
        let typed = Memory.tidied(String(own.settings.toneWish.prefix(Persona.longestWish)))
        wish = PrivateWords.hide(memory: typed) ? "" : typed
    }
}

public extension CoachValues {
    /// `completed`: erledigte Einheiten des laufenden Plans. `Settled` wie oben.
    init(_ own: UserCollections, _: Settled, records: [DayKey: DayRecord], output: EngineOutput, completed: Set<UUID>, needsHealthAccess: Bool) {
        self.init(isDemo: own.settings.demoMode, needsHealthAccess: needsHealthAccess, age: own.profile.age(), sex: own.profile.sex)
        for (key, report) in output.days {
            func vital(_ kind: VitalReport.Kind) -> Double? { report.vitals.first { $0.kind == kind }?.value }
            days[key] = Day(day: key, sleep: report.sleep.map { ShareableSleep($0) }, recovery: report.recovery, load: report.load, stress: report.stress, energy: report.energy?.withoutAlarm,
                            vitals: report.vitals, nutrition: report.nutrition, hrv: vital(.hrv) ?? records[key]?.overnightHRV,
                            restingHeartRate: vital(.restingHeartRate) ?? records[key]?.restingHeartRate)
        }
        training = output.training
        // Dieser Text geht ungefragt an das Modell auf dem iPhone.
        plan = own.plans.first { $0.status == .active }.map { ForeignTexts(own.foreignTexts).neutral($0.shareable) }; self.completed = completed
        insights = ShareableJournal(tags: own.tags, entries: [], insights: output.insights).readable(in: .assistant).insights
        biologicalAge = output.bioAge.map { ($0.biological, $0.chronological) }
    }
}

public extension EditContext {
    /// `workouts`: Trainings aus Apple Health, die nachgetragenen kommen von selbst dazu.
    init(_ own: UserCollections, workouts: [Workout] = [], completed: Set<UUID>, changeID: UUID, source: ChangeRecord.Source, now: Date, calendar: Calendar = .current) {
        self.init(changeID: changeID, source: source, now: now, calendar: calendar)
        tags = own.tags.filter(ShareableJournal.isShared)
        let ids = Set(tags.map(\.id))
        data = own.editable
        data.journal = own.journal.filter { ids.contains($0.tagID) }
        self.completed = completed
        customExercises = own.customExercises
        ownFoods = own.foods.filter { $0.origin == .own } + own.recipes.compactMap(\.food)
        changes = own.changes; usesMemory = own.settings.usesMemory; foreign = ForeignTexts(own.foreignTexts)
        // Eine fremde KI kennt weder das Gedächtnis noch die Check-ins.
        if case .connection = source { data.memories = MemoryBook(); data.checkIns = [] }
        recorded = (workouts + own.manualWorkouts).filter { $0.start <= $0.end }.map { DateInterval(start: $0.start, end: $0.end) }
    }
}

private extension ShareableSleep {
    init(_ report: SleepReport) {
        let plan = report.tonight
        self.init(score: report.score, headline: report.headline, parts: report.parts,
                  asleepMinutes: report.asleepMinutes, inBedMinutes: report.inBedMinutes, needMinutes: report.needMinutes, debtMinutes: report.debtMinutes, napMinutes: report.napMinutes,
                  efficiency: report.efficiency, awakenings: report.awakenings, stageMinutes: report.stageMinutes, bedtime: report.bedtime, wakeTime: report.wakeTime,
                  // Folgt der Plan dem Wecker, verrieten beide Uhrzeiten seine Zeit.
                  tonight: Tonight(needMinutes: plan.needMinutes, times: plan.followsAlarm ? nil : (bedtime: plan.bedtime, wakeTime: plan.wakeTime)))
    }
}

private extension EnergyReport {
    /// Die Schätzung für den Rest des Tages knickt an der Bettzeit ab und verriete sie.
    var withoutAlarm: EnergyReport { var copy = self; copy.forecast = []; return copy }
}

// MARK: Selbst vergebene Namen

extension String {
    /// Leer, wenn der Text etwas Geschütztes nennt. Ein leerer Name fehlt in jeder Antwort.
    var shareable: String { PrivateWords.hide(text: self) ? "" : self }
}
extension TrainingPlan {
    var shareable: TrainingPlan {
        var copy = self
        copy.name = name.shareable; copy.goal = goal.shareable
        for week in copy.weeks.indices { for unit in copy.weeks[week].indices { copy.weeks[week][unit].title = copy.weeks[week][unit].title.shareable } }
        return copy
    }
}
extension Routine { var shareable: Routine { var copy = self; copy.name = name.shareable; copy.note = note.shareable; return copy } }
private extension Exercise { var shareable: Exercise { var copy = self; copy.name = name.shareable; copy.hint = hint.shareable; return copy } }
private extension MealEntry { var shareable: MealEntry { var copy = self; copy.food.name = food.name.shareable; copy.food.brand = food.brand?.shareable; return copy } }
/// Fingerabdruck der Freigaben. Ändert er sich, stammen Werte und Verlauf eines Gesprächs noch von vorher.
public enum ChatSharing {
    public static func mark(_ tags: [JournalTag]) -> String {
        let shared = tags.filter(\.isShared).map { "\($0.id)=\($0.name)" }.joined(separator: ",")
        return String(Stable.hash(shared), radix: 16)
    }
}
