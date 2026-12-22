import Foundation
import LichtstandKit
import LichtstandUI

/// Fragen, die der Falter ohne Sprachmodell aus den Berichten beantwortet.
enum CoachFrage: String, CaseIterable, Identifiable {
    case training, recovery, bedtime, week, sleep, stress, form
    var id: String { rawValue }

    @MainActor func title(_ model: AppModel) -> String {
        switch self {
        case .training: return "Wie hart darf ich heute trainieren?"
        case .recovery:
            switch model.today?.recovery?.standing {
            case .attention: return "Warum ist meine Erholung niedrig?"
            case .good: return "Warum ist meine Erholung gut?"
            default: return "Wie kommt meine Erholung zustande?"
            }
        case .bedtime: return "Wann soll ich ins Bett?"
        case .week: return "Was hat sich diese Woche verändert?"
        case .sleep: return "Was hilft meinem Schlaf?"
        case .stress: return "Wie angespannt bin ich heute?"
        case .form: return "Wie steht es um meine Form?"
        }
    }
}

@MainActor
enum RegelCoach {
    static func answer(_ question: CoachFrage, model: AppModel) -> String {
        switch question {
        case .training: training(model)
        case .recovery: recovery(model)
        case .bedtime: bedtime(model)
        case .week: week(model)
        case .sleep: sleep(model)
        case .stress: stress(model)
        case .form: form(model)
        }
    }

    private static func training(_ model: AppModel) -> String {
        guard let load = model.today?.load else {
            return "Für heute gibt es noch keinen Zielbereich. Er entsteht aus deiner Erholung und deinen letzten Belastungen, sobald Pulswerte von heute da sind."
        }
        var lines = ["Dein Zielbereich für die Belastung liegt heute bei \(n(load.targetLow)) bis \(n(load.targetHigh)). Bisher stehst du bei \(n(load.score))."]
        if load.score < load.targetLow {
            lines.append("Bis zum Anfang des Bereichs fehlen \(n(load.targetLow - load.score)) Punkte. Da ist Platz für Training.")
        } else if load.score <= load.targetHigh {
            lines.append("Du bist schon im Zielbereich. Nach oben bleiben \(n(load.targetHigh - load.score)) Punkte, also eher etwas Lockeres.")
        } else {
            lines.append("Du bist \(n(load.score - load.targetHigh)) Punkte darüber. Für heute reicht es.")
        }
        if let recovery = model.today?.recovery {
            lines.append("Deine Erholung: \(n(recovery.score)) von 100. \(KoerperText.sentence(recovery.headline))")
        } else {
            lines.append("Deine Erholung von heute fehlt, der Bereich ist deshalb ungenauer.")
        }
        let planned = plannedToday(model)
        if !planned.isEmpty { lines.append("Im Plan steht heute: \(planned.joined(separator: ", ")).") }
        lines.append("Bei Schmerzen oder wenn du dich krank fühlst, mach Pause, egal was die Zahlen sagen.")
        return lines.joined(separator: "\n\n")
    }

    private static func plannedToday(_ model: AppModel) -> [String] {
        guard let plan = model.activePlan, let week = plan.weekIndex(for: .today) else { return [] }
        let weekday = (Calendar.current.component(.weekday, from: Date()) + 5) % 7 + 1   // 1 = Montag
        return plan.weeks[week].filter { $0.weekday == weekday && !$0.isDone }.map { "\($0.title) (\($0.targetMinutes) Min.)" }
    }

    private static func recovery(_ model: AppModel) -> String {
        guard let report = model.today?.recovery else {
            return "Für heute gibt es keinen Erholungswert. Dafür braucht Lichtstand die letzte Nacht mit der Apple Watch und mindestens zwei Nächte davor als Vergleich."
        }
        var lines = ["Deine Erholung liegt bei \(n(report.score)) von 100. \(KoerperText.sentence(report.headline))"]
        // Größter Verlust: fehlende Punkte mal Anteil am Ergebnis. Ein ganz üblicher Wert bringt 58 Punkte und gilt nicht als Bremse.
        let sorted = report.parts.sorted { (100 - $0.points) * $0.weight > (100 - $1.points) * $1.weight }
        let losing = sorted.filter { $0.points < 55 && (100 - $0.points) * $0.weight >= 3 }.prefix(2)
        if losing.isEmpty { lines.append("Kein Bestandteil zieht den Wert deutlich herunter.") } else {
            lines.append("Das kostet dich am meisten:\n" + losing.map(bullet).joined(separator: "\n"))
        }
        if let best = report.parts.filter({ $0.standing == .good }).max(by: { $0.points * $0.weight < $1.points * $1.weight }) {
            lines.append("Das stützt dich:\n" + bullet(best))
        }
        if report.baselineCoverage < 1 { lines.append("Deine Vergleichsbasis ist erst zu \(Format.percent(report.baselineCoverage)) gefüllt. Der Wert wird mit jeder Nacht genauer.") }
        return lines.joined(separator: "\n\n")
    }

