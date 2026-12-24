import Foundation
import LichtstandKit

/// Ein Feld einer Antwort: Name, Form, Erklärung und woher der Wert kommt. Antwort, Export, Übersicht, Wochenmittel und das Schema in
/// `Vertrag/bereiche.json` entstehen aus denselben Spalten. Ein fehlender Wert fehlt, er ist nie 0.
struct Column<Row>: Sendable {
    let name: String, schema: ActionSchema, isRequired: Bool, note: String?
    let value: @Sendable (Row) -> JSONValue?

    init(_ name: String, _ schema: ActionSchema, required: Bool = false, note: String? = nil, _ value: @escaping @Sendable (Row) -> JSONValue?) {
        self.name = name; self.schema = schema; isRequired = required; self.note = note; self.value = value
    }

    static func whole(_ name: String, note: String? = nil, _ value: @escaping @Sendable (Row) -> Double?) -> Column {
        Column(name, .integer(min: nil, max: nil), note: note) { row in value(row).flatMap { $0.isFinite ? .number($0.rounded()) : nil } }
    }
    static func decimal(_ name: String, _ digits: Int = 1, required: Bool = false, note: String? = nil, _ value: @escaping @Sendable (Row) -> Double?) -> Column {
        Column(name, .number(min: nil, max: nil), required: required, note: note) { row in
            value(row).flatMap { $0.isFinite ? .number(Format.rounded($0, digits)) : nil }
        }
    }
    static func text(_ name: String, max: Int = 80, required: Bool = false, note: String? = nil, _ value: @escaping @Sendable (Row) -> String?) -> Column {
        Column(name, .text(max: max), required: required, note: note) { row in value(row).flatMap { Format.outgoing($0, max: max) }.map(JSONValue.string) }
    }
    static func id(_ name: String, _ form: IDForm = .object, required: Bool = true, note: String? = nil, _ value: @escaping @Sendable (Row) -> String?) -> Column {
        Column(name, .id(form), required: required, note: note) { value($0).map(JSONValue.string) }
    }
    static func date(_ name: String, _ value: @escaping @Sendable (Row) -> DayKey) -> Column { Column(name, .date, required: true) { .string(value($0).description) } }
    static func flag(_ name: String, note: String? = nil, _ value: @escaping @Sendable (Row) -> Bool) -> Column { Column(name, .boolean, required: true, note: note) { .bool(value($0)) } }
    static func choice(_ name: String, _ allowed: [String], required: Bool = true, note: String? = nil, _ value: @escaping @Sendable (Row) -> String?) -> Column {
        Column(name, .choice(allowed), required: required, note: note) { value($0).map(JSONValue.string) }
    }
    static func list<Item>(_ name: String, _ table: Table<Item>, required: Bool = false, note: String? = nil, _ value: @escaping @Sendable (Row) -> [Item]?) -> Column {
        Column(name, .list(table.schema, min: 0, max: nil), required: required, note: note) { row in value(row).map { .array($0.map(table.object)) } }
    }
    static func nested<Item>(_ name: String, _ table: Table<Item>, note: String? = nil, _ value: @escaping @Sendable (Row) -> Item?) -> Column {
        Column(name, table.schema, note: note) { row in value(row).map(table.object).flatMap { $0 == .object([:]) ? nil : $0 } }
    }
}

struct Table<Row>: Sendable {
    let columns: [Column<Row>]
    init(_ columns: [Column<Row>]) { self.columns = columns }

    @Sendable func object(_ row: Row) -> JSONValue {
        var fields: [String: JSONValue] = [:]
        for column in columns { fields[column.name] = column.value(row) }
        return .object(fields)
    }
    var schema: ActionSchema { .object(columns.map { .init($0.name, $0.schema, isRequired: $0.isRequired, note: $0.note) }) }
}

/// Ein Tag mit dem, was für seine Darstellung nötig ist.
struct DayRow: Sendable {
    let day: ShareableDay, calendar: Calendar
    var meals: [MealRow] = []

