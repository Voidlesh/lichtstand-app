import LichtstandKit
import LichtstandUI
import SwiftUI

/// Übersicht aller Laborwerte mit dem letzten Stand je Wert.
struct LaborwerteView: View {
    private enum Filter: Hashable {
        case all, outside, group(LabMarker.Group)
        var name: String {
            switch self { case .all: "Alle"; case .outside: "Außerhalb"; case .group(let group): group.title }
        }
    }

    @Environment(AppModel.self) private var model
    @State private var filter = Filter.all
    @State private var enters = false

    var body: some View {
        let entries = model.labEntries
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                if entries.isEmpty {
                    EmptyNote(symbol: "testtube.2", title: "Noch keine Laborwerte",
                              text: "Trag die Zahlen aus deinem Befund ein. Lichtstand zeigt dir den Verlauf und ob ein Wert in dem Bereich liegt, den dein Labor angibt.",
                              actionTitle: "Befund eintragen") { enters = true }
                } else {
                    content(entries)
                }
                Text.ganz("Verglichen wird nur mit dem Bereich, den du aus deinem Befund einträgst. Lichtstand stellt keine Diagnose. Was ein Wert für dich bedeutet, sagt dir deine Ärztin oder dein Arzt.\n\nDeine Laborwerte liegen auf deinem iPhone und in dessen Sicherung. Die App gibt sie nicht an den Assistenten. Was du ihm selbst schreibst, wird gesendet.")
                    .font(.footnote).foregroundStyle(Theme.textFaint).fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, Theme.Space.xs).padding(.top, Theme.Space.s)
            }
            .padding(Theme.Space.l)
        }
        .pageBackground(Theme.accent)
        .navigationTitle("Laborwerte").navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Befund eintragen", systemImage: "plus") { enters = true } } }
        .sheet(isPresented: $enters) { LaborEintragView() }
    }

    @ViewBuilder private func content(_ entries: [LabEntry]) -> some View {
        let groups = LabMarker.Group.allCases.filter { group in entries.contains { $0.marker.group == group } }
        let filters: [Filter] = [.all, .outside] + groups.map(Filter.group)
        // Ein gelöschter Wert kann die gewählte Gruppe leeren.
        let chosen = filters.contains(filter) ? filter : .all
        BlutalterKarte()
        PillPicker(filters, selection: $filter) { $0.name }
        let shown = entries.filter { entry in
            switch chosen {
            case .all: true
            case .outside: entry.latest.position == .above || entry.latest.position == .below
            case .group(let group): entry.marker.group == group
            }
        }
        if chosen == .outside { outsideNote(LabHistory.summary(entries), total: entries.count) }
        ForEach(groups, id: \.self) { group in card(group, shown.filter { $0.marker.group == group }) }
        if model.phenoAge == PhenoAgeState.none {
            Text.ganz("Für das Alter aus Blutwerten braucht es neun bestimmte Werte aus derselben Blutabnahme.")
                .font(.footnote).foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, Theme.Space.xs).padding(.top, Theme.Space.s)
        }
    }

    /// Ein Haken steht nur, wenn wirklich jeder Wert verglichen wurde.
    @ViewBuilder private func outsideNote(_ summary: LabSummary, total: Int) -> some View {
        let missing = [summary.withoutRange > 0 ? "\(summary.withoutRange) von \(total) ohne Bereich" : nil,
                       summary.unclear > 0 ? "\(summary.unclear) nicht eindeutig" : nil].compactMap { $0 }
        if summary.allWithin {
            EmptyNote(symbol: "checkmark", title: "Kein Wert außerhalb", text: "Alle letzten Werte liegen in dem Bereich aus deinem Befund.")
        } else if summary.withoutRange == total {
            EmptyNote(symbol: "testtube.2", title: "Noch nichts zu vergleichen", text: "Zu keinem Wert ist ein Bereich eingetragen. Tipp einen Wert an und trag den Bereich aus dem Befund nach.")
        } else if summary.outside == 0 {
            EmptyNote(symbol: "testtube.2", title: "Nicht alles vergleichbar", text: "Kein verglichener Wert liegt außerhalb. \(missing.joined(separator: ", ")).")
        } else if !missing.isEmpty {
            Text.ganz("Nicht verglichen: \(missing.joined(separator: ", ")).").font(.footnote).foregroundStyle(Theme.textSoft)
                .padding(.horizontal, Theme.Space.xs)
        }
    }

    @ViewBuilder private func card(_ group: LabMarker.Group, _ entries: [LabEntry]) -> some View {
        if !entries.isEmpty {
            Text.ganz(group.title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.textSoft)
                .padding(.top, Theme.Space.s).accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) {
                ForEach(entries) { entry in
                    NavigationLink { LaborWertView(entry.id) } label: {
                        LaborZeile(name: entry.marker.name, result: entry.latest, code: entry.marker.printedCode,
                                   points: entry.points.map(\.value), band: entry.band, limits: entry.limits)
                    }
                    .buttonStyle(.card)
                    if entry.id != entries.last?.id { Divider().overlay(Theme.line).padding(.leading, Theme.Space.l) }
                }
            }
            .padding(.vertical, 6).glassCard(padding: 0)
        }
    }
}
