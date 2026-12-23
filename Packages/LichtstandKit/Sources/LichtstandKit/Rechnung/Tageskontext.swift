import Foundation

/// Ein Zeitraum mit Rohpunkten, z. B. ein Training.
struct LoadEvent { var start: Date, end: Date, points: Double }

struct Span {
    var start: Date, end: Date
    init(start: Date, end: Date) { self.start = start; self.end = end }
    init(_ s: SleepSession) { self.init(start: s.start, end: s.end) }
    func contains(_ d: Date) -> Bool { d >= start && d < end }
}

/// Alles, was der Rechenkern zu einem Tag vorbereitet und zwischen den Bereichen weiterreicht.
struct DayContext {
    let key: DayKey, number: Int
    let start: Date, end: Date      // Mitternacht bis Mitternacht, 23 bis 25 Stunden
    let limit: Date                 // Ende des Tages oder jetzt
    var record: DayRecord
    var workouts: [Workout]         // ohne Doppelte
    var sessions: [StrengthSession]
    var meals: [MealEntry]

    var night: Night?
    var load: DayLoad?
    var need: SleepNeed?
    var report: DayReport
    /// Stress je 15 Minuten, `nil` außerhalb bewertbarer Zeit.
    var stressBins: [Double?] = []

    static let binSeconds = 900.0
    var binCount: Int { max(1, Int((end.timeIntervalSince(start) / Self.binSeconds).rounded())) }
    /// Trainings und Kraftsitzungen samt Nachlauf in Sekunden.
    func trainingSpans(tail: Double) -> [Span] {
        workouts.map { Span(start: $0.start, end: $0.end.addingTimeInterval(tail)) }
            + sessions.map { Span(start: $0.start, end: $0.plausibleEnd.addingTimeInterval(tail)) }
    }
    /// Anteil eines Trainings, der auf diesen Kalendertag fällt, 0…1.
    func share(of w: Workout) -> Double {
        let shared = min(w.end, end).timeIntervalSince(max(w.start, start)), length = w.end.timeIntervalSince(w.start)
        return length > 0 ? Maths.clamp(shared / length, 0, 1) : 0
    }
    /// Schlaf und Trainings samt Nachlauf. Ein Training über Mitternacht gehört ganz zum Vortag und ist hier deshalb auch gesperrt.
    func occupied(tail: Double, previous: DayContext?, nextSleep: SleepSession?) -> [Span] {
        var result = trainingSpans(tail: tail)
        if let previous { result += previous.trainingSpans(tail: tail) }
        result += sleepSpans
        if let nextSleep { result.append(Span(nextSleep)) }
        return result
    }
    var sleepSpans: [Span] { ([record.sleep].compactMap { $0 } + record.naps).map(Span.init) }
    func bin(_ date: Date) -> Int { min(max(Int(date.timeIntervalSince(start) / Self.binSeconds), 0), binCount - 1) }
}

extension DayContext {
    init(key: DayKey, record: DayRecord?, sessions: [StrengthSession], meals: [MealEntry], now: Date, calendar: Calendar) {
        let start = key.start(calendar), end = DayKey(number: key.number + 1).start(calendar)
        let limit = min(end, max(start, now))
        let clean = (record ?? DayRecord(day: key)).sanitized(key: key, until: now)
        self.init(key: key, number: key.number, start: start, end: end, limit: limit, record: clean,
                  workouts: Self.withoutDuplicates(clean.workouts), sessions: sessions, meals: meals,
                  report: DayReport(day: key, vitals: [], briefings: []))
    }

    /// Dasselbe Training kann von der Uhr und von Hand kommen. Das mit Puls gewinnt, sonst das mit Anstrengung.
    static func withoutDuplicates(_ workouts: [Workout]) -> [Workout] {
        func rank(_ w: Workout) -> Int { (w.heartRate.count > 1 || w.hasOnlyAverageHeartRate ? 4 : 0) + (w.effort != nil ? 2 : 0) + (w.isManual ? 0 : 1) }
        var kept: [Workout] = []
        for var w in workouts.sorted(by: { (rank($0), $1.start, $0.id.uuidString) > (rank($1), $0.start, $1.id.uuidString) }) {
            let twin = kept.firstIndex { other in
                let shared = min(w.end, other.end).timeIntervalSince(max(w.start, other.start))
                return shared > 0.5 * min(w.end.timeIntervalSince(w.start), other.end.timeIntervalSince(other.start)) && shared > 0
            }
            if let twin {
                if kept[twin].effort == nil { kept[twin].effort = w.effort }
                if kept[twin].strengthSessionID == nil { kept[twin].strengthSessionID = w.strengthSessionID }
            } else {
                w.heartRate.sort { $0.date < $1.date }
                kept.append(w)
            }
        }
        return kept.sorted { $0.start < $1.start }
    }
}

