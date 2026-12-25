import Foundation
import Testing
@testable import LichtstandAktionen
@testable import LichtstandKit

/// Beispielwelt für die Aktionen: volle Beispieldaten über 120 Tage bis Mittwoch, 19 Uhr.
struct World: Sendable {
    var own: UserCollections, records: [DayKey: DayRecord], output: EngineOutput
    var now = at(lastDay, 19)

    static let shared: World = {
        let demo = DemoData.make(days: 120, now: at(lastDay, 19), calendar: berlin)
        return World(own: UserCollections(demo: demo), records: demo.input.records)
    }()

    init(own: UserCollections, records: [DayKey: DayRecord]) { self.own = own; self.records = records; output = EngineOutput(); compute() }

    /// Rechnet alles neu, damit ein Wert auch auf dem Umweg über die Berichte auffiele.
    mutating func compute() {
        let input = EngineInput(records: records, profile: own.profile, strength: own.sessions, journal: own.journal, tags: own.tags, meals: own.meals, customExercises: own.customExercises, wakeAlarm: own.wakeAlarm)
        output = Engine.run(input, now: now, calendar: berlin)
    }

    /// Ein Wecker für jeden Tag. Danach `compute()`, damit Schlafplan und Energieverlauf ihm folgen.
    mutating func setAlarm(_ hour: Int, _ minute: Int) {
        own.wakeAlarm.hour = hour; own.wakeAlarm.minute = minute; own.wakeAlarm.weekdays = Array(1...7)
        own.wakeAlarm = own.wakeAlarm.armed(at: now, calendar: berlin)
    }

    /// Kommen Blutdruck, Blutzucker und Laborwert dort an, wo gerechnet und exportiert wird? Sonst wäre eine Probe blind.
    func carriesMarks(on day: DayKey) -> Bool { records[day]?.carriesMarks(until: now) == true && own.labResults.contains { $0.value == CanaryValue.lab.value } }

    /// Der Kalender des iPhones, wie ihn die App für einen Aufruf gelesen hätte.
    var appointments = CalendarAnswer.read(sampleAppointments, calendars: ["arbeit"])

    var read: ReadContext {
        var context = ReadContext(own, Settled(), records: records, output: output, completed: Set(own.plans.flatMap { Array($0.doneUnits) }), now: now, calendar: berlin, isDemo: false)
        context.appointments = appointments
        return context
    }
    func edit(_ id: UUID = UUID(), source: ChangeRecord.Source = .assistant, completed: Set<UUID> = []) -> EditContext {
        EditContext(own, completed: completed, changeID: id, source: source, now: now, calendar: berlin)
    }
    func get(_ id: String, _ arguments: JSONValue = [:], _ channel: ActionSpec.Channel = .assistant) -> JSONValue {
        switch ActionReader.run(id, arguments, channel: channel, in: read) { case .success(let value): value; case .failure(let failure): .string("Fehler: \(failure)") }
    }
}

extension AreaExport {
    static func data(_ area: ShareArea, in context: ReadContext) -> JSONValue {
        do { return try content(area, in: context) } catch { Issue.record("Export \(area): \(error)"); return [:] }
    }
}

let sampleAppointments = [
    Appointment(start: at(lastDay, 9), end: at(lastDay, 10), isAllDay: false, title: "Teamrunde"),
    Appointment(start: at(lastDay, 20), end: at(lastDay, 21), isAllDay: false, title: nil),
]

func period(_ days: Int) -> JSONValue { ["from": .string(lastDay.adding(1 - days).description), "to": .string(lastDay.description)] }

/// Ein gültiger Aufruf einer lesenden Aktion.
func question(_ spec: ActionSpec, days: Int) -> JSONValue {
    switch spec.id {
    case "search_exercises": ["query": "Kniebeuge"]
    case "suggest_research": ["question": "Hilft Magnesium beim Einschlafen?"]
    case "show_chart": period(days).with("metric", "recovery")
    case "get_calendar": period(min(days, CalendarLimits.days))
    default: spec.schema.fields.contains { $0.name == "from" } ? period(days) : [:]
    }
}

