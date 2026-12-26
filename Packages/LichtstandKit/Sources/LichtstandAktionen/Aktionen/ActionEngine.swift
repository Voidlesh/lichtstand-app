import Foundation
import LichtstandKit

/// Ergebnis einer Änderung, ohne sie schon ausgeführt zu haben.
public struct ActionOutcome: Sendable {
    /// „300 ml Wasser eingetragen“
    public let summary: String
    /// Dasselbe, solange es noch nicht geschehen ist: „Plan „Laufen“ starten“
    public let proposal: String
    public internal(set) var edits: [Edit]
    /// Geht an die KI: ausgeführt mit `change_id`, oder `shown_to_user`, solange die Karte auf Zustimmung wartet.
    public let reply: JSONValue
    /// Mahlzeiten und Änderungen an Plänen und vorhandenen Routinen führt die App nie ohne Zustimmung aus.
    public let needsConfirmation: Bool
    /// Bei einer Rücknahme: die zurückgenommene Änderung.
    public var target: UUID?

    /// Dieselbe Änderung, die aber auf die Person wartet.
    var asProposal: ActionOutcome {
        var fields = reply.fields ?? [:]
        fields["summary"] = nil; fields["change_id"] = nil; fields["state"] = "shown_to_user"
        return ActionOutcome(summary: summary, proposal: proposal, edits: edits, reply: .object(fields), needsConfirmation: true, target: target)
    }
}

/// Rechnet aus einem Aufruf aus, was sich ändern würde. Reine Funktion.
public enum ActionEngine {
    /// `skipping`: in der Vorschau abgewählte Zeilen von `change_plan`.
    public static func plan(_ id: String, _ arguments: JSONValue, channel: ActionSpec.Channel, skipping: Set<Int> = [], in context: EditContext) -> Result<ActionOutcome, ActionFailure> {
        do {
            // Vor der Form: Deren Grenze gilt für ml und mg zugleich und sagte bei zu viel Koffein das Falsche.
            if id == "log_drink" { try checkAmount(arguments) }
            let spec = try ActionCatalog.checked(id, arguments, kind: .write, channel: channel)
            let outcome = try outcome(spec, arguments, skipping, context).markingOrigin(in: context)
            // Mit fremdem Text oder einem Foto im Gespräch wartet jede Änderung auf die Person.
            return .success(context.asksFirst && !outcome.needsConfirmation ? outcome.asProposal : outcome)
        } catch let failure as ActionFailure { return .failure(failure) } catch { return .failure(.unknown) }
    }

    /// Vorschau einer Planänderung, Zeile für Zeile.
    public static func review(_ arguments: JSONValue, skipping: Set<Int> = [], in context: EditContext) -> Result<PlanReview, ActionFailure> {
        do {
            _ = try ActionCatalog.checked("change_plan", arguments, kind: .write, channel: .assistant)
            return .success(PlanEditor.review(arguments["edits"]?.items ?? [], of: try trainingPlan(arguments, context), skipping: skipping, in: context))
        } catch let failure as ActionFailure { return .failure(failure) } catch { return .failure(.unknown) }
    }

    private static func outcome(_ spec: ActionSpec, _ arguments: JSONValue, _ skipping: Set<Int>, _ context: EditContext) throws -> ActionOutcome {
        switch spec.id {
        case "log_drink": return try drink(arguments, context)
        case "log_meal": return try meal(arguments, context)
        case "set_journal_entry": return try journal(arguments, context)
        case "log_workout": return try workout(arguments, context)
        case "save_routine": return try routine(arguments, context)
        case "create_plan": return try create(arguments, context)
        case "change_plan": return try change(arguments, skipping, context)
        case "set_plan_status": return try status(arguments, context)
        case "undo_change": return try undo(arguments, context)
        case "remember": return try remember(arguments, skipping, context)
        case "forget": return try forget(arguments, context)
        case "save_check_in": return try saveCheckIn(arguments, context)
        case "delete_check_in": return try deleteCheckIn(arguments, context)
        default: throw ActionFailure.unknown
        }
    }

    private static func result(_ summary: String, _ edits: [Edit], proposal: String? = nil, confirm: Bool = false, _ extra: [String: JSONValue] = [:], target: UUID? = nil, in context: EditContext) -> ActionOutcome {
        let state: [String: JSONValue] = confirm ? ["state": "shown_to_user"] : [
            "summary": .string(Format.sentence(summary, max: ActionResults.longestSummary) ?? "Ausgeführt"),
            "change_id": .string(ShortID.text(context.changeID, among: context.changes.map(\.id))),
        ]
        return ActionOutcome(summary: summary, proposal: proposal ?? summary, edits: edits, reply: .object(state.merging(extra) { _, new in new }), needsConfirmation: confirm, target: target)
    }

