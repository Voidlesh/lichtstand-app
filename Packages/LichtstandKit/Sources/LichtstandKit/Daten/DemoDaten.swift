import Foundation

/// Erfundener, aber realistischer Verlauf: sportlich, 38 Jahre, Kraft, Laufen, Rad und Fußball mit Uhr, selten eine Einheit ohne.
/// Gleicher `seed` und gleiches `now` ergeben dieselben Messwerte.
public enum DemoData {
    /// Uhrzeit der Beispieldaten: frühestens 19 Uhr. So liegt immer ein gefüllter Tag vor, auch kurz nach Mitternacht.
    public static func clock(_ now: Date = Date(), calendar: Calendar = .current) -> Date {
        max(now, DayKey(now, calendar: calendar).start(calendar).addingTimeInterval(19 * 3600))
    }

    public static func make(days: Int = 200, now: Date = clock(), calendar: Calendar = .current, seed: UInt64 = 7) -> (input: EngineInput, routines: [Routine], plan: TrainingPlan) {
        var maker = DemoMaker(count: max(days, 1), now: now, calendar: calendar, seed: seed)
        return maker.run()
    }
}

/// SplitMix64: klein, schnell, auf jedem Gerät gleich.
struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

private struct DemoMaker {
    let count: Int, now: Date, calendar: Calendar, today: DayKey
    var random: SeededGenerator

    /// Was an einem Tag passiert, beeinflusst die folgende Nacht.
    struct DayPlan {
        var key: DayKey, start: Date, training: WorkoutKind?, alcohol = 0.0, isStressful = false, lateCaffeine = false, screen = false, hasNap = false
        var morningLight = false, stretched = false, meditated = false
        var bed = Date.distantPast, wake = Date.distantPast
        var fatigue = 0.0, isIll = false, progress = 0.0
        var number: Int { key.number }
    }

    init(count: Int, now: Date, calendar: Calendar, seed: UInt64) {
        self.count = count; self.now = now; self.calendar = calendar; today = DayKey(now, calendar: calendar); random = SeededGenerator(state: seed)
    }

    mutating func uniform(_ low: Double, _ high: Double) -> Double {
        let share: Double = Double(random.next() >> 11) * 0x1p-53
        return low + (high - low) * share
    }
    mutating func chance(_ p: Double) -> Bool { uniform(0, 1) < p }
    mutating func normal(_ mean: Double, _ deviation: Double) -> Double {
        let radius: Double = (-2 * log(max(uniform(0, 1), 1e-12))).squareRoot()
        let z: Double = radius * cos(2 * Double.pi * uniform(0, 1))
        return mean + deviation * Maths.clamp(z, -2.6, 2.6)
    }
    mutating func id() -> UUID {
        let a = random.next(), b = random.next()
        func byte(_ v: UInt64, _ i: Int) -> UInt8 { UInt8(truncatingIfNeeded: v >> (UInt64(i) * 8)) }
        return UUID(uuid: (byte(a, 0), byte(a, 1), byte(a, 2), byte(a, 3), byte(a, 4), byte(a, 5), byte(a, 6) & 0x0F | 0x40, byte(a, 7),
                           byte(b, 0) & 0x3F | 0x80, byte(b, 1), byte(b, 2), byte(b, 3), byte(b, 4), byte(b, 5), byte(b, 6), byte(b, 7)))
    }

    mutating func run() -> (input: EngineInput, routines: [Routine], plan: TrainingPlan) {
        var plans = schedule()
        var records: [DayKey: DayRecord] = [:], sessions: [StrengthSession] = [], journal: [JournalEntry] = [], meals: [MealEntry] = []
        for i in plans.indices {
            let previous = i > 0 ? plans[i - 1] : nil
            plans[i].fatigue = 0.55 * (previous?.fatigue ?? 0) + (previous.map(Self.strain) ?? 0)
            var r = DayRecord(day: plans[i].key)
            addNight(plans[i], after: previous, to: &r)
            let nextBed = i + 1 < plans.count ? plans[i + 1].bed : .distantFuture
            addTraining(plans[i], to: &r, sessions: &sessions)
            addDay(plans[i], until: min(nextBed, now, plans[i].start.addingTimeInterval(86_400)), to: &r)
            addBody(plans[i], to: &r)
            addMeals(plans[i], to: &meals)
            addJournal(plans[i], to: &journal)
            records[r.day] = r
        }
        var profile = UserProfile()
        profile.name = "Demo"; profile.sex = .male; profile.heightCm = 176; profile.weightGoalKg = 75
        profile.birthDate = calendar.date(byAdding: .day, value: -13_900, to: today.start(calendar))
        profile.waterGoalMl = 2800; profile.proteinPerKg = 1.8
        let input = EngineInput(records: records, profile: profile, strength: sessions, journal: journal, tags: DefaultTags.all, meals: meals)
        return (input, StarterRoutines.all, plan(trainedToday: records[today]?.workouts.isEmpty == false))
    }

