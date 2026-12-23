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

    /// Ruhiger Tag bleibt niedrig, auch wenn der Wachpuls bei Älteren über 50 % des Maximalpulses liegt. Bewegung zählt in jedem Alter.
    @Test(arguments: [(30, 54.0, 70.0), (50, 58, 76), (70, 62, 84), (80, 66, 86)]) func alltagspulsNachPulsreserve(age: Int, sleeping: Double, waking: Double) {
        var p = adult; p.birthDate = at(DayKey(year: 2026 - age, month: 1, day: 1), 0)
        let maximum = HeartZones.estimatedMaximum(age: Double(age)), brisk = sleeping + 2 + 0.48 * (maximum - sleeping - 2)
        func load(_ change: @escaping (inout DayRecord) -> Void) -> LoadReport {
            run(history(20) { offset, r in r = record(r.day, pulse: sleeping, wakingPulse: waking); if offset == 0 { change(&r) } }, profile: p).days[lastDay]!.load!
        }
        let quiet = load { $0.steps = 2000 }
        #expect(quiet.score < 15, "\(age): \(quiet.score)")
        let active = load { r in r.heartRate = r.heartRate.map { $0.date >= at(lastDay, 10) && $0.date < at(lastDay, 12) ? Sample($0.date, brisk) : $0 } }
        #expect(active.score > quiet.score + 40, "\(age): \(active.score)")
        // Dehnen oder Gerätepausen im Ruhebereich sind auch im Training keine Ausdauerleistung.
        #expect(load { $0.workouts = [workout(.yoga, from: 17, minutes: 60, pulse: waking)] }.cardio == 0)
        #expect(load { $0.workouts = [workout(.running, from: 17, minutes: 60, pulse: brisk)] }.cardio >= 60)
    }

    @Test func zielInWorten() {
        #expect(LoadTarget(low: 45.4, high: 64.6).text == "Ziel 45 bis 65")
        #expect(LoadTarget(low: 0, high: 35).text == "Höchstens 35")
        #expect(LoadTarget(low: 60, high: 40).range == 40...60)
    }

    @Test func trainingUeberMitternachtZaehltNurAmStarttag() {
        let before = DayKey(number: lastDay.number - 1)
        func out(steps: Double?, _ late: Bool) -> EngineOutput {
            run(history(20) { offset, r in
                r.sleep = sleep(until: at(r.day, 9), hours: 7); r.steps = steps
                if late, offset == 1 { r.workouts = [workout(.running, r.day, from: 23, minutes: 120, pulse: 150)] }
                if late, offset == 0 {
                    r.heartRate = r.heartRate.map { $0.date < at(r.day, 1) ? Sample($0.date, 150) : $0.date < at(r.day, 1.5) ? Sample($0.date, 85) : $0 }
                    r.steps = steps.map { $0 + 10_000 / 1.1 }
                }
            })
        }
        // Der Lauf geht bis 1 Uhr. 120 Min. × 160 m ergeben die geschätzten Schritte, die Hälfte davon nach Mitternacht.
        for steps in [nil, 6000.0] {
            let calm = out(steps: steps, false), late = out(steps: steps, true)
            #expect(late.days[before]!.load!.cardio > calm.days[before]!.load!.cardio + 300)
            #expect(late.days[lastDay]!.load!.everyday <= calm.days[lastDay]!.load!.everyday + 8, "\(late.days[lastDay]!.load!.everyday)")
            #expect(!late.days[lastDay]!.stress!.curve.contains { $0.date < at(lastDay, 1.5) })
        }
    }

    @Test func obergrenzeStattZielBeiSchlechterErholung() {
        let limited = LoadScore.target(recentScores: [60, 60, 60], recovery: 30, isCautious: true)
        #expect(limited.low == 0 && limited.high == 48); #expect(LoadScore.target(recentScores: [60, 60, 60], recovery: 80, isCautious: true).high == 54)
        // Ein ruhiger Alltag passt immer unter die Obergrenze.
        #expect(LoadScore.target(recentScores: [15, 15, 15], recovery: 5, isCautious: true).high == 25)
        let tired = run(history(40) { if $0 == 0 { $1.overnightHRV = 35; $1.overnightHeartRate = 62; $1.sleep = sleep(until: at($1.day, 7), hours: 4) } }, now: at(lastDay, 9)).days[lastDay]!
        #expect(tired.recovery!.standing == .attention && tired.load!.isLimitOnly && tired.load!.targetPosition == .within)
        #expect(tired.load!.headline.hasPrefix("Heute höchstens"))
        // Gute Erholung, aber zwei auffällige Vitalwerte.
        let ill = run(history(40) { if $0 == 0 { $1.respiratoryRate = 18; $1.wristTemperature = 37 } }, now: at(lastDay, 9)).days[lastDay]!
        #expect(ill.unusualVitals.count == 2 && ill.recovery!.standing != .attention && ill.load!.isLimitOnly)
        for r in [tired, ill] {
            let all = ([r.load!.headline] + r.briefings.flatMap { [$0.title, $0.text] }).joined(separator: " ")
            #expect(!all.contains("bis zum Zielbereich") && !all.contains("Belastungsziel") && all.contains("höchstens"), "\(all)")
        }
        let normal = run(history(40) { if $0 == 0 { $1.steps = 0 } else { $1.steps = 15_000 } }, now: at(lastDay, 9)).days[lastDay]!
        #expect(!normal.load!.isLimitOnly && normal.load!.headline.contains("bis zum Zielbereich"))
    }

    @Test func ueberlastungFaelltNichtHeraus() {
        // Voller Tag mit auffälligen Werten, Stress und offener Anstrengung.
        let r = run(history(80) { offset, r in
            r.workouts = [workout(.running, r.day, from: 17, minutes: offset < 7 ? 120 : 25, pulse: 140)]
            guard offset == 0 else { return }
            r.respiratoryRate = 18; r.wristTemperature = 37; r.overnightHRV = 35
            r.workouts.append(workout(.football, r.day, from: 20, minutes: 60))
            r.heartRate = r.heartRate.map { $0.date >= at(r.day, 8) && $0.date < at(r.day, 15) ? Sample($0.date, $0.value + 16) : $0 }
        }).days[lastDay]!
        #expect(r.briefings.count == 4 && r.briefings.map(\.topic).prefix(2) == [.vitals, .training], "\(r.briefings.map(\.topic))")
        #expect(r.briefings[1].text.contains("In manchen Studien"))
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

    /// Ein halbes Jahr dasselbe Training, der Pulsverlauf liegt nur für 60 Tage vor. Der Höchstpuls liegt über der Altersformel.
    @Test(arguments: [WorkoutKind.running, .football, .hiit]) func gleichesTrainingMitDurchschnittspuls(kind: WorkoutKind) throws {
        func pulse(_ m: Double) -> Double {
            switch kind {
            case .running: return m < 5 ? 110 + m * 6 : 140 + 6 * sin(m)
            case .football: return 145 + 20 * sin(m / 3) + 10 * sin(m)
            default: return m.truncatingRemainder(dividingBy: 5) < 3 ? 185 : 145
            }
        }
        func make(_ day: DayKey, onlyAverage: Bool) -> Workout {
            var w = workout(kind, day, from: 17, minutes: 60)
            w.isManual = false
            let samples = (0..<60).map { m -> Sample in
                let bpm: Double = m % 20 == 7 ? 198 : pulse(Double(m))
                return Sample(w.start.addingTimeInterval(Double(m) * 60), bpm)
            }
            w.recordedAverageHeartRate = samples.map(\.value).reduce(0, +) / 60
            if !onlyAverage { w.heartRate = samples }
            return w
        }
        let out = run(history(180) { offset, r in if offset % 2 == 0 { r.workouts = [make(r.day, onlyAverage: offset > 60)] } })
        let t = try #require(out.training), curve = t.fitnessCurve.map(\.value).dropFirst(20)
        #expect(t.phase == .maintaining, "\(t.ratio ?? 0)")
        #expect(curve.max()! / curve.min()! < 1.15, "\(curve.min()!) bis \(curve.max()!)")
        let old = out.days[DayKey(number: lastDay.number - 100)]!, new = out.days[DayKey(number: lastDay.number - 20)]!
        #expect(abs(old.load!.cardio / new.load!.cardio - 1) < 0.12, "\(old.load!.cardio) zu \(new.load!.cardio)")
        #expect(old.load!.zoneMinutes == [0, 0, 0, 0, 0]); #expect(!old.briefings.contains { $0.text.contains("keinen Puls") })
        // Ohne jeden Puls bleibt die Bitte um die Anstrengung.
        let blind = today { $0.workouts = [workout(.running, from: 17, minutes: 60)] }
        #expect(blind.briefings.contains { $0.text.contains("gibt es keinen Puls") })
    }

    @Test func ewmaGegenHandrechnung() {
        // Eine Last von 70 vor genau 7 Tagen in einer langen Reihe: Rest e^-1.
        var loads = [Double](repeating: 0, count: 400); loads[392] = 70
        #expect(abs(TrainingStatus.weighted(loads, days: 7)[399] - 70 * exp(-1) * (1 - exp(-1.0 / 7))) < 1e-6)
    }
}
