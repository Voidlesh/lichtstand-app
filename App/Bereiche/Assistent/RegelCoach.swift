import Foundation
import LichtstandKit
import LichtstandUI
import SwiftUI

/// Feste Fragen, die Lichtstand ohne Sprachmodell aus den Berichten beantwortet.
enum CoachFrage: String, CaseIterable, Identifiable {
    case training, recovery, bedtime, week, sleep, stress, form
    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .training: "figure.run"
        case .recovery: "leaf.fill"
        case .bedtime: "bed.double.fill"
        case .week: "calendar"
        case .sleep: "moon.fill"
        case .stress: "waveform.path.ecg"
        case .form: "chart.line.uptrend.xyaxis"
        }
    }

    var color: Color {
        switch self { case .training: Theme.load; case .recovery: Theme.recovery; case .bedtime, .sleep: Theme.sleep; case .week: Theme.today; case .stress: Theme.neutral; case .form: Theme.accent }
    }

    /// Woraus die Antwort entsteht.
    var hint: String {
        switch self {
        case .training: "Belastung, Erholung und Plan"
        case .recovery: "Deine letzte Nacht im Vergleich"
        case .bedtime: "Dein Schlafbedarf heute"
        case .week: "Sieben Tage gegen die davor"
        case .sleep: "Was dein Journal zeigt"
        case .stress: "Deine Anspannung bis jetzt"
        case .form: "Fitness und Ermüdung"
        }
    }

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
    static func answer(_ question: CoachFrage, model: AppModel, _: Settled) -> String {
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
        let isOverdone = model.output.training?.phase == .overreaching
        guard let load = model.today?.load else {
            let reason = missing(model, "Für heute gibt es noch keinen Zielbereich. Er entsteht aus deiner Erholung und deinen letzten Belastungen, sobald Pulswerte von heute da sind.")
            return ([reason] + planned(model, isCareful: isOverdone)).joined(separator: "\n\n")
        }
        // Mit den angezeigten Zahlen rechnen, damit die Abstände dazu passen.
        let score = whole(load.score), low = whole(load.targetLow), high = whole(load.targetHigh)
        var lines: [String] = []
        if load.isLimitOnly {
            let reason = model.today?.recovery?.standing == .attention ? "Deine Erholung ist niedrig." : "Mehrere deiner Vitalwerte sind ungewöhnlich."
            lines.append("\(reason) Heute gibt es deshalb kein Ziel, nur eine Obergrenze: Bleib bei der Belastung unter \(high) %. Bisher stehst du bei \(score) %.")
        } else {
            lines.append("Dein Zielbereich für die Belastung liegt heute bei \(low) bis \(high) %. Bisher stehst du bei \(score) %.")
        }
        if load.isLimitOnly {
            lines.append(score < high ? "Ein Spaziergang oder lockere Bewegung ist in Ordnung, mehr muss heute nicht sein." : "Für heute reicht es.")
        } else if isOverdone, score < high {
            lines.append("Deine letzten 7 Tage waren aber deutlich härter als gewohnt. Halte es heute locker, auch wenn im Bereich noch Platz ist.")
        } else if score < low {
            lines.append("Bis zum Anfang des Bereichs \(low - score == 1 ? "fehlt" : "fehlen") \(points(low - score)). Da ist Platz für Training.")
        } else if score < high {
            lines.append("Du bist schon im Zielbereich. Nach oben \(high - score == 1 ? "bleibt" : "bleiben") \(points(high - score)), also eher etwas Lockeres.")
        } else if score == high {
            lines.append("Du bist genau am oberen Ende des Zielbereichs. Für heute reicht es.")
        } else {
            lines.append("Du bist \(points(score - high)) darüber. Für heute reicht es.")
        }
        if let open = unrated(.today, model) { lines.append(open) }
        if let recovery = model.today?.recovery {
            lines.append("Deine Erholung: \(n(recovery.score)) %. \(KoerperText.sentence(recovery.headline))")
        } else {
            lines.append("Deine Erholung von heute fehlt, der Bereich ist deshalb ungenauer.")
        }
        lines += planned(model, isCareful: load.isLimitOnly || isOverdone || score >= high)
        lines.append("Bei Schmerzen oder wenn du dich krank fühlst, mach Pause, egal was die Zahlen sagen.")
        return lines.joined(separator: "\n\n")
    }

    /// Einheiten von heute. `isCareful` rät zum Verschieben oder zu einer lockeren Fassung.
    private static func planned(_ model: AppModel, isCareful: Bool) -> [String] {
        let units = model.plannedUnits(on: .today), completed = model.completedUnits(on: .today)
        let remaining = units.filter { !completed.contains($0.id) }.map { "• \($0.title), \($0.targetMinutes) Min." }
        let done = units.filter { completed.contains($0.id) }.map(\.title)
        var lines: [String] = []
        if !done.isEmpty { lines.append("Aus deinem Plan schon erledigt: \(done.joined(separator: ", ")).") }
        if !remaining.isEmpty {
            lines.append("\(done.isEmpty ? "Im Plan steht heute" : "Im Plan noch offen"):\n" + remaining.joined(separator: "\n") + (isCareful ? "\nVerschiebe es besser oder mach nur eine lockere, kurze Fassung." : ""))
        }
        return lines
    }

    static func recovery(_ model: AppModel, on day: DayKey = .today) -> String {
        let unusual = unusual(model.report(day))
        guard let report = model.report(day)?.recovery else {
            let reason = missing(model, "Für \(name(day)) gibt es keinen Erholungswert. Dafür braucht Lichtstand die Nacht davor mit der Apple Watch und mindestens zwei weitere Nächte als Vergleich.")
            return [reason, unusual].compactMap { $0 }.joined(separator: "\n\n")
        }
        var lines = ["Deine Erholung für \(name(day)) liegt bei \(n(report.score)) %. \(KoerperText.sentence(report.headline))"]
        // Größter Verlust: fehlende Punkte mal Anteil am Ergebnis. Ein ganz üblicher Wert bringt 58 Punkte und gilt nicht als Bremse.
        let sorted = report.parts.sorted { (100 - $0.points) * $0.weight > (100 - $1.points) * $1.weight }
        let losing = sorted.filter { $0.points < 55 && (100 - $0.points) * $0.weight >= 3 }.prefix(2)
        if losing.isEmpty { lines.append("Kein Bestandteil zieht den Wert deutlich herunter.") } else {
            lines.append("Das kostet dich am meisten:\n" + losing.map(bullet).joined(separator: "\n"))
        }
        if let best = report.parts.filter({ $0.standing == .good }).max(by: { $0.points * $0.weight < $1.points * $1.weight }) {
            lines.append("Das stützt dich:\n" + bullet(best))
        }
        if let unusual { lines.append(unusual) }
        if (report.baselineCoverage * 100).rounded() < 100 { lines.append("Deine Vergleichsbasis ist erst zu \(Format.percent(report.baselineCoverage)) gefüllt. Der Wert wird mit jeder Nacht genauer.") }
        return lines.joined(separator: "\n\n")
    }

    private static func bedtime(_ model: AppModel) -> String {
        guard let report = model.today?.sleep else {
            return missing(model, "Für eine Empfehlung fehlt die letzte Nacht. Trage die Apple Watch heute beim Schlafen, dann rechnet Lichtstand morgen mit.")
        }
        let plan = report.tonight
        var lines = [plan.followsAlarm
            ? "Du brauchst heute Nacht \(Format.duration(plan.needMinutes)) Schlaf. Wann du dafür ins Bett solltest, steht auf der Seite Schlaf unter „Heute Nacht“."
            : "Geh gegen \(Format.time(plan.bedtime)) Uhr ins Bett. Dann kommst du bis \(Format.time(plan.wakeTime)) Uhr auf deinen Bedarf von \(Format.duration(plan.needMinutes)) Schlaf."]
        if !plan.reasons.isEmpty { lines.append("So kommt der Bedarf zustande:\n" + plan.reasons.map { "• \($0)" }.joined(separator: "\n")) }
        if report.debtMinutes >= 15 { lines.append(KoerperText.sentence("Dein Schlafdefizit der letzten 14 Nächte beträgt \(Format.duration(report.debtMinutes))")) }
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
        if changed.isEmpty && same.isEmpty { return missing(model, "Für einen Vergleich brauche ich aus beiden Wochen mindestens drei Tage mit Werten. So weit ist es noch nicht.") }
        var lines: [String] = []
        if changed.isEmpty { lines.append("Deine letzten sieben Tage gleichen den sieben davor.") } else {
            lines.append("Die letzten sieben Tage gegenüber den sieben davor:\n" + changed.joined(separator: "\n"))
        }
        if !same.isEmpty { lines.append("Kaum verändert: \(same.joined(separator: ", ")).") }
        return lines.joined(separator: "\n\n")
    }

    private static func sleep(_ model: AppModel) -> String {
        var lines: [String] = []
        if let report = model.today?.sleep {
            lines.append("Letzte Nacht hast du \(Format.duration(report.asleepMinutes)) geschlafen, dein Bedarf war \(Format.duration(report.needMinutes)). Dein Schlafwert: \(n(report.score)) %.")
        }
        let outcomes: [JournalInsight.Outcome] = [.sleep, .deepSleep]
        let relevant = model.output.insights.filter { outcomes.contains($0.outcome) }.sorted { $0.certainty > $1.certainty }
        let helpful = relevant.filter(\.isHelpful).prefix(3), harmful = relevant.filter { !$0.isHelpful }.prefix(3)
        if !helpful.isEmpty { lines.append("Was mit besserem Schlaf zusammenhängt:\n" + helpful.map(bullet).joined(separator: "\n")) }
        if !harmful.isEmpty { lines.append("Was mit schlechterem Schlaf zusammenhängt:\n" + harmful.map(bullet).joined(separator: "\n")) }
        if relevant.isEmpty {
            lines.append("Dein Journal zeigt noch keinen klaren Zusammenhang mit deinem Schlaf. Trage Gewohnheiten regelmäßig ein, auch an Tagen ohne sie, dann kann Lichtstand vergleichen.")
        } else {
            lines.append("Das sind Zusammenhänge, keine Beweise für eine Ursache.")
        }
        if let report = model.today?.sleep, let weakest = report.parts.max(by: { (100 - $0.points) * $0.weight < (100 - $1.points) * $1.weight }), weakest.points < 80 {
            lines.append("Letzte Nacht war der größte Hebel:\n" + bullet(weakest))
        }
        // Der Journal-Hinweis von heute kann auch von Erholung oder Puls handeln.
        let shown = Array(helpful) + Array(harmful)
        if let hint = model.today?.briefings.first(where: { $0.topic == .journal }), !shown.contains(where: { hint.text.contains($0.differenceText) }) {
            lines.append("Außerdem in deinem Journal:\n\(hint.text)")
        }
        return lines.joined(separator: "\n\n")
    }

    static func stress(_ model: AppModel, on day: DayKey = .today) -> String {
        guard let report = model.report(day)?.stress else {
            return missing(model, "Für \(name(day)) gibt es keinen Stresswert. Er braucht Pulswerte von dem Tag und mindestens zwei Nächte und Tage mit der Apple Watch als Vergleich.")
        }
        var lines = ["\(KoerperText.sentence(report.headline)) Dein Schnitt für \(name(day)): \(n(report.average)) von 100, der höchste Wert war \(n(report.highest))."]
        if day == .today, let current = report.current { lines.append("Zuletzt gemessen: \(n(current))" + (report.updated.map { " um \(Format.time($0)) Uhr." } ?? ".")) }
        lines.append("Zeit in den Bereichen:\n• niedrig: \(Format.duration(report.minutesLow))\n• mittel: \(Format.duration(report.minutesMedium))\n• hoch: \(Format.duration(report.minutesHigh))")
        return lines.joined(separator: "\n\n")
    }

    private static func form(_ model: AppModel) -> String {
        guard let report = model.output.training else {
            return missing(model, "Für deinen Trainingsstand braucht Lichtstand mindestens 14 Tage mit drei Trainings. So weit ist es noch nicht.")
        }
        // Form ist Fitness minus Ermüdung und muss zu den beiden angezeigten Zahlen passen.
        let fitness = whole(report.fitness), fatigue = whole(report.fatigue)
        let form = Format.signed(Double(fitness - fatigue), digits: 0)
        var lines = [KoerperText.sentence(report.headline), "• Fitness (42 Tage): \(fitness)\n• Ermüdung (7 Tage): \(fatigue)\n• Form (Fitness minus Ermüdung): \(form)"]
        if let ratio = report.ratio { lines.append("Deine letzte Woche entspricht dem \(Format.number(ratio, digits: 2))-Fachen deiner üblichen Belastung.") }
        return lines.joined(separator: "\n\n")
    }

    /// Ohne Zugriff auf Apple Health ist das der Grund, nicht zu wenige Nächte.
    static func missing(_ model: AppModel, _ reason: String) -> String {
        guard model.needsHealthAccess else { return reason }
        return "Dafür fehlen mir deine Messwerte. Lichtstand darf Apple Health noch nicht lesen. Das änderst du in den Einstellungen unter „Apple Health“."
    }

    static func whole(_ value: Double) -> Int { Int(value.rounded()) }
    private static func points(_ count: Int) -> String { count == 1 ? "1 Punkt" : "\(count) Punkte" }
    static func n(_ value: Double) -> String { Format.number(value) }
    static func bullet(_ part: ScorePart) -> String { "• \(part.name): \(part.valueText)" + (part.comparison.map { ", \($0)" } ?? "") }
    static func bullet(_ insight: JournalInsight) -> String { "• \(insight.differenceText)" }
}
