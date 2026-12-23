import Foundation
import LichtstandKit
import LichtstandUI
import SwiftUI

// Gemeinsame Hilfen des Bereichs Training: Texte, Kalender, Datenzugriff.

extension DayKey {
    /// 1 = Montag … 7 = Sonntag.
    var trainingWeekday: Int { (Calendar.current.component(.weekday, from: start()) + 5) % 7 + 1 }
    var trainingMonday: DayKey { adding(1 - trainingWeekday) }
}

enum TrainingText {
    static let german = Locale(identifier: "de_DE")
    static let weekdaysShort = ["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"]
    static let weekdays = ["Montag", "Dienstag", "Mittwoch", "Donnerstag", "Freitag", "Samstag", "Sonntag"]
    static let unknownExercise = "Gelöschte Übung"
    /// „Woche 2“ oder „Woche 2 von 8“.
    static func week(_ index: Int, of plan: TrainingPlan? = nil) -> String { plan.map { "Woche \(index + 1) von \($0.weeks.count)" } ?? "Woche \(index + 1)" }

    /// Pulszonen 1 bis 5, überall in der App gleich benannt: „Zone 2, locker“.
    static func zone(_ number: Int) -> String {
        "Zone \(number), \(["sehr locker", "locker", "zügig", "hart", "maximal"][min(max(number, 1), 5) - 1])"
    }

    static func weekday(_ number: Int) -> String { weekdays[min(max(number, 1), 7) - 1] }

    static func day(_ day: DayKey) -> String {
        if day == .today { return "Heute" }
        if day == DayKey.today.adding(-1) { return "Gestern" }
        if day == DayKey.today.adding(1) { return "Morgen" }
        return day.start().formatted(Date.FormatStyle(locale: german).weekday(.wide).day().month(.wide))
    }
    /// „Dienstag, 22. Dez.“ für Überschriften mit Knöpfen daneben.
    static func shortDay(_ day: DayKey) -> String { day.start().formatted(Date.FormatStyle(locale: german).weekday(.wide).day().month(.abbreviated)) }
    static func shortDate(_ date: Date) -> String { date.formatted(Date.FormatStyle(locale: german).day().month(.abbreviated)) }
    static func longDate(_ date: Date) -> String { date.formatted(Date.FormatStyle(locale: german).day().month(.wide).year()) }
    static func fullDate(_ date: Date) -> String { date.formatted(Date.FormatStyle(locale: german).weekday(.wide).day().month(.wide).year()) }

    /// Gewicht mit deutschem Komma und nur so vielen Stellen wie nötig: 60, 62,5, 61,25.
    static func weight(_ kg: Double) -> String {
        kg.formatted(.number.precision(.fractionLength(0...2)).grouping(.never).locale(german))
    }
    /// Liest „62,5“ und „62.5“. `nil` bei Text, der keine Zahl ab 0 ist.
    static func parse(_ text: String) -> Double? {
        let clean = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        guard let value = Double(clean), value.isFinite, value >= 0 else { return nil }
        return value
    }
    static func count(_ n: Int, _ one: String, _ many: String) -> String { "\(n) \(n == 1 ? one : many)" }
    /// Angaben mit „·“ verbunden. Umbrochen wird nur dazwischen, nicht in „Anstrengung 7“ oder „1 Std. 30 Min.“.
    static func joined(_ parts: [String]) -> String {
        parts.map { $0.replacingOccurrences(of: " ", with: "\u{00A0}") }.joined(separator: " · ")
    }
    static func sets(_ value: Double) -> String { Format.number(value, digits: value.rounded() == value ? 0 : 1) }

    static func clock(_ seconds: Int) -> String { String(format: "%d:%02d", max(0, seconds) / 60, max(0, seconds) % 60) }
    static func rest(_ seconds: Int) -> String { seconds == 0 ? "Keine Pause" : "\(clock(seconds)) Min. Pause" }