    func vital(_ kind: VitalReport.Kind) -> VitalReport? { day.vitals.first { $0.kind == kind } }
    func stage(_ stage: SleepStage) -> Double? {
        guard let minutes = day.sleep?.stageMinutes else { return nil }
        // Ältere Uhren liefern nur „Schlaf“: Dann gibt es keine Phasen, nicht 0 Minuten davon.
        let deep: Double = minutes[.deep] ?? 0, rem: Double = minutes[.rem] ?? 0
        if stage != .awake, deep + rem <= 0 { return nil }
        return minutes[stage] ?? (stage == .awake ? nil : 0)
    }
    /// Uhrzeit dort, wo geschlafen wurde. Nach einer Reise bleibt 7 Uhr so 7 Uhr.
    func sleepClock(_ date: Date?) -> JSONValue? {
        var local = calendar
        if let zone = day.sleepZone.flatMap(TimeZone.init(identifier:)) { local.timeZone = zone }
        return date.map { .string($0.clock(local)) }
    }
    var totals: Nutrients? { meals.isEmpty ? nil : meals.reduce(Nutrients()) { $0 + $1.meal.nutrients } }
}
struct MealRow: Sendable { let meal: MealEntry, id: String, calendar: Calendar }
struct WorkoutRow: Sendable { let workout: ShareableWorkout, id: String, calendar: Calendar }
struct UnitRow: Sendable { let unit: PlannedWorkout, id: String, revision: String, routine: String?, isDone: Bool }
struct WeekRow: Sendable { let number: Int, start: DayKey, units: [UnitRow] }
struct PlanRow: Sendable { let plan: TrainingPlan, id: String, currentWeek: Int?, weeks: [WeekRow] }
struct BlockRow: Sendable { let block: ExerciseBlock, name: String? }
struct RoutineRow: Sendable { let routine: Routine, id: String, blocks: [BlockRow] }
struct LiftRow: Sendable { let progress: ExerciseProgress, name: String?, last: Date?, calendar: Calendar }
struct MuscleRow: Sendable { let muscle: Muscle, sets: Double?, freshness: Double? }

enum Tables {
    static let score = "0 bis 100, höher ist besser"
    static let date = Column<DayRow>.date("date") { $0.day.day }

    static let sleep = Table<DayRow>([
        date,
        .whole("score", note: score) { $0.day.sleep?.score },
        .whole("asleep_min") { $0.day.sleep?.asleepMinutes },
        .whole("in_bed_min") { $0.day.sleep?.inBedMinutes },
        .whole("need_min", note: "persönlicher Bedarf dieser Nacht") { $0.day.sleep?.needMinutes },
        .whole("debt_min", note: "gewichtetes Defizit der letzten 14 Nächte") { $0.day.sleep?.debtMinutes },
        .whole("efficiency_pct") { $0.day.sleep.map { $0.efficiency * 100 } },
        .whole("deep_min") { $0.stage(.deep) },
        .whole("rem_min") { $0.stage(.rem) },
        .whole("core_min") { $0.stage(.core) },
        .whole("awake_min") { $0.stage(.awake) },
        .whole("awakenings") { $0.day.sleep.map { Double($0.awakenings) } },
        .whole("nap_min") { $0.day.sleep?.napMinutes },
        Column("bedtime", .time) { $0.sleepClock($0.day.sleep?.bedtime) },
        Column("wake_time", .time) { $0.sleepClock($0.day.sleep?.wakeTime) },
    ])

    static let part = Table<ScorePart>([.choice("name", RecoveryReport.PartName.allCases.map(\.rawValue)) { $0.name }, .whole("points", note: score) { $0.points }])
    static let recovery = Table<DayRow>([
        date,
        .whole("score", note: score) { $0.day.recovery?.score },
        .whole("hrv_ms", note: "Herzfrequenzvariabilität im Schlaf") { $0.vital(.hrv)?.value },
        .whole("resting_hr_bpm") { $0.vital(.restingHeartRate)?.value },
        .list("parts", part, note: "Bestandteile des Scores") { $0.day.recovery?.parts },
    ])

