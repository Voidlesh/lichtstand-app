import Foundation
@testable import LichtstandAktionen
@testable import LichtstandKit

/// Beispielwelt für die Aktionen: volle Beispieldaten über 120 Tage bis Mittwoch, 19 Uhr.
struct World: Sendable {
    var own: UserCollections, records: [DayKey: DayRecord], output: EngineOutput
    let now = at(lastDay, 19)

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

    var read: ReadContext {
        ReadContext(own, Settled(), records: records, output: output, completed: Set(own.plans.flatMap { Array($0.doneUnits) }), now: now, calendar: berlin, isDemo: false)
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
