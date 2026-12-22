import Foundation
import Testing
@testable import LichtstandKit

@Suite struct DemoTests {
    static let day = DayKey(year: 2026, month: 12, day: 22)

    @Test(arguments: [7.5, 12, 18.5, 23.9]) func heuteZeigtAlles(hour: Double) throws {
        let now = at(Self.day, hour), demo = DemoData.make(now: now, calendar: berlin), out = Engine.run(demo.input, now: now, calendar: berlin)
        try expectSane(out)
        let r = try #require(out.days[Self.day])
        #expect(r.sleep != nil && r.recovery != nil && r.load != nil && r.stress != nil && r.energy != nil && r.nutrition != nil)
        #expect(r.vitals.count == 6 && r.vitals.allSatisfy { $0.value != nil && $0.low != nil }); #expect(!r.briefings.isEmpty)
        #expect(out.training != nil && out.bioAge != nil && out.strength != nil && !out.insights.isEmpty); #expect(out.bioAge!.markers.allSatisfy { $0.isMeasured })
        #expect(demo.routines.count == 4); #expect(demo.plan.status == .active && demo.plan.weekIndex(for: Self.day) == 3)
        #expect(out.days.count == 200)
        let s = Snapshot(output: out, day: Self.day, record: demo.input.records[Self.day], profile: demo.input.profile, now: now)
        #expect(s.sleep == r.sleep!.score && s.recovery != nil && s.load != nil && s.energy != nil && s.bedtime != nil && s.tonightNeedMinutes == r.sleep!.tonight.needMinutes)
    }

    @Test func gleicherSeedGleicheZahlen() {
        let now = at(Self.day, 18), a = DemoData.make(days: 60, now: now, calendar: berlin), b = DemoData.make(days: 60, now: now, calendar: berlin)
        let x = Engine.run(a.input, now: now, calendar: berlin), y = Engine.run(b.input, now: now, calendar: berlin)
        for (k, r) in x.days { #expect(r.energy?.curve == y.days[k]!.energy?.curve && r.sleep?.score == y.days[k]!.sleep?.score && r.briefings.map(\.text) == y.days[k]!.briefings.map(\.text)) }
        #expect(x.bioAge?.biological == y.bioAge?.biological)
        #expect(DemoData.make(days: 60, now: now, calendar: berlin, seed: 8).input.records[Self.day]!.overnightHRV != a.input.records[Self.day]!.overnightHRV)
    }

    @Test func handballHatKeinenPulsAberAnstrengung() {
        let games = DemoData.make(days: 60, now: at(Self.day, 18), calendar: berlin).input.records.values.flatMap(\.workouts).filter { $0.kind == .handball }
        #expect(games.count > 10 && games.allSatisfy { $0.heartRate.isEmpty && $0.effort != nil && $0.isManual })
    }

    @Test func vierhundertTageSchnell() {
        let now = at(Self.day, 20), input = DemoData.make(days: 400, now: now, calendar: berlin).input
        let start = Date(), out = Engine.run(input, now: now, calendar: berlin), seconds = Date().timeIntervalSince(start)
        print("400 Tage in \(seconds) s"); #expect(out.days.count == 400)
        #if DEBUG
        #expect(seconds < 10)
        #else
        #expect(seconds < 1)
        #endif
    }
}

@Suite struct DatenTests {
    @Test func uebungen() {
        let all = ExerciseLibrary.all
        #expect(all.count >= 115); #expect(Set(all.map(\.id)).count == all.count); #expect(Set(all.map(\.name)).count == all.count)
        #expect(all.allSatisfy { !$0.primary.isEmpty && !$0.hint.isEmpty && Set($0.primary).isDisjoint(with: $0.secondary) })
        #expect(Set(all.flatMap(\.primary)) == Set(Muscle.allCases)); #expect(ExerciseLibrary.find("deadlift")?.name == "Kreuzheben"); #expect(ExerciseLibrary.find("x") == nil)
    }

    @Test func routinenUndPlaene() {
        #expect(StarterRoutines.all.count == 4)
        #expect(StarterRoutines.all.flatMap(\.blocks).allSatisfy { b in ExerciseLibrary.find(b.exerciseID).map { e in b.sets.allSatisfy { ($0.seconds != nil) == e.isTimed } } ?? false })
        let plans = StarterPlans.all(start: lastDay)
        #expect(plans.count == 3 && plans.allSatisfy { $0.weeks.count == 8 && $0.start.weekday == 1 })
        let planned: [PlannedWorkout] = plans.flatMap(\.weeks).flatMap { $0 }
        #expect(Set(planned.map(\.id)).count == planned.count)
        let known = Set(StarterRoutines.all.map(\.id))
        for p in plans {
            #expect(p.weeks.flatMap { $0 }.allSatisfy { (1...7).contains($0.weekday) && ($0.routineID.map(known.contains) ?? true) })
            let minutes = p.weeks.map { Double($0.reduce(0) { $0 + $1.targetMinutes }) }
            #expect(minutes[3] < minutes[2] && minutes[7] < minutes[6])
            for (a, b) in zip([0, 1, 4, 5], [1, 2, 5, 6]) { #expect(minutes[b] <= minutes[a] * 1.15) }
            #expect(minutes[4] <= minutes[2] * 1.15)
        }
    }

    @Test func lebensmittelSindStimmig() {
        #expect(BasicFoods.all.count >= 80 && Set(BasicFoods.all.map(\.id)).count == BasicFoods.all.count)
        for f in BasicFoods.all {
            let n = f.per100g, energy = 4 * n.protein + 4 * n.carbs + 9 * n.fat + 2 * n.fiber
            #expect(abs(energy - n.kcal) <= max(10, n.kcal * 0.09), "\(f.name)"); #expect(n.sugar <= n.carbs && n.saturatedFat <= n.fat && f.servingGrams! > 0, "\(f.name)")
        }
    }

    @Test func eintraegeUndNamen() {
        let ids = Set(DefaultTags.all.map(\.id)); #expect(ids.count == DefaultTags.all.count && ids.count >= 24)
        for id in ["alcohol", "smoking", "late-caffeine", "late-meal", "screen-in-bed", "stress-day", "illness", "sauna", "stretching", "magnesium", "creatine", "mood"] { #expect(ids.contains(id)) }
        #expect(Set(Muscle.allCases.map(\.name)).count == 15); #expect(Set(WorkoutKind.allCases.map(\.name)).count == WorkoutKind.allCases.count); #expect(WorkoutKind.allCases.allSatisfy { !$0.symbol.isEmpty })
        #expect(Set(Equipment.allCases.map(\.name)).count == 8 && Set(MealSlot.allCases.map(\.name)).count == 4 && Set(SleepStage.allCases.map(\.name)).count == 6)
    }
}
