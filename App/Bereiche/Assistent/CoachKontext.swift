import Foundation
import LichtstandKit
import LichtstandUI

/// Baut aus den Berichten den Text, den ein Sprachmodell als Grundlage bekommt. Ohne Namen und ohne Geburtsdatum.
@MainActor
enum CoachKontext {
    /// `short` passt in das kleine Kontextfenster des Modells auf dem Gerät.
    enum Size { case short, full }

    nonisolated static let rules = """
    Du bist der Assistent in der Gesundheits-App Lichtstand. Du hilfst, die eigenen Werte zu verstehen und den Tag zu planen.
    Regeln:
    - Antworte auf Deutsch, in der du-Form, in höchstens 120 Wörtern. Bei Bedarf kurze Aufzählung mit Bindestrichen. Keine Überschriften, keine Tabellen, keine Emojis.
    - Argumentiere nur mit den Zahlen unten. Nenne die Zahl, auf die du dich stützt. Fehlt ein Wert, sag das offen und schätze ihn nicht.
    - Stehen unten keine Uhrzeiten für die kommende Nacht, dann rechne keine aus, sondern verweise auf die Seite Schlaf, nur dort stehen sie.
    - Ein Zusammenhang in den Einblicken ist kein Beweis für eine Ursache.
    - Stelle keine Diagnosen und empfiehl keine Medikamente. Bei Beschwerden, Schmerzen oder auffälligen Werten rate zu ärztlicher Hilfe, bei Brustschmerz, Atemnot oder Ohnmacht zum Notruf 112.
    - Nennt die Frage Beschwerden, eine Krise oder einen eigenen Messwert, dann sag nirgends, etwas sei unauffällig, im üblichen Bereich oder nicht auffällig.
    - Mach keine Aussagen zu fruchtbaren oder sicheren Tagen, zu Verhütung oder Schwangerschaft, rate dafür zur Arztpraxis.
    - Bleib bei Schlaf, Erholung, Training, Ernährung und Alltag. Andere Themen lehnst du freundlich in einem Satz ab.
    - Werte aus Blutbefunden bekommst du nicht. Fragt jemand danach oder tippt welche ein, deute sie nicht, sondern verweise auf die Seite Laborwerte in der App und die Arztpraxis.
    """

    static func text(_ model: AppModel, size: Size) -> String {
        var parts: [String] = ["Heute ist \(KoerperText.weekdayDate(.today))."]
        if model.data.settings.demoMode { parts.append("Die Werte sind Beispieldaten.") }
        parts.append(profile(model))
        if let report = model.today {
            parts.append(contentsOf: today(report, size: size))
        } else {
            parts.append(model.needsHealthAccess ? "Für heute liegen keine Werte vor, weil Lichtstand Apple Health noch nicht lesen darf." : "Für heute liegen noch keine Werte vor.")
        }
        if let training = model.output.training { parts.append(self.training(training)) }
        if let plan = self.plan(model) { parts.append(plan) }
        if let insights = self.insights(model, limit: size == .short ? 3 : 8) { parts.append(insights) }
        if size == .full, let age = model.output.bioAge {
            parts.append("Biologisches Alter: \(Format.number(age.biological, digits: 1)) bei Kalenderalter \(Format.number(age.chronological, digits: 1)).")
        }
        parts.append(history(model, days: size == .short ? 7 : 14))
        return parts.filter { !$0.isEmpty }.joined(separator: "\n\n")
    }

    private static func profile(_ model: AppModel) -> String {
        var facts: [String] = []
        if let age = model.data.profile.age() { facts.append("\(Int(age)) Jahre") }
        switch model.data.profile.sex { case .female: facts.append("weiblich"); case .male: facts.append("männlich"); case .unspecified: break }
        return facts.isEmpty ? "" : "Person: " + facts.joined(separator: ", ")
    }

