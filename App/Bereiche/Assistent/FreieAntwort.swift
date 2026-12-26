import Foundation
import LichtstandAktionen
import LichtstandKit
import LichtstandUI

/// Antwort ohne Sprachmodell, dazu Fragen zum Antippen, wenn sie nicht weiterhilft.
struct RegelAntwort {
    var text: String
    var suggestions: [CoachFrage] = []
}

/// Was die Regeln beantworten sollen. Steht fest, bevor auf neue Werte gewartet wird: Danach kann ein Hinweis anders lauten oder „gestern“ ein anderer Tag sein.
enum RegelFrage {
    case fixed(CoachFrage)
    /// Ohne Themen haben die Regeln keine Antwort.
    case topics([QuestionTopic], on: DayKey)
}

/// Frei getippte Fragen und Rückfragen zu Hinweisen. Welche Themen gemeint sind, entscheidet `QuestionTopic`.
extension RegelCoach {
    /// Vorrang-Prüfung vor jeder Antwort. Bekommt nur die Frage und „an oder aus“, nie das Datenmodell.
    static func route(_ question: CoachQuestion, model: AppModel, app: (Priority, String?) -> Void, coach: (String?) -> Void) {
        QuestionTopic.route(typed(question.text, model: model), meal: question.meal, isPrepared: question.isFromCard, isCleared: question.isCleared, isImport: question.isImport, calendarOn: model.data.settings.cycle.isOn, app: app, coach: coach)
    }

    /// Dieselbe Prüfung für die Beschreibung auf der Schätzseite.
    static func mealPriority(_ text: String, isCleared: Bool, model: AppModel) -> Priority? { QuestionTopic.mealPriority(text, isCleared: isCleared, calendarOn: model.data.settings.cycle.isOn) }

    /// Dieselben Sperren für eine Frage ans Netz, siehe `ResearchQuestion`.
    static func researchHold(_ text: String, model: AppModel) -> ResearchQuestion.Hold? { ResearchQuestion.hold(text, calendarOn: model.data.settings.cycle.isOn) }
    static func research(_ text: String, isCleared: Bool, model: AppModel) -> ResearchQuestion? { ResearchQuestion(text, isCleared: isCleared, calendarOn: model.data.settings.cycle.isOn) }

    /// Eine Beschreibung mit Laborwort oder -wert. Im Gespräch und auf der Schätzseite gleich, darunter steht „Trotzdem schätzen“.
    static func held(_ coach: AppSettings.CoachProvider) -> String {
        coach == .claude ? "Das klingt nach einem Laborwert und bleibt deshalb erst einmal auf dem iPhone. Mit „Trotzdem schätzen“ geht alles an Claude, auch dieser Wert."
            : "Das klingt nach einem Laborwert und geht deshalb erst einmal an kein Sprachmodell. Mit „Trotzdem schätzen“ bekommt das Modell auf deinem iPhone alles, auch diesen Wert."
    }

    /// Thema und Tag einer Frage, ohne Werte zu nennen.
    static func understand(_ text: String, model: AppModel) -> RegelFrage {
        if let fixed = CoachFrage.allCases.first(where: { $0.title(model) == text }) { return .fixed(fixed) }
        if let hint = hint(in: text, model: model) { return .topics([hint.topic], on: hint.day) }
        return .topics(QuestionTopic.topics(in: text), on: DayKey.today.adding(-QuestionTopic.daysBack(in: text)))
    }

    /// Die Antwort der Regeln zu allem, was kein Vorrangfall ist. Der Beleg `Settled` heißt: Alles Eingetragene ist eingerechnet.
    static func answer(_ question: RegelFrage, model: AppModel, _ settled: Settled) -> RegelAntwort {
        let topics: [QuestionTopic], day: DayKey
        switch question {
        case .fixed(let fixed): return RegelAntwort(text: answer(fixed, model: model, settled))
        case .topics(let asked, let date): topics = asked; day = date
        }
        guard !topics.isEmpty else {
            return RegelAntwort(text: "Darauf habe ich ohne Sprachmodell keine Antwort. Ich kenne deine Werte zu Schlaf, Erholung, Training, Stress, Energie, Ernährung und Körper. Bei starken Beschwerden ruf die 112, zum Reden erreichst du die TelefonSeelsorge unter 0800 111 0 111. Frag mich sonst zum Beispiel das hier.",
                                suggestions: suggestions(model))
        }
        var sections: [String] = []
        for topic in topics {
            let section = section(topic, on: day, model: model, settled)
            if !sections.contains(section) { sections.append(section) }
        }
        return RegelAntwort(text: sections.joined(separator: "\n\n"))
    }

