import Foundation
import Testing
@testable import LichtstandKit

@Suite struct PlanTests {
    private func unit(_ kind: WorkoutKind, weekday: Int = 1, done: Bool = false) -> PlannedWorkout { PlannedWorkout(weekday: weekday, title: "Einheit", kind: kind, isDone: done) }
    private func workout(_ kind: WorkoutKind, hour: Double = 12) -> Workout {
        let start = lastDay.start().addingTimeInterval(hour * 3600)
        return Workout(kind: kind, start: start, end: start.addingTimeInterval(3600))
    }

    @Test func gleicheArtErledigt() {
        let run = unit(.running), strength = unit(.strength)
        #expect(PlanMatching.completedUnits([run, strength], workouts: [workout(.running)]) == [run.id])
        #expect(PlanMatching.completedUnits([run, strength], workouts: []) == [])
        #expect(PlanMatching.completedUnits([run], workouts: [workout(.cycling)]) == [])
    }

    @Test func einTrainingZaehltEinmal() {
        let first = unit(.running), second = unit(.running), checked = unit(.running, done: true)
        #expect(PlanMatching.completedUnits([first, second], workouts: [workout(.running)]).count == 1)
        #expect(PlanMatching.completedUnits([first, second], workouts: [workout(.running), workout(.running, hour: 18)]).count == 2)
        // Die abgehakte Einheit belegt das einzige Training, die offene bleibt offen.
        #expect(PlanMatching.completedUnits([first, checked], workouts: [workout(.running)]) == [checked.id])
    }

    @Test func rumpfUndKraftZaehlenFuereinander() {
        let strength = unit(.strength), core = unit(.core)
        #expect(PlanMatching.completedUnits([core], workouts: [workout(.strength)]) == [core.id])
        // Genaue Art geht vor, auch wenn die andere Einheit zuerst im Plan steht.
        #expect(PlanMatching.completedUnits([core, strength], workouts: [workout(.strength)]) == [strength.id])
    }

    @Test func ballsportZaehltFuereinander() {
        func other(_ title: String) -> Workout { var w = workout(.other); w.title = title; return w }
        let handball = unit(.handball), football = unit(.football), volleyball = PlannedWorkout(weekday: 1, title: "Volleyball im Verein", kind: .other)
        #expect(PlanMatching.completedUnits([handball], workouts: [workout(.football)]) == [handball.id])
        #expect(PlanMatching.completedUnits([football], workouts: [other("Basketball")]) == [football.id])
        #expect(PlanMatching.completedUnits([volleyball], workouts: [workout(.handball)]) == [volleyball.id])
        for title in ["Hockey", "Rugby", "American Football"] { #expect(PlanMatching.completedUnits([football], workouts: [other(title)]) == [football.id]) }
        // Genaue Art geht vor, andere Sportarten zählen nicht.
        #expect(PlanMatching.completedUnits([handball, football], workouts: [workout(.football)]) == [football.id])
        #expect(PlanMatching.completedUnits([football], workouts: [other("Klettern"), workout(.tennis), workout(.running)]) == [])
    }

    @Test func ganzerPlanNutztDenRichtigenTag() {
        let monday = lastDay.adding(1 - lastDay.weekday), a = unit(.running, weekday: 1), b = unit(.running, weekday: 3), later = unit(.running, weekday: 3)
        let plan = TrainingPlan(name: "Test", start: monday, weeks: [[a, b], [later]], status: .active)
        #expect(PlanMatching.completedUnits(in: plan) { $0 == monday.adding(9) ? [workout(.running)] : [] } == [later.id])
        #expect(PlanMatching.completedUnits(in: plan) { $0 == monday || $0 == monday.adding(2) ? [workout(.running)] : [] } == [a.id, b.id])
    }
}
