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
        Picker("Ergebnis", selection: $filter) {
            Text("Alle Ergebnisse").tag(JournalInsight.Outcome?.none)
            ForEach(outcomes, id: \.self) { outcome in
                Text(Self.name(outcome)).tag(JournalInsight.Outcome?.some(outcome))
            }
        }
        .pickerStyle(.menu)
        .frame(minHeight: 44)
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
            SectionHeader(title)
            ForEach(items) { insight in
                card(insight, symbol: symbol, word: title, color: color)
            }
        }
    }

    private func card(_ insight: JournalInsight, symbol: String, word: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            HStack(alignment: .firstTextBaseline) {
                Text(insight.tagName).font(.headline).foregroundStyle(Theme.text)
                Spacer()
                Label(Self.name(insight.outcome), systemImage: symbol).font(.footnote).foregroundStyle(color)
            }
            Text(insight.differenceText).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true)
            Text("\(insight.daysWith) Tage mit, \(insight.daysWithout) ohne · \(Self.certainty(insight.certainty))")
                .font(.footnote)
                .foregroundStyle(Theme.textFaint)
        }
        .glassCard()
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(word): \(insight.tagName), \(Self.name(insight.outcome)). \(insight.differenceText). \(insight.daysWith) Tage mit, \(insight.daysWithout) ohne. \(Self.certainty(insight.certainty)).")
    }

    static func name(_ outcome: JournalInsight.Outcome) -> String {
        switch outcome {
        case .recovery: "Erholung"
        case .sleep: "Schlaf"
        case .hrv: "HRV"
        case .restingHeartRate: "Ruhepuls"
        case .deepSleep: "Tiefschlaf"
        }
    }

    static func certainty(_ value: Double) -> String {
        if value >= 0.8 { return "ziemlich sicher" }
        if value >= 0.55 { return "wahrscheinlich" }
        return "erster Hinweis"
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