    // MARK: Ablauf

    struct Unit { var kind: WorkoutKind, title: String, minutes: Double; var routineID: UUID? = nil }

    /// Woche im Viererrhythmus, von heute aus gezählt: 0 = diese Woche, 1 = Entlastung.
    func phase(_ key: DayKey) -> Int { (((key.monday.number - today.monday.number) / 7) % 4 + 4) % 4 }

    /// Übliche Einheit eines Tages, auch Grundlage des Plans. Heute steht immer etwas an.
    func usual(_ key: DayKey) -> Unit? {
        switch (key.weekday, phase(key)) {
        case (1, 0): return Unit(kind: .running, title: "Lockerer Lauf", minutes: 45)
        case (1, 2): return Unit(kind: .hiit, title: "Intervalle auf der Bahn", minutes: 36)
        case (1, _): return Unit(kind: .cycling, title: "Lockere Radrunde", minutes: 60)
        case (2, _): return Unit(kind: .strength, title: StarterRoutines.all[0].name, minutes: 65, routineID: StarterRoutines.fullBodyA)
        case (3, _): return Unit(kind: .football, title: "Fußballtraining", minutes: 75)
        case (5, 0), (5, 2), (5, 3): return Unit(kind: .strength, title: StarterRoutines.all[1].name, minutes: 65, routineID: StarterRoutines.fullBodyB)
        case (6, 0), (6, 2): return Unit(kind: .running, title: "Langer Lauf", minutes: 70)
        case (7, 2): return Unit(kind: .cycling, title: "Lange Radrunde", minutes: 100)
        case (7, 3): return Unit(kind: .football, title: "Fußballspiel", minutes: 90)
        default: return key == today ? Unit(kind: .cycling, title: "Ruhige Radrunde", minutes: 45) : nil
        }
    }

    static func strain(_ p: DayPlan) -> Double {
        switch p.training {
        case .football: return 0.4
        case .strength: return 0.35
        case .running, .cycling: return 0.25
        case .hiit: return 0.4
        default: return 0
        }
    }

    mutating func schedule() -> [DayPlan] {
        var plans: [DayPlan] = []
        for offset in stride(from: count - 1, through: 0, by: -1) {
            let key = DayKey(number: today.number - offset), weekday = key.weekday
            var p = DayPlan(key: key, start: key.start(calendar), training: usual(key)?.kind)
            p.progress = 1 - Double(offset) / Double(max(count, 120))
            // Eine kurze Erkältung und ab und zu eine ausgefallene Einheit, aber nicht im laufenden Plan.
            if count > 90, (58...61).contains(offset) { p.isIll = true; p.training = nil }
            if chance(0.06), offset > 20 { p.training = nil }
            p.alcohol = weekday == 6 && chance(0.6) ? uniform(2, 5).rounded() : weekday == 5 && chance(0.25) ? uniform(1, 3).rounded() : 0
            p.isStressful = weekday <= 5 && chance(0.28); p.lateCaffeine = chance(0.25); p.screen = chance(0.45); p.hasNap = weekday == 7 && chance(0.35)
            p.morningLight = chance(0.55); p.stretched = chance(0.45); p.meditated = chance(0.4)
            plans.append(p)
        }
        for i in plans.indices {
            let before = i > 0 ? plans[i - 1] : nil, weekend = plans[i].key.weekday > 5
            var wake = plans[i].start.addingTimeInterval((weekend ? normal(8.3, 0.5) : normal(6.9, 0.25)) * 3600)
            // Heute muss die Nacht schon vorbei sein, damit jede Ansicht etwas zeigt.
            if plans[i].key == today { wake = max(plans[i].start.addingTimeInterval(300), min(wake, now.addingTimeInterval(-4500))) }
            var hours = normal(8.1, 0.35) + (before.map(Self.habits)?.hours ?? 0) + (plans[i].isIll ? 0.4 : 0)
            hours = Maths.clamp(hours, 4.8, 9.8)
            plans[i].wake = Self.quarterMinute(wake); plans[i].bed = Self.quarterMinute(wake.addingTimeInterval(-hours * 3600))
        }
        return plans
    }