    /// Dieselbe Antwort, wenn erst beim Ausführen auffällt, dass die Person zustimmen muss.
    static func waiting(_ reply: JSONValue) -> JSONValue { reply["state"] == nil ? ["state": "shown_to_user"] : reply }

    // MARK: Zeitpunkt

    private static func day(_ arguments: JSONValue, _ context: EditContext) throws -> DayKey {
        guard let text = arguments["date"]?.text else { return context.today }
        guard let day = DayKey(isoText: text) else { throw ActionFailure.invalid(.init("Feld date: erwartet ein Datum als JJJJ-MM-TT.", user: "Das ist kein gültiger Tag.")) }
        guard day <= context.today else { throw ActionFailure.invalid(.init("Feld date liegt in der Zukunft, heute ist \(context.today).", user: "Der Tag liegt in der Zukunft.")) }
        guard context.today.number - day.number <= ActionLimits.oldestDays else { throw ActionFailure.invalid(.init("Feld date liegt mehr als \(ActionLimits.oldestDays) Tage zurück.", user: "Das ist mehr als \(ActionLimits.oldestDays) Tage her.")) }
        return day
    }
    /// Ohne Uhrzeit jetzt, an einem früheren Tag mittags.
    private static func moment(_ arguments: JSONValue, _ context: EditContext) throws -> Date {
        let day = try day(arguments, context)
        guard let time = arguments["time"]?.text.flatMap(ClockTime.init) else {
            return day == context.today ? context.now : day.start(context.calendar).addingTimeInterval(43_200)
        }
        let date = day.at(time, context.calendar)
        guard date <= context.now else { throw ActionFailure.invalid(.init("Feld time liegt in der Zukunft, es ist \(context.now.clock(context.calendar)) Uhr.", user: "Die Uhrzeit liegt in der Zukunft.")) }
        return date
    }
    private static func when(_ date: Date, _ context: EditContext) -> String { when(DayKey(date, calendar: context.calendar), context) }
    /// „ am 12.6.“, am selben Tag nichts. Der Text bleibt im Verlauf stehen, „heute“ und „gestern“ wären dort bald falsch.
    private static func when(_ day: DayKey, _ context: EditContext) -> String { day == context.today ? "" : " am \(day.day).\(day.month)." }

    // MARK: Einträge

    private static func checkAmount(_ arguments: JSONValue) throws {
        guard let kind = arguments["kind"]?.text, let amount = arguments["amount"]?.double,
              let (range, what) = ["water": (ActionLimits.water, "ml Wasser"), "caffeine": (ActionLimits.caffeine, "mg Koffein")][kind] else { return }
        guard range.contains(amount) else {
            throw ActionFailure.invalid(.init("Auf einmal gehen \(Format.range(range)) \(what).", user: "Nicht eingetragen. Auf einmal gehen \(Format.shownRange(range)) \(what)."))
        }
    }

    private static func drink(_ arguments: JSONValue, _ context: EditContext) throws -> ActionOutcome {
        let isWater = arguments["kind"]?.text == "water", amount = arguments["amount"]?.double ?? 0
        let unit = isWater ? "ml" : "mg"
        let value = LocalValue(id: context.changeID, kind: isWater ? .water : .caffeine, amount: amount, date: try moment(arguments, context))
        let what = "\(Format.number(amount)) \(unit) \(isWater ? "Wasser" : "Koffein")\(when(value.date, context))"
        return result("\(what) eingetragen", [.drink(value, isAdded: true)], proposal: "\(what) eintragen", in: context)
    }

    private static func meal(_ arguments: JSONValue, _ context: EditContext) throws -> ActionOutcome {
        let items = try (arguments["items"]?.items ?? []).map { item in
            do { return try JSONDecoder().decode(MealEstimate.Item.self, from: item.encoded()) } catch { throw ActionFailure.invalid(.init("Feld items lässt sich nicht lesen.", user: "Die Lebensmittel lassen sich nicht lesen.")) }
        }
        for (index, item) in items.enumerated() where EstimateCheck.review(MealEstimate(isFood: true, items: [item]), own: []).items.isEmpty {
            throw ActionFailure.invalid(.init("Feld items[\(index)]: Die Nährwerte von „\(item.name)“ passen nicht zusammen. Angaben je 100 g, Kalorien passend zu Protein, Kohlenhydraten und Fett.", user: "Die Nährwerte von „\(item.name)“ passen nicht zusammen."))
        }
        let foods = EstimateCheck.review(MealEstimate(isFood: true, items: items), own: context.ownFoods).items
        let slot = arguments["slot"]?.text.flatMap(MealSlot.init) ?? .snack, date = try moment(arguments, context)
        return meals(foods.map { MealEntry(date: date, slot: slot, food: $0.food, grams: $0.grams) }, in: context)
    }

