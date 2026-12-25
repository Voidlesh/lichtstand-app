#if DEBUG
import LichtstandKit

extension Kanarienprobe {
    /// Eigener, nicht freigegebener Eintrag mit deutlichem Zusammenhang. Den Namen kennt keine Wortliste.
    static let journal = Kanarienprobe(
        clear: { model in
            model.update(\.journal, recompute: false) { $0 = [] }
            model.update(\.tags, recompute: false) { $0.removeAll { $0.id == id } }
        },
        fill: { model in
            let nights = model.output.days.compactMap { day, report in report.sleep.map { (day: day, score: $0.score) } }.filter { $0.day > .today.adding(-80) }
            let middle = nights.map(\.score).sorted().dropFirst(nights.count / 2).first ?? 0
            model.update(\.tags, recompute: false) { $0.append(JournalTag(id: id, name: name, symbol: "leaf", isCustom: true)) }
            // Ein Eintrag gehört zur Nacht danach.
            model.update(\.journal, recompute: false) { $0 = nights.map { JournalEntry(day: $0.day.adding(-1), tagID: id, value: $0.score < middle ? 1 : 0) } }
            return nights.count > 20
        },
        arrived: { model in model.output.insights.contains { $0.tagName == name } },
        words: [name])

    private static let id = "custom-00000000-0000-4000-8000-000000000098", name = "Zwirbelkur"
}
#endif