    static func quarterMinute(_ d: Date) -> Date { Date(timeIntervalSince1970: (d.timeIntervalSince1970 / 60).rounded() * 60) }

    // MARK: Nacht

    /// Erholung der Nacht: 0 = normal, negativ = belastet.
    func shape(_ p: DayPlan, after b: DayPlan?) -> Double {
        let body: Double = -0.55 * (p.fatigue - 0.45) - (p.isIll ? 1.6 : 0) + 0.3 * p.progress
        return body + (b.map(Self.habits)?.recovery ?? 0)
    }
    /// Gewohnheiten des Vortags, damit die Einblicke nachvollziehbare Zusammenhänge zeigen.
    /// `recovery` in Streuungen, `hours` Schlafdauer, `deep` Anteil am üblichen Tiefschlaf.
    static func habits(_ b: DayPlan) -> (recovery: Double, hours: Double, deep: Double) {
        var recovery = -0.2, hours = 0.0, deep = 1.0
        func apply(_ isOn: Bool, _ change: (Double, Double, Double)) {
            guard isOn else { return }
            recovery += change.0; hours += change.1; deep *= change.2
        }
        apply(b.alcohol > 0, (-0.9, -0.5, 0.6))
        apply(b.isStressful, (-0.4, -0.25, 0.88))
        apply(b.lateCaffeine, (-0.5, -0.45, 0.8))
        apply(b.screen, (-0.35, -0.35, 0.9))
        apply(b.morningLight, (0.45, 0.2, 1.12))
        apply(b.stretched, (0.4, 0.15, 1.15))
        apply(b.meditated, (0.4, 0.2, 1.12))
        return (recovery, hours, deep)
    }
    func sleepingPulse(_ p: DayPlan) -> Double { 53 - 3 * p.progress }

    mutating func addNight(_ p: DayPlan, after b: DayPlan?, to r: inout DayRecord) {
        let state = shape(p, after: b) + normal(0, 0.22), deepShare = b.map(Self.habits)?.deep ?? 1
        var t = p.bed, segments: [SleepSegment] = []
        func append(_ stage: SleepStage, _ m: Double) {
            guard t < p.wake else { return }
            let end = min(p.wake, t.addingTimeInterval(max(1, m.rounded()) * 60))
            segments.append(SleepSegment(start: t, end: end, stage: stage)); t = end
        }
        append(.awake, uniform(5, 14) + (b?.screen == true ? 8 : 0))
        var phaseIndex = 0
        while t < p.wake {
            let deepBase = [30.0, 24, 12, 4, 0, 0][min(phaseIndex, 5)] * deepShare, remBase = [8.0, 18, 26, 32, 34, 30][min(phaseIndex, 5)]
            append(.core, uniform(14, 24))
            if deepBase > 0 { append(.deep, deepBase * uniform(0.75, 1.2)) }
            append(.core, uniform(16, 26))
            append(.rem, remBase * uniform(0.75, 1.2))
            if chance(b?.alcohol ?? 0 > 0 ? 0.75 : 0.4) { append(.awake, uniform(1, chance(0.3) ? 14 : 5)) }
            phaseIndex += 1
        }
        if let last = segments.last, last.stage == .awake { segments[segments.count - 1].stage = .core }
        r.sleep = SleepSession(id: id(), segments: segments)

        let pulse = sleepingPulse(p) - 2.6 * state
        r.overnightHRV = (72 + 10 * p.progress) * exp(0.17 * state)
        r.overnightHeartRate = pulse
        r.restingHeartRate = (pulse + normal(1.5, 0.6)).rounded()
        r.respiratoryRate = 14.2 + (p.isIll ? 1.8 : 0) + normal(0, 0.25)
        r.oxygenSaturation = min(1, (p.isIll ? 0.95 : 0.968) + normal(0, 0.005))
        r.wristTemperature = 35.6 + (p.isIll ? 0.9 : 0) + (b?.alcohol ?? 0 > 0 ? 0.15 : 0) + normal(0, 0.12)
        for hour in stride(from: 0.7, to: p.wake.timeIntervalSince(p.bed) / 3600, by: 1.6) {
            let s = Sample(p.bed.addingTimeInterval(hour * 3600), (r.overnightHRV ?? 70) * exp(normal(0, 0.15)))
            if s.date >= p.start { r.hrv.append(s) }
        }
    }

