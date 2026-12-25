import Foundation
import LichtstandKit

/// Führt lesende Aktionen aus. Reine Funktion, rechnet nichts nach, sondern wählt aus fertigen Berichten aus.
public enum ActionReader {
    public static func run(_ id: String, _ arguments: JSONValue, channel: ActionSpec.Channel, in context: ReadContext) -> Result<JSONValue, ActionFailure> {
        do {
            let spec = try ActionCatalog.checked(id, arguments, kind: .read, channel: channel)
            if case .area(let area) = spec.access, !context.shared.contains(area) { throw ActionFailure.notShared }
            let value = try answer(spec.id, arguments, channel, context)
            do { try spec.result?.check(value) } catch { throw ActionFailure.broken }
            return .success(value)
        } catch let failure as ActionFailure { return .failure(failure) } catch { return .failure(.unknown) }
    }

    static func answer(_ id: String, _ arguments: JSONValue, _ channel: ActionSpec.Channel, _ context: ReadContext) throws -> JSONValue {
        switch id {
        case "get_overview": return overview(channel, context)
        case "get_sleep": return try days(Tables.sleep, arguments, channel, context)
        case "get_recovery": return try days(Tables.recovery, arguments, channel, context)
        case "get_load": return try days(Tables.load, arguments, channel, context)
        case "get_stress": return try days(Tables.stress, arguments, channel, context)
        case "get_vitals": return try days(Tables.vitals, arguments, channel, context)
        case "get_nutrition": return try days(Tables.nutrition, arguments, channel, context)
        case "get_body_age": return context.bodyAge.map { Tables.body.object(context.shared.contains(.journal) ? $0 : $0.withoutJournal) } ?? .object([:])
        case "get_workouts": return try workouts(arguments, channel, context)
        case "get_strength": return try strength(arguments, context)
        case "get_plans": return plans(context)
        case "search_exercises": return search(arguments, context)
        case "get_journal": return try journal(arguments, channel, context)
        case "show_chart": return try chart(arguments, context).reply
        case "suggest_research": return ["state": "shown_to_user"]      // zeigt nur eine Karte, ins Netz geht hier nichts
        case "get_calendar": return try appointments(arguments, context)
        case "get_check_ins": return checkIns(context)
        default: throw ActionFailure.unknown      // `get_changes` beantwortet der Server selbst
        }
    }

    // MARK: Zeitraum

    struct Period {
        let from: DayKey, to: DayKey
        var count: Int { to.number - from.number + 1 }
        var days: [DayKey] { (from.number...to.number).map(DayKey.init(number:)) }
        func contains(_ day: DayKey) -> Bool { from <= day && day <= to }
    }
    static let longestPeriod = ActionLimits.longestPeriod, longestDaily = 31

    private static func period(_ arguments: JSONValue, _ context: ReadContext) throws -> Period {
        guard let from = arguments["from"]?.text.flatMap(DayKey.init(isoText:)), let to = arguments["to"]?.text.flatMap(DayKey.init(isoText:)) else {
            throw ActionFailure.invalid(.init("Felder from und to: erwartet ein Datum als JJJJ-MM-TT.", user: "Der Zeitraum lässt sich nicht lesen."))
        }
        guard from <= to else { throw ActionFailure.invalid(.init("Feld from liegt nach to.", user: "Der Zeitraum endet vor seinem Anfang.")) }
        guard from <= context.today else { throw ActionFailure.invalid(.init("Feld from liegt in der Zukunft, heute ist \(context.today).", user: "Der Zeitraum liegt in der Zukunft.")) }
        // „Diese Woche“ endet am Sonntag: Kommende Tage haben noch keine Werte.
        let period = Period(from: from, to: min(to, context.today))
        guard period.count <= longestPeriod else { throw ActionFailure.invalid(.both("Höchstens \(longestPeriod) Tage auf einmal, das sind \(period.count).")) }
        return period
    }

    private static func usesWeeks(_ period: Period, _ channel: ActionSpec.Channel) -> Bool { channel == .assistant && period.count > longestDaily }
    private static func frame(_ period: Period, _ context: ReadContext, _ fields: [String: JSONValue]) -> JSONValue {
        let base: [String: JSONValue] = ["from": .string(period.from.description), "to": .string(period.to.description), "today": .string(context.today.description)]
        return .object(base.merging(fields) { _, new in new })
    }

    // MARK: Tage

    static func row(_ day: DayKey, _ context: ReadContext, meals: [DayKey: [MealEntry]]) -> DayRow {
        let ids = context.meals.map(\.id)
        let own = (meals[day] ?? []).map { MealRow(meal: $0, id: ShortID.text($0.id, among: ids), calendar: context.calendar) }
        return DayRow(day: context.days[day] ?? ShareableDay(day: day), calendar: context.calendar, meals: own)
    }
    private static func mealsByDay(_ context: ReadContext) -> [DayKey: [MealEntry]] {
        Dictionary(grouping: context.meals.filter { $0.date <= context.now }) { DayKey($0.date, calendar: context.calendar) }
    }

