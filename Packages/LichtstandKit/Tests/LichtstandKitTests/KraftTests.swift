import Foundation
import Testing
@testable import LichtstandKit

@Suite struct KraftTests {
    @Test func epley() {
        #expect(abs(StrengthMath.oneRepMax(weight: 100, reps: 10) - 133.333) < 0.001); #expect(StrengthMath.oneRepMax(weight: 100, reps: 5) > 116.6)
        #expect(StrengthMath.oneRepMax(weight: 100, reps: 1) == 100); #expect(StrengthMath.oneRepMax(weight: 100, reps: 0) == 0); #expect(StrengthMath.oneRepMax(weight: 0, reps: 8) == 0)
    }

    @Test func scheiben() {
        let sizes = [25.0, 20, 15, 10, 5, 2.5, 1.25]
        #expect(StrengthMath.plates(for: 100, bar: 20, available: sizes) == [25, 15]); #expect(StrengthMath.plates(for: 142.5, bar: 20, available: sizes) == [25, 25, 10, 1.25])
        #expect(StrengthMath.plates(for: 20, bar: 20, available: sizes) == []); #expect(StrengthMath.plates(for: 60, bar: 20, available: []) == [])
        // Gierig wäre 25 + Rest 15 nicht lösbar.
        #expect(StrengthMath.plates(for: 100, bar: 20, available: [25, 20]) == [20, 20])
        // Nicht erreichbar: nächstkleinere Beladung.
        #expect(StrengthMath.plates(for: 63, bar: 20, available: sizes) == [20, 1.25])
        #expect(StrengthMath.plates(for: .nan, bar: 20, available: sizes) == [])
    }

    @Test func fortschritt() {
        let a = session(DayKey(number: lastDay.number - 7), weight: 100), b = session(weight: 105)
        var open = session(weight: 200); open.blocks[0].sets = open.blocks[0].sets.map { var s = $0; s.done = false; return s }
        let p = StrengthMath.progress(for: "barbell-back-squat", in: [b, open, a])
        #expect(p.oneRepMaxCurve.count == 2 && p.oneRepMaxCurve[0].value < p.oneRepMaxCurve[1].value)
        #expect(abs(p.bestOneRepMax! - 122.5) < 0.01); #expect(p.volumeCurve.last!.value == 2625); #expect(p.lastSets.first!.weightKg == 105)
        let none = StrengthMath.progress(for: "plank", in: [a]); #expect(none.bestOneRepMax == nil && none.lastSets.isEmpty)
    }

    /// Das iPhone und die Uhr beginnen eine Routine mit den Werten vom letzten Mal.
    @Test func vorlageMitLetztenWerten() {
        let template = ExerciseBlock(exerciseID: "barbell-back-squat", sets: [StrengthSet(kind: .warmup, reps: 10), StrengthSet(reps: 5), StrengthSet(reps: 5)], restSeconds: 90)
        let filled = StrengthMath.filled(Routine(name: "Beine", blocks: [template]), from: [session(DayKey(number: lastDay.number - 7), sets: 1, weight: 90), session(sets: 1, weight: 100, reps: 6)]).blocks[0]
        // Aufwärmen hat kein Gegenstück und bleibt. Der zweite Arbeitssatz fehlte zuletzt und übernimmt nur das Gewicht.
        #expect(filled.sets.map(\.weightKg) == [0, 100, 100] && filled.sets.map(\.reps) == [10, 6, 5])
        #expect(filled.id == template.id && filled.sets.map(\.id) == template.sets.map(\.id) && filled.restSeconds == 90 && !filled.sets.contains(where: \.done))
        #expect(StrengthMath.filled(template, from: []) == template)
        // Leichter geplante Sätze behalten ihr Gewicht.
        let falling = ExerciseBlock(exerciseID: "barbell-back-squat", sets: [100, 80, 80].map { StrengthSet(weightKg: $0, reps: 5) })
        #expect(StrengthMath.filled(falling, from: [session(sets: 2, weight: 105)]).sets.map(\.weightKg) == [105, 105, 105])
        #expect(StrengthMath.filled(falling, from: [session(sets: 1, weight: 105)]).sets.map(\.weightKg) == [105, 80, 80])
    }

    @Test func wochensaetzeUndErholung() {
        let s = run(history(20), strength: [session(DayKey(number: lastDay.number - 1), sets: 6), session(DayKey(number: lastDay.number - 20), sets: 9)]).strength!
        #expect(s.weeklySets[.quads] == 6 && s.weeklySets[.hamstrings] == 3 && s.weeklySets[.chest] == nil)
        #expect(s.muscleFreshness[.quads]! < s.muscleFreshness[.hamstrings]!); #expect(s.muscleFreshness[.chest] == 1)
        #expect(s.weeklyVolume.count == 4 && s.weeklyVolume.map(\.value) == [4500, 0, 0, 3000])
        #expect(run(history(20)).strength == nil)
        let later = run(history(20, until: DayKey(number: lastDay.number)), strength: [session(DayKey(number: lastDay.number - 5), sets: 6)]).strength!
        #expect(later.muscleFreshness[.quads]! > s.muscleFreshness[.quads]!)
    }

    @Test func eigeneUebungZaehlt() {
        let own = Exercise(id: "own", name: "Eigene", primary: [.calves], equipment: .other)
        #expect(run(history(5), strength: [session(exercise: "own", sets: 4)], custom: [own]).strength!.weeklySets[.calves] == 4)
        #expect(run(history(5), strength: [session(exercise: "own", sets: 4)]).strength!.weeklySets.isEmpty)
    }

    @Test func fussballBelastetBeineOhneSaetze() {
        let out = run(history(20) { if $0 == 0 { $1.workouts = [workout(.football, $1.day, from: 18, minutes: 90, effort: 8)] } }, strength: [session(DayKey(number: lastDay.number - 13), exercise: "dumbbell-curl")])
        #expect(out.strength!.muscleFreshness[.quads]! < 0.6)
    }
}