    static func result(_ set: StrengthSet) -> String {
        let amount: String
        if let seconds = set.seconds { amount = "\(seconds) Sek." } else { amount = "\(set.reps)" }
        if set.weightKg > 0 { return "\(weight(set.weightKg)) kg × \(amount)" }
        return set.seconds == nil ? "\(set.reps) Wdh." : amount
    }
}

extension SetKind {
    var trainingName: String {
        switch self {
        case .warmup: "Aufwärmsatz"
        case .work: "Arbeitssatz"
        case .drop: "Reduktionssatz"
        case .failure: "Bis zum Versagen"
        }
    }
    /// Kurzzeichen in der Satzzeile; Arbeitssätze zeigen ihre Nummer.
    var trainingMark: String? {
        switch self { case .warmup: "A"; case .work: nil; case .drop: "R"; case .failure: "V" }
    }
}

extension TrainingStatusReport.Phase {
    var trainingName: String {
        switch self {
        case .building: "Aufbau"
        case .maintaining: "Erhalt"
        case .peaking: "Bestform"
        case .recovering: "Entlastung"
        case .overreaching: "Zu viel auf einmal"
        case .detraining: "Form lässt nach"
        }
    }
    var trainingSymbol: String {
        switch self {
        case .building: "arrow.up.right"
        case .maintaining: "equal"
        case .peaking: "star.fill"
        case .recovering: "leaf.fill"
        case .overreaching: "exclamationmark.triangle.fill"
        case .detraining: "arrow.down.right"
        }
    }
}

extension TrainingPlan.Status {
    var trainingName: String {
        switch self { case .draft: "Entwurf"; case .active: "Aktiv"; case .paused: "Pausiert"; case .finished: "Beendet" }
    }
}

extension TrainingPlan {
    var trainingUnits: [PlannedWorkout] { weeks.flatMap { $0 } }
    var trainingLastDay: DayKey { start.adding(max(0, weeks.count * 7 - 1)) }
    mutating func markDone(_ units: Set<UUID>) {
        guard !units.isEmpty else { return }
        for w in weeks.indices { for u in weeks[w].indices where units.contains(weeks[w][u].id) { weeks[w][u].isDone = true } }
    }
    func trainingDay(week: Int, weekday: Int) -> DayKey { start.adding(week * 7 + weekday - 1) }
    /// Woche, ab der es nach einer Pause weitergeht: die letzte mit erledigten Einheiten, oder die danach, wenn dort nichts mehr offen ist.
    var trainingResumeWeek: Int {
        guard let last = weeks.lastIndex(where: { week in week.contains { $0.isDone } }) else { return 0 }
        let isComplete = weeks[last].allSatisfy(\.isDone)
        return min(isComplete ? last + 1 : last, max(0, weeks.count - 1))
    }
}

extension AppModel {
    var finishedSessions: [StrengthSession] { data.sessions.filter { $0.end != nil } }
    var openSession: StrengthSession? { data.sessions.filter { $0.end == nil }.max { $0.start < $1.start } }

    func exerciseName(_ id: String) -> String { exercise(id)?.name ?? TrainingText.unknownExercise }

    // MARK: Aktivitäten eines Tages

    /// Eingetragene Sätze zu einem Training: über die Kennung oder, wenn die Uhr getrennt aufgezeichnet hat, über die Zeit.
    func strengthSession(for workout: Workout) -> StrengthSession? {
        if let id = workout.strengthSessionID, let match = data.sessions.first(where: { $0.id == id }) { return match }
        guard workout.kind.isStrength else { return nil }
        return finishedSessions.first { session in
            guard let end = session.end else { return false }
            let shared = min(end, workout.end).timeIntervalSince(max(session.start, workout.start))
            let shorter = min(end.timeIntervalSince(session.start), workout.end.timeIntervalSince(workout.start))
            return shared > 0 && shared > shorter * 0.5
        }
    }

