import Foundation

/// Zusammenhänge zwischen Tagebuch und der folgenden Nacht. Zeigt nie eine Ursache, nur einen Unterschied.
enum Insights {
    static let window = 90, minimumDays = 5
    static let certainty = 0.95, falseDiscoveryRate = 0.10

    struct Rule { var outcome: JournalInsight.Outcome, name: String, unit: (one: String, many: String), digits: Int, minimum: Double, higherIsBetter: Bool }
    static let rules: [Rule] = [
        Rule(outcome: .recovery, name: "deine Erholung", unit: ("Punkt", "Punkte"), digits: 0, minimum: 3, higherIsBetter: true),
        Rule(outcome: .sleep, name: "dein Schlafwert", unit: ("Punkt", "Punkte"), digits: 0, minimum: 3, higherIsBetter: true),
        Rule(outcome: .hrv, name: "deine Herzfrequenzvariabilität", unit: ("ms", "ms"), digits: 0, minimum: 2.5, higherIsBetter: true),
        Rule(outcome: .restingHeartRate, name: "dein Puls im Schlaf", unit: ("S/min", "S/min"), digits: 1, minimum: 1, higherIsBetter: false),
        Rule(outcome: .deepSleep, name: "dein Tiefschlaf", unit: ("Min.", "Min."), digits: 0, minimum: 5, higherIsBetter: true),
    ]

    static func value(_ outcome: JournalInsight.Outcome, _ d: DayContext) -> Double? {
        switch outcome {
        case .recovery: return d.report.recovery?.score
        case .sleep: return d.report.sleep?.score
        case .hrv: return d.night?.hrv
        case .restingHeartRate: return d.night?.heartRate
        case .deepSleep: return d.night.flatMap { $0.session.hasStages ? $0.stages[.deep] ?? 0 : nil }
        }
    }

    /// Ja/Nein und Mengen: über 0 heißt „mit“. Skala 1–5: ab 4 „mit“, bis 2 „ohne“, 3 zählt nicht.
    static func isWith(_ value: Double, input: JournalTag.Input) -> Bool? {
        guard value.isFinite else { return nil }
        if case .scale = input { return value >= 4 ? true : value <= 2 && value >= 1 ? false : nil }
        return value > 0
    }

    /// Einträge zu Zyklus, Blutwerten und Ähnlichem zählen für sich. Sonst entschiede ihre Anzahl über die Schwelle unten mit, welche
    /// anderen Zusammenhänge erscheinen, und das wäre in Antworten des Assistenten zu sehen.
    static func find(_ days: [DayContext], input: EngineInput, today: DayKey) -> [JournalInsight] {
        let hidden = Set(input.tags.filter { PrivateWords.hide(entryNamed: $0.name) }.map(\.id))
        guard !hidden.isEmpty else { return search(days, input: input, today: today) { _ in true } }
        return search(days, input: input, today: today) { !hidden.contains($0) } + search(days, input: input, today: today) { hidden.contains($0) }
    }

    private static func search(_ days: [DayContext], input: EngineInput, today: DayKey, _ isIncluded: (String) -> Bool) -> [JournalInsight] {
        let from = today.number - window
        // Was an einem Tag eingetragen ist, wirkt auf die Nacht danach, also auf den Bericht des Folgetags.
        let next = Dictionary(uniqueKeysWithValues: days.filter { $0.number > from && $0.number <= today.number }.map { ($0.number - 1, $0) })
        var tags = Dictionary(DefaultTags.all.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for t in input.tags { tags[t.id] = t }
        var answers: [String: [Int: Double]] = [:]
        for e in input.journal.sorted(by: { $0.updated < $1.updated }) where e.day.number >= from && e.day.number < today.number { answers[e.tagID, default: [:]][e.day.number] = e.value }

        var found: [(insight: JournalInsight, p: Double)] = [], tested = 0
        for id in answers.keys.sorted() where isIncluded(id) {
            guard let tag = tags[id], let entries = answers[id] else { continue }
            for rule in rules {
                var with: [Double] = [], without: [Double] = []
                for day in entries.keys.sorted() {
                    guard let answer = entries[day], let isWith = isWith(answer, input: tag.input), let d = next[day], let v = value(rule.outcome, d) else { continue }
                    if isWith { with.append(v) } else { without.append(v) }
                }
                guard with.count >= minimumDays, without.count >= minimumDays,
                      let test = Maths.welch(with, without, minimumDeviation: rule.minimum / 4) else { continue }
                tested += 1
                guard abs(test.difference) >= rule.minimum, 1 - test.pValue >= certainty else { continue }
                let helpful = (test.difference > 0) == rule.higherIsBetter
                found.append((JournalInsight(tagID: id, tagName: tag.name, outcome: rule.outcome, difference: test.difference, differenceText: text(tag, rule, test.difference),
                                             daysWith: with.count, daysWithout: without.count, certainty: min(0.99, 1 - test.pValue), isHelpful: helpful), test.pValue))
            }
        }
        // Benjamini-Hochberg: Wer viel vergleicht, findet zufällig etwas. Diese Schwelle hält solche Treffer klein.
        found.sort { ($0.p, $0.insight.id) < ($1.p, $1.insight.id) }
        let last = found.indices.last { found[$0].p <= falseDiscoveryRate * Double($0 + 1) / Double(max(tested, 1)) }
        return last.map { found[...$0].map(\.insight) } ?? []
    }

    private static func text(_ tag: JournalTag, _ rule: Rule, _ difference: Double) -> String {
        let amount = Text.number(abs(difference), rule.digits), unit = amount == "1" ? rule.unit.one : rule.unit.many
        let isScale: Bool = { if case .scale = tag.input { return true }; return false }()
        let word = rule.outcome == .deepSleep ? (difference > 0 ? "länger" : "kürzer") : difference > 0 ? "höher" : "niedriger"
        return "Nach Tagen mit \(isScale ? "hohem Wert bei " : "")„\(tag.name)“ war \(rule.name) im Schnitt \(amount) \(unit) \(word)."
    }
}