    // MARK: Training

    mutating func addTraining(_ p: DayPlan, to r: inout DayRecord, sessions: inout [StrengthSession]) {
        guard let kind = p.training, let unit = usual(p.key) else { return }
        let isWeekend = p.key.weekday > 5
        let hour: Double = isWeekend ? 10.25 : kind == .football ? 18.25 : 17
        let start = p.start.addingTimeInterval((hour + uniform(-0.25, 0.25)).rounded(toQuarter: true) * 3600)
        let length: Double = kind == .hiit || kind == .football ? unit.minutes : (unit.minutes * uniform(0.92, 1.08)).rounded()
        let end = start.addingTimeInterval(length * 60)
        guard end <= now else { return }
        var w = Workout(id: id(), kind: kind, start: start, end: end, title: unit.title)
        switch kind {
        case .football:
            w.effort = isWeekend ? 8 : normal(6.5, 0.6).rounded()
            // Einmal in vier Wochen fehlt die Uhr, dann ist die Einheit von Hand nachgetragen.
            if !isWeekend, phase(p.key) == 3 { w.isManual = true; break }
            let base = isWeekend ? 146.0 : 138
            w.heartRate = pulseCurve(start: start, minutes: length) { x in
                let m: Double = x * length
                if abs(x - 0.5) < 0.05 { return 112 }        // Pause
                return base + 15 * sin(m / 6 * 2 * .pi) + 8 * sin(m / 1.7 * 2 * .pi)
            }
            w.distanceMeters = (length * 95).rounded(); w.energyKcal = (length * 9.5).rounded(); w.heartRateRecovery = normal(35, 3).rounded()
        case .cycling:
            w.heartRate = pulseCurve(start: start, minutes: length) { x in 118 - 3 * p.progress + 14 * x + 6 * sin(x * length / 9 * 2 * .pi) }
            w.distanceMeters = (length * 60 * (6.6 + 0.4 * p.progress)).rounded(); w.energyKcal = (length * 8.5).rounded()
            w.effort = length > 80 ? 6 : 4
        case .strength:
            w.heartRate = pulseCurve(start: start, minutes: length) { x in 104 + 16 * sin(x * length / 4.2 * 2 * .pi / 2) }
            w.energyKcal = (length * 6.2).rounded(); w.effort = normal(7, 0.6).rounded()
            let s = session(p, start: start, end: end)
            sessions.append(s); w.strengthSessionID = s.id; w.title = s.title
        case .hiit:
            w.heartRate = pulseCurve(start: start, minutes: length) { x in
                let m = x * length
                return m < 9 ? 120 + m * 2 : m > 30 ? 145 : (m - 9).truncatingRemainder(dividingBy: 5) < 3.2 ? 180 : 155
            }
            w.distanceMeters = 6200; w.energyKcal = 480; w.effort = 9; w.heartRateRecovery = normal(38, 3).rounded()
        default:
            let base = isWeekend ? 129.0 : 126
            w.heartRate = pulseCurve(start: start, minutes: length) { x in base - 4 * p.progress + 15 * x }
            w.distanceMeters = (length * 60 * (2.85 + 0.25 * p.progress)).rounded(); w.energyKcal = (length * 11.5).rounded()
            w.effort = 5; w.heartRateRecovery = normal(34, 3).rounded()
        }
        r.workouts.append(w)
    }

    /// Je 30 Sekunden ein Wert, mit Anlauf zu Beginn. `x` läuft von 0 bis 1.
    mutating func pulseCurve(start: Date, minutes: Double, _ shape: (Double) -> Double) -> [Sample] {
        stride(from: 0, through: minutes, by: 0.5).map { m in
            let target = shape(m / minutes), warm = min(1, 0.55 + m / 7)
            return Sample(start.addingTimeInterval(m * 60), (90 + (target - 90) * warm + normal(0, 2)).rounded())
        }
    }

