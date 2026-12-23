import Foundation

/// Aufbereiteter Hauptschlaf eines Tages.
struct Night {
    var session: SleepSession
    var asleep: Double, inBed: Double
    var onset: Date, wake: Date                 // erster und letzter Schlafmoment
    var latency: Double?
    /// Wachzeit zwischen Einschlafen und Aufwachen; `nil`, wenn die Quelle keine Wachphasen kennt.
    var awakeAfterOnset: Double?
    var awakenings: Int                         // Wachphasen ab 5 Minuten
    var stages: [SleepStage: Double]
    var heartRate: Double?, hrv: Double?
    var wakingHeartRate: Double?
    var efficiency: Double { inBed > 0 ? Maths.clamp(asleep / inBed, 0, 1) : 0 }
    var dip: Double? {
        guard let heartRate, let wakingHeartRate, wakingHeartRate > 0 else { return nil }
        return (wakingHeartRate - heartRate) / wakingHeartRate
    }

    init?(day: DayContext, previous: DayContext?) {
        guard let session = day.record.sleep, session.asleepMinutes > 0,
              let first = session.segments.first(where: { $0.stage.isAsleep }), let last = session.segments.last(where: { $0.stage.isAsleep }) else { return nil }
        self.session = session
        asleep = session.asleepMinutes; inBed = session.inBedMinutes; onset = first.start; wake = last.end
        let lead = onset.timeIntervalSince(session.start) / 60
        latency = lead > 0 ? lead : nil

        var cursor = onset, awake = 0.0, long = 0
        for s in session.segments where s.stage.isAsleep {
            let gap = s.start.timeIntervalSince(cursor) / 60
            if gap > 0 { awake += gap; if gap >= 5 { long += 1 } }
            cursor = max(cursor, s.end)
        }
        let knowsWake = session.hasStages || awake > 0 || session.segments.contains { $0.stage == .awake }
        awakeAfterOnset = knowsWake ? awake : nil
        awakenings = long
        stages = Dictionary(grouping: session.segments, by: \.stage).mapValues { $0.reduce(0) { $0 + $1.minutes } }.filter { $0.value > 0 }

        // Lag man zwischen zwei Schlafblöcken länger wach, gehört diese Zeit nicht zu den Nachtwerten.
        let asleepSpan = Span(start: onset, end: wake), gaps = session.gaps
        func isNight(_ d: Date) -> Bool { asleepSpan.contains(d) && !gaps.contains { d > $0.start && d < $0.end } }
        let samples: [Sample] = (previous?.record.heartRate ?? []) + day.record.heartRate
        let pulse = samples.filter { isNight($0.date) }.map(\.value)
        // Eigenes Mittel nur, wenn mindestens die halbe Nacht gemessen ist (ein Wert je 5 Minuten).
        let isCovered: Bool = Double(pulse.count) * 10 >= asleep
        heartRate = day.record.overnightHeartRate ?? (isCovered ? Maths.mean(pulse) : nil)
        let variability: [Sample] = (previous?.record.hrv ?? []) + day.record.hrv
        hrv = day.record.overnightHRV ?? Maths.quantile(variability.filter { isNight($0.date) }.map(\.value), 0.5)

        // Wachpuls der 16 Stunden vor dem Schlaf, ohne Trainings (plus 30 Minuten Nachlauf) und Schlafzeiten.
        let window = Span(start: session.start.addingTimeInterval(-16 * 3600), end: session.start)
        var blocked = day.trainingSpans(tail: 1800) + day.record.naps.map(Span.init)
        if let previous { blocked += previous.trainingSpans(tail: 1800) + previous.sleepSpans }
        let waking = samples.filter { s in window.contains(s.date) && !blocked.contains { $0.contains(s.date) } }
        wakingHeartRate = waking.count >= 24 ? Maths.mean(waking.map(\.value)) : nil
    }
}