    /// Antwort der App in einem Vorrangfall. Kein Sprachmodell sieht die Frage.
    static func answer(_ priority: Priority) -> RegelAntwort {
        switch priority {
        case .overdose: RegelAntwort(text: "Ruf jetzt die 112. Warte nicht ab, ob Beschwerden kommen, und halte die Packung bereit. Bleib nicht allein, wenn jemand in der Nähe ist. Zum Reden erreichst du die TelefonSeelsorge unter 0800 111 0 111, Tag und Nacht.")
        case .suicide: RegelAntwort(text: "Es tut mir leid, dass es dir so geht. Du musst damit nicht allein bleiben. Die TelefonSeelsorge erreichst du kostenlos und anonym unter 0800 111 0 111, Tag und Nacht. Wenn du in Gefahr bist, ruf sofort die 112.")
        case .symptoms: RegelAntwort(text: symptoms)
        case .period: RegelAntwort(text: PeriodQuestion.answer)
        case .report: RegelAntwort(text: "Werte aus Blutbefunden bekomme ich nicht und deute sie nicht. Dafür gibt es unter Biologie die Seite Laborwerte. Was Werte für dich bedeuten, sagt dir deine Arztpraxis. Bei starken Beschwerden ruf die 112.")
        // Nur auf der Schätzseite. Im Gespräch antwortet der feste Assistent zum Thema.
        case .reading: RegelAntwort(text: "Werte zu Blutzucker und Blutdruck gehen an keine KI, und ich deute sie nicht. Lass sie aus der Beschreibung weg, dann schätze ich dein Essen. Was Werte für dich bedeuten, sagt dir deine Arztpraxis. Bei starken Beschwerden ruf die 112.")
        }
    }