    mutating func session(_ p: DayPlan, start: Date, end: Date) -> StrengthSession {
        let isA = p.key.weekday == 2, routine = StarterRoutines.all[isA ? 0 : 1]
        let starting: [String: Double] = ["barbell-back-squat": 85, "barbell-bench-press": 65, "barbell-row": 57.5, "lateral-raise": 8, "romanian-deadlift": 80, "overhead-press": 40,
                                          "lat-pulldown": 57.5, "bulgarian-split-squat": 14, "dumbbell-curl": 12, "rope-pushdown": 22.5]
        let blocks = routine.blocks.map { b -> ExerciseBlock in
            let goal = (starting[b.exerciseID] ?? 0) * (1 + 0.24 * p.progress), step = goal < 20 ? 1.0 : 2.5, weight = (goal / step).rounded() * step
            let sets = b.sets.enumerated().map { i, s -> StrengthSet in
                let isLast = i == b.sets.count - 1
                let reps = s.seconds != nil ? 0 : s.kind == .warmup ? s.reps : max(1, s.reps - (isLast && chance(0.35) ? 1 : 0))
                return StrengthSet(id: id(), kind: s.kind, weightKg: s.kind == .warmup ? (weight * 0.55 / 2.5).rounded() * 2.5 : weight, reps: reps, seconds: s.seconds, done: true)
            }
            return ExerciseBlock(id: id(), exerciseID: b.exerciseID, sets: sets, restSeconds: b.restSeconds, supersetGroup: b.supersetGroup)
        }
        return StrengthSession(id: id(), routineID: routine.id, title: routine.name, start: start, end: end, blocks: blocks, effort: normal(7.3, 0.6).rounded())
    }

    // MARK: Tag

    mutating func addDay(_ p: DayPlan, until end: Date, to r: inout DayRecord) {
        // Puls je 5 Minuten von Mitternacht an, Schritte je Viertelstunde. Bei nachgetragenen Einheiten fehlt beides.
        let away = r.workouts.filter(\.isManual).map { ($0.start.addingTimeInterval(-600), $0.end.addingTimeInterval(900)) }
        let charging = (p.start.addingTimeInterval(21.3 * 3600), p.start.addingTimeInterval(22 * 3600))
        let nap = p.hasNap ? (p.start.addingTimeInterval(14 * 3600), p.start.addingTimeInterval(14.6 * 3600)) : nil
        if let nap, nap.1 <= end { r.naps = [SleepSession(id: id(), segments: [SleepSegment(start: nap.0, end: nap.1, stage: .core)], isNap: true)] }
        let tension = p.isStressful ? 9.0 : 0, resting = sleepingPulse(p) - 2.6 * shape(p, after: nil)
        var drift = 0.0, steps = [Sample](), walking = 0.0
        var t = p.start, index = 0
        while t < min(now, p.start.addingTimeInterval(86_400)) {
            defer { t = t.addingTimeInterval(300); index += 1 }
            let hour = t.timeIntervalSince(p.start) / 3600
            if t < p.wake || t >= end {
                // Schlaf (auch der Anfang der nächsten Nacht)
                let phase = t < p.wake ? t.timeIntervalSince(p.bed) / max(1, p.wake.timeIntervalSince(p.bed)) : 0.05
                r.heartRate.append(Sample(t, (resting + 4 * (0.5 - phase) + normal(0, 1.4)).rounded(toTenth: true)))
                if index % 3 == 0 { steps.append(Sample(t, 0)) }
                continue
            }
            if index % 3 == 0 {
                let commute = p.key.weekday <= 5 && (abs(hour - 7.75) < 0.3 || abs(hour - 15.5) < 0.3), lunch = abs(hour - 12.6) < 0.25
                walking = commute ? uniform(650, 1150) : lunch ? uniform(300, 700) : chance(0.25) ? uniform(80, 380) : uniform(0, 45)
                let sport = r.workouts.first { t >= $0.start && t < $0.end }?.kind
                if sport == .running || sport == .hiit { walking = 2350 } else if sport == .football { walking = 1750 } else if sport == .strength { walking = 160 } else if sport == .cycling { walking = 0 }
                let wornSteps = away.contains { t >= $0.0 && t < $0.1 } ? 0 : walking
                steps.append(Sample(t, wornSteps.rounded()))
            }
            if away.contains(where: { t >= $0.0 && t < $0.1 }) || (t >= charging.0 && t < charging.1) { continue }
            drift = 0.86 * drift + normal(0, 2.4)
            var pulse = resting + 13 + 3 * sin((hour - 9) / 14 * .pi) + drift + min(30, walking / 45)
            if p.isStressful, (10...12.5).contains(hour) || (14...17).contains(hour) { pulse += tension } else if p.isIll { pulse += 6 }
            if (12.7...13.5).contains(hour) || (18.7...19.4).contains(hour) { pulse += 4 }
            if let nap, t >= nap.0, t < nap.1 { pulse = resting + 4 }
            if let w = r.workouts.first(where: { !$0.heartRate.isEmpty && t >= $0.start && t < $0.end.addingTimeInterval(1500) }) {
                pulse = t < w.end ? Maths.mean(w.heartRate.filter { abs($0.date.timeIntervalSince(t)) < 150 }.map(\.value)) ?? pulse : pulse + 22 * exp(-t.timeIntervalSince(w.end) / 900)
            }
            r.heartRate.append(Sample(t, pulse.rounded(toTenth: true)))
            if index % 34 == 20 { r.hrv.append(Sample(t, (r.overnightHRV ?? 70) * 0.78 * exp(normal(p.isStressful ? -0.2 : 0, 0.16)))) }
        }
        r.hrv.sort { $0.date < $1.date }
        r.stepSamples = steps
        let total = steps.reduce(0) { $0 + $1.value }, share = Maths.clamp(min(now, p.start.addingTimeInterval(86_400)).timeIntervalSince(p.start) / 86_400, 0, 1)
        let awake = max(0, min(end, now).timeIntervalSince(p.wake)) / 3600
        r.steps = total
        r.distanceMeters = (total * 0.78).rounded()
        r.activeKcal = (total * 0.036 + r.workouts.reduce(0) { $0 + ($1.energyKcal ?? 0) } * 0.75 + awake * 9).rounded()
        r.basalKcal = (1890 * share).rounded()
        r.exerciseMinutes = r.workouts.reduce(0) { $0 + $1.minutes } + (total / 700).rounded()
        r.standHours = min(14, (awake * 0.85).rounded())
        r.daylightMinutes = max(0, normal(p.key.weekday > 5 ? 95 : 55, 20) * min(1, awake / 12)).rounded()
        r.walkingHeartRate = (resting + 38 + normal(0, 2)).rounded()
        r.walkingSpeed = 1.38 + normal(0, 0.04)
        r.waterMl = (min(1, awake / 15) * normal(2600, 350) / 250).rounded() * 250
        let coffees = [(0.6, 80.0), (6.2, 80)] + (p.lateCaffeine ? [(9.8, 80)] : [])
        let taken = coffees.map { Sample(p.wake.addingTimeInterval($0.0 * 3600), $0.1) }.filter { $0.date <= min(end, now) }
        r.caffeineSamples = taken; r.caffeineMg = taken.reduce(0) { $0 + $1.value }
    }

