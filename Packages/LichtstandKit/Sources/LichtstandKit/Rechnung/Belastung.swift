import Foundation

/// Belastung eines Tages in Rohpunkten.
struct DayLoad {
    var cardio = 0.0, muscular = 0.0, everyday = 0.0
    var zoneMinutes = [0.0, 0.0, 0.0, 0.0, 0.0]
    var hasData = false
    /// Rohpunkte je Viertelstunde des Tages.
    var bins: [Double] = []
    /// Ausdauerminuten nach Intensität (locker, zügig, sehr hart), auch aus gefühlter Anstrengung.
    var easy = 0.0, hard = 0.0, veryHard = 0.0
    /// Minuten für das biologische Alter: moderat (Zone 2–3), intensiv (Zone 4–5), Krafttraining.
    var moderate = 0.0, vigorous = 0.0, strengthMinutes = 0.0
    /// Trainings, die weder Puls noch Anstrengung noch Sätze haben.
    var unrated: [Workout] = []
    /// Punkte je Trainingsart, für den Erholungsstand der Muskeln.
    var byKind: [(kind: WorkoutKind, end: Date, points: Double)] = []

    var training: Double { cardio + muscular }
    var raw: Double { training + everyday }
    var score: Double { Self.score(raw) }

    static let scale = 60.0, full = 500.0
    /// Logarithmische Sättigung: 0 Punkte = 0, 500 Punkte = 100.
    static func score(_ raw: Double) -> Double { Maths.clamp(100 * log(1 + max(0, raw) / scale) / log(1 + full / scale), 0, 100) }

    /// Zonen-TRIMP nach Edwards: Minuten in Zone k mal k.
    static func trimp(_ zoneMinutes: [Double]) -> Double { zoneMinutes.enumerated().reduce(0) { $0 + Double($1.offset + 1) * $1.element } }
    /// Training ohne Puls: Dauer × Anstrengung. Der Faktor 0,5 legt Anstrengung 10 auf Zone 5.
    static func effortPoints(minutes: Double, effort: Double) -> Double { max(0, minutes) * Maths.clamp(effort, 0, 10) * 0.5 }

    init(day: DayContext, previous: DayContext?, nextSleep: SleepSession?, maximum: Double, resting: Double, library: (String) -> Exercise?, bestLifts: [String: Double]) {
        bins = [Double](repeating: 0, count: day.binCount)
        var usedSessions = Set<UUID>()

        for w in day.workouts {
            hasData = true
            let session = day.sessions.first { s in
                w.strengthSessionID == s.id || (w.kind.isStrength && s.start < w.end && s.plausibleEnd > w.start)
            }
            var points = 0.0, muscle = 0.0
            let measured = HeartZones.measure(w, maximum: maximum, resting: resting)
            if measured.coverage >= 0.5 || (measured.coverage > 0 && w.effort == nil) {
                let m = measured.counted
                for k in 1...5 { zoneMinutes[k - 1] += measured.minutes[k] }
                points = Self.trimp(Array(m[1...]))
                if w.kind.isCardio { easy += m[0] + m[1] + m[2]; hard += m[3] + m[4]; veryHard += m[5] }
                moderate += m[2] + m[3]; vigorous += m[4] + m[5]
            } else if let effort = w.effort, !w.kind.isStrength {
                points = Self.effortPoints(minutes: w.minutes, effort: effort)
                if w.kind.isCardio {
                    if effort >= 8 { hard += w.minutes / 2; veryHard += w.minutes / 2 } else if effort >= 5 { hard += w.minutes } else { easy += w.minutes }
                }
                // Harte Spielsportarten wechseln ständig das Tempo, deshalb zählt nur die Hälfte als intensiv.
                if effort >= 7 { vigorous += w.minutes / 2; moderate += w.minutes / 2 } else if effort >= 3 { moderate += w.minutes }
            }
            if w.kind.isStrength {
                strengthMinutes += w.minutes
                if session == nil, let effort = w.effort { muscle = w.minutes * effort * 0.3 }
                if session == nil, w.effort == nil, measured.coverage == 0 { unrated.append(w) }
            } else if points == 0, measured.coverage == 0, session == nil { unrated.append(w) }
            if let session, usedSessions.insert(session.id).inserted { muscle = Self.points(for: session, library: library, bestLifts: bestLifts) }
            cardio += points; muscular += muscle
            byKind.append((w.kind, w.end, points))
            add(LoadEvent(start: w.start, end: w.end, points: points + muscle), to: day)
        }
        for s in day.sessions where !usedSessions.contains(s.id) {
            let points = Self.points(for: s, library: library, bestLifts: bestLifts)
            guard points > 0 else { continue }
            hasData = true
            muscular += points
            let end = min(s.plausibleEnd, day.limit)
            strengthMinutes += Maths.clamp(end.timeIntervalSince(s.start) / 60, 0, 240)
            add(LoadEvent(start: s.start, end: end, points: points), to: day)
        }
        addEveryday(day, previous: previous, nextSleep: nextSleep, maximum: maximum, resting: resting)
    }