    static let load = Table<DayRow>([
        date,
        .whole("score", note: "Belastung 0 bis 100, wächst über den Tag") { $0.day.load?.score },
        .whole("target_low", note: "0 heißt: nur die Obergrenze zählt") { $0.day.load?.targetLow },
        .whole("target_high") { $0.day.load?.targetHigh },
        Column("zone_min", .list(.integer(min: nil, max: nil), min: 5, max: 5), note: "Minuten in den Pulszonen 1 bis 5") { row in
            row.day.load.flatMap { $0.zoneMinutes.count == 5 ? .array($0.zoneMinutes.map { .number($0.rounded()) }) : nil }
        },
        .whole("steps") { $0.day.steps },
        .whole("active_kcal") { $0.day.activeKcal },
        .whole("exercise_min") { $0.day.exerciseMinutes },
        .decimal("fitness", note: "chronische Last, 42 Tage") { $0.day.fitness },
        .decimal("fatigue", note: "akute Last, 7 Tage") { $0.day.fatigue },
        .decimal("form", note: "fitness minus fatigue") { row in row.day.fitness.flatMap { fitness in row.day.fatigue.map { fitness - $0 } } },
    ])

    static let stress = Table<DayRow>([
        date,
        .whole("stress_avg", note: "0 bis 100, niedriger ist ruhiger") { $0.day.stress?.average },
        .whole("stress_high", note: "höchster Wert des Tages") { $0.day.stress?.highest },
        .whole("high_min") { $0.day.stress?.minutesHigh },
        .whole("medium_min") { $0.day.stress?.minutesMedium },
        .whole("low_min") { $0.day.stress?.minutesLow },
        .whole("energy_wake", note: "Energie beim Aufwachen, 0 bis 100") { $0.day.energy?.atWake },
        .whole("energy_now", note: "Energie zuletzt an diesem Tag, 0 bis 100") { $0.day.energy?.current },
    ])

    static let range = Table<VitalReport>([.decimal("low") { $0.low }, .decimal("high") { $0.high }])
    static let usual = Table<DayRow>([
        .nested("respiratory_rate", range) { $0.vital(.respiratoryRate) },
        .nested("spo2_pct", range) { $0.vital(.oxygenSaturation) },
        .nested("wrist_temp_c", range) { $0.vital(.wristTemperature) },
    ])
    static let vitals = Table<DayRow>([
        date,
        .decimal("respiratory_rate", note: "Atemzüge je Minute im Schlaf") { $0.vital(.respiratoryRate)?.value },
        .decimal("spo2_pct", note: "Sauerstoffsättigung im Schlaf") { $0.vital(.oxygenSaturation)?.value },
        .decimal("wrist_temp_c", 2, note: "Temperatur am Handgelenk im Schlaf") { $0.vital(.wristTemperature)?.value },
        .decimal("vo2max") { $0.day.vo2Max },
        .decimal("weight_kg") { $0.day.weightKg },
        .decimal("body_fat_pct") { $0.day.bodyFat.map { $0 * 100 } },
        .nested("usual", usual, note: "persönlicher üblicher Bereich") { $0 },
    ])

    static let meal = Table<MealRow>([
        .id("id") { $0.id },
        Column("time", .time, required: true) { .string($0.meal.date.clock($0.calendar)) },
        .choice("slot", MealSlot.allCases.map(\.rawValue)) { $0.meal.slot.rawValue },
        .text("name") { $0.meal.food.name },
        .whole("grams") { $0.meal.grams },
        .whole("kcal") { $0.meal.nutrients.kcal },
    ])
    static let goals = Table<ShareableDay>([
        .whole("kcal") { $0.goal?.kcal },
        .whole("protein_g") { $0.goal?.protein },
        .whole("carbs_g") { $0.goal?.carbs },
        .whole("fat_g") { $0.goal?.fat },
        .whole("water_ml") { $0.waterGoalMl },
    ])
    private static let nutrients: [Column<DayRow>] = [
        date,
        .whole("kcal") { $0.totals?.kcal },
        .whole("protein_g") { $0.totals?.protein },
        .whole("carbs_g") { $0.totals?.carbs },
        .whole("fat_g") { $0.totals?.fat },
        // Diese drei fehlen bei vielen Lebensmitteln. Eine Summe mit Lücken wäre zu klein, dann steht das Feld nicht da.
        .whole("fiber_g") { $0.totals?.complete(.fiber) },
        .whole("sugar_g") { $0.totals?.complete(.sugar) },
        .decimal("salt_g") { $0.totals?.complete(.salt) },
        .whole("water_ml") { $0.day.waterMl },
        .whole("caffeine_mg") { $0.day.caffeineMg },
        .nested("goals", goals, note: "Tagesziele") { $0.day },
    ]
    static let nutrition = Table<DayRow>(nutrients + [.list("meals", meal) { $0.meals.isEmpty ? nil : $0.meals }])
    static let nutritionToday = Table<DayRow>(nutrients)

