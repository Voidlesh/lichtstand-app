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
                Text.ganz(day == model.day ? "Heute" : TagebuchDatum.long(day)).font(.headline).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
                if let line = report.flatMap({ ZyklusText.dayLine($0, day) }) {
                    Text.ganz(line).font(.subheadline).foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true)
                }
            }
            Text.ganz("Blutung eintragen").font(.footnote.weight(.semibold)).foregroundStyle(Theme.textFaint)
            TagebuchRaster(columns: 3) {
                ForEach([CycleMark.light, .medium, .heavy, .unspecified, .spotting], id: \.self) { choice in
                    tile(ZyklusText.title(choice), symbol: ZyklusText.symbol(choice), isChosen: mark == choice) { enter(choice) }
                }
                tile("Löschen", symbol: "trash", isChosen: false) { enter(nil) }
                    .disabled(mark == nil || isForeign).opacity(mark == nil || isForeign ? 0.45 : 1)
            }
            if isForeign {
                Text.ganz(ZyklusText.foreign).font(.footnote).foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true)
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
            TagebuchKachel(title, symbol: symbol, color: Theme.food, alignment: .top)
                .overlay { if isChosen { RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Theme.food, lineWidth: 2) } }
        }
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

/// Wo der Zyklus steht. Reine Ansicht: Der Bericht kommt von außen.
struct ZyklusStandKarte: View {
    let report: CycleReport
    var needsAccess = false
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let words = ZyklusText.state(report, needsAccess: needsAccess)
        if report.state == .empty {
            // Ohne Zeichen und linksbündig: So ist die Anleitung schon beim Öffnen unter dem Kalender zu lesen.
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                Text.ganz(words.title).font(.headline).foregroundStyle(Theme.text)
                Text.ganz(words.text).font(.subheadline).foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true)
            }
            .glassCard()
            .accessibilityElement(children: .combine)
        } else {
            // Der Text steht unter Ring und Titel: Daneben maß SwiftUI die Höhe zu knapp und kürzte mit „…“.
            // Bei sehr großer Schrift steht auch der Titel unter dem Ring.
            let header = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Space.s)) : AnyLayout(HStackLayout(spacing: 15))
            VStack(alignment: .leading, spacing: Theme.Space.m) {
                header {
                    IconRing("calendar", color: Theme.food, fraction: fraction).frame(width: 56, height: 56)
                    Text.ganz(words.title).font(.headline).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true)
                }
                Text.ganz(words.text).font(.subheadline).foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true)
            }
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
            Text.ganz(footer).font(.footnote).foregroundStyle(Theme.textFaint).fixedSize(horizontal: false, vertical: true)
        }
        .font(.subheadline)
        .glassCard()
    }

    private var footer: String {
        let counts = comparison.map(\.cycles), most = counts.max() ?? 0
        return "Zweite Zyklushälfte gegenüber der ersten, Schnitt aus \(counts.min() == most ? "\(most)" : "bis zu \(most)") Zyklen."
    }
}

/// Die letzten Zyklen, neueste zuerst. Im Balken ist der Anteil der Periode kräftig.
struct ZyklusVerlauf: View {
    let report: CycleReport

    private var shown: [CycleReport.Cycle] { Array(report.cycles.suffix(12).reversed()) }

    var body: some View {
        if !report.cycles.isEmpty {
            SectionHeader("Letzte Zyklen")
            let longest = max(shown.compactMap(\.length).max() ?? 1, 1)
            VStack(alignment: .leading, spacing: Theme.Space.l) {
                ForEach(shown) { cycle in row(cycle, longest: longest) }
            }
            .glassCard()
        }
    }

    private func row(_ cycle: CycleReport.Cycle, longest: Int) -> some View {
        let day = report.today.days(since: cycle.start) + 1
        return VStack(alignment: .leading, spacing: 6) {
            if let length = cycle.length {
                Text.ganz("\(ZyklusText.date(cycle.start)) bis \(ZyklusText.date(cycle.start.adding(length - 1)))").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text)
                Text.ganz("\(length) Tage, Periode \(cycle.periodDays) \(cycle.periodDays == 1 ? "Tag" : "Tage")").font(.footnote).foregroundStyle(Theme.textSoft)
                bar(length, period: cycle.periodDays, longest: longest, color: cycle.use == .counted ? Theme.food : Theme.textFaint)
            } else {
                Text.ganz("Seit \(ZyklusText.date(cycle.start))").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text)
                Text.ganz("Tag \(day)").font(.footnote).foregroundStyle(Theme.textSoft)
                bar(day, period: cycle.periodDays, longest: longest, color: Theme.food)
            }
            if let note = note(cycle.use) { Text.ganz(note).font(.footnote).foregroundStyle(Theme.textFaint) }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func bar(_ length: Int, period: Int, longest: Int, color: Color) -> some View {
        LevelBar(value: Double(length) / Double(longest), color: color.opacity(0.4))
            .overlay(alignment: .leading) {
                GeometryReader { space in Capsule().fill(color).frame(width: space.size.width * min(Double(period) / Double(longest), 1)) }
            }
            .accessibilityHidden(true)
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
