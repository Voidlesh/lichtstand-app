import Foundation

/// Warum ein Ergebnis noch fehlt. Benutzt dieselben Schwellen wie die Rechnung, damit Text und Rechnung nicht auseinanderlaufen.
public extension NutritionReport {
    /// Kalorien, die bis zur Bewertung der Qualität noch fehlen. 0, sobald ein Drittel des Ziels erreicht ist.
    var kcalUntilQuality: Double { max(0, goal.kcal * NutritionModel.scoreFrom - totals.kcal) }
}

/// Wie viele auswertbare Tage ein Tagebuch-Eintrag schon hat.
public struct InsightProgress: Sendable, Identifiable, Equatable {
    public static let window = Insights.window, neededDays = Insights.minimumDays
    public var id: String, name: String, with: Int, without: Int
    public var missing: Int { max(0, Self.neededDays - with) + max(0, Self.neededDays - without) }

    /// Zählt wie `Insights.find`: nur Tage im Zeitraum, deren folgende Nacht einen Schlaf- oder Erholungswert hat.
    public static func all(tags: [JournalTag], journal: [JournalEntry], reports: [DayKey: DayReport], today: DayKey) -> [InsightProgress] {
        let sleep = Set(reports.values.filter { $0.sleep?.score != nil }.map { $0.day.number - 1 })
        let recovery = Set(reports.values.filter { $0.recovery?.score != nil }.map { $0.day.number - 1 })
        let days = (today.number - window)..<today.number
        let entries = Dictionary(grouping: journal.filter { days.contains($0.day.number) }, by: \.tagID)
        return tags.compactMap { tag in
            guard let own = entries[tag.id] else { return nil }
            let answers = own.compactMap { entry in Insights.isWith(entry.value, input: tag.input).map { (day: entry.day.number, isWith: $0) } }
            let options = [sleep, recovery].map { measured -> InsightProgress in
                let usable = answers.filter { measured.contains($0.day) }, with = usable.filter(\.isWith).count
                return InsightProgress(id: tag.id, name: tag.name, with: with, without: usable.count - with)
            }
            return options.min { ($0.missing, -$0.with - $0.without) < ($1.missing, -$1.with - $1.without) }
        }
    }
}