    /// Trainings des Tages, dazu Krafteinheiten, die (noch) nicht als Training aus Apple Health zurückkamen.
    func trainingActivities(on day: DayKey) -> [Workout] {
        let workouts = record(day)?.workouts ?? []
        let linked = Set(workouts.compactMap { strengthSession(for: $0)?.id })
        let extra = finishedSessions.filter { DayKey($0.start) == day && !linked.contains($0.id) }.map { session in
            Workout(id: session.id, kind: .strength, start: session.start, end: session.end ?? session.start, title: session.title,
                    effort: session.effort, strengthSessionID: session.id)
        }
        return (workouts + extra).sorted { $0.start < $1.start }
    }

    /// Aktueller Stand eines Trainings, falls es sich seit dem Öffnen geändert hat.
    func currentWorkout(_ workout: Workout) -> Workout {
        trainingActivities(on: DayKey(workout.start)).first { $0.id == workout.id } ?? workout
    }

    func setTrainingEffort(_ effort: Double, for workout: Workout) {
        if let session = strengthSession(for: workout) {
            update(\.sessions) { list in if let i = list.firstIndex(where: { $0.id == session.id }) { list[i].effort = effort } }
        }
        if record(DayKey(workout.start))?.workouts.contains(where: { $0.id == workout.id }) == true { setEffort(effort, for: workout) }
    }

    // MARK: Krafteinheiten vorbereiten

    func progress(_ exerciseID: String) -> ExerciseProgress { StrengthMath.progress(for: exerciseID, in: finishedSessions) }

    /// Sätze einer Vorlage mit den Werten vom letzten Mal füllen, Satzart für Satzart.
    func prefilled(_ block: ExerciseBlock) -> ExerciseBlock {
        let last = progress(block.exerciseID).lastSets
        var fresh = block
        fresh.id = UUID()
        fresh.sets = block.sets.map { set in
            let previous = TrainingSets.previous(for: set, in: block.sets, last: last)
            return StrengthSet(kind: set.kind, weightKg: previous?.weightKg ?? set.weightKg, reps: previous?.reps ?? set.reps, seconds: previous?.seconds ?? set.seconds)
        }
        return fresh
    }

    /// Neuer Block für eine Übung: wie beim letzten Mal, sonst drei Sätze zum Anpassen.
    func newBlock(for exercise: Exercise) -> ExerciseBlock {
        let last = progress(exercise.id).lastSets
        let sets: [StrengthSet]
        if last.isEmpty {
            sets = (0..<3).map { _ in StrengthSet(reps: exercise.isTimed ? 0 : 8, seconds: exercise.isTimed ? 30 : nil) }
        } else {
            sets = last.map { StrengthSet(kind: $0.kind, weightKg: $0.weightKg, reps: $0.reps, seconds: $0.seconds) }
        }
        return ExerciseBlock(exerciseID: exercise.id, sets: sets, restSeconds: exercise.isTimed ? 60 : 120)
    }

    /// Neue Bestwerte einer Einheit gegenüber allen früheren.
    func newBests(in session: StrengthSession) -> [TrainingBest] {
        let earlier = finishedSessions.filter { $0.id != session.id && $0.start < session.start }
        var seen = Set<String>()
        return session.blocks.compactMap { block in
            guard seen.insert(block.exerciseID).inserted else { return nil }
            let now = TrainingSets.counted(session.blocks, exerciseID: block.exerciseID)
            let before = earlier.flatMap { TrainingSets.counted($0.blocks, exerciseID: block.exerciseID) }
            guard !now.isEmpty, !before.isEmpty else { return nil }
            let name = exerciseName(block.exerciseID)
            if let best = now.compactMap(\.seconds).max() {
                guard let old = before.compactMap(\.seconds).max(), best > old else { return nil }
                return TrainingBest(id: block.exerciseID, name: name, text: "\(best) Sek. gehalten, bisher \(old) Sek.")
            }
            let estimate = StrengthMath.progress(for: block.exerciseID, in: [session]).bestOneRepMax
            if let estimate {
                guard let old = StrengthMath.progress(for: block.exerciseID, in: earlier).bestOneRepMax, estimate > old + 0.05 else { return nil }
                return TrainingBest(id: block.exerciseID, name: name, text: "Geschätztes Maximum \(Format.number(estimate, digits: 1)) kg, bisher \(Format.number(old, digits: 1)) kg")
            }
            guard (now + before).allSatisfy({ $0.weightKg == 0 }), let best = now.map(\.reps).max(), let old = before.map(\.reps).max(), best > old else { return nil }
            return TrainingBest(id: block.exerciseID, name: name, text: "\(best) Wiederholungen, bisher \(old)")
        }
    }