    /// Muskelarbeit: 5,5 Punkte je hartem Satz, angepasst an Last, Wiederholungen, Muskelgröße und Anstrengung.
    static func points(for session: StrengthSession, library: (String) -> Exercise?, bestLifts: [String: Double]) -> Double {
        let effort = Maths.clamp((session.effort ?? 7) / 7, 0.4, 1.4)
        return session.blocks.reduce(0) { sum, block in
            let size = library(block.exerciseID)?.primary.map(\.size).max() ?? 0.9
            return sum + block.sets.reduce(0) { $0 + setPoints($1, best: bestLifts[block.exerciseID]) } * size * effort
        }
    }

    static func setPoints(_ set: StrengthSet, best: Double?) -> Double {
        guard set.done, set.kind != .warmup, set.reps > 0 || (set.seconds ?? 0) > 0 else { return 0 }
        let kind = set.kind == .failure ? 1.2 : set.kind == .drop ? 0.8 : 1
        let work = set.reps > 0 ? Maths.curve(Double(set.reps), [(1, 0.6), (5, 0.9), (8, 1), (15, 1.15)]) : Maths.curve(Double(set.seconds ?? 0), [(10, 0.4), (30, 0.8), (60, 1.1)])
        var intensity = 1.0
        if let best, best > 0, set.weightKg > 0, set.reps > 0 {
            intensity = Maths.curve(StrengthMath.oneRepMax(weight: set.weightKg, reps: set.reps) / best, [(0.5, 0.6), (0.85, 1), (1, 1.15)])
        }
        return 5.5 * kind * work * intensity
    }

    /// Alltag außerhalb von Trainings: Puls oder Schritte, der größere Wert zählt, damit nichts doppelt vorkommt.
    private mutating func addEveryday(_ day: DayContext, previous: DayContext?, nextSleep: SleepSession?, maximum: Double, resting: Double) {
        let r = day.record
        let blocked = day.occupied(tail: 600, previous: previous, nextSleep: nextSleep)
        func free(_ d: Date) -> Bool { !blocked.contains { $0.contains(d) } }

        var pulse: [LoadEvent] = []
        for s in r.heartRate where free(s.date) {
            let zone = HeartZones.everydayZone(s.value, resting: resting, maximum: maximum)
            guard zone > 0 else { continue }
            pulse.append(LoadEvent(start: s.date, end: s.date.addingTimeInterval(300), points: 5 * (zone == 1 ? 0.5 : Double(zone))))
            if zone >= 4 { vigorous += 5 } else if zone >= 2 { moderate += 5 }
        }
        var walking: [LoadEvent] = []
        if let samples = r.stepSamples {
            walking = samples.filter { free($0.date) }.map { LoadEvent(start: $0.date, end: $0.date.addingTimeInterval(900), points: $0.value * 0.005) }
        } else {
            // Trainingsschritte aus der Strecke geschätzt (Schrittlänge 0,75 m gehend, 1,1 m laufend).
            let trainings = (previous?.workouts ?? []) + day.workouts
            let own = trainings.reduce(0.0) { sum, w in
                switch w.kind {
                case .running: return sum + (w.distanceMeters ?? w.minutes * 160) / 1.1 * day.share(of: w)
                case .walking, .hiking: return sum + (w.distanceMeters ?? w.minutes * 75) / 0.75 * day.share(of: w)
                default: return sum
                }
            }
            var points = r.steps.map { max(0, $0 - own) * 0.005 }
            if points == nil, r.heartRate.isEmpty, let kcal = r.activeKcal {
                points = max(0, kcal - trainings.reduce(0) { $0 + ($1.energyKcal ?? 0) * day.share(of: $1) }) * 0.08
            }
            if let points, points > 0 {
                let from = max(day.start, r.sleep?.end ?? day.start.addingTimeInterval(7 * 3600))
                let to = min(day.limit, max(from.addingTimeInterval(900), nextSleep?.start ?? day.start.addingTimeInterval(22 * 3600)))
                walking = [LoadEvent(start: min(from, day.limit), end: max(to, min(from, day.limit)), points: points)]
            }
        }
        hasData = hasData || !r.heartRate.isEmpty || r.steps != nil || r.stepSamples != nil || r.activeKcal != nil
        let a = pulse.reduce(0) { $0 + $1.points }, b = walking.reduce(0) { $0 + $1.points }
        everyday = max(a, b)
        for e in a >= b ? pulse : walking { add(e, to: day) }
    }