    /// Schreibt Tag und Uhrzeit einer Mahlzeit oder eines Getränks fest. Wer erst morgen zustimmt, trägt sie trotzdem für den Tag des Vorschlags ein.
    /// Von einem Vorschlag fürs Gedächtnis bleibt an der Stelle privater Einträge nur ein Strich: Auch der Verlauf hält sie nicht fest.
    static func dated(_ arguments: JSONValue, _ outcome: ActionOutcome, in context: EditContext) -> JSONValue {
        if case .memory = outcome.edits.first, let entries = arguments["entries"]?.items {
            return ["entries": .array(entries.map { PrivateWords.hide(memory: $0.text ?? "") ? .string(Memory.withheld) : $0 })]
        }
        let date: Date? = switch outcome.edits.first {
        case .meal(before: nil, after: let meal?): meal.date
        case .drink(let value, isAdded: true): value.date
        default: nil
        }
        guard let date, var fields = arguments.fields else { return arguments }
        fields["date"] = .string(DayKey(date, calendar: context.calendar).description)
        fields["time"] = .string(date.clock(context.calendar))
        return .object(fields)
    }

    /// Die Mahlzeit aus `arguments`, wie die Person sie auf der Prüfseite berichtigt hat.
    static func corrected(_ foods: [MealEntry], of arguments: JSONValue?, in context: EditContext) -> ActionOutcome {
        let typed = (arguments?["items"]?.items ?? []).compactMap { $0["name"]?.text }
        return meals(foods, in: context).markingOrigin(in: context, typed: typed)
    }

    /// Die Lebensmittel einer Mahlzeit, wie sie vorgeschlagen oder vom Nutzer berichtigt sind.
    private static func meals(_ foods: [MealEntry], in context: EditContext) -> ActionOutcome {
        var meals = foods
        for i in meals.indices { meals[i].id = meals.count == 1 ? context.changeID : Stable.id(context.changeID, "meal-\(i)") }
        let kcal = meals.reduce(0.0) { $0 + $1.nutrients.kcal }.rounded(), names = meals.map(\.food.name)
        let list = names.prefix(3).joined(separator: ", ") + (names.count > 3 ? " und \(names.count - 3) mehr" : "")
        let title = meals.first.map { $0.slot.name + when($0.date, context) } ?? ""
        return result("\(title): \(list), \(Format.number(kcal)) kcal", meals.map { .meal(before: nil, after: $0) }, confirm: true, ["kcal": .number(kcal)], in: context)
    }

    private static func journal(_ arguments: JSONValue, _ context: EditContext) throws -> ActionOutcome {
        let id = arguments["tag_id"]?.text ?? "", day = try day(arguments, context)
        // Verborgene, nicht freigegebene und unbekannte Einträge klingen gleich, sonst verriete die Antwort den Unterschied.
        guard let tag = context.tags.first(where: { $0.id == id }) else { throw ActionFailure.notFound(.init("Einen freigegebenen Eintrag mit der Kennung \(id) gibt es nicht.", user: "Diesen Eintrag gibt es im Journal nicht.")) }
        let before = context.data.journal.first { $0.day == day && $0.tagID == id }, on = when(day, context)
        guard let value = arguments["value"]?.double else {
            guard before != nil else { throw ActionFailure.notFound(.both("„\(tag.name)“ ist für den Tag nicht beantwortet.")) }
            return result("„\(tag.name)“\(on) geleert", [.journal(day: day, tagID: id, before: before, after: nil)], proposal: "„\(tag.name)“\(on) leeren", in: context)
        }
        let text: String
        switch tag.input {
        case .yesNo:
            guard value == 0 || value == 1 else { throw ActionFailure.invalid(.init("Feld value: „\(tag.name)“ erwartet 1 für ja oder 0 für nein.", user: "Bei „\(tag.name)“ geht nur Ja oder Nein.")) }
            text = value == 1 ? "mit „Ja“" : "mit „Nein“"
        case .scale:
            guard ActionLimits.scale.contains(value), value.rounded() == value else { throw ActionFailure.invalid(.init("Feld value: „\(tag.name)“ erwartet eine ganze Zahl von \(Format.range(ActionLimits.scale)).", user: "Bei „\(tag.name)“ gehen nur ganze Zahlen von \(Format.range(ActionLimits.scale)).")) }
            text = "\(Format.number(value)) von \(Format.number(ActionLimits.scale.upperBound))"
        case .amount(let unit, _): text = "\(Format.number(value)) \(unit)"
        }
        let after = JournalEntry(day: day, tagID: id, value: value, updated: context.now)
        // Ohne Doppelpunkt: „Stimmung: 4 von 5 eingetragen“ klänge, als wären vier von fünf Einträgen erledigt.
        return result("\(tag.name) \(text)\(on) eingetragen", [.journal(day: day, tagID: id, before: before, after: after)], proposal: "\(tag.name) \(text)\(on) eintragen", in: context)
    }