    mutating func addBody(_ p: DayPlan, to r: inout DayRecord) {
        let weight = 73.2 + 1.2 * p.progress + normal(0, 0.35)
        if p.number % 2 == 0 || p.key == today {
            r.weightKg = weight.rounded(toTenth: true); r.bodyFat = 0.152 - 0.012 * p.progress + normal(0, 0.003)
            r.leanMassKg = (weight * (1 - (r.bodyFat ?? 0.15))).rounded(toTenth: true)
        }
        if p.number % 5 == 0 || p.key == today { r.vo2Max = (49 + 3 * p.progress + normal(0, 0.3)).rounded(toTenth: true) }
        if p.number % 7 == 0 || p.key == today {
            r.systolic = normal(119, 4).rounded(); r.diastolic = normal(72, 3).rounded()
            // Gelegentliche Einzelmessung morgens, unauffällig.
            r.bloodGlucose = 92 + Double(p.number % 5)
        }
    }

    // MARK: Essen und Tagebuch

    mutating func addMeals(_ p: DayPlan, to meals: inout [MealEntry]) {
        guard p.number > today.number - 45 else { return }
        let menus: [(MealSlot, Double, [[(String, Double)]])] = [
            (.breakfast, 0.3, [[("haferflocken", 90), ("milch-15", 250), ("banane", 120), ("proteinpulver", 30)], [("vollkornbrot", 120), ("ei", 116), ("gouda", 40), ("tomaten", 100)],
                               [("skyr", 300), ("muesli", 80), ("beeren", 125), ("walnuesse", 20)]]),
            (.lunch, 5.8, [[("haehnchenbrust", 170), ("reis-gekocht", 300), ("brokkoli", 200), ("olivenoel", 12)], [("vollkornnudeln-gekocht", 320), ("rinderhack", 125), ("tomaten", 150), ("gouda", 20)],
                           [("doener", 380), ("salat", 60)]]),
            (.snack, 8.6, [[("magerquark", 250), ("apfel", 150), ("honig", 15)], [("proteinriegel", 50), ("banane", 120)], [("mandeln", 40), ("apfel", 150), ("schokolade-dunkel", 20)]]),
            (.dinner, 12.2, [[("lachs", 150), ("kartoffeln-gekocht", 350), ("spinat", 200), ("rapsoel", 10)], [("vollkornbrot", 200), ("huettenkaese", 200), ("avocado", 80), ("paprika", 150)],
                             [("pizza-margherita", 330), ("salat", 80)]]),
        ]
        let foods = Dictionary(uniqueKeysWithValues: BasicFoods.all.map { ($0.id, $0) })
        for (slot, offset, options) in menus {
            let date = p.wake.addingTimeInterval(offset * 3600), pick = min(options.count - 1, Int(uniform(0, Double(options.count))))
            guard date <= now else { continue }
            for (name, grams) in options[pick] {
                if let food = foods["basic-" + name] { meals.append(MealEntry(id: id(), date: date, slot: slot, food: food, grams: (grams * uniform(0.9, 1.15) / 5).rounded() * 5)) }
            }
        }
    }