    // MARK: Plan

    func plannedUnits(on day: DayKey) -> [PlannedWorkout] {
        guard let plan = activePlan, let week = plan.weekIndex(for: day) else { return [] }
        return plan.weeks[week].filter { $0.weekday == day.trainingWeekday }
    }

    /// Erledigte Einheiten eines Tages im aktiven Plan: abgehakt oder durch ein Training belegt.
    func completedUnits(on day: DayKey) -> Set<UUID> {
        PlanMatching.completedUnits(plannedUnits(on: day), workouts: trainingActivities(on: day))
    }

    /// Hinweise zu Training und Belastung eines Tages, heute mit dem Tageshinweis zuerst.
    func trainingBriefings(on day: DayKey) -> [Briefing] {
        let list = (report(day)?.briefings ?? []).filter { $0.topic == .training || $0.topic == .load }
        return (day == .today ? [todayTrainingHint].compactMap { $0 } : []) + list
    }

    /// Was heute ansteht oder geschafft ist, im Licht von Erholung und Zielbereich.
    var todayTrainingHint: Briefing? {
        let today = DayKey.today
        var next: (unit: PlannedWorkout, day: DayKey)?
        for offset in 1...14 where next == nil {
            let day = today.adding(offset)
            next = plannedUnits(on: day).first { !$0.isDone }.map { ($0, day) }
        }
        return TrainingHint.make(on: today, report: report(today), units: plannedUnits(on: today), completed: completedUnits(on: today),
                                 workouts: trainingActivities(on: today), next: next, phase: output.training?.phase, now: clock)
    }

    /// Nur der laufende Plan gleicht sich mit Trainings ab. Bei allen anderen zählt, was beim Anhalten festgehalten wurde.
    func completedUnits(in plan: TrainingPlan) -> Set<UUID> {
        guard plan.status == .active else { return Set(plan.trainingUnits.filter(\.isDone).map(\.id)) }
        return PlanMatching.completedUnits(in: plan) { day in day > .today ? [] : trainingActivities(on: day) }
    }

    func setUnit(_ unitID: UUID, in planID: UUID, done: Bool) {
        update(\.plans, recompute: false) { plans in
            guard let p = plans.firstIndex(where: { $0.id == planID }) else { return }
            for w in plans[p].weeks.indices {
                for u in plans[p].weeks[w].indices where plans[p].weeks[w][u].id == unitID { plans[p].weeks[w][u].isDone = done }
            }
        }
    }

    /// Sichert einen Plan. Wird er aktiv, pausiert der bisher aktive.
    func savePlan(_ plan: TrainingPlan) {
        // Hält ein Plan an, werden erkannte Einheiten fest abgehakt: Beim Fortsetzen verschieben sich seine Tage.
        let running = activePlan, stops = running?.id == plan.id ? plan.status != .active : plan.status == .active
        var settled: Set<UUID> = []
        if stops, let running { settled = completedUnits(in: running) }
        storePlan(plan, settled: settled, runningID: running?.id)
        guard plan.status == .active else { return }
        // Mitgelieferte Routinen, die der Plan braucht, aber gelöscht wurden, wiederherstellen.
        let needed = Set(plan.trainingUnits.compactMap(\.routineID)).subtracting(data.routines.map(\.id))
        let missing = StarterRoutines.all.filter { needed.contains($0.id) }
        if !missing.isEmpty { update(\.routines, recompute: false) { $0.append(contentsOf: missing) } }
    }