    private static func workout(_ arguments: JSONValue, _ context: EditContext) throws -> ActionOutcome {
        let start = try moment(arguments, context), minutes = arguments["minutes"]?.int ?? 0, end = start.addingTimeInterval(Double(minutes) * 60)
        guard end <= context.now else { throw ActionFailure.invalid(.both("Das Training wäre erst um \(end.clock(context.calendar)) Uhr zu Ende. Eingetragen wird nur, was vorbei ist.")) }
        let workout = Workout(id: context.changeID, kind: arguments["kind"]?.text.flatMap(WorkoutKind.init) ?? .other, start: start, end: end,
                              effort: arguments["effort"]?.double, isManual: true)
        let overlaps = context.recorded.contains { $0.start < end && $0.end > start }
        let what = "\(workout.kind.name), \(minutes) Min.\(when(start, context))"
        let hint = context.asksFirst ? "Zu dieser Zeit gab es schon ein Training. War es dasselbe, soll die Person den Vorschlag verwerfen, sonst zählen beide zur Belastung."
            : "Zu dieser Zeit gab es schon ein Training, jetzt zählen beide zur Belastung. Frag nach, ob es dasselbe war. Dann nimm diesen Eintrag mit undo_change zurück."
        return result("\(what) nachgetragen", [.workout(before: nil, after: workout)], proposal: "\(what) nachtragen", overlaps ? ["hint": .string(hint)] : [:], in: context)
    }

    // MARK: Routinen und Pläne

    private static func routine(_ arguments: JSONValue, _ context: EditContext) throws -> ActionOutcome {
        let old = try arguments["id"]?.text.map { text -> Routine in
            let id = try PlanBuilder.routine(text, in: context)
            guard let routine = context.data.routines.first(where: { $0.id == id }) else { throw ActionFailure.notFound(.init("Die Routine \(text) gibt es nicht.", user: "Diese Routine gibt es nicht mehr.")) }
            return routine
        }
        let id = old?.id ?? Stable.id(context.changeID, "routine")
        var unused = old?.blocks ?? []
        let blocks = try (arguments["blocks"]?.items ?? []).enumerated().map { index, value -> ExerciseBlock in
            let exerciseID = value["exercise_id"]?.text ?? "", place = "Feld blocks[\(index)]"
            guard let exercise = context.exercise(exerciseID) else { throw ActionFailure.invalid(.init("\(place): Die Übung \(exerciseID) gibt es nicht. Suche sie mit search_exercises.", user: "Eine der Übungen gibt es nicht.")) }
            let reps = value["reps"]?.int, seconds = value["seconds"]?.int
            guard exercise.isTimed ? seconds != nil && reps == nil : reps != nil && seconds == nil else {
                throw ActionFailure.invalid(.init("\(place): „\(exercise.name)“ braucht \(exercise.isTimed ? "seconds statt reps" : "reps statt seconds").",
                                                          user: exercise.isTimed ? "„\(exercise.name)“ zählt nach Zeit, nicht nach Wiederholungen." : "„\(exercise.name)“ zählt nach Wiederholungen, nicht nach Zeit."))
            }
            let count = value["sets"]?.int ?? 1, weight = value["weight_kg"]?.double ?? 0, rest = value["rest_seconds"]?.int ?? 0
            // Aufwärmsätze, Notiz und Supersatz kennt der Aufruf nicht. Sie bleiben vom alten Stand der Übung.
            let same = unused.firstIndex { $0.exerciseID == exerciseID }.map { unused.remove(at: $0) }
            var block = same ?? ExerciseBlock(id: Stable.id(context.changeID, "block-\(index)"), exerciseID: exerciseID, sets: [])
            block.restSeconds = rest
            let first = block.workSets.first
            let isSame = block.workSets.count == count && first?.reps ?? 0 == reps ?? 0 && first?.seconds == seconds && first?.weightKg == weight
            if !isSame {
                let work = (0..<count).map { number in StrengthSet(id: Stable.id(context.changeID, "set-\(index)-\(number)"), weightKg: weight, reps: reps ?? 0, seconds: seconds) }
                block.sets = block.sets.filter { $0.kind == .warmup } + work
            }
            return block
        }
        var routine = Routine(id: id, name: arguments["name"]?.text ?? "", blocks: blocks, note: old?.note ?? "")
        routine.textsFromAI = old?.textsFromAI
        guard routine != old else { throw ActionFailure.invalid(.both("Die Routine ist schon genau so gesichert.")) }
        let exercises = blocks.count == 1 ? "1 Übung" : "\(blocks.count) Übungen"
        return result(old == nil ? "Routine „\(routine.name)“ mit \(exercises) angelegt" : "Routine „\(routine.name)“ geändert, \(exercises)",
                      [.routine(before: old, after: routine)], proposal: old == nil ? "Routine „\(routine.name)“ mit \(exercises) anlegen" : "Routine „\(routine.name)“ ändern, \(exercises)", confirm: old != nil, ["routine_id": .string(ShortID.text(id, among: context.data.routines.map(\.id)))], in: context)
    }