    mutating func addJournal(_ p: DayPlan, to journal: inout [JournalEntry]) {
        // Abends beantwortet, heute erst, wenn die Uhrzeit erreicht ist.
        let noon = p.start.addingTimeInterval(12 * 3600), evening = p.start.addingTimeInterval(21.5 * 3600)
        // Ohne Wirkung in den Messwerten, deshalb fast immer gleich beantwortet: So entsteht kein zufälliger Zusammenhang.
        let isRare = p.number % 30 == 0
        let entries: [(String, Double, Date)] = [
            ("morning-light", p.morningLight ? 1 : 0, noon), ("creatine", isRare ? 0 : 1, noon), ("illness", p.isIll ? 1 : 0, noon),
            ("soreness", Maths.clamp((1 + p.fatigue * 2.4).rounded(), 1, 5), noon),
            ("stress-day", p.isStressful ? 1 : 0, evening), ("late-caffeine", p.lateCaffeine ? 1 : 0, evening), ("alcohol", p.alcohol, evening), ("smoking", 0, evening),
            ("screen-in-bed", p.screen ? 1 : 0, evening), ("stretching", p.stretched ? 1 : 0, evening), ("meditation", p.meditated ? 1 : 0, evening), ("magnesium", isRare ? 1 : 0, evening),
            ("mood", Maths.clamp((3.8 - (p.isStressful ? 1 : 0) - (p.isIll ? 1.2 : 0) + normal(0, 0.6)).rounded(), 1, 5), evening),
        ]
        for (tag, value, date) in entries where date <= now { journal.append(JournalEntry(day: p.key, tagID: tag, value: value, updated: date)) }
    }

    /// Laufender Plan in der dritten Woche, passend zu den aufgezeichneten Einheiten. Vergangene sind erledigt.
    mutating func plan(trainedToday: Bool) -> TrainingPlan {
        let start = DayKey(number: today.monday.number - 14)
        var weeks: [[PlannedWorkout]] = []
        for week in 0..<8 {
            var units: [PlannedWorkout] = []
            for weekday in 1...7 {
                let key = DayKey(number: start.number + week * 7 + weekday - 1)
                guard let unit = usual(key) else { continue }
                units.append(PlannedWorkout(id: id(), weekday: weekday, title: unit.title, kind: unit.kind, routineID: unit.routineID, targetMinutes: Int(unit.minutes),
                                            isDone: key < today || (key == today && trainedToday)))
            }
            weeks.append(units)
        }
        return TrainingPlan(id: id(), name: "Kraft, Ausdauer, Fußball", goal: "Zweimal Kraft, dazu Laufen oder Radfahren und Fußball. Jede vierte Woche ist ruhiger.",
                            start: start, weeks: weeks, status: .active)
    }
}

private extension Double {
    func rounded(toTenth: Bool) -> Double { (self * 10).rounded() / 10 }
    func rounded(toQuarter: Bool) -> Double { (self * 4).rounded() / 4 }
}

// MARK: Laborwerte