    private static func days(_ table: Table<DayRow>, _ arguments: JSONValue, _ channel: ActionSpec.Channel, _ context: ReadContext) throws -> JSONValue {
        let period = try period(arguments, context), meals = mealsByDay(context)
        let rows = period.days.map { day in (day: day, value: table.object(row(day, context, meals: meals))) }
            .filter { ($0.value.fields?.count ?? 0) > 1 }      // nur ein Datum: An dem Tag wurde nichts gemessen
        if usesWeeks(period, channel) { return frame(period, context, ["weeks": .array(weeks(rows, table, period))]) }
        return frame(period, context, ["days": .array(rows.map(\.value))])
    }

    /// Mittel je Woche von Montag bis Sonntag über die Tage mit Wert. Texte und Listen von Einträgen fallen weg.
    private static func weeks(_ rows: [(day: DayKey, value: JSONValue)], _ table: Table<DayRow>, _ period: Period) -> [JSONValue] {
        let groups = Dictionary(grouping: rows) { $0.day.monday }
        return groups.keys.sorted().map { monday in
            let own = groups[monday] ?? []
            var fields: [String: JSONValue] = [
                "from": .string(max(monday, period.from).description), "to": .string(min(monday.adding(6), period.to).description), "days": .number(Double(own.count)),
            ]
            for column in table.columns {
                let values = own.compactMap { $0.value[column.name] }
                if let mean = mean(values) { fields[column.name] = mean }
            }
            return .object(fields)
        }
    }
    private static func mean(_ values: [JSONValue]) -> JSONValue? {
        let numbers = values.compactMap(\.double)
        if !numbers.isEmpty { return .number(Format.rounded(numbers.reduce(0, +) / Double(numbers.count), 1)) }
        let lists = values.compactMap { $0.items?.compactMap(\.double) }.filter { $0.count == 5 }
        guard !lists.isEmpty else { return nil }
        return .array((0..<5).map { index in
            let sum = lists.reduce(0.0) { $0 + $1[index] }
            return .number(Format.rounded(sum / Double(lists.count), 1))
        })
    }

    // MARK: Diagramm

    /// Ein Diagramm braucht mindestens zwei Tage, sonst wäre es ein Punkt.
    static func chart(_ arguments: JSONValue, _ context: ReadContext) throws -> (request: ChartRequest, reply: JSONValue) {
        let period = try period(arguments, context)
        guard let metric = arguments["metric"]?.text.flatMap(ChartMetric.init) else { throw ActionFailure.unknown }
        let last = metric.needsFullDay ? min(period.to, context.today.adding(-1)) : period.to
        let days = (context.chartDays[metric] ?? []).filter { period.from <= $0 && $0 <= last }.count
        guard days >= ChartMetric.fewestDays else {
            throw ActionFailure.notFound(.init("In diesem Zeitraum gibt es dafür nur an \(days) Tagen Werte, das reicht für kein Diagramm. Der laufende Tag zählt bei Tagessummen nicht mit.", user: "Für ein Diagramm gibt es in diesem Zeitraum zu wenige Werte."))
        }
        let request = ChartRequest(metric: metric, from: period.from, to: period.to)
        return (request, ["metric": .string(metric.rawValue), "from": .string(period.from.description), "to": .string(period.to.description), "days": .number(Double(days))])
    }

    // MARK: Training

    private static func workoutRows(_ context: ReadContext, _ period: Period) -> [WorkoutRow] {
        let ids = context.workouts.map(\.id)
        return context.workouts.filter { period.contains(DayKey($0.start, calendar: context.calendar)) }
            .map { WorkoutRow(workout: $0, id: ShortID.text($0.id, among: ids), calendar: context.calendar) }
    }

    private static func workouts(_ arguments: JSONValue, _ channel: ActionSpec.Channel, _ context: ReadContext) throws -> JSONValue {
        let period = try period(arguments, context), rows = workoutRows(context, period)
        guard usesWeeks(period, channel) else { return frame(period, context, ["workouts": .array(rows.map(Tables.workout.object))]) }
        let groups = Dictionary(grouping: rows) { DayKey($0.workout.start, calendar: context.calendar).monday }
        let weeks = groups.keys.sorted().map { monday -> JSONValue in
            let own = groups[monday] ?? [], minutes = own.reduce(0.0) { $0 + $1.workout.minutes }
            let kinds = Dictionary(grouping: own, by: \.workout.kind.rawValue).mapValues { JSONValue.number(Double($0.count)) }
            return ["from": .string(max(monday, period.from).description), "to": .string(min(monday.adding(6), period.to).description),
                    "workouts": .number(Double(own.count)), "minutes": .number(minutes.rounded()), "kinds": .object(kinds)]
        }
        return frame(period, context, ["weeks": .array(weeks)])
    }