/// Ein kleiner Stand mit einem laufenden und einem entworfenen Plan. Die laufende Woche ist die zweite.
func planWorld() -> World {
    var own = UserCollections()
    let monday = lastDay.monday
    func unit(_ day: Int, _ title: String, done: Bool = false) -> PlannedWorkout { PlannedWorkout(weekday: day, title: title, kind: .running, targetMinutes: 30, isDone: done) }
    let weeks = (1...4).map { week in [unit(1, "Lauf \(week)a", done: week == 1), unit(4, "Lauf \(week)b", done: week == 1)] }
    own.plans = [TrainingPlan(name: "Laufplan", goal: "Locker", start: monday.adding(-7), weeks: weeks, status: .active),
                 TrainingPlan(name: "Kraftplan", start: monday, weeks: [[PlannedWorkout(weekday: 2, title: "Ganzkörper", kind: .strength, routineID: StarterRoutines.fullBodyA)]])]
    own.checkIns = [CheckIn(id: weeklyCheckIn, title: "Wochenrückblick", task: "Fass meine Woche zusammen.", rhythm: .weekly(weekdays: [7]), hour: 19, minute: 0, since: at(monday, 0))]
    return World(own: own, records: [:])
}
let weeklyCheckIn = UUID(uuidString: "3C4D5E6F-0000-4000-8000-000000000001")!

extension Result where Failure == ActionFailure {
    var failure: ActionFailure? { if case .failure(let failure) = self { return failure } else { return nil } }
    var isInvalid: Bool { if case .invalid = failure { return true } else { return false } }
}
extension JSONValue {
    var string: String { String(decoding: encoded(), as: UTF8.self) }
    func with(_ key: String, _ value: JSONValue?) -> JSONValue { var fields = fields ?? [:]; fields[key] = value; return .object(fields) }
}

/// Hält Rechnungen an, bis der Test sie durchlässt.
actor Gate {
    private var isOpen: Bool, waiting: [CheckedContinuation<Void, Never>] = []
    init(isOpen: Bool) { self.isOpen = isOpen }
    func pass() async { if !isOpen { await withCheckedContinuation { waiting.append($0) } } }
    func open() { isOpen = true; waiting.forEach { $0.resume() }; waiting = [] }
    /// Lässt nur durch, was gerade wartet.
    func letOne() { waiting.forEach { $0.resume() }; waiting = [] }
    var count: Int { waiting.count }
}

/// Wartet höchstens zehn Sekunden. `nil`: So lange kam kein Ergebnis.
@MainActor func inTime<Value: Sendable>(_ work: @escaping @MainActor () async -> Value) async -> Value? {
    var result: Value?
    Task { result = await work() }
    for _ in 0..<1000 where result == nil { try? await Task.sleep(for: .milliseconds(10)) }
    return result
}

/// Nachgebildete App: eigene Daten im Speicher, eine Platte und ein Apple Health mit Schreibrecht zum Umschalten.
@MainActor
final class FakeApp: ActionHost, ChatHost {
    struct Denied: LocalizedError { var errorDescription: String? { "Kein Recht." } }

    var world: World
    var clock: Date { world.now }
    var isFullyLoaded = true, mayWrite = true, notices: [String] = []
    /// Apple Health: Mahlzeiten und Getränke nach Kennung. `deletions`: je Löschen die Kennungen.
    var meals: [UUID: MealEntry] = [:], drinks: [UUID: LocalValue] = [:], deletions: [[UUID]] = []
    /// Läuft während des nächsten Sicherns, als tippte der Nutzer gerade.
    var duringSave: ((FakeApp) -> Void)?
    /// Läuft beim nächsten Lesen, während der Assistent noch auf die Werte wartet.
    var duringRead: (() async -> Void)?
    var failsToSave = false, failsToRemove = false
    /// Stand auf der Platte, wie ihn ein Neustart fände.
    var disk: UserCollections?, saves: [UserCollections] = []
    /// Berichte wie in der App: Messwerte und Getränke, gerechnet erst, wenn `gate` offen ist.
    let gate: Gate
    var shown: [DayKey: DayRecord] = [:], calculations = 0
    lazy var recalculation = Recalculation<[DayKey: DayRecord], [DayKey: DayRecord]>(
        read: { [weak self] in
            guard let self else { return nil }
            var records = self.world.records
            for drink in self.drinks.values { records.add(drink) }
            return records
        },
        calculate: { [gate] in await gate.pass(); return $0 },
        take: { [weak self] in self?.shown = $0; self?.calculations += 1 })
    lazy var actions = ActionRunner(host: self)

    /// `isSlow`: Gerechnet wird erst, wenn der Test `gate` öffnet. `isLoading`: Das erste Laden läuft noch.
    init(_ world: World = planWorld(), isSlow: Bool = false, isLoading: Bool = false) {
        self.world = world; gate = Gate(isOpen: !isSlow)
        if !isLoading { recalculation.finishLoading() }
    }

