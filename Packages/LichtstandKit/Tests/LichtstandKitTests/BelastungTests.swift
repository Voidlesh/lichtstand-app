import Foundation
import Testing
@testable import LichtstandKit

@Suite struct BelastungTests {
    var max200: UserProfile { var p = adult; p.maxHeartRateOverride = 200; return p }

    @Test func trimpVonHand() {
        // 10 Min. bei 110 (Zone 1), 30 Min. bei 145 (Zone 3), 20 Min. bei 185 (Zone 5): 10·1 + 30·3 + 20·5 = 200.
        let start = at(lastDay, 17)
        let values: [Double] = Array(repeating: 110, count: 10) + Array(repeating: 145, count: 30) + Array(repeating: 185, count: 20)
        let pulse = values.enumerated().map { Sample(start.addingTimeInterval(Double($0.offset) * 60), $0.element) }
        let w = Workout(kind: .running, start: start, end: start.addingTimeInterval(3600), heartRate: pulse)
        let load = today(profile: max200) { $0.workouts = [w] }.load!
        #expect(abs(load.cardio - 200) < 0.01)
        #expect(zip(load.zoneMinutes, [10, 0, 30, 0, 20]).allSatisfy { abs($0 - $1) < 0.01 })
        #expect(zip(HeartZones.minutes(in: w, maximum: 200), load.zoneMinutes).allSatisfy { abs($0 - $1) < 0.01 })
    }

    @Test func zonengrenzen() {
        #expect([99.0, 100, 119, 120, 140, 160, 180, 250].map { HeartZones.zone($0, maximum: 200) } == [0, 1, 1, 2, 3, 4, 5, 5])
        #expect((1...5).map { HeartZones.lowerBound(zone: $0, maximum: 200).rounded() } == [100, 120, 140, 160, 180])
        #expect(HeartZones.estimatedMaximum(age: 20) == 194)
    }

    @Test func maximalpulsRegel() {
        let hard = workout(.running, from: 10, minutes: 20, pulse: 199), date = at(lastDay, 12)
        #expect(HeartZones.maxHeartRate(profile: adult, workouts: [], on: date, calendar: berlin) < 188)
        #expect(HeartZones.maxHeartRate(profile: adult, workouts: [hard], on: date, calendar: berlin) == 199)
        #expect(HeartZones.maxHeartRate(profile: max200, workouts: [hard], on: date, calendar: berlin) == 200)
        #expect(HeartZones.maxHeartRate(profile: adult, workouts: [hard], on: at(DayKey(number: lastDay.number - 1), 12), calendar: berlin) < 188)
        var spike = workout(.running, from: 10, minutes: 20, pulse: 150); spike.heartRate[5].value = 222
        #expect(HeartZones.maxHeartRate(profile: adult, workouts: [spike], on: date, calendar: berlin) < 188)
    }

    @Test func fussballOhnePulsZaehltUeberAnstrengung() {
        // 90 Min. × Anstrengung 8 × 0,5 = 360.
        let base = today().load!, load = today { $0.workouts = [workout(.football, from: 19, minutes: 90, effort: 8)] }.load!
        #expect(load.cardio == 360); #expect(load.zoneMinutes == [0, 0, 0, 0, 0])
        #expect(load.score > base.score + 20)
        let easier = today { $0.workouts = [workout(.football, from: 19, minutes: 90, effort: 5)] }.load!
        #expect(easier.score < load.score)
    }

    @Test func ohnePulsUndAnstrengungHinweisStattErfundenerZahl() {
        let r = today { $0.workouts = [workout(.football, from: 19, minutes: 90)] }
        #expect(r.load!.cardio == 0)
        #expect(r.briefings.contains { $0.topic == .load && $0.text.contains("Fußball") })
    }

    /// Knapp über dem Bereich ist die Einstufung noch `.okay`, darf aber nirgends „unter Ziel“ heißen.
    @Test func lageZumZielbereich() {
        func report(_ score: Double) -> LoadReport {
            LoadReport(score: score, targetLow: 77.6, targetHigh: 87.4, standing: .okay, headline: "", cardio: 0, muscular: 0, everyday: 0, zoneMinutes: [], curve: [])
        }
        #expect(report(88).targetPosition == .above); #expect(report(87.4).targetPosition == .within); #expect(report(77.5).targetPosition == .within)
        #expect(report(77.4).targetPosition == .below); #expect(report(100).targetPosition == .above)
    }

    @Test func saettigungUndGrenzen() {
        #expect(DayLoad.score(0) == 0); #expect(abs(DayLoad.score(500) - 100) < 1e-9); #expect(DayLoad.score(5000) == 100)
        #expect(DayLoad.score(200) - DayLoad.score(100) < DayLoad.score(100) - DayLoad.score(0))
    }