    static func strengthSummary(_ context: ReadContext) -> [String: JSONValue] {
        let used = Set(context.sessions.flatMap { $0.blocks.map(\.exerciseID) }).filter(IDForm.exercise.fits).sorted()
        let lifts = used.map { lift($0, context) }.filter { !$0.progress.lastSets.isEmpty }
        let muscles = Muscle.allCases.map { MuscleRow(muscle: $0, sets: context.strength?.weeklySets[$0], freshness: context.strength?.muscleFreshness[$0]) }
        return ["exercises": .array(lifts.map(Tables.lift.object)), "muscles": .array((context.strength == nil ? [] : muscles).map(Tables.muscle.object))]
    }
    private static func lift(_ id: String, _ context: ReadContext) -> LiftRow {
        let last = context.sessions.filter { session in session.blocks.contains { $0.exerciseID == id && $0.sets.contains(where: \.done) } }.map(\.start).max()
        return LiftRow(progress: StrengthMath.progress(for: id, in: context.sessions), name: context.exercise(id)?.name, last: last, calendar: context.calendar)
    }
    private static func strength(_ arguments: JSONValue, _ context: ReadContext) throws -> JSONValue {
        guard let id = arguments["exercise_id"]?.text else { return .object(strengthSummary(context)) }
        guard context.exercise(id) != nil else { throw ActionFailure.notFound(.init("Die Übung \(id) gibt es nicht. Suche sie mit search_exercises.", user: "Diese Übung gibt es nicht.")) }
        let row = lift(id, context)
        return ["exercises": .array(row.progress.lastSets.isEmpty ? [] : [Tables.lift.object(row)])]
    }

    static func unitRows(_ units: [PlannedWorkout], week: Int, _ context: ReadContext) -> [UnitRow] {
        let all = context.plans.flatMap(\.trainingUnits).map(\.id), routines = context.routines.map(\.id)
        return units.sorted { ($0.weekday, $0.title) < ($1.weekday, $1.title) }.map { unit in
            UnitRow(unit: unit, id: ShortID.text(unit.id, among: all), revision: unit.revision(week: week),
                    routine: unit.routineID.map { ShortID.text($0, among: routines) }, isDone: unit.isDone || context.completed.contains(unit.id))
        }
    }
    private static func plans(_ context: ReadContext) -> JSONValue {
        let planIDs = context.plans.map(\.id), routineIDs = context.routines.map(\.id)
        let plans = context.plans.map { plan -> PlanRow in
            let weeks = plan.weeks.enumerated().map { index, units in
                WeekRow(number: index + 1, start: plan.start.adding(index * 7), units: unitRows(units, week: index + 1, context))
            }
            let current = plan.status == .active ? plan.weekIndex(for: context.today).map { $0 + 1 } : nil
            return PlanRow(plan: plan, id: ShortID.text(plan.id, among: planIDs), currentWeek: current, weeks: weeks)
        }
        let routines = context.routines.map { routine in
            RoutineRow(routine: routine, id: ShortID.text(routine.id, among: routineIDs), blocks: routine.blocks.filter { IDForm.exercise.fits($0.exerciseID) }.map { BlockRow(block: $0, name: context.exercise($0.exerciseID)?.name) })
        }
        return ["plans": .array(plans.map(Tables.plan.object)), "routines": .array(routines.map(Tables.routine.object))]
    }

    private static func search(_ arguments: JSONValue, _ context: ReadContext) -> JSONValue {
        let hits = ExerciseSearch(custom: context.customExercises.filter { IDForm.exercise.fits($0.id) }).matches(arguments["query"]?.text ?? "", muscle: arguments["muscle"]?.text.flatMap(Muscle.init),
                                                                           equipment: arguments["equipment"]?.text.flatMap(Equipment.init))
        let shown = hits.prefix(20).map { exercise -> JSONValue in
            ["id": .string(exercise.id), "name": .string(Format.outgoing(exercise.name) ?? "Ohne Namen"), "muscles": .array(exercise.primary.map { .string($0.rawValue) }),
             "equipment": .string(exercise.equipment.rawValue), "is_timed": .bool(exercise.isTimed)]
        }
        return ["exercises": .array(Array(shown)), "total": .number(Double(hits.count))]
    }

    // MARK: Journal