    /// Verteilt die Punkte eines Zeitraums auf die Viertelstunden. Was über den Tag hinausragt, landet am Rand.
    private mutating func add(_ e: LoadEvent, to day: DayContext) {
        guard e.points > 0 else { return }
        let first = day.bin(e.start), last = day.bin(max(e.start, e.end.addingTimeInterval(-1)))
        guard last > first else { bins[first] += e.points; return }
        let length = e.end.timeIntervalSince(e.start)
        var left = e.points
        for b in first..<last {
            let from = max(e.start, day.start.addingTimeInterval(Double(b) * DayContext.binSeconds))
            let share = min(left, e.points * max(0, day.start.addingTimeInterval(Double(b + 1) * DayContext.binSeconds).timeIntervalSince(from)) / length)
            bins[b] += share; left -= share
        }
        bins[last] += left
    }

    func curve(_ day: DayContext) -> [Sample] {
        var result = [Sample(day.start, 0)], sum = 0.0
        for (i, points) in bins.enumerated() {
            sum += points
            let t = day.start.addingTimeInterval(Double(i + 1) * DayContext.binSeconds)
            if t >= day.limit { break }
            if (i + 1) % 4 == 0 { result.append(Sample(t, Self.score(sum))) }
        }
        if day.limit > day.start { result.append(Sample(day.limit, score)) }
        return result
    }
}

extension Muscle {
    /// Relative Größe der Muskelgruppe, bestimmt den Anteil an der Belastung.
    var size: Double {
        switch self {
        case .quads, .glutes: return 1.2
        case .hamstrings, .lats, .upperBack, .chest, .lowerBack: return 1.05
        case .shoulders, .adductors, .abs: return 0.85
        case .biceps, .triceps, .calves, .obliques, .forearms: return 0.7
        }
    }
}

enum LoadScore {
    /// Zielbereich: Mittel der letzten 14 Tage, um bis zu ±16 Punkte nach der Erholung verschoben, ±10 Punkte breit.
    /// Mit `isCautious` (niedrige Erholung oder mehrere auffällige Vitalwerte) gibt es kein Ziel, nur eine Obergrenze:
    /// Der Bereich beginnt bei 0 und endet 6 oder mehr Punkte unter dem Üblichen, aber nie unter 25. So passt ein normaler Alltag hinein.
    static func target(recentScores: [Double], recovery: Double?, isCautious: Bool = false) -> (low: Double, high: Double) {
        // Unter drei Vergleichstagen gilt ein mittlerer Startwert.
        let base = recentScores.count >= 3 ? Maths.mean(recentScores) ?? 45 : 45
        let shift = recovery.map { Maths.clamp(($0 - 60) * 0.4, -16, 16) } ?? 0
        if isCautious { return (0, Maths.clamp(base + min(shift, -6), 25, 85)) }
        let middle = Maths.clamp(base + shift, 15, 85)
        return (middle - 10, middle + 10)
    }

    static func report(_ load: DayLoad, day: DayContext, target: (low: Double, high: Double), isToday: Bool) -> LoadReport {
        let s = load.score
        // Verglichen wird gerundet, so wie die Zahlen angezeigt werden.
        let shown = s.rounded(), low = target.low.rounded(), high = target.high.rounded()
        let standing: Standing = shown > high + 5 ? .attention : shown >= low && shown <= high ? .good : .okay
        let headline: String
        if target.low <= 0 {
            if shown > high { headline = shown > high + 5 ? "Mehr, als heute guttut" : "Knapp über der Obergrenze" }
            else { headline = isToday ? "Heute höchstens \(Text.number(high))" : "Ruhig geblieben" }
        } else if shown > high { headline = shown > high + 5 ? "Über deinem Zielbereich" : "Knapp über deinem Zielbereich" }
        else if shown >= low { headline = "Im Zielbereich" }
        else if isToday { headline = "Noch \(Text.count(Int(low - shown), "Punkt", "Punkte")) bis zum Zielbereich" }
        else { headline = "Ruhiger Tag" }
        return LoadReport(score: s, targetLow: target.low, targetHigh: target.high, standing: standing, headline: headline, cardio: load.cardio,
                          muscular: load.muscular, everyday: load.everyday, zoneMinutes: load.zoneMinutes, curve: load.curve(day))
    }
}
