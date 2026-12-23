import LichtstandAktionen
import LichtstandKit
import LichtstandUI
import SwiftUI

/// Verlauf von allem, was der Assistent oder eine verbundene KI geändert hat. Wartendes steht oben.
struct AenderungenView: View {
    private enum Filter: Hashable, CaseIterable {
        case all, waiting, assistant, ownAI
        var name: String {
            switch self { case .all: "Alle"; case .waiting: "Wartet"; case .assistant: "Assistent"; case .ownAI: "Eigene KI" }
        }
        func includes(_ record: ChangeRecord) -> Bool {
            switch self {
            case .all: true
            case .waiting: record.state == .waiting
            case .assistant: !record.source.isOwnAI
            case .ownAI: record.source.isOwnAI
            }
        }
    }

    @Environment(AppModel.self) private var model
    @State private var filter = Filter.all

    var body: some View {
        let records = model.data.changes
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                PageTitle("Änderungen", subtitle: records.isEmpty ? nil : "Rückgängig geht \(ChangeRecord.undoDays) Tage lang").padding(.bottom, Theme.Space.s)
                if records.isEmpty {
                    EmptyNote(symbol: "clock.arrow.circlepath", title: "Noch nichts geändert", text: "Hier steht alles, was der Assistent oder deine KI einträgt.")
                } else {
                    PillPicker(Filter.allCases, selection: $filter) { $0.name }
                    list(records.filter(filter.includes).sorted { $0.date > $1.date })
                }
            }
            .padding(Theme.Space.l)
        }
        .pageBackground(Theme.load, trailing: Theme.sleep)
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder private func list(_ records: [ChangeRecord]) -> some View {
        let waiting = records.filter { $0.state == .waiting }, days = Dictionary(grouping: records.filter { $0.state != .waiting }) { DayKey($0.date) }
        if records.isEmpty {
            EmptyNote(symbol: filter == .waiting ? "checkmark" : "line.3.horizontal.decrease", title: filter == .waiting ? "Nichts wartet auf dich" : "Nichts in dieser Auswahl",
                      text: filter == .waiting ? "Vorschläge zu Mahlzeiten und Plänen erscheinen hier, bevor sie gelten." : "Von hier kam noch keine Änderung.", actionTitle: "Alle zeigen") { filter = .all }
        }
        if !waiting.isEmpty {
            heading("Wartet auf dich")
            ForEach(waiting) { PlanVorschlag(record: $0) }
        }
        ForEach(days.keys.sorted(by: >), id: \.self) { day in
            heading(TrainingText.day(day))
            let rows = days[day] ?? []
            VStack(spacing: 0) {
                ForEach(rows) { record in
                    Aktionszeile(record: record).padding(.horizontal, Theme.Space.l).padding(.vertical, Theme.Space.m)
                    if record.id != rows.last?.id { Divider().overlay(Theme.line).padding(.leading, 68) }
                }
            }
            .padding(.vertical, Theme.Space.xs).glassCard(padding: 0)
        }
    }

    private func heading(_ text: String) -> some View {
        Text(text).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.textSoft).padding(.top, Theme.Space.m).accessibilityAddTraits(.isHeader)
    }
}