    var changes: [ChangeRecord] { world.own.changes }
    var editable: EditableData { world.own.editable }
    var allCompletedUnits: Set<UUID> = []
    func editContext(for changeID: UUID, from source: ChangeRecord.Source) -> EditContext { world.edit(changeID, source: source, completed: allCompletedUnits) }
    func updateChanges(_ change: (inout [ChangeRecord]) -> Void) { change(&world.own.changes) }
    func apply(_ edits: [Edit]) { for edit in edits { world.own.editable.apply(edit) } }
    func saveNow() async throws {
        if failsToSave { throw Denied() }
        let work = duringSave
        duringSave = nil
        work?(self)
        disk = world.own; saves.append(world.own)
    }
    func report(_ problem: String) { notices.append(problem) }
    /// Läuft beim nächsten Eintragen eines Getränks, als wäre Apple Health langsam.
    var duringEnter: (() async -> Void)?
    func enter(_ drink: LocalValue) async {
        let work = duringEnter
        duringEnter = nil
        await work?()
        drinks[drink.id] = drink
    }
    func remove(_ drink: LocalValue) async throws {
        if failsToRemove { throw Denied() }
        drinks[drink.id] = nil
    }
    func recalculate() { recalculation.request() }
    /// Was verbundene KIs ändern dürfen, und was der Server vor dem Übernehmen sagt.
    var rights: (UUID) -> ConnectionRights? = { _ in nil }, askServer: (ChangeRecord) async -> String? = { _ in nil }, outsideChanges = 0
    /// Beispieldaten: Dann hat der Server hier nichts zu suchen.
    var isBlocked: () -> Bool = { false }
    var isServerBlocked: Bool { isBlocked() }
    func rights(of connection: UUID) -> ConnectionRights? { rights(connection) }
    func clearance(for record: ChangeRecord) async -> String? { await askServer(record) }
    func outsideChanged() { outsideChanges += 1 }
    /// Was der Assistent für heute an Wasser liest.
    func water(_ settled: Settled) -> Double {
        let output = World(own: world.own, records: shown).output
        return ReadContext(world.own, settled, records: shown, output: output, completed: [], now: world.now, calendar: berlin, isDemo: false).days[lastDay]?.waterMl ?? 0
    }
    /// Was das Modell auf dem iPhone bei einer Frage bekommt, wie `AppModel.coachValues`.
    func coachValues(_ settled: Settled) -> CoachValues {
        let output = World(own: world.own, records: shown).output
        return CoachValues(world.own, settled, records: shown, output: output, completed: [], needsHealthAccess: false)
    }
    func writeMealToHealth(_ meal: MealEntry) async -> Bool {
        if mayWrite { meals[meal.id] = meal }
        return mayWrite
    }
    func deleteMealsFromHealth(_ ids: [UUID]) async throws {
        guard mayWrite else { throw Denied() }
        deletions.append(ids)
        for id in ids { meals[id] = nil }
    }
    /// Immer gleich, damit zwei Gespräche mit denselben Aufrufen dieselben Kennungen ergeben.
    let chatID = UUID(uuidString: "10000000-0000-4000-8000-000000000001")!
    var gap: ChatFacts.HealthGap?
    /// Wie im Gespräch eingestellt.
    var usesMemory = true, isConfidential = false
    var chatFacts: ChatFacts { ChatFacts(world.own, page: .sleep, valuesFrom: world.now.addingTimeInterval(-1080), gap: gap, usesMemory: usesMemory, isConfidential: isConfidential) }
    /// Wie in der App: erst einrechnen lassen, dann lesen.
    func readContext() async throws -> ReadContext {
        let work = duringRead
        duringRead = nil
        await work?()
        _ = try await recalculation.settled()
        guard !drinks.isEmpty else { return world.read }
        var fresh = world
        fresh.records = shown
        return fresh.read
    }
    /// Der Kalender des iPhones: was die App las, und was sie gerade lesen darf.
    var calendarReads: [CalendarPeriod] = [], sharedCalendars: Set<String> = ["arbeit"]
    func appointments(in period: CalendarPeriod) async -> CalendarAnswer { calendarReads.append(period); return world.appointments }
    func state(_ id: UUID) -> ChangeRecord.State? { changes.first { $0.id == id }?.state }
}

/// Die Blöcke der ersten Nachricht, ohne Angaben zur Person.
func opening(_ question: OutgoingText, _ world: World) -> [JSONValue] {
    var log = ChatLog()
    log.ask(question, facts: ChatFacts(ageYears: nil, sex: nil, page: nil, valuesFrom: nil), in: world.read)
    return log.messages.first?["content"]?.items ?? []
}
