import Foundation

/// Eingaben für den Rechenkern.
public struct EngineInput: Sendable {
    public var records: [DayKey: DayRecord]
    public var profile: UserProfile
    public var strength: [StrengthSession]
    public var journal: [JournalEntry]
    public var tags: [JournalTag]
    public var meals: [MealEntry]
    /// Eigene Übungen zusätzlich zur `ExerciseLibrary`, damit auch ihre Muskeln zählen.
    public var customExercises: [Exercise]
    /// Gestellter Wecker, er zählt für die Bettzeit der kommenden Nacht.
    public var wakeAlarm: WakeAlarm?
    public init(records: [DayKey: DayRecord], profile: UserProfile, strength: [StrengthSession] = [], journal: [JournalEntry] = [], tags: [JournalTag] = [], meals: [MealEntry] = [], customExercises: [Exercise] = [], wakeAlarm: WakeAlarm? = nil) {
        self.records = records; self.profile = profile; self.strength = strength; self.journal = journal; self.tags = tags; self.meals = meals; self.customExercises = customExercises; self.wakeAlarm = wakeAlarm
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

/// Rechnet aus Messwerten alle Berichte. Reine Funktion: gleiche Eingabe, gleiche Ausgabe.
/// Jeder Tag kennt nur sich und seine Vorgeschichte, ältere Werte ändern sich also nicht nachträglich.
public enum Engine {
    public static func run(_ input: EngineInput, now: Date = Date(), calendar: Calendar = .current) -> EngineOutput {
        let today = DayKey(now, calendar: calendar)
        let sessions = input.strength.filter { s in s.start <= now && s.blocks.contains { $0.sets.contains(where: \.done) } }
            .map(\.sanitized).sorted { ($0.start, $0.id.uuidString) < ($1.start, $1.id.uuidString) }
        var days = prepare(input, sessions: sessions, today: today, now: now, calendar: calendar)
        guard !days.isEmpty else { return EngineOutput() }

        let custom = Dictionary(input.customExercises.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let library: (String) -> Exercise? = { custom[$0] ?? ExerciseLibrary.find($0) }
        let profile = input.profile

        var sleep = SleepModel(profile: profile), recovery = RecoveryModel(), stress = StressModel(), vitals = VitalsModel()
        var resting = Baseline(), scores = Baseline(), burned = Baseline()
        var bestLifts: [String: Double] = [:], observedMaximum: Double?, weight: Double?

        // Ältere Trainings haben nur einen Durchschnittspuls. Ihre Zonen sollen dieselben sein wie bei den neueren.
        let highestPeak = days.flatMap(\.workouts).compactMap(HeartZones.observedPeak).max()

        for i in days.indices {
            let previous = i > 0 && days[i - 1].number == days[i].number - 1 ? days[i - 1] : nil
            let nextSleep = i + 1 < days.count && days[i + 1].number == days[i].number + 1 ? days[i + 1].record.sleep : nil
            let isToday = days[i].key == today
            let age = HeartZones.plausibleAge(profile, on: days[i].start, calendar: calendar)
            weight = days[i].record.weightKg ?? weight
            days[i].night = Night(day: days[i], previous: previous)

            // Schlaf: Bedarf dieser Nacht aus dem Vortag.
            let need = sleep.need(for: days[i].number, age: age, loadBefore: previous?.load?.score, napBefore: previous?.napMinutes ?? 0)
            days[i].need = need
            let score = days[i].night.map { SleepScore.parts($0, need: need.total, age: age, sex: profile.sex).score }

            if let score { days[i].report.recovery = recovery.report(days[i], sleepScore: score) }
            recovery.add(days[i])

            days[i].report.vitals = vitals.report(days[i])
            let hasUnusualVitals = days[i].report.unusualVitals.count > 1, isTired = days[i].report.recovery?.standing == .attention
            if hasUnusualVitals, days[i].report.recovery?.standing == .good { days[i].report.recovery?.headline = "Gut erholt, aber auffällige Werte" }
            resting.add(days[i].number, days[i].record.restingHeartRate ?? days[i].night?.heartRate)
            let rest = resting.stats(before: days[i].number + 1)?.mean ?? 60

            // Belastung: Maximalpuls aus dem Alter, ein sicher gemessener höherer Wert gewinnt.
            observedMaximum = ([observedMaximum].compactMap { $0 } + days[i].workouts.compactMap(HeartZones.observedPeak)).max()
            let isEstimated = days[i].workouts.contains(where: \.hasOnlyAverageHeartRate)
            let maximum = HeartZones.maximum(profile: profile, age: age, observed: isEstimated ? highestPeak : observedMaximum)
            let load = DayLoad(day: days[i], previous: previous, nextSleep: nextSleep, maximum: maximum, resting: rest, library: library, bestLifts: bestLifts)
            days[i].load = load
            for s in days[i].sessions { for b in s.blocks { if let best = StrengthMath.best(b.sets) { bestLifts[b.exerciseID] = max(best, bestLifts[b.exerciseID] ?? 0) } } }
            if load.hasData {
                let target = LoadScore.target(recentScores: scores.values(before: days[i].number, window: 14), recovery: days[i].report.recovery?.score,
                                              isCautious: isTired || hasUnusualVitals)
                days[i].report.load = LoadScore.report(load, day: days[i], target: target, isToday: isToday)
                scores.add(days[i].number, load.score)
            }

            sleep.add(days[i], base: need.base, calendar: calendar)
            if let night = days[i].night {
                let after = days[i].number + 1
                let coming = sleep.need(for: after, age: age, loadBefore: load.score, napBefore: days[i].napMinutes)
                days[i].report.sleep = SleepScore.report(night, day: days[i], need: need, debt: sleep.debt(before: after),
                                                         tonight: sleep.tonight(after: days[i], need: coming, alarm: isToday ? input.wakeAlarm : nil, calendar: calendar), age: age, sex: profile.sex)
            }

            // Stress: Ruhewert nur aus der Vergangenheit.
            let quiet = StressModel.quiet(days[i], previous: previous, nextSleep: nextSleep, resting: rest, maximum: maximum)
            stress.add(night: days[i])
            if let bins = stress.bins(days[i], quiet: quiet) {
                days[i].stressBins = bins
                days[i].report.stress = StressModel.report(days[i], now: now, isToday: isToday)
            }
            stress.add(days[i], quiet: quiet)

            let context = NutritionModel.Context(weight: weight, burned: burned.values(before: days[i].number, window: 14), age: age, previousCaffeine: previous?.intakes ?? [])
            days[i].report.nutrition = NutritionModel.report(days[i], profile: profile, context: context)
            if let a = days[i].record.activeKcal, let b = days[i].record.basalKcal, a + b >= 1000 { burned.add(days[i].number, a + b) }
        }
        EnergyModel.run(&days, now: now)

        var output = EngineOutput()
        output.training = TrainingStatus.report(days, calendar: calendar)
        output.bioAge = BioAge.report(days, input: input, today: today, now: now, calendar: calendar)
        output.insights = Insights.find(days, input: input, today: today)
        output.strength = StrengthSummary.report(sessions, days: days, library: library, now: now, calendar: calendar)
        for i in days.indices {
            let isToday = days[i].key == today
            days[i].report.briefings = Briefings.make(days[i], isToday: isToday, training: isToday ? output.training : nil, insight: isToday ? output.insights.first : nil, now: now, calendar: calendar)
        }
        output.days = Dictionary(uniqueKeysWithValues: days.map { ($0.key, $0.report) })
        return output
    }

    /// Alle Tage mit Daten bis heute, dazu heute selbst, sobald es überhaupt Daten gibt (Ziele und Plan sollen sichtbar sein).
    private static func prepare(_ input: EngineInput, sessions: [StrengthSession], today: DayKey, now: Date, calendar: Calendar) -> [DayContext] {
        let sessionsByDay = Dictionary(grouping: sessions) { DayKey($0.start, calendar: calendar) }
        let mealsByDay = Dictionary(grouping: input.meals.filter { $0.date <= now && $0.grams >= 0 && $0.nutrients.kcal.isFinite }) { DayKey($0.date, calendar: calendar) }
        var keys = Set(input.records.filter { !$0.value.isEmpty }.keys).union(sessionsByDay.keys).union(mealsByDay.keys).filter { $0 <= today }
        if !keys.isEmpty { keys.insert(today) }
        return keys.sorted().map { key in
            DayContext(key: key, record: input.records[key], sessions: sessionsByDay[key] ?? [], meals: (mealsByDay[key] ?? []).sorted { $0.date < $1.date }, now: now, calendar: calendar)
        }
    }
}