    // MARK: Training

    static let workout = Table<WorkoutRow>([
        .id("id") { $0.id },
        .date("date") { DayKey($0.workout.start, calendar: $0.calendar) },
        Column("time", .time, required: true) { .string($0.workout.start.clock($0.calendar)) },
        .choice("kind", WorkoutKind.allCases.map(\.rawValue)) { $0.workout.kind.rawValue },
        .text("title") { $0.workout.title },
        .whole("minutes") { $0.workout.minutes },
        .whole("avg_hr_bpm") { $0.workout.averageHeartRate },
        .whole("max_hr_bpm") { $0.workout.maxHeartRate },
        .whole("kcal") { $0.workout.energyKcal },
        .decimal("distance_km", 2) { $0.workout.distanceMeters.map { $0 / 1000 } },
        .decimal("effort", note: "gefühlte Anstrengung 1 bis 10") { $0.workout.effort },
        .flag("is_manual", note: "nachgetragen, nicht gemessen") { $0.workout.isManual },
    ])
    static let unit = Table<UnitRow>([
        .id("id") { $0.id },
        .id("revision", .revision, note: "bei move, update und remove mitgeben") { $0.revision },
        .whole("weekday", note: "1 = Montag bis 7 = Sonntag") { Double($0.unit.weekday) },
        .text("title") { $0.unit.title },
        .choice("kind", WorkoutKind.allCases.map(\.rawValue)) { $0.unit.kind.rawValue },
        .whole("minutes") { Double($0.unit.targetMinutes) },
        .id("routine_id", required: false) { $0.routine },
        .flag("done") { $0.isDone },
    ])
    static let week = Table<WeekRow>([
        .whole("week") { Double($0.number) },
        .date("start") { $0.start },
        .list("units", unit, required: true) { $0.units },
    ])
    static let plan = Table<PlanRow>([
        .id("id") { $0.id },
        .text("name") { $0.plan.name },
        // Das Ziel schreibt der Nutzer selbst, eine Aufzählung geht nicht. Nennt es etwas Geschütztes, fehlt es.
        .text("goal", max: 200) { PrivateWords.hide(text: $0.plan.goal) ? nil : $0.plan.goal },
        .choice("status", TrainingPlan.Status.allCases.map(\.rawValue)) { $0.plan.status.rawValue },
        .date("start") { $0.plan.start },
        .whole("current_week") { $0.currentWeek.map(Double.init) },
        .list("weeks", week, required: true) { $0.weeks },
    ])
    static let block = Table<BlockRow>([
        .id("exercise_id", .exercise) { $0.block.exerciseID },
        .text("name") { $0.name },
        .whole("sets", note: "Arbeitssätze") { Double($0.block.workSets.count) },
        .whole("warmup_sets") { row in row.block.warmupCount > 0 ? Double(row.block.warmupCount) : nil },
        .whole("reps") { row in row.block.workSets.first.flatMap { $0.seconds == nil ? Double($0.reps) : nil } },
        .whole("seconds") { row in row.block.workSets.first?.seconds.map(Double.init) },
        .decimal("weight_kg", 2) { row in row.block.workSets.first.flatMap { $0.weightKg > 0 ? $0.weightKg : nil } },
        .whole("rest_seconds") { Double($0.block.restSeconds) },
    ])
    static let routine = Table<RoutineRow>([
        .id("id") { $0.id },
        .text("name") { $0.routine.name },
        .list("blocks", block, required: true) { $0.blocks },
    ])
    static let set = Table<StrengthSet>([
        .whole("reps") { $0.seconds == nil ? Double($0.reps) : nil },
        .whole("seconds") { $0.seconds.map(Double.init) },
        .decimal("weight_kg", 2) { $0.weightKg > 0 ? $0.weightKg : nil },
    ])
    static let lift = Table<LiftRow>([
        .id("exercise_id", .exercise) { $0.progress.exerciseID },
        .text("name") { $0.name },
        .decimal("best_1rm_kg", note: "geschätztes Maximum für eine Wiederholung") { $0.progress.bestOneRepMax },
        Column("last_date", .date) { row in row.last.map { .string(DayKey($0, calendar: row.calendar).description) } },
        .list("last_sets", set) { $0.progress.lastSets.filter { $0.kind != .warmup } },
    ])
    static let muscle = Table<MuscleRow>([
        .choice("muscle", Muscle.allCases.map(\.rawValue)) { $0.muscle.rawValue },
        .text("name") { $0.muscle.name },
        .decimal("sets_7d", note: "Arbeitssätze in 7 Tagen, Nebenmuskeln zählen halb") { $0.sets },
        .whole("freshness_pct", note: "geschätzte Erholung") { $0.freshness.map { $0 * 100 } },
    ])