    private static func trainingPlan(_ arguments: JSONValue, _ context: EditContext) throws -> TrainingPlan {
        let id = try ShortID.find(arguments["plan_id"]?.text ?? "", among: context.data.plans.map(\.id), what: .plan)
        guard let plan = context.data.plans.first(where: { $0.id == id }) else { throw ActionFailure.notFound(.both("Diesen Plan gibt es nicht.")) }
        return plan
    }

    /// Rechnet mit denselben Regeln wie die Planseite, also mit pausiertem Plan und wiederhergestellten Routinen.
    private static func edits(saving plan: TrainingPlan, _ context: EditContext) -> [Edit] {
        var data = context.data
        let running = data.plans.first { $0.status == .active }.map { Set($0.trainingUnits.map(\.id)) } ?? []
        data.save(plan, completed: context.completed.intersection(running))
        return data.edits(since: context.data)
    }

    private static func create(_ arguments: JSONValue, _ context: EditContext) throws -> ActionOutcome {
        let plan = try PlanBuilder.plan(arguments, in: context), weeks = plan.weeks.count == 1 ? "1 Woche" : "\(plan.weeks.count) Wochen"
        return result("Plan „\(plan.name)“, \(weeks)\(plan.status == .active ? ", startet am \(plan.start.day).\(plan.start.month)." : ", als Entwurf")",
                      edits(saving: plan, context), confirm: true, ["plan_id": .string(ShortID.text(plan.id, among: context.data.plans.map(\.id)))], in: context)
    }

    private static func change(_ arguments: JSONValue, _ skipping: Set<Int>, _ context: EditContext) throws -> ActionOutcome {
        let review = PlanEditor.review(arguments["edits"]?.items ?? [], of: try trainingPlan(arguments, context), skipping: skipping, in: context)
        if let issue = review.changes.first(where: { !skipping.contains($0.id) && $0.issue != nil })?.issue { throw issue }
        guard review.after != review.before else { throw ActionFailure.invalid(.both("Am Plan ändert sich dadurch nichts.")) }
        let taken = review.changes.filter { !skipping.contains($0.id) }
        let name = review.after.name, words = Self.words(taken.map(\.id), of: arguments["edits"]?.items ?? [], taken.counted, name)
        return result(words.done, [.plan(before: review.before, after: review.after)], proposal: words.wish, confirm: true,
                      ["changes": .array(review.changes.filter { !skipping.contains($0.id) }.map { .string(Format.sentence($0.text, max: ActionResults.longestSummary) ?? "Änderung") })], in: context)
    }

    /// „geändert, 1 Änderung“ sagte dasselbe zweimal. Der alte Name steht nie da: Er kann etwas Geschütztes nennen.
    private static func words(_ taken: [Int], of edits: [JSONValue], _ counted: String, _ name: String) -> (done: String, wish: String) {
        let kinds = taken.map { edits[$0]["type"]?.text }
        if kinds == ["rename"], edits[taken[0]]["name"] != nil, edits[taken[0]]["goal"] == nil { return ("Plan in „\(name)“ umbenannt", "Plan in „\(name)“ umbenennen") }
        if counted.hasSuffix("Änderung") { return ("Plan „\(name)“ geändert", "Plan „\(name)“ ändern") }
        if counted.hasSuffix("Änderungen") { return ("Plan „\(name)“ an \(taken.count) Stellen geändert", "Plan „\(name)“ an \(taken.count) Stellen ändern") }
        return ("Plan „\(name)“ geändert, \(counted)", "Plan „\(name)“ ändern, \(counted)")
    }

