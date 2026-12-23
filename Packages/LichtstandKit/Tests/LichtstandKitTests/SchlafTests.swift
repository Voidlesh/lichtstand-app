import Foundation
import Testing
@testable import LichtstandKit

@Suite struct SchlafTests {
    func score(_ s: SleepSession) -> Double { today { $0.sleep = s }.sleep!.score }

    @Test func mehrSchlafGibtMehrPunkte() {
        let scores = [3.0, 4, 5, 6, 7, 7.5, 8].map { score(sleep(until: at(lastDay, 7), hours: $0)) }
        for (a, b) in zip(scores, scores.dropFirst()) { #expect(b > a) }
        #expect(scores[0] < 50); #expect(scores[6] >= 85)
    }

    @Test func wachphasenTiefUndREMWirken() {
        let calm = score(sleep(until: at(lastDay, 7), hours: 7.5))
        #expect(score(sleep(until: at(lastDay, 7), hours: 7.5, awakeMinutes: 60, awakenings: 4)) < calm)
        #expect(score(sleep(until: at(lastDay, 7), hours: 7.5, deep: 3)) < calm)
        #expect(score(sleep(until: at(lastDay, 7), hours: 7.5, rem: 4)) < calm)
    }

    @Test func gewichteErgebenImmerEins() {
        for (s, count) in [(sleep(until: at(lastDay, 7), hours: 7), 6), (sleep(until: at(lastDay, 7), hours: 7, stages: false), 2)] {
            let parts = today { $0.sleep = s }.sleep!.parts
            #expect(parts.count == count)
            #expect(abs(totalWeight(parts) - 1) < 1e-9)
        }
    }

    @Test func pulsabsenkungFehltOhneWachpuls() {
        let r = run([lastDay: record(lastDay, samples: false)]).days[lastDay]!
        #expect(!r.sleep!.parts.contains { $0.id == "dip" })
    }

    @Test func pulsabsenkungVonHand() {
        // Wachpuls rund 70, Schlafpuls 52: (70 − 52) / 70 = 26 %.
        let night = today().sleep!.parts.first { $0.id == "dip" }
        #expect(night?.valueText == "26 %")
    }

    @Test func trainingsZaehlenNichtZumWachpuls() {
        let plain = run(history(3)).days[lastDay]!.sleep!.parts.first { $0.id == "dip" }!.valueText
        let trained = run(history(3) { offset, r in
            guard offset == 1 else { return }
            r.workouts = [workout(.running, r.day, from: 18, minutes: 60, pulse: 170)]
            r.heartRate = r.heartRate.map { $0.date >= at(r.day, 18) && $0.date < at(r.day, 19) ? Sample($0.date, 170) : $0 }
        }).days[lastDay]!.sleep!.parts.first { $0.id == "dip" }!.valueText
        #expect(plain == trained)
    }

    @Test func nickerchenSenkenDefizitUndBedarfAberNichtDenScore() {
        func out(_ nap: Bool) -> SleepReport {
            run(history(20) { offset, r in
                r.sleep = sleep(until: at(r.day, 7), hours: 6.5)
                if nap, offset == 0 { r.naps = [SleepSession(segments: [SleepSegment(start: at(r.day, 14), end: at(r.day, 15), stage: .asleep)], isNap: true)] }
            }).days[lastDay]!.sleep!
        }
        let a = out(false), b = out(true)
        #expect(a.score == b.score)
        #expect(b.napMinutes == 60)
        #expect(b.debtMinutes < a.debtMinutes)
        #expect(b.tonight.needMinutes < a.tonight.needMinutes)
        #expect(b.tonight.reasons.contains { $0.contains("Nickerchen") })
    }

    @Test func bedarfNachAlterUndEigenemWert() {
        #expect(SleepModel.recommended(age: 16) == 540); #expect(SleepModel.recommended(age: 30) == 480); #expect(SleepModel.recommended(age: 70) == 450)
        var p = adult; p.sleepNeedOverride = 510
        #expect(today(1, profile: p).sleep!.needMinutes == 510)
    }

    @Test func belastungErhoehtDenBedarfDerFolgenacht() {
        func out(_ hard: Bool) -> EngineOutput { run(history(20) { if $0 == 1, hard { $1.workouts = [workout(.running, $1.day, from: 17, minutes: 90, pulse: 165)] } }) }
        let calm = out(false), hard = out(true), before = DayKey(number: lastDay.number - 1)
        #expect(hard.days[lastDay]!.sleep!.needMinutes > calm.days[lastDay]!.sleep!.needMinutes)
        // Der Plan vom Vorabend ist genau der Bedarf, an dem die Nacht gemessen wird.
        #expect(hard.days[before]!.sleep!.tonight.needMinutes == hard.days[lastDay]!.sleep!.needMinutes)
    }

    @Test func planPasstZurAufstehzeit() {
        let t = today().sleep!.tonight
        #expect(t.wakeTime == at(DayKey(number: lastDay.number + 1), 7))
        #expect(t.wakeTime.timeIntervalSince(t.bedtime) / 60 >= t.needMinutes)
        #expect(!t.reasons.isEmpty)
    }

    @Test func einschlafzeitNurWennGemessen() {
        #expect(today().sleep!.latencyMinutes == nil)
        let s = sleep(until: at(lastDay, 7), hours: 7)
        let withLatency = SleepSession(segments: [SleepSegment(start: s.start.addingTimeInterval(-900), end: s.start, stage: .awake)] + s.segments)
        #expect(today { $0.sleep = withLatency }.sleep!.latencyMinutes == 15)
    }

    @Test func nurImBettIstKeinSchlaf() {
        let r = today { $0.sleep = SleepSession(segments: [SleepSegment(start: at(lastDay, 0), end: at(lastDay, 7), stage: .inBed)]) }
        #expect(r.sleep == nil); #expect(r.recovery == nil)
    }
}

@Suite struct AnteileTests {
    /// Gerundete Teile ergeben zusammen genau die ganze Zahl.
    @Test func teileErgebenDasGanze() {
        #expect(WholeShares.split([1, 1, 1], total: 100) == [34, 33, 33])
        #expect(WholeShares.split([22.6, 17.5, 20, 12.4, 9.4], total: 82).reduce(0, +) == 82)
        #expect(WholeShares.split([0, 5], total: 10) == [0, 10] && WholeShares.split([0, 0], total: 10) == [0, 0] && WholeShares.split([], total: 10).isEmpty)
        #expect(WholeShares.split([.nan, 3, -2], total: 7) == [0, 7, 0])
    }

    /// Die Schlafphasen samt Wachzeit ergeben in jeder Nacht 100 %.
    @Test func schlafphasenErgeben100Prozent() {
        let demo = DemoData.make()
        let nights = Engine.run(demo.input).days.values.compactMap(\.sleep).filter { !$0.stageMinutes.isEmpty }
        #expect(nights.count > 20)
        for night in nights { #expect(night.stageShares.values.reduce(0, +) == 100) }
    }
}