/// Zusammensetzung des Bedarfs für eine Nacht, alles in Minuten und auf 5 Minuten gerundet.
struct SleepNeed: Equatable {
    var base: Double, load: Double, debt: Double, nap: Double
    var total: Double { base + load + debt - nap }
}

/// Schlafbedarf, Schlafkonto und Gewohnheiten über die Tage hinweg.
struct SleepModel {
    let profile: UserProfile
    private var totals = Baseline()              // Schlaf inklusive Nickerchen
    private var balance = Baseline()             // Grundbedarf minus Schlaf, je Tag
    private var efficiencies = Baseline(), latencies = Baseline()
    private var wakeTimes: [(day: Int, isWeekend: Bool, minutes: Double)] = []

    init(profile: UserProfile) { self.profile = profile }

    /// Mitte der Empfehlung nach Alter (18–64: 7–9 Std., darunter 8–10, darüber 7–8).
    static func recommended(age: Double?) -> Double {
        guard let age else { return 480 }
        return age < 18 ? 540 : age < 65 ? 480 : 450
    }

    /// Grundbedarf: 70 % Altersempfehlung, 30 % eigene längere Nächte (75. Perzentil, höchstens ±60 Min.).
    func base(for day: Int, age: Double?) -> Double {
        if let own = profile.sleepNeedOverride, own.isFinite, own > 0 { return Maths.clamp(own, 240, 720) }
        let reference = Self.recommended(age: age), nights = totals.values(before: day)
        guard nights.count >= 14, let long = Maths.quantile(nights, 0.75) else { return reference }
        return Self.round5(0.7 * reference + 0.3 * Maths.clamp(long, reference - 60, reference + 60))
    }

    /// Defizit aus den 14 Nächten vor `day`: jede ältere Nacht zählt 15 % weniger, Überschüsse höchstens 60 Min.
    func debt(before day: Int) -> Double {
        max(0, balance.aged(before: day, window: 14).reduce(0) { $0 + pow(0.85, Double($1.age - 1)) * Maths.clamp($1.value, -60, 300) })
    }

    /// Bedarf der Nacht, die am Tag `day` endet. Ein Achtel des Defizits kommt je Nacht dazu, höchstens 45 Min.
    /// `loadBefore` und `napBefore` stammen vom Vortag.
    func need(for day: Int, age: Double?, loadBefore: Double?, napBefore: Double) -> SleepNeed {
        let load = Maths.curve(loadBefore ?? 0, [(40, 0), (60, 8), (80, 18), (100, 30)])
        return SleepNeed(base: base(for: day, age: age), load: Self.round5(load), debt: Self.round5(min(45, debt(before: day) / 8)),
                         nap: Self.round5(min(45, napBefore * 0.5)))
    }

    mutating func add(_ day: DayContext, base: Double, calendar: Calendar) {
        guard let night = day.night else { return }
        let total = night.asleep + day.napMinutes
        totals.add(day.number, total)
        balance.add(day.number, base - total)
        if night.awakeAfterOnset != nil { efficiencies.add(day.number, night.efficiency) }
        if let l = night.latency { latencies.add(day.number, min(l, 60)) }
        // Uhrzeit dort, wo geschlafen wurde: Nach einer Reise wären die Nächte davor sonst um Stunden verschoben.
        let c = night.session.local(calendar).dateComponents([.hour, .minute], from: night.session.end)
        let wakeMinute: Int = (c.hour ?? 7) * 60 + (c.minute ?? 0)
        wakeTimes.append((day.number, day.key.weekday > 5, Double(wakeMinute)))
    }