    private static func status(_ arguments: JSONValue, _ context: EditContext) throws -> ActionOutcome {
        let old = try trainingPlan(arguments, context)
        guard let status = arguments["status"]?.text.flatMap(TrainingPlan.Status.init) else { throw ActionFailure.invalid(.init("Feld status fehlt.", user: "Es fehlt, was mit dem Plan passieren soll.")) }
        guard status != old.status else { throw ActionFailure.invalid(.both("Der Plan „\(old.name)“ hat diesen Status schon.")) }
        var plan = old
        switch (old.status, status) {
        case (.finished, _): throw ActionFailure.invalid(.init("Der Plan „\(old.name)“ ist beendet. Lege mit create_plan einen neuen an.", user: "Der Plan „\(old.name)“ ist beendet. Lege einen neuen an."))
        case (.draft, .paused), (.draft, .finished): throw ActionFailure.invalid(.both("Der Plan „\(old.name)“ ist ein Entwurf und läuft noch nicht."))
        case (.draft, .active):
            guard !old.trainingUnits.isEmpty else { throw ActionFailure.invalid(.both("Der Plan „\(old.name)“ enthält keine Einheit.")) }
            plan.status = .active; plan.start = max(old.start, context.today.monday)
        case (.paused, .active): plan = old.resumed(on: context.today)
        default: plan.status = status
        }
        let (done, wish) = switch status { case .active: ("gestartet", "starten"); case .paused: ("pausiert", "pausieren"); default: ("beendet", "beenden") }
        return result("Plan „\(old.name)“ \(done)", edits(saving: plan, context), proposal: "Plan „\(old.name)“ \(wish)", confirm: true, in: context)
    }

    // MARK: Gedächtnis

    /// Ein Eintrag wirkt gleich, mehrere sind ein Vorschlag, und aus fremdem Text auch ein einzelner. Das entscheidet die App, das Modell kann es nicht verlangen.
    private static func remember(_ arguments: JSONValue, _ skipping: Set<Int>, _ context: EditContext) throws -> ActionOutcome {
        guard context.usesMemory else { throw memoryIsOff }
        let review = MemoryReview(arguments, skipping: skipping, in: context), isProposal = review.rows.count > 1 || context.asksFirst
        let entries = review.rows.map { row -> JSONValue in
            switch row.outcome {
            case .success(let memory): isProposal ? ["status": "shown_to_user"] : ["status": "remembered", "id": .string(memory.code)]
            case .failure(let problem): refusal(problem)
            }
        }
        let added = review.rows.filter { !skipping.contains($0.id) }.compactMap(\.memory)
        guard let first = added.first else {
            let texts = Set(review.rows.compactMap(\.problem?.text)).sorted()
            throw ActionFailure.refused(["state": "refused", "entries": .array(entries)], user: texts.isEmpty ? "Es ist nichts ausgewählt." : texts.joined(separator: " "))
        }
        var reply: [String: JSONValue] = ["state": isProposal ? "shown_to_user" : "remembered", "entries": .array(entries)]
        if !isProposal { reply["change_id"] = .string(ShortID.text(context.changeID, among: context.changes.map(\.id))) }
        let what = added.count == 1 ? first.quoted : "\(added.count) Zeilen"
        return ActionOutcome(summary: "\(what) gemerkt", proposal: "\(what) merken", edits: added.map { .memory(before: nil, after: $0) }, reply: .object(reply), needsConfirmation: isProposal)
    }

    private static func refusal(_ problem: Memory.Problem) -> JSONValue {
        switch problem {
        case .known(let memory): ["status": "refused", "reason": "known", "id": .string(memory.code), "message": "Das steht schon im Gedächtnis."]
        case .full: ["status": "refused", "reason": "full", "message": "Das Gedächtnis ist voll. Frag, welcher Eintrag weg kann, und benutze dann forget."]
        case .hidden, .empty, .tooLong: ["status": "refused", "reason": "private", "message": "Das gehört zu den Themen, die Lichtstand sich nie merkt. Versuch es nicht mit anderen Worten."]
        }
    }

    private static func forget(_ arguments: JSONValue, _ context: EditContext) throws -> ActionOutcome {
        guard context.usesMemory else { throw memoryIsOff }
        // Einen verborgenen Eintrag gibt es für die KI nicht.
        let code = arguments["id"]?.text ?? ""
        guard let memory = context.data.memories.shareable.first(where: { $0.code == code }) else {
            throw ActionFailure.notFound(.init("Im Gedächtnis gibt es \(code) nicht oder nicht mehr.", user: "Das merke ich mir nicht mehr."))
        }
        // Ein Vorschlag nennt die Zeile nicht: Löscht die Person sie vorher selbst, bliebe sie sonst im Verlauf stehen. Die Karte zeigt sie.
        return result("\(memory.quoted) vergessen", [.memory(before: memory, after: nil)], proposal: "Gemerktes löschen", in: context)
    }
    static let memoryIsOff = ActionFailure.conflict(.init("In diesem Gespräch ist das Gedächtnis ausgeschaltet. Sag das kurz, wenn die Person darum gebeten hat.", user: "Das Gedächtnis ist ausgeschaltet."))
    /// In vertraulichen Gesprächen kann das Gedächtnis eingeschaltet sein, benutzt wird es dort trotzdem nicht zum Ändern.
    static func memoryIsClosed(_ id: String) -> ActionFailure {
        id == "forget"
            ? .conflict(.init("Dieses Gespräch ist vertraulich, hier löscht die App nichts Gemerktes. Sag der Person, dass sie das in den Einstellungen unter „Was ich mir merke“ selbst löschen kann.",
                              user: "In vertraulichen Gesprächen lösche ich nichts Gemerktes. Das geht in den Einstellungen unter „Was ich mir merke“."))
            : .conflict(.init("Dieses Gespräch ist vertraulich, hier merkt sich die App nichts. Sag das kurz und behaupte nicht, es sei gemerkt.", user: "In vertraulichen Gesprächen merke ich mir nichts."))
    }

