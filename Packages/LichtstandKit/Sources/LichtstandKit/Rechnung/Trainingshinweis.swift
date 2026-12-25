import Foundation

/// Tageshinweis der Fitness-Seite: verbindet das Geplante mit Erholung und Zielbereich.
public enum TrainingHint {
    /// `units` sind die Einheiten des Tages, `completed` die erledigten darunter, `next` die nächste offene an einem späteren Tag.
    /// Ohne Plan, Training und Erholung gibt es nichts zu sagen.
    public static func make(on day: DayKey, report: DayReport?, units: [PlannedWorkout] = [], completed: Set<UUID> = [], workouts: [Workout] = [],
                            next: (unit: PlannedWorkout, day: DayKey)? = nil, phase: TrainingStatusReport.Phase? = nil,
                            now: Date = Date(), calendar: Calendar = .current) -> Briefing? {
        let open = units.filter { !completed.contains($0.id) }
        let recovery = report?.recovery, load = report?.load
        // Steht die Belastung schon in einem eigenen Hinweis, wird sie hier nicht wiederholt.
        let isKnown = report?.briefings.contains { $0.topic == .load } == true, state = isKnown ? nil : load.map(describe)
        let isReached = load?.targetPosition == .within && load?.isLimitOnly == false
        let upcoming = next.map { announce($0.unit, in: $0.day.days(since: day, calendar: calendar), weekday: $0.unit.weekday) }
        let title: String, sentences: [String?]
        // Nennt der Text den Stand der Belastung, gilt er für jetzt, sonst seit dem letzten Training oder dem Aufstehen.
        var tellsLoad = state != nil, isWarning = false

        if !open.isEmpty {
            let reason = caution(report, phase: phase, isKnown: isKnown), several = open.count > 1
            tellsLoad = reason?.tellsLoad ?? (tellsLoad || isReached); isWarning = reason != nil
            let plan = "In deinem Plan \(several ? "stehen" : "steht") \(names(open.map(\.title))), \(several ? "zusammen " : "")etwa \(Text.duration(Double(open.reduce(0) { $0 + $1.targetMinutes })))"
            title = reason == nil ? "Dein Training für heute" : "Heute lieber leichter"
            if let reason {
                sentences = [Text.sentence(plan), "\(reason.text) Trainier locker oder verschieb die \(several ? "Einheiten" : "Einheit")."]
            } else {
                sentences = [Text.sentence(plan), recovery.map { r in
                    "Deine Erholung liegt bei \(Text.number(r.score)) %\(isReached ? "." : r.standing == .good ? ", das passt gut." : ". Steigere dich nur, wenn es sich gut anfühlt.")"
                }, state, !isReached ? nil : isKnown ? "Dein Zielbereich ist schon erreicht, halte es deshalb eher locker." : "Halte es deshalb eher locker."]
            }
        } else if !units.isEmpty {
            title = "Für heute geschafft"
            sentences = ["\(names(units.map(\.title))) \(units.count > 1 ? "sind" : "ist") erledigt.", state, upcoming]
        } else if !workouts.isEmpty {
            title = "Heute schon trainiert"
            sentences = ["Dazu gehört heute \(names(workouts.map { $0.title ?? $0.kind.name })).", state, upcoming]
        } else if let upcoming {
            title = "Heute ist trainingsfrei"
            sentences = ["Für heute ist nichts geplant.", upcoming, state]
        } else if let recovery {
            let reason = caution(report, phase: phase, isKnown: isKnown)
            tellsLoad = reason?.tellsLoad ?? (tellsLoad || isReached); isWarning = reason != nil
            title = reason != nil ? "Heute lieber ruhiger" : isReached ? "Dein Zielbereich ist erreicht" : recovery.standing == .good ? "Guter Tag für ein Training" : "Ein mittlerer Tag passt gut"
            sentences = reason.map { [$0.text, "Gut passen ein Spaziergang oder Dehnen."] } ?? ["Deine Erholung liegt bei \(Text.number(recovery.score)) %.", state, isReached ? "Mehr als etwas Lockeres braucht es nicht." : nil]
        } else {
            return nil
        }
        let morning = report?.sleep?.wakeTime ?? day.start(calendar).addingTimeInterval(8 * 3600)
        let date = tellsLoad ? now : open.isEmpty ? workouts.map(\.end).max() ?? morning : morning
        return Briefing(id: "\(day)-training-heute", topic: .training, title: title, text: sentences.compactMap { $0 }.joined(separator: " "), date: min(date, now), isWarning: isWarning)
    }

    /// Grund, heute kürzerzutreten, das Wichtigste zuerst.
    private static func caution(_ report: DayReport?, phase: TrainingStatusReport.Phase?, isKnown: Bool) -> (text: String, tellsLoad: Bool)? {
        if let load = report?.load, load.targetPosition == .above {
            let target = load.isLimitOnly ? "der Obergrenze" : "deinem Zielbereich"
            return (isKnown ? "Deine Belastung liegt schon über \(target)." : "Deine Belastung liegt mit \(Text.number(load.score)) % schon über \(target) von \(range(load)).", true)
        }
        if let load = report?.load, load.isLimitOnly { return ("Dein Körper braucht heute Ruhe, deine Obergrenze liegt bei \(range(load)) Belastung.", false) }
        if let recovery = report?.recovery, recovery.standing == .attention { return ("Deine Erholung liegt nur bei \(Text.number(recovery.score)) %.", false) }
        return phase == .overreaching ? ("Deine letzten 7 Tage waren deutlich härter als gewohnt.", false) : nil
    }

    private static func describe(_ load: LoadReport) -> String {
        let score = "Deine Belastung liegt mit \(Text.number(load.score)) %"
        switch load.targetPosition {
        case .above: return "\(score) über \(load.isLimitOnly ? "der Obergrenze" : "deinem Zielbereich") von \(range(load))."
        case .within: return "\(score) \(load.isLimitOnly ? "unter der Obergrenze" : "in deinem Zielbereich") von \(range(load))."
        case .below: return "\(score) noch unter deinem Zielbereich von \(range(load))."
        }
    }
    private static func range(_ load: LoadReport) -> String {
        load.isLimitOnly ? "\(Text.number(load.targetHigh)) %" : "\(Text.number(load.targetLow)) bis \(Text.number(load.targetHigh)) %"
    }

    private static let weekdays = ["Montag", "Dienstag", "Mittwoch", "Donnerstag", "Freitag", "Samstag", "Sonntag"]
    private static func announce(_ unit: PlannedWorkout, in days: Int, weekday: Int) -> String {
        let date = days == 1 ? "Morgen" : days < 7 ? "Am \(weekdays[min(max(weekday, 1), 7) - 1])" : "In \(days) Tagen"
        return "\(date) steht \(names([unit.title])) an."
    }

    /// „Laufen“, „Dehnen“ und „Kraft“.
    private static func names(_ titles: [String]) -> String {
        let quoted = titles.map { "„\($0)“" }
        guard let last = quoted.last, quoted.count > 1 else { return quoted.first ?? "" }
        return "\(quoted.dropLast().joined(separator: ", ")) und \(last)"
    }
}
