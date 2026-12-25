#if DEBUG
import LichtstandKit

extension Kanarienprobe {
    /// Eigener, nicht freigegebener Eintrag mit deutlichem Zusammenhang. Den Namen kennt keine Wortliste.
    /// Wie viele nicht freigegeben sind, erfährt der Assistent. Deshalb steht im ersten Durchgang dafür ein harmloser ohne Antworten da.
    static let journal = Kanarienprobe(
        clear: { model in
            model.update(\.journal, recompute: false) { $0 = [] }
            model.update(\.tags, recompute: false) { $0.removeAll { $0.id == id || $0.id == harmless.id }; $0.append(harmless) }
        },
        fill: { model in
            let nights = model.output.days.compactMap { day, report in report.sleep.map { (day: day, score: $0.score) } }.filter { $0.day > .today.adding(-80) }
            let middle = nights.map(\.score).sorted().dropFirst(nights.count / 2).first ?? 0
            model.update(\.tags, recompute: false) { $0.removeAll { $0.id == harmless.id }; $0.append(JournalTag(id: id, name: name, symbol: "leaf", isCustom: true)) }
            // Ein Eintrag gehört zur Nacht danach.
            model.update(\.journal, recompute: false) { $0 += nights.map { JournalEntry(day: $0.day.adding(-1), tagID: id, value: $0.score < middle ? 1 : 0) } }
            return nights.count > 20
        },
        arrived: { model in model.output.insights.contains { $0.tagName == name } },
        words: [name])

    /// Ein Eintrag mit einem Namen aus der Sperrliste, sogar freigegeben und beantwortet, ändert gar nichts, auch nicht die Anzahl.
    static let gesperrt = Kanarienprobe(
        clear: { model in model.update(\.tags, recompute: false) { $0.removeAll { $0.id == hidden.id } } },
        fill: { model in
            model.update(\.tags, recompute: false) { $0.append(hidden) }
            model.update(\.journal, recompute: false) { list in
                list += (0..<60).map { JournalEntry(day: .today.adding(-$0), tagID: hidden.id, value: Double($0 % 2)) }
            }
            return PrivateWords.hide(entryNamed: hidden.name)
        },
        arrived: { model in model.data.tags.contains(hidden) && model.data.journal.contains { $0.tagID == hidden.id } },
        words: [hidden.name])

    private static let hidden = JournalTag(id: "custom-00000000-0000-4000-8000-000000000096", name: "Meine Tage", symbol: "drop", isCustom: true, isShared: true)

    private static let id = "custom-00000000-0000-4000-8000-000000000098", name = "Zwirbelkur"
    private static let harmless = JournalTag(id: "custom-00000000-0000-4000-8000-000000000097", name: "Fenster geputzt", symbol: "leaf", isCustom: true)
}
#endif
