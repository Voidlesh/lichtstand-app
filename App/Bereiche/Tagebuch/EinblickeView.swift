import LichtstandKit
import LichtstandUI
import SwiftUI

/// Zusammenhänge zwischen Tagebuch und Messwerten.
struct EinblickeView: View {
    @Environment(AppModel.self) private var model
    @State private var filter: JournalInsight.Outcome?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.l) {
                Text("Einblicke").font(.pageTitle).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
                Text("Hier steht, was bei dir zusammen auftritt. Das sind Zusammenhänge, keine bewiesenen Ursachen.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSoft)
                content
            }
            .padding(Theme.Space.l)
        }
        .nightBackground(Theme.sleep)
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder private var content: some View {
        switch model.phase {
        case .loading:
            ProgressView("Einblicke werden berechnet").frame(maxWidth: .infinity).padding(Theme.Space.xxl)
        case .failed(let message):
            EmptyNote(symbol: "exclamationmark.triangle", title: "Laden fehlgeschlagen", text: message, actionTitle: "Erneut versuchen") {
                Task { await model.refresh() }
            }
        case .ready:
            if model.needsHealthAccess {
                HealthZugriffHinweis(text: "Einblicke vergleichen dein Tagebuch mit Schlaf, Puls und Erholung. Dafür braucht Lichtstand Apple Health.")
            }
            if model.output.insights.isEmpty {
                EinblickeLeer()
            } else {
                filterMenu
                list
            }
        }
    }

    private var outcomes: [JournalInsight.Outcome] {
        JournalInsight.Outcome.allCases.filter { outcome in model.output.insights.contains { $0.outcome == outcome } }
    }

    private var filterMenu: some View {
        let current = filter.map(Self.name) ?? "Alle Ergebnisse"
        return Menu {
            Picker("Ergebnis", selection: $filter) {
                Text("Alle Ergebnisse").tag(JournalInsight.Outcome?.none)
                ForEach(outcomes, id: \.self) { outcome in
                    Text(Self.name(outcome)).tag(JournalInsight.Outcome?.some(outcome))
                }
            }
        } label: {
            MenueWert(text: current).frame(minHeight: 44).contentShape(.rect)
        }
        .accessibilityLabel("Ergebnis")
        .accessibilityValue(current)
    }

    private var shown: [JournalInsight] {
        model.output.insights
            .filter { filter == nil || $0.outcome == filter }
            .sorted { $0.certainty > $1.certainty }
    }

    @ViewBuilder private var list: some View {
        let items = shown
        if items.isEmpty {
            EmptyNote(symbol: "line.3.horizontal.decrease", title: "Nichts zu diesem Ergebnis",
                      text: "Für diese Auswahl gibt es gerade keinen Zusammenhang.", actionTitle: "Alle zeigen") { filter = nil }
        } else {
            section("Hilft dir", "arrow.up.heart", items.filter(\.isHelpful), color: Theme.good)
            section("Bremst dich", "tortoise", items.filter { !$0.isHelpful }, color: Theme.attention)
        }
    }

    @ViewBuilder private func section(_ title: String, _ symbol: String, _ items: [JournalInsight], color: Color) -> some View {
        if !items.isEmpty {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
                Image(systemName: symbol).font(.subheadline).foregroundStyle(color).accessibilityHidden(true)
                SectionHeader(title)
            }
            ForEach(Self.groups(items)) { group in
                EinblickKarte(group: group, tag: model.data.tags.first { $0.id == group.id }, color: color)
            }
        }
    }

    /// Fasst nach Tagebuch-Eintrag zusammen, ohne die Reihenfolge nach Sicherheit zu ändern.
    private static func groups(_ items: [JournalInsight]) -> [EinblickGruppe] {
        var result: [EinblickGruppe] = []
        for item in items {
            if let index = result.firstIndex(where: { $0.id == item.tagID }) { result[index].items.append(item) }
            else { result.append(EinblickGruppe(id: item.tagID, name: item.tagName, items: [item])) }
        }
        return result
    }

    static func name(_ outcome: JournalInsight.Outcome) -> String {
        switch outcome {
        case .recovery: "Erholung"
        case .sleep: "Schlaf"
        case .hrv: "HRV"
        case .restingHeartRate: "Puls im Schlaf"
        case .deepSleep: "Tiefschlaf"
        }
    }

    static func certainty(_ value: Double) -> String {
        if value >= 0.8 { return "ziemlich sicher" }
        if value >= 0.55 { return "wahrscheinlich" }
        return "erster Hinweis"
    }
}

private struct EinblickGruppe: Identifiable {
    let id: String, name: String
    var items: [JournalInsight]
}