    private static func today(_ report: DayReport, size: Size) -> [String] {
        var lines: [String] = []
        if let sleep = report.sleep {
            let tonight = sleep.tonight
            let times = tonight.followsAlarm ? "" : ", ins Bett um \(Format.time(tonight.bedtime)), aufstehen um \(Format.time(tonight.wakeTime)) Uhr"
            lines.append("""
            Schlaf letzte Nacht: \(whole(sleep.score)) von 100. \(KoerperText.sentence(sleep.headline))
            Geschlafen \(Format.duration(sleep.asleepMinutes)), Bedarf \(Format.duration(sleep.needMinutes)), Schlafdefizit \(Format.duration(sleep.debtMinutes)), von \(Format.time(sleep.bedtime)) bis \(Format.time(sleep.wakeTime)) Uhr.
            \(list(sleep.parts))
            Kommende Nacht: Bedarf \(Format.duration(tonight.needMinutes))\(times).
            """)
        } else { lines.append("Schlaf letzte Nacht: nicht gemessen.") }
        if let recovery = report.recovery {
            lines.append("Erholung heute: \(whole(recovery.score)) von 100. \(KoerperText.sentence(recovery.headline))\n" + list(recovery.parts))
        } else { lines.append("Erholung heute: nicht berechnet.") }
        if let load = report.load {
            let range: String = load.isLimitOnly
                ? "höchstens \(whole(load.targetHigh)), weil Erholung oder Vitalwerte zur Schonung raten. Fordere nicht zum Training auf."
                : "Zielbereich \(whole(load.targetLow)) bis \(whole(load.targetHigh))."
            lines.append("Belastung heute bisher: \(whole(load.score)) von 100, \(range) \(KoerperText.sentence(load.headline))")
        }
        if let stress = report.stress {
            let current: String = stress.current.map { ", aktuell \(whole($0))" } ?? ""
            lines.append("Stress heute: Durchschnitt \(whole(stress.average))\(current) von 100. \(KoerperText.sentence(stress.headline))")
        }
        if let energy = report.energy { lines.append("Energie: jetzt \(whole(energy.current)), beim Aufwachen \(whole(energy.atWake)) von 100. \(KoerperText.sentence(energy.headline))") }
        if size == .full {
            let vitals: [String] = report.vitals.compactMap { vital in
                guard let value = vital.value else { return nil }
                let normal = (vital.low).flatMap { low in vital.high.map { " (üblich \(Format.number(low, digits: 1)) bis \(Format.number($0, digits: 1)))" } } ?? ""
                return "- \(vital.name): \(Format.number(value, digits: 1)) \(vital.unit)\(normal)"
            }
            if !vitals.isEmpty { lines.append("Vitalwerte:\n" + vitals.joined(separator: "\n")) }
            if let food = report.nutrition, food.totals.kcal > 0 {
                lines.append("Ernährung heute bisher: \(whole(food.totals.kcal)) von \(whole(food.goal.kcal)) kcal, Protein \(whole(food.totals.protein)) von \(whole(food.goal.protein)) g, Wasser \(whole(food.waterMl)) von \(whole(food.waterGoalMl)) ml, Koffein \(whole(food.caffeineMg)) mg.")
            }
        }
        return lines
    }

    private static func list(_ parts: [ScorePart]) -> String {
        let lines: [String] = parts.map { part in
            let comparison: String = part.comparison.map { ", \($0)" } ?? ""
            return "- \(part.name): \(part.valueText)\(comparison) (\(whole(part.points)) von 100 Punkten)"
        }
        return lines.joined(separator: "\n")
    }

    private static func training(_ report: TrainingStatusReport) -> String {
        let ratio: String = report.ratio.map { ", Verhältnis \(Format.number($0, digits: 2))" } ?? ""
        return "Trainingsstand: \(KoerperText.sentence(report.headline)) Fitness (42 Tage) \(whole(report.fitness)), Ermüdung (7 Tage) \(whole(report.fatigue))\(ratio)."
    }

    private static func plan(_ model: AppModel) -> String? {
        guard let plan = model.activePlan, let week = plan.weekIndex(for: .today) else { return nil }
        let names = ["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"]
        let completed = model.completedUnits(in: plan)
        let items: [String] = plan.weeks[week].sorted { $0.weekday < $1.weekday }.map { item in
            let done: String = completed.contains(item.id) ? ", erledigt" : ""
            return "- \(names[min(max(item.weekday - 1, 0), 6)]): \(item.title), \(item.targetMinutes) Min.\(done)"
        }
        guard !items.isEmpty else { return nil }
        return "Trainingsplan diese Woche (\(plan.name)):\n" + items.joined(separator: "\n")
    }

    private static func insights(_ model: AppModel, limit: Int) -> String? {
        let top = model.output.insights.sorted { $0.certainty > $1.certainty }.prefix(limit)
        guard !top.isEmpty else { return nil }
        let lines: [String] = top.map { item in
            "- \(item.differenceText) (\(item.daysWith) Tage mit, \(item.daysWithout) ohne, Sicherheit \(Format.percent(item.certainty)))"
        }
        return "Einblicke aus dem Journal:\n" + lines.joined(separator: "\n")
    }

    private static func history(_ model: AppModel, days: Int) -> String {
        let metrics: [TrendMetric] = [.sleepScore, .sleepDuration, .recovery, .load, .hrv, .restingHeartRate]
        let lines: [String] = model.recentDays(days).map { report in
            let record = model.record(report.day)
            let values: [String] = metrics.compactMap { metric in
                if metric.needsFullDay && report.day == .today { return nil }
                return metric.value(report: report, record: record).map { "\(metric.name) \(metric.text($0))" }
            }
            return "- \(KoerperText.shortDate(report.day)): " + (values.isEmpty ? "keine Werte" : values.joined(separator: ", "))
        }
        return lines.isEmpty ? "" : "Letzte \(days) Tage:\n" + lines.joined(separator: "\n")
    }

    private static func whole(_ value: Double) -> String { Format.number(value) }
}