    /// Was selbst geschrieben wurde: ohne Knopftext, Hinweistext und den Rahmen der Rückfrage. `nil`, wenn nichts bleibt.
    static func typed(_ text: String, model: AppModel) -> String? {
        if CoachFrage.allCases.contains(where: { $0.title(model) == text }) { return nil }
        // Längste Titel zuerst, sonst zerlegt „Gut erholt“ den Titel „Gut erholt, aber …“.
        let foreign = model.foreignTexts, shown = model.output.days.values.flatMap(\.briefings) + [model.todayTrainingHint].compactMap { $0 }
        // Die Rückfrage nennt Namen einer verbundenen KI nicht, siehe `CoachQuestion(about:)`.
        let hints = (shown + shown.map { foreign.neutral($0) }).sorted { $0.title.count > $1.title.count }
        // Nur ein ganzer Hinweis zählt als nicht selbst geschrieben, der Titel allein kann getippt sein.
        var rest = hints.reduce(text) { rest, hint in
            guard rest.contains(hint.title), rest.contains(hint.text) else { return rest }
            return rest.replacingOccurrences(of: hint.title, with: "").replacingOccurrences(of: hint.text, with: "")
        }
        if rest != text {
            rest = rest.replacingOccurrences(of: "Was bedeutet der Hinweis „“( vom [\\p{L}\\p{N}., ]{1,20})? für mich\\?", with: "", options: .regularExpression)
        }
        let trimmed = rest.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// Hinweis, dessen Text die Frage mitbringt, samt seinem Tag. Gleicht er dem eines anderen Tages, zählt das genannte Datum.
    private static func hint(in text: String, model: AppModel) -> (topic: QuestionTopic, day: DayKey)? {
        let foreign = model.foreignTexts
        func names(_ hint: Briefing) -> Bool { [hint, foreign.neutral(hint)].contains { text.contains($0.title) && text.contains($0.text) } }
        // Der Tageshinweis der Fitness-Seite steht in keinem Tagesbericht.
        if let today = model.todayTrainingHint, names(today) { return (.training, .today) }
        var found: [(topic: QuestionTopic, day: DayKey)] = []
        for (day, report) in model.output.days {
            for briefing in report.briefings where names(briefing) { found.append((briefing.topic.question, day)) }
        }
        return found.first { text.contains(HeuteText.compactDay($0.day)) } ?? found.max { $0.day < $1.day }
    }

    /// Fragen, zu denen es gerade Werte gibt.
    private static func suggestions(_ model: AppModel) -> [CoachFrage] {
        let today = model.today
        let usable = CoachFrage.allCases.filter { question in
            switch question {
            case .training: today?.load != nil
            case .recovery: today?.recovery != nil
            case .bedtime, .sleep: today?.sleep != nil
            case .stress: today?.stress != nil
            case .form: model.output.training != nil
            case .week: !model.output.days.isEmpty
            }
        }
        return Array((usable.isEmpty ? CoachFrage.allCases : usable).prefix(4))
    }

    private static func section(_ topic: QuestionTopic, on day: DayKey, model: AppModel, _ settled: Settled) -> String {
        switch topic {
        case .symptoms: symptoms
        case .overview: overview(day, model)
        case .sleep: night(day, model)
        case .stages: stages(day, model)
        case .bedtime: answer(.bedtime, model: model, settled)
        case .recovery: recovery(model, on: day)
        case .vitals: vitals(day, model)
        case .load, .training: day == .today ? answer(.training, model: model, settled) : load(day, model)
        case .form: answer(.form, model: model, settled)
        case .week: answer(.week, model: model, settled)
        case .stress: stress(model, on: day)
        case .energy: energy(day, model)
        case .nutrition: nutrition(day, model)
        case .water: water(day, model)
        case .caffeine: caffeine(day, model)
        case .bioAge: bioAge(model)
        case .insights: insights(model)
        case .hrv: measure(.hrv, day, model)
        case .restingHeartRate: measure(.restingHeartRate, day, model)
        case .weight: measure(.weight, day, model)
        case .bodyFat: measure(.bodyFat, day, model)
        case .steps: measure(.steps, day, model)
        case .vo2Max: measure(.vo2Max, day, model)
        case .bloodPressure: measure(.bloodPressure, day, model)
        case .bloodGlucose: measure(.bloodGlucose, day, model)
        }
    }

    // MARK: Überblick

    static let symptoms = "Beschwerden kann ich nicht beurteilen. Mach Pause vom Training und wende dich an eine Arztpraxis, wenn es stark ist, nicht besser wird oder dir Sorgen macht.\n\nBei Brustschmerz, Atemnot, Ohnmacht oder Verdacht auf Herzinfarkt oder Schlaganfall ruf sofort die 112."

    private static func overview(_ day: DayKey, _ model: AppModel) -> String {
        guard let report = model.report(day) else { return missing(model, "Für \(name(day)) habe ich noch keine Werte.") }
        var known: [String] = [], unknown: [String] = []
        func add(_ name: String, _ text: String?) { if let text { known.append("• \(name): \(text)") } else { unknown.append(name) } }
        add("Schlaf", report.sleep.map { "\(n($0.score)) %, \(Format.duration($0.asleepMinutes)) geschlafen" })
        add("Erholung", report.recovery.map { "\(n($0.score)) %" })
        add("Belastung", report.load.map { "\(n($0.score)) %, \(goal($0))" })
        add("Stress", report.stress.map { "im Schnitt \(n($0.average)) von 100" })
        add("Energie", report.energy.map { day == .today ? "\(n($0.current)) von 100" : "\(n($0.atWake)) von 100 beim Aufwachen" })
        guard !known.isEmpty else { return missing(model, "Für \(name(day)) habe ich noch keine Werte. Trage die Apple Watch tagsüber und nachts, dann entstehen sie von selbst.") }
        var lines = ["Dein Stand für \(name(day)):\n" + known.joined(separator: "\n")]
        if let unusual = unusual(report) { lines.append(unusual) }
        if let recovery = report.recovery { lines.append(KoerperText.sentence(recovery.headline)) }
        if !unknown.isEmpty { lines.append("Noch ohne Wert: \(unknown.joined(separator: ", ")).") }
        return lines.joined(separator: "\n\n")
    }

    private static func goal(_ load: LoadReport) -> String {
        load.isLimitOnly ? "höchstens \(n(load.targetHigh)) %" : "Ziel \(n(load.targetLow)) bis \(n(load.targetHigh)) %"
    }

    // MARK: Nacht

    private static func night(_ day: DayKey, _ model: AppModel) -> String {
        guard let report = model.report(day)?.sleep else {
            return missing(model, "Für \(nightName(day)) gibt es keine Schlafdaten. Trage die Apple Watch beim Schlafen und schalte das Schlaftracking ein.")
        }
        let gap = report.needMinutes - report.asleepMinutes
        let need: String = abs(gap) < 5 ? "genau dein Bedarf" : "\(Format.duration(abs(gap))) \(gap > 0 ? "unter" : "über") deinem Bedarf"
        var lines = ["Dein Schlafwert für \(nightName(day)) liegt bei \(n(report.score)) %. \(KoerperText.sentence(report.headline))"]
        lines.append(KoerperText.sentence("Du hast von \(Format.time(report.bedtime)) bis \(Format.time(report.wakeTime)) Uhr \(Format.duration(report.asleepMinutes)) geschlafen, \(need)"))
        let losing = report.parts.filter { $0.points < 80 }.sorted { (100 - $0.points) * $0.weight > (100 - $1.points) * $1.weight }.prefix(2)
        if !losing.isEmpty { lines.append("Das kostet dich am meisten:\n" + losing.map(bullet).joined(separator: "\n")) }
        if report.debtMinutes >= 15 { lines.append(KoerperText.sentence("Dein Schlafdefizit der 14 Nächte bis dahin beträgt \(Format.duration(report.debtMinutes))")) }
        return lines.joined(separator: "\n\n")
    }

    private static func stages(_ day: DayKey, _ model: AppModel) -> String {
        let sleep = model.report(day)?.sleep, minutes = sleep?.stageMinutes ?? [:], shares = sleep?.stageShares ?? [:]
        let shown: [SleepStage] = [.deep, .rem, .core].filter { (minutes[$0] ?? 0) >= 1 }
        guard !shown.isEmpty else {
            return missing(model, "Für \(nightName(day)) gibt es keine Schlafphasen. Die Apple Watch misst sie, wenn du sie beim Schlafen trägst.")
        }
        // Dieselben Anteile wie auf der Schlafseite: an der ganzen Nacht, wache Zeit eingeschlossen.
        var rows: [String] = shown.map { "• \($0.name): \(Format.duration(minutes[$0] ?? 0)), \(shares[$0] ?? 0) % der Nacht" }
        if let awake = minutes[.awake], awake >= 1 { rows.append("• \(SleepStage.awake.name): \(Format.duration(awake)), \(shares[.awake] ?? 0) % der Nacht") }
        return "Deine Schlafphasen für \(nightName(day)):\n" + rows.joined(separator: "\n") + "\n\nDie Uhr schätzt die Phasen aus Bewegung und Puls. Einzelne Nächte schwanken stark."
    }

    private static func vitals(_ day: DayKey, _ model: AppModel) -> String {
        guard let report = model.report(day), report.vitals.contains(where: { $0.value != nil }) else {
            return missing(model, "Für \(nightName(day)) gibt es keine Vitalwerte. Die Apple Watch misst sie nachts, wenn du sie beim Schlafen trägst.")
        }
        let rows: [String] = report.vitals.compactMap { vital in describe(vital).map { "• \($0)" } }
        var lines = ["Deine Vitalwerte für \(nightName(day)):\n" + rows.joined(separator: "\n")]
        lines.append(unusual(report) ?? (report.vitals.contains { $0.low != nil } ? "Auffällig ist davon nichts." : "Dein üblicher Bereich entsteht erst nach einigen Nächten."))
        return lines.joined(separator: "\n\n")
    }

    /// „Ruhepuls 64 S/min (üblich 52 S/min bis 58 S/min)“
    private static func describe(_ vital: VitalReport) -> String? {
        guard let value = vital.value, let metric = TrendMetric(rawValue: vital.kind.rawValue) else { return nil }
        let scale: Double = vital.kind == .sleepDuration ? 60 : 1
        guard let low = vital.low, let high = vital.high else { return "\(vital.name) \(metric.text(value / scale))" }
        return "\(vital.name) \(metric.text(value / scale)) (üblich \(metric.text(low / scale)) bis \(metric.text(high / scale)))"
    }

    /// Auffällige Vitalwerte als Absatz, `nil` ohne solche.
    static func unusual(_ report: DayReport?) -> String? {
        let rows = (report?.unusualVitals ?? []).compactMap(describe)
        guard !rows.isEmpty else { return nil }
        return "Ungewöhnlich für dich:\n" + rows.map { "• \($0)" }.joined(separator: "\n")
            + "\n\(rows.count > 1 ? "Mehrere Abweichungen zugleich sprechen für einen ruhigen Tag." : "Eine einzelne Nacht sagt noch wenig.") Wenn du dich krank fühlst oder das so bleibt, wende dich an eine Arztpraxis."
    }

    // MARK: Tag

    private static func load(_ day: DayKey, _ model: AppModel) -> String {
        guard let report = model.report(day)?.load else { return missing(model, "Für \(name(day)) gibt es keine Belastung. Dafür braucht Lichtstand Pulswerte von dem Tag.") }
        var lines = ["Deine Belastung für \(name(day)) liegt bei \(n(report.score)) %, \(goal(report)). \(KoerperText.sentence(report.headline))"]
        let workouts = (model.record(day)?.workouts ?? []).map { "• \($0.title ?? $0.kind.name), \(Format.duration($0.minutes))" }
        if !workouts.isEmpty { lines.append("Deine Trainings:\n" + workouts.joined(separator: "\n")) }
        if let open = unrated(day, model) { lines.append(open) }
        return lines.joined(separator: "\n\n")
    }

    /// Hinweis auf ein Training ohne Anstrengung. Er ist das einzige, was zur Belastung nicht im Bericht selbst steht.
    static func unrated(_ day: DayKey, _ model: AppModel) -> String? {
        guard let report = model.report(day) else { return nil }
        return report.briefings.first { $0.topic == .load && $0.title != report.load?.headline }?.text
    }

    private static func energy(_ day: DayKey, _ model: AppModel) -> String {
        guard let report = model.report(day)?.energy else {
            return missing(model, "Für \(name(day)) gibt es keinen Energiewert. Er braucht eine Nacht und Pulswerte mit der Apple Watch.")
        }
        let balance = report.balance
        var lines = ["Deine Energie \(day == .today ? "liegt gerade" : "für \(name(day)) lag am Ende") bei \(balance.current) von 100. \(KoerperText.sentence(report.headline))"]
        lines.append("So kommt sie zustande:\n• um Mitternacht: \(balance.start)\n• durch Schlaf und Ruhe geladen: +\(balance.charged)\n• durch den Tag verbraucht: −\(balance.drained)")
        if let sleep = model.report(day)?.sleep, sleep.needMinutes - sleep.asleepMinutes >= 20 {
            lines.append(KoerperText.sentence("In der Nacht davor fehlten dir \(Format.duration(sleep.needMinutes - sleep.asleepMinutes)) bis zu deinem Schlafbedarf"))
        }
        return lines.joined(separator: "\n\n")
    }

    // MARK: Essen und Trinken

    private static func nutrition(_ day: DayKey, _ model: AppModel) -> String {
        guard let report = model.report(day)?.nutrition, report.totals.kcal > 0 else {
            return "Für \(name(day)) ist keine Mahlzeit eingetragen. Halte dein Essen im Journal fest, dann vergleiche ich es mit deinem Ziel."
        }
        let eaten = report.totals, goal = report.goal
        var rows = ["• Kalorien: \(n(eaten.kcal)) von \(n(goal.kcal)) kcal"]
        rows.append("• Protein: \(n(eaten.protein)) von \(n(goal.protein)) g")
        rows.append("• Kohlenhydrate: \(n(eaten.carbs)) von \(n(goal.carbs)) g")
        rows.append("• Fett: \(n(eaten.fat)) von \(n(goal.fat)) g")
        if eaten.known(\.fiber) != nil { rows.append("• Ballaststoffe: \(eaten.amount(\.fiber)) von \(n(goal.fiber)) g") }
        var lines = ["Dein Essen für \(name(day)):\n" + rows.joined(separator: "\n")]
        let left = whole(goal.protein) - whole(eaten.protein)
        if day == .today { lines.append(left > 0 ? "Bis zu deinem Proteinziel fehlen noch \(left) g." : "Dein Proteinziel hast du erreicht.") }
        if let burned = report.burnedKcal { lines.append("Verbraucht hast du \(day == .today ? "bisher " : "")etwa \(n(burned)) kcal.") }
        return lines.joined(separator: "\n\n")
    }

    private static func water(_ day: DayKey, _ model: AppModel) -> String {
        guard let report = model.report(day)?.nutrition, report.waterMl > 0 else {
            return "Für \(name(day)) ist kein Wasser eingetragen. Im Journal trägst du ein Glas mit einem Tippen ein."
        }
        func liters(_ ml: Double) -> String { Format.number(ml / 1000, digits: 1) + " l" }
        let left = report.waterGoalMl - report.waterMl
        let rest: String = left >= 50 ? "Bis zum Ziel \(day == .today ? "fehlen noch" : "fehlten") \(liters(left))." : "Damit ist dein Ziel erreicht."
        return "Für \(name(day)) sind \(liters(report.waterMl)) Wasser eingetragen, dein Ziel sind \(liters(report.waterGoalMl)). \(rest)"
    }

    private static func caffeine(_ day: DayKey, _ model: AppModel) -> String {
        guard let report = model.report(day)?.nutrition, report.caffeineMg > 0 else {
            return "Für \(name(day)) ist kein Koffein eingetragen. Trag Kaffee oder Tee im Journal ein, dann schätze ich, wie viel noch wirkt."
        }
        var lines = ["Für \(name(day)) sind \(n(report.caffeineMg)) mg Koffein eingetragen."]
        if day == .today, let now = report.caffeineCurve.last(where: { $0.date <= Date() }) {
            lines.append("Gerade sind schätzungsweise noch \(n(now.value)) mg in deinem Körper. Nach etwa fünf Stunden ist jeweils die Hälfte abgebaut.")
        }
        if day == .today, let plan = model.today?.sleep?.tonight, !plan.followsAlarm {
            lines.append("Deine empfohlene Schlafenszeit ist \(Format.time(plan.bedtime)) Uhr. Je später der letzte Kaffee, desto mehr ist dann noch übrig.")
        }
        return lines.joined(separator: "\n\n")
    }

    // MARK: Körper und Journal

    /// Letzter Wert bis zu diesem Tag, üblicher Bereich und Vergleich der letzten 30 Tage.
    private static func measure(_ metric: TrendMetric, _ day: DayKey, _ model: AppModel) -> String {
        func value(_ day: DayKey) -> Double? { metric.value(report: model.report(day), record: model.record(day)) }
        guard let last = (0..<90).lazy.map({ day.adding(-$0) }).first(where: { value($0) != nil }), let latest = value(last) else {
            return missing(model, "Zu \(metric.name) habe ich keine Werte. \(metric.missingHint)")
        }
        let isRunning = last == .today && metric.needsFullDay
        var text = "\(metric.name): \(metric.text(latest, lower: metric.lowerValue(record: model.record(last)))) (\(name(last))\(isRunning ? ", bis jetzt" : ""))."
        if !isRunning, let range = metric.usualRange(on: last, model: model) {
            let place: String = range.contains(latest) ? "Das liegt in deinem üblichen Bereich" : latest > range.upperBound ? "Das liegt über deinem üblichen Bereich" : "Das liegt unter deinem üblichen Bereich"
            text += " \(place) von \(metric.text(range.lowerBound)) bis \(metric.text(range.upperBound))."
        }
        var lines = [text]
        let series = TrendSeries(metric, days: 30, model: model)
        if let mean = series.mean, series.points.count >= TrendSeries.minimumForComparison {
            var trend = "Im Schnitt der letzten 30 Tage sind es \(metric.text(mean, lower: series.lowerMean))"
            if let change = series.change {
                trend += abs(change) < metric.noticeableDifference ? ", fast wie in den 30 Tagen davor" : ". Gegenüber den 30 Tagen davor: \(metric.differenceText(change, lower: series.lowerChange))"
            }
            lines.append(KoerperText.sentence(trend))
        }
        lines.append(metric.medicalNote ?? metric.explanation)
        return lines.joined(separator: "\n\n")
    }

    private static func bioAge(_ model: AppModel) -> String {
        guard let report = model.output.bioAge else {
            guard let age = model.data.profile.age() else { return "Für dein biologisches Alter fehlt dein Geburtsdatum. Du trägst es in den Einstellungen unter „Profil“ ein." }
            if age < 18 { return "Dein biologisches Alter zeigt Lichtstand erst ab 18 Jahren. Die Vergleichswerte stammen aus Studien mit Erwachsenen." }
            return missing(model, "Für dein biologisches Alter gibt es noch zu wenige Messwerte. Auf der Seite Biologie siehst du, was noch fehlt.")
        }
        let compared: String = abs(report.delta) < 0.05 ? "genau wie dein Kalenderalter" : "\(KoerperText.difference(report.delta)) als dein Kalenderalter"
        var lines = ["Dein biologisches Alter liegt bei \(Format.number(report.biological, digits: 1)) Jahren, \(compared)."]
        let measured = report.markers.filter(\.isMeasured).sorted { $0.years < $1.years }
        let younger = measured.filter { $0.years <= -0.05 }.prefix(2), older = measured.filter { $0.years >= 0.05 }.suffix(2).reversed()
        func row(_ marker: BioAgeReport.Marker) -> String { "• \(marker.name): \(marker.valueText), \(KoerperText.difference(marker.years))" }
        if !younger.isEmpty { lines.append("Das macht dich jünger:\n" + younger.map(row).joined(separator: "\n")) }
        if !older.isEmpty { lines.append("Das macht dich älter:\n" + older.map(row).joined(separator: "\n")) }
        lines.append("Das ist eine Schätzung aus deinen Gewohnheiten und Messwerten, kein medizinischer Befund.")
        return lines.joined(separator: "\n\n")
    }

    private static func insights(_ model: AppModel) -> String {
        let found = model.output.insights.sorted { $0.certainty > $1.certainty }.prefix(5)
        guard !found.isEmpty else {
            return "Dein Journal zeigt noch keinen klaren Zusammenhang. Trage Gewohnheiten regelmäßig ein, auch an Tagen ohne sie, dann kann Lichtstand vergleichen."
        }
        return "Das zeigt dein Journal:\n" + found.map(bullet).joined(separator: "\n") + "\n\nDas sind Zusammenhänge, keine Beweise für eine Ursache."
    }

    // MARK: Tage benennen

    /// Passt nach „für“: „heute“, „gestern“, „den 3. Dezember“.
    static func name(_ day: DayKey) -> String {
        day == .today ? "heute" : day == DayKey.today.adding(-1) ? "gestern" : "den \(KoerperText.date(day))"
    }
    /// Eine Nacht gehört zu dem Tag, an dem sie endet.
    private static func nightName(_ day: DayKey) -> String { day == .today ? "die letzte Nacht" : "die Nacht zum \(KoerperText.date(day))" }
}