    private static func journal(_ arguments: JSONValue, _ channel: ActionSpec.Channel, _ context: ReadContext) throws -> JSONValue {
        let period = try period(arguments, context), journal = context.journal.readable(in: channel)
        let entries = journal.entries.filter { period.contains($0.day) }.sorted { ($0.day, $0.tagID) < ($1.day, $1.tagID) }
        var fields: [String: JSONValue] = [
            "tags": .array(journal.tags.map(Tables.tag.object)), "insights": .array(journal.insights.map(Tables.insight.object)),
            "not_shared": .number(Double(journal.notShared)),
        ]
        if usesWeeks(period, channel) {
            let weeks = Dictionary(grouping: entries) { $0.day.monday }
            fields["weeks"] = .array(weeks.keys.sorted().map { monday -> JSONValue in
                let from = max(monday, period.from), to = min(monday.adding(6), period.to)
                return ["from": .string(from.description), "to": .string(to.description), "tags": .array(means(weeks[monday] ?? []))]
            })
        } else { fields["entries"] = .array(entries.map(Tables.entry.object)) }
        return frame(period, context, fields)
    }

    /// Je Eintrag die Zahl der Tage und das Mittel.
    private static func means(_ entries: [JournalEntry]) -> [JSONValue] {
        let byTag = Dictionary(grouping: entries, by: \.tagID)
        return byTag.keys.sorted().map { id -> JSONValue in
            let values: [Double] = (byTag[id] ?? []).map(\.value), count = Double(values.count)
            let mean: Double = values.reduce(0, +) / count
            return ["tag_id": .string(id), "days": .number(count), "mean": .number(Format.rounded(mean, 2))]
        }
    }

    // MARK: Check-ins

    /// Einen, dessen Aufgabe etwas Geschütztes nennt, gibt es für das Modell nicht.
    private static func checkIns(_ context: ReadContext) -> JSONValue {
        let ids = context.checkIns.map(\.id)
        return ["check_ins": .array(context.checkIns.filter { $0.shareableTask != nil }.map { CheckInForm.table.object(CheckInRow($0, id: ShortID.text($0.id, among: ids), now: context.now, calendar: context.calendar)) })]
    }

    // MARK: Übersicht

    private static func overview(_ channel: ActionSpec.Channel, _ context: ReadContext) -> JSONValue {
        let areas = ShareArea.allCases.filter(context.shared.contains).map { ($0.rawValue, overview($0, channel, context)) }
        return ["as_of": .string(context.now.stamp(context.calendar)), "today": .string(context.today.description), "is_demo": .bool(context.isDemo),
                "areas": .object(Dictionary(uniqueKeysWithValues: areas))]
    }

    /// Der Beitrag eines Bereichs zu `get_overview`. Der Export benutzt dieselbe Funktion.
    static func overview(_ area: ShareArea, _ channel: ActionSpec.Channel, _ context: ReadContext) -> JSONValue {
        func today(_ table: Table<DayRow>) -> JSONValue { table.object(row(context.today, context, meals: mealsByDay(context))) }
        switch area {
        case .sleep: return today(Tables.sleep)
        case .recovery: return today(Tables.recovery)
        case .load: return today(Tables.load)
        case .stress: return today(Tables.stress)
        case .vitals: return today(Tables.vitals)
        case .nutrition: return today(Tables.nutritionToday)
        case .body: return context.bodyAge.map(Tables.bodyShort.object) ?? .object([:])
        case .journal: return Tables.journalToday.object(context.journal.readable(in: channel).entries.filter { $0.day == context.today }.sorted { $0.tagID < $1.tagID })
        case .training:
            let plan = context.plans.first { $0.status == .active }, week = plan?.weekIndex(for: context.today)
            var units = week.flatMap { index in plan.map { unitRows($0.weeks[index].filter { $0.weekday == context.today.weekday }, week: index + 1, context) } } ?? []
            var workouts = workoutRows(context, Period(from: context.today, to: context.today)), name = plan?.name
            // Die Übersicht steht ungefragt am Anfang jedes Gesprächs und in der Anfrage für Karten. Namen von einer verbundenen KI nennt erst `get_plans`, Titel anderer Apps erst `get_workouts`.
            if channel == .assistant {
                name = name.map { context.foreign.neutral($0, ForeignTexts.plan) }
                for i in units.indices { units[i].unit.title = context.foreign.neutral(units[i].unit.title, ForeignTexts.unit) }
                for i in workouts.indices { workouts[i].workout.title = workouts[i].workout.hasOwnTitle ? workouts[i].workout.title.map { context.foreign.neutral($0, ForeignTexts.workout) } : nil }
            }
            return Tables.trainingToday.object(.init(plan: name, units: units, workouts: workouts, phase: context.phase))
        }
    }
}