    private static func bedtime(_ model: AppModel) -> String {
        guard let report = model.today?.sleep else {
            return "Für eine Empfehlung fehlt die letzte Nacht. Trage die Apple Watch heute beim Schlafen, dann rechnet Lichtstand morgen mit."
        }
        let plan = report.tonight
        var lines = ["Geh gegen \(Format.time(plan.bedtime)) Uhr ins Bett. Dann kommst du bis \(Format.time(plan.wakeTime)) Uhr auf deinen Bedarf von \(Format.duration(plan.needMinutes)) Schlaf."]
        if !plan.reasons.isEmpty { lines.append("So kommt der Bedarf zustande:\n" + plan.reasons.map { "• \($0)" }.joined(separator: "\n")) }
        if report.debtMinutes >= 15 { lines.append(KoerperText.sentence("Deine Schlafschuld der letzten 14 Nächte beträgt \(Format.duration(report.debtMinutes))")) }
        return lines.joined(separator: "\n\n")
    }

    private static func week(_ model: AppModel) -> String {
        let metrics: [TrendMetric] = [.sleepScore, .sleepDuration, .recovery, .load, .stress, .hrv, .restingHeartRate, .steps]
        var changed: [String] = [], same: [String] = []
        for metric in metrics {
            let series = TrendSeries(metric, days: 7, model: model)
            guard let change = series.change, let mean = series.mean else { continue }
            if abs(change) < metric.noticeableDifference { same.append(metric.name) } else {
                changed.append("• \(metric.name): \(metric.differenceText(change)), jetzt im Schnitt \(metric.text(mean))")
            }
        }
        if changed.isEmpty && same.isEmpty { return "Für einen Vergleich brauche ich aus beiden Wochen mindestens drei Tage mit Werten. So weit ist es noch nicht." }
        var lines: [String] = []
        if changed.isEmpty { lines.append("Deine letzten sieben Tage gleichen den sieben davor.") } else {
            lines.append("Die letzten sieben Tage gegenüber den sieben davor:\n" + changed.joined(separator: "\n"))
        }
        if !same.isEmpty { lines.append("Kaum verändert: \(same.joined(separator: ", ")).") }
        return lines.joined(separator: "\n\n")
    }

    private static func sleep(_ model: AppModel) -> String {
        var lines: [String] = []
        let outcomes: [JournalInsight.Outcome] = [.sleep, .deepSleep]
        let relevant = model.output.insights.filter { outcomes.contains($0.outcome) }.sorted { $0.certainty > $1.certainty }
        let helpful = relevant.filter(\.isHelpful).prefix(3), harmful = relevant.filter { !$0.isHelpful }.prefix(3)
        if !helpful.isEmpty { lines.append("Was mit besserem Schlaf zusammenhängt:\n" + helpful.map(bullet).joined(separator: "\n")) }
        if !harmful.isEmpty { lines.append("Was mit schlechterem Schlaf zusammenhängt:\n" + harmful.map(bullet).joined(separator: "\n")) }
        if relevant.isEmpty {
            lines.append("Dein Tagebuch zeigt noch keinen klaren Zusammenhang mit deinem Schlaf. Trage Gewohnheiten regelmäßig ein, auch an Tagen ohne sie, dann kann Lichtstand vergleichen.")
        } else {
            lines.append("Das sind Zusammenhänge, keine Beweise für eine Ursache.")
        }
        if let report = model.today?.sleep, let weakest = report.parts.max(by: { (100 - $0.points) * $0.weight < (100 - $1.points) * $1.weight }), weakest.points < 80 {
            lines.append("Letzte Nacht war der größte Hebel:\n" + bullet(weakest))
        }
        return lines.joined(separator: "\n\n")
    }

    private static func stress(_ model: AppModel) -> String {
        guard let report = model.today?.stress else {
            return "Für heute gibt es noch keinen Stresswert. Er braucht Pulswerte von heute und mindestens zwei Nächte und Tage mit der Apple Watch als Vergleich."
        }
        var lines = ["\(KoerperText.sentence(report.headline)) Im Tagesschnitt liegst du bei \(n(report.average)) von 100, der höchste Wert war \(n(report.highest))."]
        if let current = report.current { lines.append("Zuletzt gemessen: \(n(current))" + (report.updated.map { " um \(Format.time($0)) Uhr." } ?? ".")) }
        lines.append("Zeit in den Bereichen:\n• niedrig: \(Format.duration(report.minutesLow))\n• mittel: \(Format.duration(report.minutesMedium))\n• hoch: \(Format.duration(report.minutesHigh))")
        return lines.joined(separator: "\n\n")
    }

    private static func form(_ model: AppModel) -> String {
        guard let report = model.output.training else {
            return "Für deinen Trainingsstand braucht Lichtstand mindestens 14 Tage mit drei Trainings. So weit ist es noch nicht."
        }
        var lines = [KoerperText.sentence(report.headline), "• Fitness (42 Tage): \(n(report.fitness))\n• Ermüdung (7 Tage): \(n(report.fatigue))\n• Form: \(Format.signed(report.form, digits: 0))"]
        if let ratio = report.ratio { lines.append("Deine letzte Woche entspricht dem \(Format.number(ratio, digits: 2))-Fachen deiner üblichen Belastung.") }
        return lines.joined(separator: "\n\n")
    }

    private static func n(_ value: Double) -> String { Format.number(value) }
    private static func bullet(_ part: ScorePart) -> String { "• \(part.name): \(part.valueText)" + (part.comparison.map { ", \($0)" } ?? "") }
    private static func bullet(_ insight: JournalInsight) -> String { "• \(insight.differenceText)" }
}