    private func storePlan(_ plan: TrainingPlan, settled: Set<UUID>, runningID: UUID?) {
        update(\.plans, recompute: false) { plans in
            if plan.status == .active { for i in plans.indices where plans[i].status == .active && plans[i].id != plan.id { plans[i].status = .paused } }
            if let i = plans.firstIndex(where: { $0.id == plan.id }) { plans[i] = plan } else { plans.insert(plan, at: 0) }
            if let i = plans.firstIndex(where: { $0.id == runningID }) { plans[i].markDone(settled) }
        }
    }

    /// Setzt einen pausierten oder beendeten Plan in dieser Woche fort.
    func resumePlan(_ plan: TrainingPlan) {
        var resumed = plan
        resumed.start = DayKey.today.trainingMonday.adding(-7 * plan.trainingResumeWeek)
        resumed.status = .active
        savePlan(resumed)
    }
}

struct TrainingBest: Identifiable { let id: String, name: String, text: String }

/// Reine Regeln für Sätze und Blöcke, gemeinsam für laufendes Training und Routinen.
enum TrainingSets {
    /// Erledigte Sätze ohne Aufwärmen.
    static func counted(_ blocks: [ExerciseBlock], exerciseID: String) -> [StrengthSet] {
        blocks.filter { $0.exerciseID == exerciseID }.flatMap(\.sets).filter { $0.done && $0.kind != .warmup }
    }
    /// Der passende Satz vom letzten Mal: gleiche Art, gleiche Stelle.
    static func previous(for set: StrengthSet, in sets: [StrengthSet], last: [StrengthSet]) -> StrengthSet? {
        let same = sets.filter { $0.kind == set.kind }, before = last.filter { $0.kind == set.kind }
        guard let index = same.firstIndex(where: { $0.id == set.id }), index < before.count else { return nil }
        return before[index]
    }
    static func isTimed(_ block: ExerciseBlock, _ exercise: Exercise?) -> Bool { exercise?.isTimed ?? block.sets.contains { $0.seconds != nil } }
}

extension Array where Element == ExerciseBlock {
    /// Verbindet eine Übung mit der nächsten zu einem Supersatz.
    mutating func linkWithNext(_ id: UUID) {
        guard let i = firstIndex(where: { $0.id == id }), i + 1 < count else { return }
        let group = self[i].supersetGroup ?? self[i + 1].supersetGroup ?? ((compactMap(\.supersetGroup).max() ?? 0) + 1)
        let other = self[i + 1].supersetGroup
        for j in indices where j == i || j == i + 1 || (other != nil && self[j].supersetGroup == other) { self[j].supersetGroup = group }
        normalizeSupersets()
    }
    mutating func unlink(_ id: UUID) {
        guard let i = firstIndex(where: { $0.id == id }) else { return }
        self[i].supersetGroup = nil
        normalizeSupersets()
    }
    /// Supersätze bestehen nur aus benachbarten Übungen und haben mindestens zwei.
    mutating func normalizeSupersets() {
        var next = 1, i = 0
        while i < count {
            guard let group = self[i].supersetGroup else { i += 1; continue }
            var end = i + 1
            while end < count, self[end].supersetGroup == group { end += 1 }
            for j in i..<end { self[j].supersetGroup = end - i > 1 ? next : nil }
            if end - i > 1 { next += 1 }
            i = end
        }
    }
    mutating func shift(_ id: UUID, by offset: Int) {
        guard let i = firstIndex(where: { $0.id == id }), indices.contains(i + offset) else { return }
        swapAt(i, i + offset)
        normalizeSupersets()
    }
    mutating func removeBlock(_ id: UUID) { removeAll { $0.id == id }; normalizeSupersets() }

