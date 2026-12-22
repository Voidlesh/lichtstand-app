import Foundation
import Testing
@testable import LichtstandKit

@Suite struct StressEnergieTests {
    func raised(_ bpm: Double, from: Double = 10, to: Double = 14) -> (inout DayRecord) -> Void {
        { r in r.heartRate = r.heartRate.map { $0.date >= at(lastDay, from) && $0.date < at(lastDay, to) ? Sample($0.date, $0.value + bpm) : $0 } }
    }

    @Test func hoehererPulsHoehererStress() {
        let values = [0.0, 5, 10, 15].map { today(raisedDays: raised($0)).stress!.average }
        for (a, b) in zip(values, values.dropFirst()) { #expect(b > a) }
    }
    func today(raisedDays change: @escaping (inout DayRecord) -> Void) -> DayReport { LichtstandKitTests.today(40, change) }

    @Test func niedrigeHRVHoehererStress() {
        #expect(today(raisedDays: { $0.hrv = $0.hrv.map { Sample($0.date, 25) } }).stress!.average > today(raisedDays: { _ in }).stress!.average)
    }

    @Test func brauchtZweiVolleNaechte() {
        let out = run(history(4))
        #expect(out.days[DayKey(number: lastDay.number - 3)]!.stress == nil); #expect(out.days[DayKey(number: lastDay.number - 2)]!.stress == nil)
        #expect(out.days[lastDay]!.stress != nil)
        #expect(run(history(20) { $1.sleep = nil; $1.overnightHeartRate = nil }).days[lastDay]!.stress == nil)
    }

    @Test func trainingUndNachlaufAusgelassen() {
        let w = workout(.running, from: 17, minutes: 60, pulse: 160)
        let curve = today(raisedDays: { $0.workouts = [w] }).stress!.curve
        #expect(!curve.contains { $0.date >= at(lastDay, 17) && $0.date < at(lastDay, 18.5) })
        #expect(curve.contains { $0.date >= at(lastDay, 18.5) }); #expect(!curve.contains { $0.date < at(lastDay, 7) })
        #expect(zip(curve, curve.dropFirst()).allSatisfy { $1.date.timeIntervalSince($0.date) >= 900 })
    }

    @Test func gehenIstKeinStress() {
        let walking = (0..<4).map { Sample(at(lastDay, 12 + Double($0) / 4), 1500) }
        let r = today(raisedDays: { $0.stepSamples = walking; self.raised(25, from: 12, to: 13)(&$0) })
        #expect(!r.stress!.curve.contains { $0.date >= at(lastDay, 12) && $0.date < at(lastDay, 13) })
    }

    @Test func aktuellerWertNurWennFrisch() {
        let records = history(20)
        #expect(run(records, now: at(lastDay, 15)).days[lastDay]!.stress!.current != nil)
        var old = records; old[lastDay]!.heartRate.removeAll { $0.date > at(lastDay, 11) }
        #expect(run(old, now: at(lastDay, 15)).days[lastDay]!.stress!.current == nil)
        let s = run(records).days[lastDay]!.stress!
        #expect(s.lowest <= s.average && s.average <= s.highest)
        #expect(s.minutesLow + s.minutesMedium + s.minutesHigh == Double(s.curve.count) * 15)
    }

    @Test func energieLaedtImSchlafUndUebertraegt() {
        let out = run(history(20)), e = out.days[lastDay]!.energy!, before = out.days[DayKey(number: lastDay.number - 1)]!.energy!
        #expect(e.curve.first!.value == before.current)
        #expect(e.atWake > e.curve.first!.value); #expect(e.current < e.atWake)
        #expect(e.charged > 0 && e.drained > 0)
        #expect(e.forecast.first?.value == e.current); #expect(e.forecast.last?.date == at(DayKey(number: lastDay.number + 1), 0))
        #expect(before.forecast.isEmpty)
    }

    @Test func energieReagiertAufSchlafStressUndTraining() {
        let normal = today(raisedDays: { _ in }).energy!
        #expect(today(raisedDays: { $0.sleep = sleep(until: at(lastDay, 7), hours: 4) }).energy!.atWake < normal.atWake)
        #expect(today(raisedDays: raised(15)).energy!.current < normal.current)
        #expect(today(raisedDays: { $0.workouts = [workout(.handball, from: 18, minutes: 90, effort: 8)] }).energy!.current < normal.current)
    }

    @Test func energieNichtlinearAnDenRaendern() {
        #expect(EnergyModel.asleep(95, hours: 1, quality: 1) - 95 < EnergyModel.asleep(40, hours: 1, quality: 1) - 40)
        #expect(3 - EnergyModel.awake(3, hours: 1, stress: 80, load: 0) < 60 - EnergyModel.awake(60, hours: 1, stress: 80, load: 0))
        #expect(EnergyModel.awake(1, hours: 10, stress: 100, load: 900) >= 0); #expect(EnergyModel.asleep(99, hours: 30, quality: 1.15) <= 100)
    }

    @Test func energieOhneNachtIstGekennzeichnet() {
        let r = today(raisedDays: { $0.sleep = nil })
        #expect(r.energy!.headline.contains("geschätzt"))
    }
}