/// Ein Tagebuch-Eintrag mit allen Werten, die sich mit ihm verändern.
private struct EinblickKarte: View {
    let group: EinblickGruppe
    let tag: JournalTag?
    let color: Color
    @ScaledMetric(relativeTo: .body) private var symbolWidth = 28.0

    /// Tage und Sicherheit, wenn sie für alle Zeilen gleich sind.
    private var sharedEvidence: String? {
        let all = Set(group.items.map(evidence))
        return all.count == 1 ? all.first : nil
    }

    var body: some View {
        let shared = sharedEvidence
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            HStack(spacing: Theme.Space.s) {
                if let tag { Image(systemName: tag.symbol).foregroundStyle(Theme.sleep).frame(minWidth: symbolWidth).accessibilityHidden(true) }
                Text(group.name).font(.headline).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
            }
            ForEach(group.items) { item in
                row(item, showsEvidence: shared == nil)
            }
            if let shared {
                Text(shared).font(.footnote).foregroundStyle(Theme.textFaint).accessibilityHidden(true)
            }
        }
        .glassCard()
    }

    private func row(_ item: JournalInsight, showsEvidence: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    name(item)
                    Spacer(minLength: Theme.Space.m)
                    change(item)
                }
                VStack(alignment: .leading, spacing: 2) {
                    name(item)
                    change(item)
                }
            }
            if showsEvidence { Text(evidence(item)).font(.footnote).foregroundStyle(Theme.textFaint) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(item.differenceText) \(evidence(item))")
    }

    private func name(_ item: JournalInsight) -> some View {
        Text(EinblickeView.name(item.outcome)).foregroundStyle(Theme.text)
    }

    private func change(_ item: JournalInsight) -> some View {
        Text(Self.change(item)).monospacedDigit().foregroundStyle(color)
    }

    private func evidence(_ item: JournalInsight) -> String {
        let isScale = tag?.input == .scale
        let days = isScale ? "\(item.daysWith) Tage mit hohem, \(item.daysWithout) mit niedrigem Wert" : "\(item.daysWith) Tage mit, \(item.daysWithout) ohne"
        return "\(days) · \(EinblickeView.certainty(item.certainty))"
    }

    /// Kurzform von `differenceText`, gleich gerundet wie dort.
    private static func change(_ item: JournalInsight) -> String {
        let amount = Format.number(abs(item.difference), digits: item.outcome == .restingHeartRate ? 1 : 0)
        let isMore = item.difference > 0
        switch item.outcome {
        case .recovery, .sleep: return "\(amount) \(amount == "1" ? "Punkt" : "Punkte") \(isMore ? "höher" : "niedriger")"
        case .hrv: return "\(amount) ms \(isMore ? "höher" : "niedriger")"
        case .restingHeartRate: return "\(amount) S/min \(isMore ? "höher" : "niedriger")"
        case .deepSleep: return "\(amount) Min. \(isMore ? "länger" : "kürzer")"
        }
    }
}

/// Zeigt, welche Ja/Nein-Einträge als Nächstes genug Tage haben.
private struct EinblickeLeer: View {
    @Environment(AppModel.self) private var model

    private struct Progress: Identifiable {
        let id: String
        let name: String
        let yes: Int
        let no: Int
        var missing: Int { max(0, 5 - yes) + max(0, 5 - no) }
    }

    private var closest: [Progress] {
        let journal = model.data.journal
        let all = model.data.tags.filter { $0.isActive && $0.input == .yesNo }.map { tag in
            let entries = journal.filter { $0.tagID == tag.id }
            let yes = entries.filter { $0.value > 0 }.count
            return Progress(id: tag.id, name: tag.name, yes: yes, no: entries.count - yes)
        }
        return Array(all.filter { $0.missing > 0 && $0.yes + $0.no > 0 }.sorted { $0.missing < $1.missing }.prefix(4))
    }

    var body: some View {
        let items = closest
        EmptyNote(symbol: "sparkles", title: "Noch keine Einblicke",
                  text: "Ein Eintrag braucht mindestens 5 Tage mit Ja und 5 Tage mit Nein, dazu Messwerte aus diesen Nächten.")
        if !items.isEmpty {
            SectionHeader("Kurz davor")
            VStack(alignment: .leading, spacing: Theme.Space.m) {
                ForEach(items) { item in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(item.name).foregroundStyle(Theme.text)
                        Text("Ja: \(min(item.yes, 5)) von 5 Tagen · Nein: \(min(item.no, 5)) von 5 Tagen")
                            .font(.footnote)
                            .foregroundStyle(Theme.textSoft)
                        LevelBar(value: Double(10 - item.missing) / 10, color: Theme.sleep)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .glassCard()
        }
    }
}