extension DayRecord {
    /// Entfernt Zukunftsdaten und unmögliche Messwerte. Aus unmöglich wird „nicht gemessen“, nie 0.
    func sanitized(key: DayKey, until now: Date) -> DayRecord {
        var r = self
        func inRange(_ v: Double?, _ low: Double, _ high: Double) -> Double? {
            guard let v, v.isFinite, v >= low, v <= high else { return nil }
            return v
        }
        func samples(_ s: [Sample], _ low: Double, _ high: Double) -> [Sample] {
            var kept = s.filter { $0.date <= now && $0.value >= low && $0.value <= high }
            if !zip(kept, kept.dropFirst()).allSatisfy({ $0.date <= $1.date }) { kept.sort { $0.date < $1.date } }
            return kept
        }
        r.day = key
        r.heartRate = samples(heartRate, 25, 240)
        r.hrv = samples(hrv, 4, 300)
        r.stepSamples = stepSamples.map { samples($0, 0, 10_000) }
        r.caffeineSamples = caffeineSamples.map { samples($0, 0.1, 2000) }
        r.sleep = sleep?.clipped(to: now)
        r.naps = naps.compactMap { $0.clipped(to: now) }
        r.workouts = workouts.compactMap { w in
            guard w.start < now, w.end > w.start else { return nil }
            var w = w
            w.end = min(w.end, now, w.start.addingTimeInterval(86_400))
            w.heartRate = w.heartRate.filter { $0.date >= w.start && $0.date <= w.end && $0.value >= 25 && $0.value <= 240 }
            w.effort = inRange(w.effort, 0.5, 10)
            w.recordedAverageHeartRate = inRange(w.recordedAverageHeartRate, 25, 240)
            return w
        }
        r.overnightHRV = inRange(overnightHRV, 4, 300)
        r.overnightHeartRate = inRange(overnightHeartRate, 25, 180)
        r.restingHeartRate = inRange(restingHeartRate, 25, 150)
        r.respiratoryRate = inRange(respiratoryRate, 4, 45)
        r.oxygenSaturation = inRange(oxygenSaturation, 0.5, 1)
        r.wristTemperature = inRange(wristTemperature, 20, 45)
        r.steps = inRange(steps, 0, 200_000)
        r.activeKcal = inRange(activeKcal, 0, 20_000)
        r.basalKcal = inRange(basalKcal, 0, 10_000)
        r.vo2Max = inRange(vo2Max, 8, 100)
        r.weightKg = inRange(weightKg, 20, 400)
        r.bodyFat = inRange(bodyFat, 0.02, 0.75)
        r.leanMassKg = inRange(leanMassKg, 15, 200)
        r.waterMl = inRange(waterMl, 0, 30_000)
        r.caffeineMg = inRange(caffeineMg, 0, 5000)
        r.bloodGlucose = inRange(bloodGlucose, 10, 1000)
        return r
    }

    var isEmpty: Bool {
        sleep == nil && naps.isEmpty && workouts.isEmpty && heartRate.isEmpty && hrv.isEmpty
            && [overnightHRV, overnightHeartRate, restingHeartRate, respiratoryRate, oxygenSaturation, wristTemperature, steps, distanceMeters,
                activeKcal, basalKcal, exerciseMinutes, standHours, daylightMinutes, vo2Max, walkingHeartRate, walkingSpeed, weightKg, bodyFat,
                leanMassKg, systolic, diastolic, bloodGlucose, waterMl, caffeineMg].allSatisfy { $0 == nil }
    }
}

extension StrengthSession {
    /// Unmögliche Gewichte zählen als „ohne Gewicht“, unmögliche Anstrengung als nicht angegeben.
    var sanitized: StrengthSession {
        var s = self
        if let e = effort, !(0.5...10).contains(e) { s.effort = nil }
        for b in s.blocks.indices {
            for i in s.blocks[b].sets.indices where !(0...1000).contains(s.blocks[b].sets[i].weightKg) { s.blocks[b].sets[i].weightKg = 0 }
        }
        return s
    }

    /// Offene Sitzungen gelten als einstündig.
    var plausibleEnd: Date { max(start, end ?? start.addingTimeInterval(3600)) }
}

extension Workout {
    var hasOnlyAverageHeartRate: Bool { heartRate.isEmpty && recordedAverageHeartRate != nil }
}

extension SleepSession {
    func clipped(to now: Date) -> SleepSession? {
        let kept = segments.compactMap { s -> SleepSegment? in
            guard s.start < now, s.end > s.start else { return nil }
            return SleepSegment(start: s.start, end: min(s.end, now), stage: s.stage)
        }
        return kept.isEmpty ? nil : SleepSession(id: id, segments: kept, isNap: isNap, timeZoneID: timeZoneID)
    }
}