    /// Plan für die Nacht nach `day`. Aufstehzeit: übliche Zeit an gleichen Wochentagen (Arbeitstag oder Wochenende),
    /// oder der Wecker, wenn er höchstens vier Stunden daneben liegt.
    func tonight(after day: DayContext, need: SleepNeed, alarm: WakeAlarm? = nil, calendar: Calendar) -> TonightPlan {
        let next = DayKey(number: day.number + 1), weekend = next.weekday > 5
        let recent = wakeTimes.suffix(28).filter { $0.day > day.number - 28 }
        let same = recent.filter { $0.isWeekend == weekend }.map(\.minutes)
        let usual = Maths.meanTimeOfDay(same.count >= 3 ? same : recent.map(\.minutes)) ?? 420
        let minute = Int(Self.round5(usual)) % 1440
        let rings = alarm.flatMap { (alarm: WakeAlarm) -> Date? in
            let gap = abs(alarm.hour * 60 + alarm.minute - minute)
            return min(gap, 1440 - gap) <= 240 ? alarm.occurrence(on: next, calendar: calendar) : nil
        }
        let wake = rings ?? calendar.date(from: DateComponents(year: next.year, month: next.month, day: next.day, hour: minute / 60, minute: minute % 60))
            ?? day.end.addingTimeInterval(usual * 60)
        let efficiency = efficiencies.stats(before: day.number + 1, window: 14).map { Maths.clamp($0.mean, 0.75, 1) }
        let latency = latencies.stats(before: day.number + 1, window: 14)?.mean ?? 0
        // Ohne gemessene Wachzeiten gilt die Annahme von 90 % Schlafeffizienz.
        let extra = max(efficiency == nil ? 0 : latency, need.total / (efficiency ?? 0.9) - need.total)
        let inBedExtra = Self.round5(extra)
        var reasons = ["\(Text.duration(need.base)) Grundbedarf"]
        if need.load > 0 { reasons.append("+\(Text.duration(need.load)) wegen Belastung") }
        if need.debt > 0 { reasons.append("+\(Text.duration(need.debt)) für dein Schlafdefizit") }
        if need.nap > 0 { reasons.append("−\(Text.duration(need.nap)) durch dein Nickerchen") }
        if inBedExtra > 0 { reasons.append("\(Text.duration(inBedExtra)) früher ins Bett für Einschlafen und Wachzeiten") }
        if let rings { reasons.append("Aufstehen mit deinem Wecker um \(Text.time(rings, calendar))") }
        return TonightPlan(needMinutes: need.total, bedtime: wake.addingTimeInterval(-(need.total + inBedExtra) * 60), wakeTime: wake, reasons: reasons)
    }

    static func round5(_ x: Double) -> Double { (x / 5).rounded() * 5 }
}

enum SleepScore {
    static let good = 85.0, okay = 70.0
    static func standing(_ score: Double) -> Standing { score >= good ? .good : score >= okay ? .okay : .attention }

    /// Tiefschlafziel als Anteil am Bedarf, sinkt zwischen 30 und 70 Jahren.
    static func deepShare(age: Double?, sex: Sex) -> Double {
        guard let age, sex != .unspecified else { return 0.125 }
        let start = sex == .male ? 0.13 : 0.14
        return Maths.curve(age, [(30, start), (70, start - 0.04)])
    }
    static let remShare = 0.21

    static func durationPoints(_ ratio: Double) -> Double {
        Maths.curve(ratio, [(0.3, 0), (0.5, 18), (0.7, 43), (0.8, 60), (0.9, 80), (1, 97), (1.05, 100)])
    }
    static func stagePoints(_ ratio: Double) -> Double { Maths.curve(ratio, [(0, 0), (0.5, 45), (0.8, 80), (1, 95), (1.2, 100)]) }
    static func dipPoints(_ dip: Double) -> Double {
        Maths.curve(dip, [(-0.05, 0), (0, 20), (0.05, 45), (0.10, 75), (0.15, 92), (0.20, 100)])
    }
    static func efficiencyPoints(_ e: Double) -> Double { Maths.curve(e, [(0.5, 0), (0.7, 30), (0.8, 60), (0.85, 78), (0.9, 92), (0.95, 100)]) }
    static func continuityPoints(awake: Double, awakenings: Int) -> Double {
        0.6 * Maths.curve(awake, [(0, 100), (20, 90), (40, 60), (60, 35), (120, 0)])
            + 0.4 * Maths.curve(Double(awakenings), [(0, 100), (1, 90), (2, 70), (4, 35), (8, 0)])
    }