    // MARK: Check-ins

    private static func checkIn(_ arguments: JSONValue, _ context: EditContext) throws -> CheckIn {
        // Einen verborgenen gibt es für das Modell nicht.
        let id = try ShortID.find(arguments["check_in_id"]?.text ?? "", among: context.data.checkIns.filter { $0.shareableTask != nil }.map(\.id), what: .checkIn)
        guard let found = context.data.checkIns[id: id] else { throw ActionFailure.notFound(.both("Diesen Check-in gibt es nicht.")) }
        return found
    }

    private static func saveCheckIn(_ arguments: JSONValue, _ context: EditContext) throws -> ActionOutcome {
        let old = try arguments["check_in_id"] == nil ? nil : checkIn(arguments, context)
        guard let rhythm = CheckInForm.read(rhythm: arguments["rhythm"]), let time = arguments["time"]?.text.flatMap(ClockTime.init) else {
            throw ActionFailure.invalid(.init("Feld rhythm oder time lässt sich nicht lesen.", user: "Der Zeitpunkt lässt sich nicht lesen."))
        }
        let draft = CheckIn(id: old?.id ?? Stable.id(context.changeID, "check-in"), title: arguments["title"]?.text ?? "", task: arguments["task"]?.text ?? "", rhythm: rhythm,
                            hour: time.hour, minute: time.minute, end: arguments["end"]?.text.flatMap(DayKey.init(isoText:)), isPaused: arguments["paused"]?.flag ?? false)
        let new: CheckIn
        do { new = try context.data.checkIns.checked(draft, at: context.now, calendar: context.calendar) } catch {
            throw ActionFailure.invalid(.init(error == .hiddenTask ? "Die Aufgabe nennt etwas, das Lichtstand nie an dich gibt. Versuch es nicht mit anderen Worten." : error.text, user: error.text))
        }
        guard new.settings != old?.settings else { throw ActionFailure.invalid(.both("Der Check-in ist schon genau so gesichert.")) }
        var extra: [String: JSONValue] = ["check_in_id": .string(ShortID.text(new.id, among: context.data.checkIns.map(\.id)))]
        if let next = new.next(after: context.now, calendar: context.calendar) { extra["next_date"] = .string(next.day.description) }
        return result("Check-in „\(new.title)“ \(old == nil ? "angelegt" : "geändert")", [.checkIn(before: old, after: new)], proposal: "Check-in „\(new.title)“ \(old == nil ? "anlegen" : "ändern")", extra, in: context)
    }

    private static func deleteCheckIn(_ arguments: JSONValue, _ context: EditContext) throws -> ActionOutcome {
        let old = try checkIn(arguments, context)
        return result("Check-in „\(old.title)“ gelöscht", [.checkIn(before: old, after: nil)], proposal: "Check-in „\(old.title)“ löschen", in: context)
    }

    // MARK: Rückgängig

    private static func undo(_ arguments: JSONValue, _ context: EditContext) throws -> ActionOutcome {
        // Fremde Änderungen sind für diese Quelle unsichtbar.
        let own = context.changes.filter { $0.source.isSame(as: context.source) }
        let id = try ShortID.find(arguments["change_id"]?.text ?? "", among: own.map(\.id), what: .change)
        guard let record = own.first(where: { $0.id == id }) else { throw ActionFailure.notFound(.both("Diese Änderung gibt es nicht.")) }
        let undo = UndoContext(data: context.data, completed: context.completed, now: context.now)
        try undo.check(record)
        // Mahlzeiten, Pläne und vorhandene Routinen ändert eine KI nie ohne Zustimmung, auch nicht zurück.
        let needsConsent = record.edits.contains { edit in
            switch edit { case .meal, .plan, .routine(before: .some, _): true; case .journal, .drink, .workout, .routine, .memory, .checkIn: false }
        }
        // Ohne Freigabe sieht `context` den Eintrag als leer. Ob die Person ihn seitdem geändert hat, darf die Antwort auch nicht verraten.
        let isHidden = record.edits.contains { edit in if case .journal(_, let tagID, _, _) = edit { !context.tags.contains { $0.id == tagID } } else { false } }
        return result(undo.summary(record), undo.edits(record), proposal: undo.proposal(record), confirm: needsConsent || isHidden || undo.data.isChanged(since: record), target: record.id, in: context)
    }

