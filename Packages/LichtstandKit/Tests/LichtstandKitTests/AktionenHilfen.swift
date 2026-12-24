import Foundation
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
        let input = EngineInput(records: records, profile: own.profile, strength: own.sessions, journal: own.journal, tags: own.tags, meals: own.meals, customExercises: own.customExercises)
        output = Engine.run(input, now: now, calendar: berlin)
    }

    var read: ReadContext {
        ReadContext(own, records: records, output: output, completed: Set(own.plans.flatMap { Array($0.doneUnits) }), now: now, calendar: berlin, isDemo: false)
    }
    func edit(_ id: UUID = UUID(), source: ChangeRecord.Source = .assistant, completed: Set<UUID> = []) -> EditContext {
        EditContext(own, completed: completed, changeID: id, source: source, now: now, calendar: berlin)
    }
    func get(_ id: String, _ arguments: JSONValue = [:], _ channel: ActionSpec.Channel = .assistant) -> JSONValue {
        switch ActionReader.run(id, arguments, channel: channel, in: read) { case .success(let value): value; case .failure(let failure): .string("Fehler: \(failure)") }
    }
}

func period(_ days: Int) -> JSONValue { ["from": .string(lastDay.adding(1 - days).description), "to": .string(lastDay.description)] }

/// Ein kleiner Stand mit einem laufenden und einem entworfenen Plan. Die laufende Woche ist die zweite.
func planWorld() -> World {
    var own = UserCollections()
    let monday = lastDay.monday
    func unit(_ day: Int, _ title: String, done: Bool = false) -> PlannedWorkout { PlannedWorkout(weekday: day, title: title, kind: .running, targetMinutes: 30, isDone: done) }
    let weeks = (1...4).map { week in [unit(1, "Lauf \(week)a", done: week == 1), unit(4, "Lauf \(week)b", done: week == 1)] }
    own.plans = [TrainingPlan(name: "Laufplan", goal: "Locker", start: monday.adding(-7), weeks: weeks, status: .active),
                 TrainingPlan(name: "Kraftplan", start: monday, weeks: [[PlannedWorkout(weekday: 2, title: "Ganzkörper", kind: .strength, routineID: StarterRoutines.fullBodyA)]])]
    return World(own: own, records: [:])
}

extension Result where Failure == ActionFailure {
    var failure: ActionFailure? { if case .failure(let failure) = self { return failure } else { return nil } }
    var isInvalid: Bool { if case .invalid = failure { return true } else { return false } }
}
extension JSONValue {
    var string: String { String(decoding: encoded(), as: UTF8.self) }
    func with(_ key: String, _ value: JSONValue?) -> JSONValue { var fields = fields ?? [:]; fields[key] = value; return .object(fields) }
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
    var failsToSave = false
    lazy var actions = ActionRunner(host: self)

    init(_ world: World = planWorld()) { self.world = world }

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
    }
    func report(_ problem: String) { notices.append(problem) }
    func enter(_ drink: LocalValue) async { drinks[drink.id] = drink }
    func remove(_ drink: LocalValue) async throws { drinks[drink.id] = nil }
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
    var chatFacts: ChatFacts { ChatFacts(world.own, page: .sleep, valuesFrom: world.now.addingTimeInterval(-1080)) }
    func readContext() async -> ReadContext { world.read }
    func state(_ id: UUID) -> ChangeRecord.State? { changes.first { $0.id == id }?.state }
}

/// Die Blöcke der ersten Nachricht, ohne Angaben zur Person.
func opening(_ question: OutgoingText, _ world: World) -> [JSONValue] {
    var log = ChatLog()
    log.ask(question, facts: ChatFacts(ageYears: nil, sex: nil, page: nil, valuesFrom: nil), in: world.read)
    return log.messages.first?["content"]?.items ?? []
}