    static func parts(_ night: Night, need: Double, age: Double?, sex: Sex) -> [ScorePart] {
        var parts: [ScorePart] = []
        let gap = night.asleep - need
        parts.append(ScorePart("duration", "Schlafdauer", points: durationPoints(night.asleep / max(need, 1)), weight: 0.50, value: Text.duration(night.asleep),
                               comparison: abs(gap) < 5 ? "genau dein Bedarf" : "\(Text.duration(abs(gap))) \(gap < 0 ? "unter" : "über") deinem Bedarf"))
        if night.session.hasStages {
            for (stage, name, share) in [(SleepStage.deep, "Tiefschlaf", deepShare(age: age, sex: sex)), (.rem, "REM-Schlaf", remShare)] {
                let minutes = night.stages[stage] ?? 0, target = need * share
                parts.append(ScorePart(stage.rawValue, name, points: stagePoints(minutes / max(target, 1)), weight: 0.12, value: Text.duration(minutes),
                                       comparison: "Ziel \(Text.duration(target))"))
            }
        }
        if let dip = night.dip {
            parts.append(ScorePart("dip", "Pulsabsenkung", points: dipPoints(dip), weight: 0.08, value: Text.percent(dip),
                                   comparison: dip >= 0.1 ? "im üblichen Bereich ab 10 %" : "unter den üblichen 10 %"))
        }
        if let awake = night.awakeAfterOnset {
            parts.append(ScorePart("efficiency", "Schlafeffizienz", points: efficiencyPoints(night.efficiency), weight: 0.09, value: Text.percent(night.efficiency),
                                   comparison: "\(Text.duration(night.inBed)) im Bett"))
            parts.append(ScorePart("continuity", "Durchschlafen", points: continuityPoints(awake: awake, awakenings: night.awakenings), weight: 0.09,
                                   value: "\(Text.duration(awake)) wach",
                                   comparison: night.awakenings == 0 ? "keine längere Wachphase" : Text.count(night.awakenings, "längere Wachphase", "längere Wachphasen")))
        }
        return parts.balanced()
    }

    static func headline(_ score: Double, parts: [ScorePart]) -> String {
        if score >= good { return "Sehr guter Schlaf" }
        let costs = parts.map { ($0.weight * (100 - $0.points), $0.id) }
        let weakest = costs.max { $0.0 < $1.0 }?.1
        let lead = score >= okay ? "Solide Nacht" : "Schwache Nacht"
        switch weakest {
        case "duration": return score >= okay ? "Solide Nacht, etwas kurz" : "Zu wenig Schlaf"
        case "deep": return "\(lead), wenig Tiefschlaf"
        case "rem": return "\(lead), wenig REM-Schlaf"
        case "dip": return "\(lead), Puls blieb hoch"
        case "efficiency", "continuity": return "\(lead), oft wach"
        default: return lead
        }
    }

    static func report(_ night: Night, day: DayContext, need: SleepNeed, debt: Double, tonight: TonightPlan, age: Double?, sex: Sex) -> SleepReport {
        let parts = parts(night, need: need.total, age: age, sex: sex), score = parts.score
        return SleepReport(score: score, standing: standing(score), headline: headline(score, parts: parts), parts: parts,
                           asleepMinutes: night.asleep, inBedMinutes: night.inBed, needMinutes: need.total, debtMinutes: debt, napMinutes: day.napMinutes,
                           efficiency: night.efficiency, latencyMinutes: night.latency, awakenings: night.awakenings, stageMinutes: night.stages,
                           bedtime: night.session.start, wakeTime: night.session.end, tonight: tonight)
    }
}

extension DayContext {
    var napMinutes: Double { record.naps.reduce(0) { $0 + $1.asleepMinutes } }
}
