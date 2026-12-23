import Foundation
import Testing
@testable import LichtstandKit

/// JSONEncoder wirft bei NaN und Unendlich, damit prüft er jede Zahl im Bericht.
func expectSane(_ out: EngineOutput) throws {
    for r in out.days.values {
        _ = try JSONEncoder().encode(r)
        for s in [r.sleep?.score, r.recovery?.score, r.load?.score, r.load?.targetLow, r.load?.targetHigh, r.stress?.average, r.stress?.highest, r.stress?.lowest, r.energy?.current, r.energy?.atWake, r.nutrition?.qualityScore].compactMap({ $0 }) {
            #expect((0...100).contains(s))
        }
        for p in (r.sleep?.parts ?? []) + (r.recovery?.parts ?? []) + (r.nutrition?.parts ?? []) { #expect((0...100).contains(p.points)) }
        for s in (r.load?.curve ?? []) + (r.stress?.curve ?? []) + (r.energy?.curve ?? []) + (r.energy?.forecast ?? []) { #expect((0...100).contains(s.value)) }
        #expect(r.briefings.count <= 4); #expect(Set(r.briefings.map(\.id)).count == r.briefings.count)
        #expect(!r.briefings.contains { $0.text.contains("..") || $0.text.contains("nan") })
    }
    if let t = out.training { _ = try JSONEncoder().encode(t) }
    if let b = out.bioAge { _ = try JSONEncoder().encode(b) }
    if let s = out.strength { _ = try JSONEncoder().encode(s) }
}

@Suite struct RandfallTests {
    @Test func leereEingabe() throws {
        let out = run([:]); #expect(out.days.isEmpty && out.training == nil && out.bioAge == nil && out.insights.isEmpty && out.strength == nil)
        #expect(run([lastDay: DayRecord(day: lastDay)]).days.isEmpty)
        let s = Snapshot(output: out, day: lastDay, record: nil, profile: UserProfile(), now: at(lastDay, 9)); #expect(s.sleep == nil && s.energy == nil && !s.headline.isEmpty)
    }

    @Test func fehlendIstNieNull() {
        var r = DayRecord(day: lastDay); r.steps = 4000
        let d = run([lastDay: r]).days[lastDay]!
        #expect(d.sleep == nil && d.recovery == nil && d.stress == nil && d.energy == nil && d.vitals.isEmpty); #expect(d.load != nil)
        #expect(d.nutrition?.burnedKcal == nil && d.nutrition?.qualityScore == nil)
        var only = DayRecord(day: lastDay); only.weightKg = 80
        #expect(run([lastDay: only]).days[lastDay]!.load == nil)
    }

    @Test func einzelnerMesswert() throws {
        var r = DayRecord(day: lastDay); r.heartRate = [Sample(at(lastDay, 9), 72)]
        let out = run([lastDay: r]); try expectSane(out); #expect(out.days[lastDay]!.stress == nil)
    }

    @Test func zukunftsdatenZaehlenNicht() {
        let base = history(20), now = at(lastDay, 12)
        var future = base
        for i in 1...3 { let k = DayKey(number: lastDay.number + i); future[k] = record(k, hours: 3, hrv: 10) }
        future[lastDay]!.workouts = [workout(.running, from: 18, minutes: 60, pulse: 170)]
        let a = run(base, now: now), b = run(future, meals: [MealEntry(date: at(lastDay, 20), slot: .dinner, food: BasicFoods.all[0], grams: 500)], now: now)
        #expect(b.days.keys.max() == lastDay); #expect(a.days[lastDay]!.load!.score == b.days[lastDay]!.load!.score); #expect(b.days[lastDay]!.nutrition!.totals.kcal == 0)
        #expect(b.days[lastDay]!.energy!.curve.allSatisfy { $0.date <= now }); #expect(b.days[lastDay]!.stress!.curve.allSatisfy { $0.date <= now })
    }

    @Test func vergangeneTageAendernSichNichtNachtraeglich() {
        let long = history(40), cut = DayKey(number: lastDay.number - 10)
        let full = run(long), early = run(long.filter { $0.key <= cut }, now: at(cut, 23.99))
        #expect(full.days[cut]!.sleep!.score == early.days[cut]!.sleep!.score); #expect(full.days[cut]!.recovery!.score == early.days[cut]!.recovery!.score)
        #expect(full.days[cut]!.load!.targetLow == early.days[cut]!.load!.targetLow)
    }

    @Test func zeitumstellung() throws {
        for (y, m, d, hours) in [(2026, 3, 29, 23), (2026, 10, 25, 25)] {
            let day = DayKey(year: y, month: m, day: d), after = DayKey(number: day.number + 1)
            var records = history(20, until: after)
            // Echte sieben Stunden Schlaf über die Umstellung hinweg.
            let wake = berlin.date(from: DateComponents(year: y, month: m, day: d, hour: 7))!
            records[day]!.sleep = sleep(until: wake, hours: 7)
            let out = run(records, now: at(after, 20)); try expectSane(out)
            let r = out.days[day]!
            #expect(abs(r.sleep!.asleepMinutes - 420) < 0.01)
            #expect(r.load!.curve.count == hours + 1); #expect(r.energy!.curve.last!.date == after.start(berlin)); #expect(r.energy!.curve.count == hours * 2 + 1)
            #expect(berlin.component(.hour, from: out.days[DayKey(number: day.number - 1)]!.sleep!.tonight.wakeTime) == 7)
        }
    }

    @Test func schichtarbeitSchlafAmTag() throws {
        let out = run(history(30) { _, r in
            r.sleep = sleep(until: at(r.day, 16), hours: 7.5)
            r.heartRate = pulseDay(r.day, asleep: 52, awake: 70) { $0 >= 8.5 && $0 < 16 }
        }, now: at(lastDay, 23))
        try expectSane(out)
        let r = out.days[lastDay]!
        #expect(r.sleep!.score > 80); #expect(r.sleep!.parts.contains { $0.id == "dip" }); #expect(berlin.component(.hour, from: r.sleep!.tonight.wakeTime) == 16)
        #expect(!r.stress!.curve.contains { $0.date >= at(lastDay, 8.5) && $0.date < at(lastDay, 16) })
        #expect(r.energy!.atWake > r.energy!.curve.first { $0.date == at(lastDay, 8) }!.value)
    }

    @Test func andereZeitzonenUndKalender() throws {
        for zone in ["Pacific/Kiritimati", "America/St_Johns", "Asia/Kathmandu"] {
            var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: zone)!; c.firstWeekday = 1
            let now = Date(timeIntervalSince1970: 1_780_000_000), demo = DemoData.make(days: 40, now: now, calendar: c)
            let out = Engine.run(demo.input, now: now, calendar: c); try expectSane(out); #expect(out.days[DayKey(now, calendar: c)] != nil)
        }
    }

    @Test func unsinnigeWerte() throws {
        var random = SeededGenerator(state: 3)
        let bad: [Double] = [.nan, .infinity, -.infinity, -5, 0, 1e12, 0.0001, 55, 1]
        func pick() -> Double? { let i = Int(random.next() % 12); return i < bad.count ? bad[i] : nil }
        for _ in 0..<15 {
            let records = history(25) { _, r in
                r.overnightHRV = pick(); r.overnightHeartRate = pick(); r.restingHeartRate = pick(); r.respiratoryRate = pick(); r.oxygenSaturation = pick(); r.wristTemperature = pick()
                r.steps = pick(); r.activeKcal = pick(); r.basalKcal = pick(); r.vo2Max = pick(); r.weightKg = pick(); r.bodyFat = pick(); r.leanMassKg = pick(); r.waterMl = pick(); r.caffeineMg = pick(); r.bloodGlucose = pick()
                if let v = pick() { r.heartRate = r.heartRate.enumerated().map { $0.offset % 7 == 0 ? Sample($0.element.date, v) : $0.element }; r.hrv = [Sample(at(r.day, 10), v)] }
                if let v = pick() { r.workouts = [workout(.running, r.day, from: 17, minutes: 30, pulse: v, effort: v), workout(.other, r.day, from: 19, minutes: -10, effort: v)]; r.workouts[1].end = at(r.day, 20); r.workouts[1].recordedAverageHeartRate = v }
                if pick() == nil { r.sleep = SleepSession(segments: []) }
            }
            var p = adult; p.maxHeartRateOverride = pick(); p.sleepNeedOverride = pick(); p.kcalGoal = pick(); p.heightCm = pick(); p.proteinPerKg = pick() ?? 1.6
            let journal = (0..<25).map { JournalEntry(day: DayKey(number: lastDay.number - $0), tagID: "alcohol", value: pick() ?? 0) }
            try expectSane(run(records, profile: p, strength: [session(weight: pick() ?? 0, reps: 5, effort: pick())], journal: journal))
        }
    }

    /// Gespeicherte Tage und Trainings von früher kennen die neuen Felder nicht.
    @Test func aeltereDatenBleibenLesbar() throws {
        var r = record(lastDay); r.workouts = [workout(.running, from: 17, minutes: 30, pulse: 140)]
        let text = try #require(String(data: JSONEncoder().encode(r), encoding: .utf8))
        #expect(!text.contains("bloodGlucose") && !text.contains("timeZoneID") && !text.contains("recordedAverageHeartRate"))
        let back = try JSONDecoder().decode(DayRecord.self, from: Data(text.utf8))
        #expect(back.bloodGlucose == nil && back.sleep == r.sleep && back.workouts == r.workouts)
        r.bloodGlucose = 95; r.sleep?.timeZoneID = "Asia/Tokyo"; r.workouts[0].recordedAverageHeartRate = 141
        let new = try JSONDecoder().decode(DayRecord.self, from: JSONEncoder().encode(r))
        #expect(new.bloodGlucose == 95 && new.sleep?.timeZoneID == "Asia/Tokyo" && new.workouts[0].recordedAverageHeartRate == 141)
        var only = DayRecord(day: lastDay); only.bloodGlucose = 95; #expect(!only.isEmpty)
        only.bloodGlucose = -3; #expect(only.sanitized(key: lastDay, until: at(lastDay, 22)).bloodGlucose == nil)
    }

    @Test func langeLueckeInDenDaten() throws {
        var records = history(10); for (k, v) in history(10, until: DayKey(number: lastDay.number - 4000)) { records[k] = v }
        let out = run(records); try expectSane(out); #expect(out.days.count == 20)
    }

    @Test func tagesnummernUndWochentage() {
        for n in stride(from: -1000, to: 40_000, by: 13) { #expect(DayKey(number: n).number == n) }
        #expect(DayKey(year: 1970, month: 1, day: 1).number == 0); #expect(DayKey(year: 2026, month: 12, day: 21).weekday == 1); #expect(DayKey(year: 2028, month: 2, day: 29).number + 1 == DayKey(year: 2028, month: 3, day: 1).number)
    }

    @Test func deutscheTexte() {
        #expect(Text.number(1234.56, 1) == "1.234,6"); #expect(Text.number(-0.04, 1) == "0,0"); #expect(Text.number(1_234_567) == "1.234.567"); #expect(Text.number(-3.5, 1) == "−3,5")
        #expect(Text.signed(2.25, 2) == "+2,25"); #expect(Text.signed(0) == "0"); #expect(Text.number(.nan) == "–")
        #expect(Text.duration(385) == "6 Std. 25 Min."); #expect(Text.duration(60) == "1 Std."); #expect(Text.duration(59.6) == "1 Std."); #expect(Text.time(at(lastDay, 7.25), berlin) == "07:15")
    }
}