public extension DemoData {
    /// Drei frei erfundene Blutabnahmen. Zeilen: Wert, Einheit, Zahl, Bereich von, Bereich bis (wie im Befund geschrieben).
    static func labResults(today: DayKey) -> (results: [LabResult], own: [LabMarker]) {
        var copper = LabMarker.own(name: "Kupfer", unit: "µg/dl")
        copper.id = "eigen-00000000-0000-4000-8000-000000000001"
        let draws: [(daysAgo: Int, rows: [[String]])] = [(20, latestDraw + [[copper.id, "µg/dl", "98", "70", "140"]]), (200, otherLabDraw), (390, firstDraw)]
        var results: [LabResult] = []
        for draw in draws {
            let day = today.adding(-draw.daysAgo)
            results.save(draw.rows.compactMap { row in
                guard let marker = row[0] == copper.id ? copper : LabCatalog.find(row[0]) else { return nil }
                var field = LabDraft(marker: marker)
                field.unit = row[1]; field.text = row[2]; field.lowText = row[3]; field.highText = row[4]
                return field.result(on: day, last: nil)
            })
        }
        return (results, [copper])
    }

    private static let latestDraw: [[String]] = [
        ["leukocytes", "Tsd./µl", "6,2", "4,0", "10,0"], ["erythrocytes", "Mio./µl", "5,0", "4,4", "5,9"],
        ["hemoglobin", "g/dl", "15,1", "13,5", "17,5"], ["hematocrit", "%", "45", "40", "52"], ["mcv", "fl", "90", "80", "96"],
        ["mch", "pg", "30,2", "28", "33"], ["mchc", "g/dl", "33,6", "32", "36"], ["rdw", "%", "13,1", "11,5", "14,5"],
        ["thrombocytes", "Tsd./µl", "245", "150", "400"], ["lymphocytes", "%", "31", "20", "45"], ["glucose", "mg/dl", "91", "70", "99"],
        ["hba1c", "%", "5,3", "", "5,6"], ["cholesterol", "mg/dl", "204", "", ""], ["ldl", "mg/dl", "128", "", "116"],
        ["hdl", "mg/dl", "56", "40", ""], ["triglycerides", "mg/dl", "98", "", "150"], ["alt", "U/l", "28", "", "50"],
        ["ggt", "U/l", "24", "", "60"], ["alp", "U/l", "62", "40", "130"], ["albumin", "g/l", "45", "35", "52"],
        ["creatinine", "mg/dl", "0,94", "0,70", "1,20"], ["egfr", "ml/min/1,73 m²", ">90", "60", ""], ["crp", "mg/l", "0,8", "", "5,0"],
        ["ferritin", "µg/l", "96", "30", "400"], ["vitamin-d", "ng/ml", "24", "30", "60"], ["tsh", "mU/l", "1,8", "0,4", "4,0"],
    ]

    private static let otherLabDraw: [[String]] = [
        ["hemoglobin", "g/dl", "14,9", "13,5", "17,5"], ["glucose", "mmol/l", "5,1", "3,9", "5,5"], ["hba1c", "mmol/mol", "34", "", "38"],
        ["cholesterol", "mmol/l", "5,1", "", ""], ["ldl", "mmol/l", "3,1", "", "3,0"], ["creatinine", "µmol/l", "82", "62", "106"],
        ["ferritin", "ng/ml", "88", "20", "300"], ["vitamin-d", "nmol/l", "78", "75", "150"], ["tsh", "mU/l", "2,1", "0,4", "4,0"],
    ]

    private static let firstDraw: [[String]] = [
        ["leukocytes", "Tsd./µl", "5,8", "4,0", "10,0"], ["hemoglobin", "g/dl", "15,0", "13,5", "17,5"], ["mcv", "fl", "89", "80", "96"],
        ["rdw", "%", "13,3", "11,5", "14,5"], ["lymphocytes", "%", "33", "20", "45"], ["glucose", "mg/dl", "94", "70", "99"],
        ["hba1c", "%", "5,4", "", "5,6"], ["cholesterol", "mg/dl", "196", "", ""], ["ldl", "mg/dl", "121", "", "116"],
        ["hdl", "mg/dl", "53", "40", ""], ["triglycerides", "mg/dl", "110", "", "150"], ["alp", "U/l", "66", "40", "130"],
        ["albumin", "g/l", "44", "35", "52"], ["creatinine", "mg/dl", "0,91", "0,70", "1,20"], ["crp", "mg/l", "1,1", "", "5,0"],
        ["ferritin", "µg/l", "74", "30", "400"], ["vitamin-d", "ng/ml", "19", "30", "60"], ["tsh", "mU/l", "1,9", "0,4", "4,0"],
    ]
}
