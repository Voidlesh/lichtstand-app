import LichtstandKit
import LichtstandUI
import SwiftUI

/// Die Karte eines Tages: Zyklustag und die Kacheln zum Eintragen. Steht auch im Blatt des Journals.
struct ZyklusAuswahl: View {
    let day: DayKey
    @Environment(AppModel.self) private var model

    var body: some View {
        let report = model.cycle.report, mark = report?.marks[day]
        let isForeign = report?.foreignOnly.contains(day) ?? false
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            VStack(alignment: .leading, spacing: 2) {
                Text(day == .today ? "Heute" : TagebuchDatum.long(day)).font(.headline).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
                if let line = report.flatMap({ ZyklusText.dayLine($0, day) }) {
                    Text(line).font(.subheadline).foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true)
                }
            }
            TagebuchRaster(columns: 3) {
                ForEach([CycleMark.light, .medium, .heavy, .unspecified, .spotting], id: \.self) { choice in
                    tile(ZyklusText.title(choice), symbol: ZyklusText.symbol(choice), isChosen: mark == choice) { enter(choice) }
                }
                tile("Löschen", symbol: "trash", isChosen: false) { enter(nil) }
                    .disabled(mark == nil || isForeign).opacity(mark == nil || isForeign ? 0.45 : 1)
            }
            if isForeign {
                Text(ZyklusText.foreign).font(.footnote).foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true)
            }
        }
        .glassCard()
        .sensoryFeedback(.selection, trigger: mark)
    }

    private func enter(_ mark: CycleMark?) {
        Task { await model.enterCycle(mark, on: day) }
    }

    private func tile(_ title: String, symbol: String, isChosen: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            TagebuchKachel(title, symbol: symbol, color: Theme.food)
                .overlay { if isChosen { RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Theme.food, lineWidth: 2) } }
        }
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

/// Wo der Zyklus steht. Reine Ansicht: Der Bericht kommt von außen.
struct ZyklusStandKarte: View {
    let report: CycleReport

    var body: some View {
        let words = ZyklusText.state(report)
        if report.state == .empty {
            EmptyNote(symbol: "calendar", title: words.title, text: words.text)
        } else {
            // Ring daneben als Auflage: In einem `HStack` maß SwiftUI die Höhe zu knapp und kürzte den Text mit „…“.
            VStack(alignment: .leading, spacing: Theme.Space.xs) {
                Text(words.title).font(.headline).foregroundStyle(Theme.text)
                Text(words.text).font(.subheadline).foregroundStyle(Theme.textSoft)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, minHeight: 56, alignment: .topLeading)
            .padding(.leading, 71)
            .overlay(alignment: .topLeading) { IconRing("calendar", color: Theme.food, fraction: fraction).frame(width: 56, height: 56) }
            .glassCard()
            .accessibilityElement(children: .combine)
        }
    }

    /// Anteil des Zyklustags an der geschätzten Länge. Ohne Schätzung bleibt der Ring leer.
    private var fraction: Double {
        guard let length = report.estimate?.length, let day = report.cycleDay(report.today) else { return 0 }
        return min(Double(day) / Double(max(length, 1)), 1)
    }
}

/// Eigene Werte: zweite gegenüber erster Hälfte.
struct ZyklusVergleich: View {
    let comparison: [CycleReport.Comparison]

    var body: some View {
        SectionHeader("Deine Werte im Zyklus")
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            ForEach(comparison) { item in
                ValueLine(ZyklusText.name(item.kind), ZyklusText.difference(item.difference, item.kind))
            }
            Text(footer).font(.footnote).foregroundStyle(Theme.textFaint).fixedSize(horizontal: false, vertical: true)
        }
        .font(.subheadline)
        .glassCard()
    }

    private var footer: String {
        let counts = comparison.map(\.cycles), most = counts.max() ?? 0
        return "Zweite Zyklushälfte gegenüber der ersten, Schnitt aus \(counts.min() == most ? "\(most)" : "bis zu \(most)") Zyklen."
    }
}

/// Die letzten Zyklen, neueste zuerst.
struct ZyklusVerlauf: View {
    let report: CycleReport

    private var shown: [CycleReport.Cycle] { Array(report.cycles.suffix(12).reversed()) }

    var body: some View {
        if !report.cycles.isEmpty {
            SectionHeader("Letzte Zyklen")
            let longest = max(shown.compactMap(\.length).max() ?? 1, 1)
            ForEach(shown) { cycle in row(cycle, longest: longest) }
        }
    }

    private func row(_ cycle: CycleReport.Cycle, longest: Int) -> some View {
        let day = report.today.days(since: cycle.start) + 1
        return VStack(alignment: .leading, spacing: 6) {
            if let length = cycle.length {
                Text("\(KoerperText.date(cycle.start)) bis \(KoerperText.date(cycle.start.adding(length - 1)))").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text)
                Text("\(length) Tage, Periode \(cycle.periodDays) \(cycle.periodDays == 1 ? "Tag" : "Tage")").font(.footnote).foregroundStyle(Theme.textSoft)
                LevelBar(value: Double(length) / Double(longest), color: cycle.use == .counted ? Theme.food : Theme.textFaint)
            } else {
                Text("seit \(KoerperText.date(cycle.start))").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text)
                Text("Tag \(day)").font(.footnote).foregroundStyle(Theme.textSoft)
                LevelBar(value: Double(day) / Double(longest), color: Theme.food)
            }
            if let note = note(cycle.use) { Text(note).font(.footnote).foregroundStyle(Theme.textFaint) }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, Theme.Space.s)
        .rowCard()
        .accessibilityElement(children: .combine)
    }

    private func note(_ use: CycleReport.Use) -> String? {
        switch use {
        case .gap: "Zählt nicht mit, vielleicht fehlt ein Eintrag"
        case .tooLong: "Zählt nicht mit, länger als 60 Tage"
        case .paused: "Zählt nicht mit, Pause"
        case .counted, .older, .running: nil
        }
    }
}
