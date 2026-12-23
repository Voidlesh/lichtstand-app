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

    /// Jeden Tag schwanken die Einzelmessungen stark, das Tagesmittel ist immer gleich. Ein üblicher niedriger Einzelwert ist dann kein Stress.
    @Test func einzelneHRVMitStreuungEinzelnerMessungen() {
        let values = [40.0, 90, 40, 90], hours = [9.0, 13, 17, 21]
        func stress(_ hour: Double, hasHRV: Bool) -> Double {
            let out = run(history(40) { _, r in r.hrv = hasHRV ? zip(hours, values).map { Sample(at(r.day, $0), $1) } : [] })
            return out.days[lastDay]!.stress!.curve.first { $0.date == at(lastDay, hour) }!.value
        }
        let low = stress(9, hasHRV: true) - stress(9, hasHRV: false), high = stress(13, hasHRV: true) - stress(13, hasHRV: false)
        #expect(low > high && low < 10, "\(low), \(high)")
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
        #expect(e.charged > 0 && e.drained > 0); #expect(e.start == before.current)
        #expect(e.forecast.first?.value == e.current); #expect(e.forecast.last?.date == at(DayKey(number: lastDay.number + 1), 0))
        #expect(before.forecast.isEmpty)
    }

    @Test func energieReagiertAufSchlafStressUndTraining() {
        let normal = today(raisedDays: { _ in }).energy!
        #expect(today(raisedDays: { $0.sleep = sleep(until: at(lastDay, 7), hours: 4) }).energy!.atWake < normal.atWake)
        #expect(today(raisedDays: raised(15)).energy!.current < normal.current)
        #expect(today(raisedDays: { $0.workouts = [workout(.football, from: 18, minutes: 90, effort: 8)] }).energy!.current < normal.current)
    }

    @Test func energieNichtlinearAnDenRaendern() {
        #expect(EnergyModel.asleep(95, hours: 1, quality: 1) - 95 < EnergyModel.asleep(40, hours: 1, quality: 1) - 40)
        #expect(3 - EnergyModel.awake(3, hours: 1, stress: 80, load: 0) < 60 - EnergyModel.awake(60, hours: 1, stress: 80, load: 0))
        #expect(EnergyModel.awake(1, hours: 10, stress: 100, load: 900) >= 0); #expect(EnergyModel.asleep(99, hours: 30, quality: 1.15) <= 100)
    }

    @Test(arguments: [0.2, 7.5, 13, 22]) func energieLaesstSichNachrechnen(hour: Double) {
        let day = DayKey(year: 2026, month: 12, day: 22), now = at(day, hour)
        let reports = Engine.run(DemoData.make(now: now, calendar: berlin).input, now: now, calendar: berlin).days.values.compactMap(\.energy)
        #expect(reports.count > 190)
        for e in reports {
            #expect(abs(e.start + e.charged - e.drained - e.current) < 1e-6)
            let b = e.balance
            #expect(b.start + b.charged - b.drained == b.current && b.charged >= 0 && b.drained >= 0)
            #expect(b.start == Int(e.start.rounded()) && b.current == Int(e.current.rounded()))
            #expect(abs(Double(b.charged) - e.charged) <= 1.5 && abs(Double(b.drained) - e.drained) <= 1.5)
        }
    }

    @Test func energieOhneNachtIstGekennzeichnet() {
        let r = today(raisedDays: { $0.sleep = nil })
        #expect(r.energy!.headline.contains("geschätzt"))
    }
}
