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
                Text("Verglichen wird nur mit dem Bereich, den du aus deinem Befund einträgst. Lichtstand stellt keine Diagnose. Was ein Wert für dich bedeutet, sagt dir deine Ärztin oder dein Arzt. Der Coach bekommt deine Laborwerte nicht.")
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
        if shown.isEmpty {
            EmptyNote(symbol: "checkmark", title: "Kein Wert außerhalb", text: "Kein letzter Wert liegt außerhalb des Bereichs aus deinem Befund.")
        }
        ForEach(groups, id: \.self) { group in card(group, shown.filter { $0.marker.group == group }) }
    }

    @ViewBuilder private func card(_ group: LabMarker.Group, _ entries: [LabEntry]) -> some View {
        if !entries.isEmpty {
            Text(group.title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.textSoft)
                .padding(.top, Theme.Space.s).accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) {
                ForEach(entries) { entry in
                    NavigationLink { LaborWertView(entry.id) } label: {
                        LaborZeile(name: entry.marker.name, result: entry.latest, points: entry.points.map(\.value), band: entry.band)
                    }
                    .buttonStyle(.card)
                    if entry.id != entries.last?.id { Divider().overlay(Theme.line).padding(.leading, Theme.Space.l) }
                }
            }
            .padding(.vertical, 6).glassCard(padding: 0)
        }
    }
}
