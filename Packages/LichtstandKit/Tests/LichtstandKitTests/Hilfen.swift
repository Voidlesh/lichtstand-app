import Foundation
@testable import LichtstandKit

let berlin: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Europe/Berlin")!; return c }()
let lastDay = DayKey(year: 2026, month: 6, day: 17)     // Mittwoch

func at(_ day: DayKey, _ hour: Double) -> Date { day.start(berlin).addingTimeInterval(hour * 3600) }

/// Nacht mit Phasen: je Stunde 20 Min. Kern, 10 Min. tief, 20 Min. Kern, 10 Min. REM; optional Wachphasen am Ende jeder Stunde.
func sleep(until wake: Date, hours: Double, awakeMinutes: Double = 0, awakenings: Int = 1, stages: Bool = true, deep: Double = 10, rem: Double = 13) -> SleepSession {
    var t = wake.addingTimeInterval(-(hours * 60 + awakeMinutes) * 60), segments: [SleepSegment] = [], left = hours * 60, block = 0
    func add(_ stage: SleepStage, _ minutes: Double) {
        guard minutes > 0 else { return }
        let end = t.addingTimeInterval(minutes * 60); segments.append(SleepSegment(start: t, end: end, stage: stage)); t = end
    }
    while left > 0.01 {
        let part = min(60, left), scale = part / 60
        if stages { add(.core, (60 - deep - rem) / 2 * scale); add(.deep, deep * scale); add(.core, (60 - deep - rem) / 2 * scale); add(.rem, rem * scale) } else { add(.asleep, part) }
        left -= part; block += 1
        if awakeMinutes > 0, block <= awakenings, left > 0.01 { add(.awake, awakeMinutes / Double(awakenings)) }
    }
    return SleepSession(segments: segments)
}

/// Ein Wert je 5 Minuten, wach mit leichter Schwankung.
func pulseDay(_ day: DayKey, asleep: Double, awake: Double, isAsleep: (Double) -> Bool) -> [Sample] {
    (0..<288).map { i -> Sample in
        let hour: Double = Double(i) / 12
        let value: Double = isAsleep(hour) ? asleep : awake + 3 * sin(hour * 5)
        return Sample(at(day, hour), value)
    }
}

func totalWeight(_ parts: [ScorePart]) -> Double { parts.map(\.weight).reduce(0, +) }

/// Ein ganz gleichmäßiger Tag. Damit ist auch die Streuung 0 abgedeckt.
func record(_ day: DayKey, hours: Double = 8, hrv: Double? = 60, pulse: Double? = 52, wakingPulse: Double = 70, steps: Double? = 6000, samples: Bool = true) -> DayRecord {
    var r = DayRecord(day: day)
    r.sleep = sleep(until: at(day, 7), hours: hours)
    r.overnightHRV = hrv; r.overnightHeartRate = pulse; r.restingHeartRate = pulse.map { $0 + 2 }
    r.respiratoryRate = 14; r.oxygenSaturation = 0.97; r.wristTemperature = 35.5
    r.steps = steps; r.activeKcal = 600; r.basalKcal = 1900
    if samples {
        r.heartRate = pulseDay(day, asleep: pulse ?? 52, awake: wakingPulse) { $0 < 7 || $0 >= 23 }
        r.hrv = [9.0, 13, 17, 21].map { Sample(at(day, $0), (hrv ?? 60) * 0.8) }
    }
    return r
}

func history(_ count: Int, until day: DayKey = lastDay, _ change: (Int, inout DayRecord) -> Void = { _, _ in }) -> [DayKey: DayRecord] {
    var result: [DayKey: DayRecord] = [:]
    for offset in 0..<count {
        let key = DayKey(number: day.number - offset)
        var r = record(key)
        change(offset, &r)
        result[key] = r
    }
    return result
}

var adult: UserProfile { var p = UserProfile(); p.birthDate = at(DayKey(year: 1996, month: 6, day: 1), 0); p.sex = .male; p.heightCm = 180; return p }

func run(_ records: [DayKey: DayRecord], profile: UserProfile = adult, strength: [StrengthSession] = [], journal: [JournalEntry] = [], meals: [MealEntry] = [], custom: [Exercise] = [], now: Date = at(lastDay, 22)) -> EngineOutput {
    Engine.run(EngineInput(records: records, profile: profile, strength: strength, journal: journal, tags: DefaultTags.all, meals: meals, customExercises: custom), now: now, calendar: berlin)
}

/// Bericht des letzten Tages nach einer gleichmäßigen Vorgeschichte.
func today(_ count: Int = 40, profile: UserProfile = adult, _ change: @escaping (inout DayRecord) -> Void = { _ in }) -> DayReport {
    run(history(count) { if $0 == 0 { change(&$1) } }, profile: profile).days[lastDay]!
}

func workout(_ kind: WorkoutKind, _ day: DayKey = lastDay, from hour: Double, minutes: Double, pulse: Double? = nil, effort: Double? = nil) -> Workout {
    let start = at(day, hour), end = start.addingTimeInterval(minutes * 60)
    let samples = pulse.map { p in stride(from: 0, to: minutes, by: 1).map { Sample(start.addingTimeInterval($0 * 60), p) } } ?? []
    return Workout(kind: kind, start: start, end: end, heartRate: samples, effort: effort, isManual: pulse == nil)
}

func session(_ day: DayKey = lastDay, hour: Double = 17, exercise: String = "barbell-back-squat", sets: Int = 5, weight: Double = 100, reps: Int = 5, effort: Double? = nil) -> StrengthSession {
    StrengthSession(title: "Test", start: at(day, hour), end: at(day, hour + 1),
                    blocks: [ExerciseBlock(exerciseID: exercise, sets: (0..<sets).map { _ in StrengthSet(weightKg: weight, reps: reps, done: true) })], effort: effort)
}