    @Test func doppeltesTrainingZaehltEinmal() {
        let watch = workout(.running, from: 17, minutes: 60, pulse: 150), manual = workout(.running, from: 17.1, minutes: 55, effort: 6)
        #expect(today { $0.workouts = [watch] }.load!.cardio == today { $0.workouts = [manual, watch] }.load!.cardio)
    }

    @Test func pulsImTrainingZaehltNichtImAlltag() {
        // Der Tagespuls enthält das Training ebenfalls.
        let w = workout(.running, from: 17, minutes: 60, pulse: 150)
        func inDay(_ r: inout DayRecord) { r.heartRate = r.heartRate.map { $0.date >= w.start && $0.date < w.end ? Sample($0.date, 150) : $0 } }
        let with = today { inDay(&$0); $0.workouts = [w] }.load!, without = today().load!
        #expect(with.everyday <= without.everyday + 0.01)
        // Ohne eingetragenes Training zählt derselbe Puls zum Alltag.
        #expect(today { inDay(&$0) }.load!.everyday > without.everyday)
    }

    @Test func kraftZaehltAuchOhnePuls() {
        func load(_ s: [StrengthSession]) -> LoadReport { run(history(20), strength: s).days[lastDay]!.load! }
        let five = load([session(sets: 5)]), ten = load([session(sets: 10)])
        #expect(load([]).muscular == 0); #expect(five.muscular > 20); #expect(ten.muscular > five.muscular * 1.9)
        #expect(load([session(sets: 5, effort: 10)]).muscular > five.muscular)
        // Verknüpftes Training und Sitzung zählen die Sätze nur einmal.
        let s = session(sets: 5); var w = workout(.strength, from: 17, minutes: 60, effort: 7); w.strengthSessionID = s.id
        #expect(run(history(20) { if $0 == 0 { $1.workouts = [w] } }, strength: [s]).days[lastDay]!.load!.muscular == five.muscular)
    }

    @Test func kurveSteigtUndEndetBeimScore() {
        let load = today { $0.workouts = [workout(.running, from: 17, minutes: 60, pulse: 160)] }.load!
        #expect(zip(load.curve, load.curve.dropFirst()).allSatisfy { $0.value <= $1.value && $0.date < $1.date })
        #expect(load.curve.last!.value == load.score); #expect(load.curve.last!.date == at(lastDay, 22))
    }

    @Test func zielbereichFolgtErholungUndGewohnheit() {
        #expect(LoadScore.target(recentScores: [], recovery: nil).low == 35)
        let quiet = LoadScore.target(recentScores: [30, 30, 30], recovery: 60), active = LoadScore.target(recentScores: [70, 70, 70], recovery: 60)
        #expect(quiet.low < active.low)
        #expect(LoadScore.target(recentScores: [50, 50, 50], recovery: 90).low > LoadScore.target(recentScores: [50, 50, 50], recovery: 30).low)
    }

    @Test func einzelnerPulswertImTraining() {
        var w = workout(.running, from: 17, minutes: 60, effort: 6); w.heartRate = [Sample(at(lastDay, 17.5), 190)]
        #expect(today { $0.workouts = [w] }.load!.cardio == 180)          // Anstrengung statt eines einzelnen Werts
        w.effort = nil
        let only = today(profile: max200) { $0.workouts = [w] }.load!
        #expect(abs(only.cardio - 25) < 0.01)                             // 5 Min. Zone 5
    }

    @Test func trainingsstand() {
        func status(_ minutes: @escaping (Int) -> Double) -> TrainingStatusReport? {
            run(history(80) { offset, r in let m = minutes(offset); if m > 0 { r.workouts = [workout(.running, r.day, from: 17, minutes: m, pulse: 135)] } }).training
        }
        let steady = status { _ in 45 }!
        #expect(abs(steady.ratio! - 1) < 0.02); #expect(steady.phase == .maintaining); #expect(abs(steady.form) < 1)
        #expect(status { $0 < 7 ? 120 : 30 }!.phase == .overreaching)
        #expect(status { $0 < 14 ? 60 : 40 }!.phase == .building)
        #expect(status { $0 < 14 ? 0 : 45 }!.phase == .detraining)
        #expect(status { $0 < 7 ? 22 : 45 }!.phase == .peaking)
        #expect(abs(steady.focusLow + steady.focusHigh + steady.focusAnaerobic - 1) < 1e-9)
        #expect(status { _ in 0 } == nil)
        #expect(run(history(10) { $1.workouts = [workout(.running, $1.day, from: 17, minutes: 30, pulse: 140)] }).training == nil)
    }

    @Test func ewmaGegenHandrechnung() {
        // Eine Last von 70 vor genau 7 Tagen in einer langen Reihe: Rest e^-1.
        var loads = [Double](repeating: 0, count: 400); loads[392] = 70
        #expect(abs(TrainingStatus.weighted(loads, days: 7)[399] - 70 * exp(-1) * (1 - exp(-1.0 / 7))) < 1e-6)
    }
}