    /// Für den Knopf des Nutzers: jede Quelle, der ganze Stand, und eine Rückfrage nur nach eigenen Änderungen. Eine Antwort nach außen gibt es nicht.
    public static func undoing(_ record: ChangeRecord, in context: UndoContext) -> Result<ActionOutcome, ActionFailure> {
        do { try context.check(record) } catch let failure as ActionFailure { return .failure(failure) } catch { return .failure(.unknown) }
        return .success(ActionOutcome(summary: context.summary(record), proposal: context.proposal(record), edits: context.edits(record), reply: .null,
                                      needsConfirmation: context.data.isChanged(since: record), target: record.id))
    }
}

/// Die Einträge eines Vorschlags fürs Gedächtnis, wie sie jetzt gemerkt würden.
public struct MemoryReview: Sendable {
    public struct Row: Sendable, Identifiable {
        /// `text` ist bei einem privaten Eintrag leer.
        public let id: Int, text: String
        let outcome: Result<Memory, Memory.Problem>
        public var problem: Memory.Problem? { if case .failure(let problem) = outcome { problem } else { nil } }
        var memory: Memory? { try? outcome.get() }
    }
    public let rows: [Row]

    /// Der Reihe nach, damit auch zwei gleiche Einträge im selben Aufruf und die Grenze auffallen. Abgewählte zählen nicht mit.
    init(_ arguments: JSONValue, skipping: Set<Int>, in context: EditContext) {
        var book = context.data.memories, rows: [Row] = []
        for (index, value) in (arguments["entries"]?.items ?? []).enumerated() {
            let text = Memory.tidied(value.text ?? "")
            var trial = book
            var outcome: Result<Memory, Memory.Problem>
            do { outcome = .success(try trial.add(text, at: context.now, isOwn: false)) } catch { outcome = .failure(error) }
            if case .failure(.empty) = outcome { outcome = .failure(.hidden) }
            if !skipping.contains(index), case .success = outcome { book = trial }
            rows.append(Row(id: index, text: outcome.isHidden ? "" : text, outcome: outcome))
        }
        self.rows = rows
    }
}

private extension Result where Success == Memory, Failure == Memory.Problem {
    var isHidden: Bool { if case .failure(.hidden) = self { true } else { false } }
}

/// Der ungefilterte Stand für „Rückgängig“. Damit lässt sich nur zurücknehmen, für alles andere braucht es `EditContext`.
public struct UndoContext: Sendable {
    let data: EditableData, completed: Set<UUID>, now: Date
    public init(data: EditableData, completed: Set<UUID>, now: Date) { self.data = data; self.completed = completed; self.now = now }

    fileprivate func check(_ record: ChangeRecord) throws {
        guard record.state == .applied else { throw ActionFailure.invalid(.both("„\(record.summary)“ \(record.state.explanation).")) }
        guard record.target == nil, !record.edits.isEmpty else { throw ActionFailure.invalid(.both("„\(record.summary)“ lässt sich nicht zurücknehmen.")) }
        guard !record.isOlder(than: ChangeRecord.undoDays, at: now) else { throw ActionFailure.tooOld }
    }
    fileprivate func edits(_ record: ChangeRecord) -> [Edit] { data.undoing(record, completed: completed, at: now) }
    fileprivate func summary(_ record: ChangeRecord) -> String { "Zurückgenommen: \(content(record))" }
    fileprivate func proposal(_ record: ChangeRecord) -> String { "Zurücknehmen: \(content(record))" }
    /// „300 ml Wasser“ statt „300 ml Wasser eingetragen“, sonst widersprechen sich die beiden Wörter.
    private func content(_ record: ChangeRecord) -> String {
        for word in [" eingetragen", " nachgetragen", " angelegt", " gemerkt"] where record.summary.hasSuffix(word) { return String(record.summary.dropLast(word.count)) }
        return record.summary
    }
}

extension ChangeRecord.State {
    /// Setzt „Name“ fort: „… wartet noch auf Zustimmung“.
    var explanation: String {
        switch self {
        case .waiting: "wartet noch auf Zustimmung"
        case .running: "wird gerade ausgeführt"
        case .applied: "ist ausgeführt"
        case .declined: "wurde abgelehnt"
        case .undone: "ist schon zurückgenommen"
        case .failed: "wurde nicht ausgeführt"
        case .expired: "ist verfallen"
        case .withdrawn: "gilt nicht mehr"
        }
    }
}
