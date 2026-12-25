import Foundation

/// Kurze Hinweise je Tag, höchstens vier. Reihenfolge = Wichtigkeit.
enum Briefings {
    static let medicalNote = "Lichtstand ist kein Medizinprodukt. Wenn du dich krank fühlst oder die Werte so bleiben, wende dich an eine Arztpraxis."

    static func make(_ day: DayContext, isToday: Bool, training: TrainingStatusReport?, insight: JournalInsight?, now: Date, calendar: Calendar) -> [Briefing] {
        let r = day.report
        let morning = min(day.night?.session.end ?? day.start.addingTimeInterval(8 * 3600), day.limit)
        var list: [Briefing] = []
        func add(_ topic: Briefing.Topic, _ title: String, _ text: String, at date: Date, isWarning: Bool = false) {
            list.append(Briefing(id: "\(day.key)-\(topic.rawValue)", topic: topic, title: title, text: text, date: date, isWarning: isWarning))
        }

        let unusual = r.unusualVitals
        if !unusual.isEmpty {
            let names = unusual.compactMap(describe)
            add(.vitals, unusual.count == 1 ? "Ein Wert ist ungewöhnlich" : "\(unusual.count) Werte sind ungewöhnlich",
                "\(names.joined(separator: ", ")). \(unusual.count > 1 ? "Mehrere Abweichungen zugleich sprechen für einen ruhigen Tag. " : "Eine einzelne Nacht sagt noch wenig. ")\(medicalNote)", at: morning, isWarning: true)
        }

        // Eine Überlastung gehört nach vorn, sonst fällt sie an vollen Tagen aus den vier Hinweisen heraus.
        if let training, let ratio = training.ratio, training.phase == .overreaching {
            add(.training, training.headline, "Deine letzten 7 Tage liegen beim \(Text.number(ratio, 1))-Fachen deiner Gewohnheit. In manchen Studien ging ein so schneller Anstieg mit mehr Verletzungen einher. Ein paar leichtere Tage sind die vorsichtige Wahl.", at: day.limit, isWarning: true)
        }

        if let recovery = r.recovery {
            let limit = r.load.flatMap { $0.isLimitOnly ? "\(Text.number($0.targetHigh)) %" : nil }
            let range = r.load.map { "\(Text.number($0.targetLow)) bis \(Text.number($0.targetHigh)) %" }
            let hrv = recovery.parts.first { $0.id == "hrv" }.map { " Deine Herzfrequenzvariabilität lag bei \($0.valueText)\($0.comparison.map { ", \($0)" } ?? "")." } ?? ""
            var advice = ""
            if let limit {
                advice = " Belaste dich heute höchstens bis \(limit)" + (recovery.standing == .attention ? " und geh früh schlafen." : ", weil mehrere Werte ungewöhnlich sind.")
            } else if let range {
                advice = recovery.standing == .good ? " Heute passt ein Belastungsziel von \(range)." : " Ein mittlerer Tag mit \(range) Belastung passt gut."
            }
            add(.recovery, recovery.headline, "Deine Erholung liegt bei \(Text.number(recovery.score)) %.\(hrv)\(isToday ? advice : "")", at: morning, isWarning: limit != nil || recovery.standing == .attention)
        }

        if let sleep = r.sleep {
            let gap = sleep.needMinutes - sleep.asleepMinutes
            var text = "Du hast \(Text.duration(sleep.asleepMinutes)) geschlafen, "
            text += abs(gap) < 5 ? "genau dein Bedarf." : "\(Text.duration(abs(gap))) \(gap > 0 ? "unter" : "über") deinem Bedarf."
            let isShort = isToday && (gap >= 20 || sleep.debtMinutes >= 60)
            if isShort, sleep.tonight.followsAlarm {
                // Zu Hinweisen kann man den Assistenten fragen, die Weckzeit gehört dort nicht hin.
                text += Text.sentence(" Heute Nacht brauchst du \(Text.duration(sleep.tonight.needMinutes)) Schlaf")
            } else if isShort, sleep.tonight.bedtime > now {
                text += Text.sentence(" Mit Licht aus um \(Text.time(sleep.tonight.bedtime, calendar)) kommst du heute Nacht auf \(Text.duration(sleep.tonight.needMinutes))")
            } else if let weak = sleep.parts.filter({ $0.id != "duration" }).min(by: { $0.points < $1.points }), weak.standing == .attention {
                text += Text.sentence(" Am schwächsten: \(weak.name) mit \(weak.valueText)")
            }
            add(.sleep, sleep.headline, text, at: morning, isWarning: sleep.standing == .attention)
        }

        if let open = day.load?.unrated.first {
            add(.load, "Anstrengung fehlt", "Für „\(open.title ?? open.kind.name)“ (\(Text.duration(open.minutes))) gibt es keinen Puls. Trag ein, wie anstrengend es war, dann zählt das Training zu deiner Belastung.", at: open.end, isWarning: true)
        } else if let load = r.load, load.score.rounded() > load.targetHigh.rounded() {
            add(.load, load.headline, "Deine Belastung liegt bei \(Text.number(load.score)) %, \(load.isLimitOnly ? "die Obergrenze war" : "dein Bereich endet bei") \(Text.number(load.targetHigh)) %.\(load.standing == .attention ? " Plane danach Erholung ein." : "")", at: day.limit, isWarning: true)
        } else if let load = r.load, !load.isLimitOnly, load.score.rounded() >= load.targetLow.rounded() {
            add(.load, load.headline, "Deine Belastung liegt bei \(Text.number(load.score)) % und damit im Bereich von \(Text.number(load.targetLow)) bis \(Text.number(load.targetHigh)) %.", at: day.limit)
        }

        if let stress = r.stress, stress.standing == .attention || stress.minutesHigh >= 90 {
            add(.stress, stress.headline, "Dein Stresswert lag im Schnitt bei \(Text.number(stress.average)), davon \(Text.duration(stress.minutesHigh)) im hohen Bereich.\(isToday ? " Ein paar ruhige Minuten mit langsamer Atmung können helfen." : "")", at: stress.updated ?? day.limit, isWarning: true)
        }

        if let training, let ratio = training.ratio, training.phase == .building {
            add(.training, training.headline, "Deine letzten 7 Tage liegen beim \(Text.number(ratio, 1))-Fachen deiner Gewohnheit. Du steigerst dich, aber nicht sprunghaft.", at: day.limit)
        }
        if let insight {
            list.append(.journal(insight, on: day.key, at: day.limit))
        }
        return Array(list.prefix(4))
    }

    private static func describe(_ v: VitalReport) -> String? {
        guard let value = v.value else { return nil }
        let digits = VitalsModel.describe(v.kind).digits, unit = v.unit.hasPrefix("/") ? v.unit : " " + v.unit
        guard let low = v.low, let high = v.high else { return "\(v.name) \(Text.number(value, digits))\(unit)" }
        return "\(v.name) \(Text.number(value, digits))\(unit) (üblich \(Text.number(low, digits)) bis \(Text.number(high, digits)))"
    }
}

public extension Briefing {
    /// Hinweis zu einem Zusammenhang aus dem Journal. Er trägt ihn bei sich, damit seine Herkunft bekannt bleibt.
    static func journal(_ insight: JournalInsight, on day: DayKey, at date: Date) -> Briefing {
        Briefing(id: "\(day)-\(Topic.journal.rawValue)", topic: .journal, title: "Aus deinem Journal",
                 text: "\(insight.differenceText) Das ist ein Zusammenhang, kein Beweis für eine Ursache.", date: date, insight: insight)
    }
}