    mutating func addSet(to id: UUID, timed: Bool) {
        guard let i = firstIndex(where: { $0.id == id }) else { return }
        let last = self[i].sets.last
        self[i].sets.append(StrengthSet(kind: last?.kind == .failure ? .failure : .work, weightKg: last?.weightKg ?? 0,
                                        reps: last?.reps ?? (timed ? 0 : 8), seconds: timed ? (last?.seconds ?? 30) : nil))
    }

    /// Reihenfolge der Eingabefelder für „Weiter“.
    func field(after field: SatzFeld) -> SatzFeld? {
        let all = flatMap(\.sets).flatMap { [SatzFeld(setID: $0.id, part: .weight), SatzFeld(setID: $0.id, part: .amount)] }
        guard let i = all.firstIndex(of: field), i + 1 < all.count else { return nil }
        return all[i + 1]
    }
    /// Plus und Minus über der Tastatur.
    mutating func step(_ field: SatzFeld, up: Bool, weightStep: Double) {
        for b in indices {
            guard let s = self[b].sets.firstIndex(where: { $0.id == field.setID }) else { continue }
            let sign = up ? 1 : -1
            if field.part == .weight {
                self[b].sets[s].weightKg = Swift.min(Swift.max(self[b].sets[s].weightKg + Double(sign) * weightStep, 0), 999)
            } else if let seconds = self[b].sets[s].seconds {
                self[b].sets[s].seconds = Swift.min(Swift.max(seconds + sign * 5, 0), 3600)
            } else {
                self[b].sets[s].reps = Swift.min(Swift.max(self[b].sets[s].reps + sign, 0), 999)
            }
            return
        }
    }
    func block(containing setID: UUID) -> ExerciseBlock? { first { $0.sets.contains { $0.id == setID } } }
}

struct SatzFeld: Hashable {
    enum Part: Hashable { case weight, amount }
    var setID: UUID, part: Part
}

/// Verständliche Worte zu jeder Stufe der Anstrengung.
enum TrainingEffort {
    static let words = ["Kaum spürbar", "Sehr leicht", "Leicht", "Zügig", "Mittel", "Fordernd", "Hart", "Sehr hart", "Fast alles", "Alles gegeben"]
    static let details = [
        "Wie ein ruhiger Spaziergang.", "Du könntest nebenbei singen.", "Unterhalten geht ohne Mühe.", "Du atmest tiefer, sprichst aber in ganzen Sätzen.",
        "Sprechen geht, du merkst es aber deutlich.", "Nur noch kurze Sätze.", "Nur noch einzelne Wörter, du willst bald eine Pause.",
        "Reden geht kaum, lange hältst du das nicht.", "Kurz vor deiner Grenze.", "Mehr ging heute nicht.",
    ]
    static func index(_ value: Double) -> Int { min(max(Int(value.rounded()), 1), 10) - 1 }
    static func word(_ value: Double) -> String { words[index(value)] }
    static func detail(_ value: Double) -> String { details[index(value)] }
}

extension WorkoutKind {
    /// Farbe der Sportart, überall im Bereich gleich: Kraft orange, Bewegung grün.
    var trainingColor: Color { isStrength ? Theme.strength : Theme.accent }
    var trainingSymbol: String { self == .strength ? "figure.strengthtraining.traditional" : symbol }
}

extension View {
    /// Hintergrund jeder Seite des Bereichs: links olivgolden, rechts rotbraun. Mit `color` ein einzelner Ton.
    func trainingScreen(_ color: Color? = nil) -> some View { pageBackground(color ?? Theme.gold, trailing: color ?? Theme.alert, strength: color == nil ? 0.22 : 0.16) }
}