    // MARK: Journal und biologisches Alter

    static let tag = Table<JournalTag>([
        .id("id", .tag) { $0.id },
        .text("name", required: true) { Format.outgoing($0.name) ?? "Ohne Namen" },
        .choice("kind", ["yes_no", "amount", "scale"], note: ActionLimits.valueNote) { $0.kindName },
        .text("unit") { tag in if case .amount(let unit, _) = tag.input { return unit } else { return nil } },
    ])
    static let entry = Table<JournalEntry>([
        .date("date") { $0.day },
        .id("tag_id", .tag) { $0.tagID },
        .decimal("value", 2, required: true) { $0.value },
    ])
    static let insight = Table<JournalInsight>([
        .id("tag_id", .tag) { $0.tagID },
        .choice("outcome", JournalInsight.Outcome.allCases.map(\.rawValue)) { $0.outcome.rawValue },
        .decimal("difference", note: "mit minus ohne; Erholung und Schlaf in Punkten, HRV in ms, Ruhepuls in Schlägen je Minute, Tiefschlaf in Minuten") { $0.difference },
        .whole("days_with") { Double($0.daysWith) },
        .whole("days_without") { Double($0.daysWithout) },
        .whole("certainty_pct") { $0.certainty * 100 },
    ])
    static let marker = Table<BioAgeReport.Marker>([
        .choice("name", BioAgeReport.Marker.Name.allCases.map(\.rawValue)) { $0.name },
        .text("value") { $0.valueText },
        .text("target") { $0.targetText },
        .decimal("years", note: "negativ macht jünger") { $0.years },
    ])
    static let bodyShort = Table<ShareableBodyAge>([
        .decimal("biological_age") { $0.biological },
        .whole("age_years") { Double($0.ageYears) },
    ])
    static let body = Table<ShareableBodyAge>(bodyShort.columns + [
        .whole("confidence_pct") { $0.confidence * 100 },
        .decimal("week_change_years", 2) { $0.weekChange },
        .date("calculated_on") { $0.asOf },
        .date("next_update") { $0.nextUpdate },
        .list("markers", marker, required: true, note: "Einflüsse aus Alltag, Schlaf, Fitness und Gewohnheiten") { $0.markers },
    ])

    // MARK: Übersicht von heute

    struct TrainingToday: Sendable { let plan: String?, units: [UnitRow], workouts: [WorkoutRow], phase: String? }
    static let trainingToday = Table<TrainingToday>([
        .text("active_plan") { $0.plan },
        .list("units", unit, required: true, note: "heute geplant") { $0.units },
        .list("workouts", workout, required: true, note: "heute erledigt") { $0.workouts },
        .choice("phase", TrainingStatusReport.Phase.allCases.map(\.rawValue), required: false) { $0.phase },
    ])
    static let journalToday = Table<[JournalEntry]>([.list("entries", entry, required: true, note: "heute beantwortet") { $0 }])
}

extension ExerciseBlock {
    var workSets: [StrengthSet] { sets.filter { $0.kind != .warmup } }
    var warmupCount: Int { sets.filter { $0.kind == .warmup }.count }
}
extension JournalTag {
    var kindName: String {
        switch input { case .yesNo: "yes_no"; case .amount: "amount"; case .scale: "scale" }
    }
}
extension PlannedWorkout {
    /// Ändert sich, sobald sich an der Einheit etwas ändert. Erledigt zählt nicht mit.
    public func revision(week: Int) -> String {
        Stable.short([title, kind.rawValue, String(targetMinutes), routineID?.uuidString ?? "-", String(week), String(weekday)].joined(separator: "\u{1F}"))
    }
}
