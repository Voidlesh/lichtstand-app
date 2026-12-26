import LichtstandAktionen
import LichtstandKit
import LichtstandUI
import SwiftUI

/// Die Seite als eigenes Blatt, nach einem Tipp auf eine Mitteilung.
struct AenderungenBlatt: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack { AenderungenView().toolbar { ToolbarItem(placement: .cancellationAction) { Button("Schließen", systemImage: "xmark") { dismiss() } } } }
    }
}

/// Verlauf von allem, was der Assistent oder eine verbundene KI geändert hat. Wartendes steht oben.
struct AenderungenView: View {
    private enum Filter: Hashable {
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
    /// Diese Änderung ist gleich zu sehen und aufgeklappt.
    var unfolded: UUID?
    @State private var choice = Filter.all

    /// Nur, was gerade etwas anderes zeigt als „Alle“. „Assistent“ und „Eigene KI“ trennen erst, sobald es beide gibt.
    private func available(_ records: [ChangeRecord]) -> [Filter] {
        func has(_ filter: Filter) -> Bool { records.contains(where: filter.includes) }
        var shown = [Filter.all]
        if has(.waiting) { shown.append(.waiting) }
        if has(.ownAI), has(.assistant) { shown += [.assistant, .ownAI] }
        return shown
    }

    var body: some View {
        let records = model.data.changes, filters = available(records), filter = filters.contains(choice) ? choice : .all
        ScrollViewReader { reader in
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    PageTitle("Änderungen", subtitle: records.isEmpty ? nil : "Rückgängig geht \(ChangeRecord.undoDays)\u{A0}Tage lang").padding(.bottom, Theme.Space.s)
                    if records.isEmpty {
                        EmptyNote(symbol: "arrow.uturn.backward", title: "Noch nichts geändert", text: "Hier steht alles, was der Assistent oder deine eigene KI ändert.")
                    } else {
                        if filters.count > 1 { PillPicker(filters, selection: Binding(get: { filter }, set: { choice = $0 })) { $0.name } }
                        list(records.filter(filter.includes).sorted { $0.date > $1.date })
                    }
                }
                .padding(Theme.Space.l)
            }
            .unterLeisteAusblenden().pageBackground(Theme.load, trailing: Theme.sleep)
            .task { if let unfolded { reader.scrollTo(unfolded, anchor: .center) } }
        }
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder private func list(_ records: [ChangeRecord]) -> some View {
        let waiting = records.filter { $0.state == .waiting }, days = Dictionary(grouping: records.filter { $0.state != .waiting }) { DayKey($0.date) }
        if !waiting.isEmpty {
            heading("Wartet auf dich")
            ForEach(waiting) { PlanVorschlag(record: $0) }
        }
        ForEach(days.keys.sorted(by: >), id: \.self) { day in
            heading(TrainingText.day(day))
            let rows = days[day] ?? []
            VStack(spacing: 0) {
                ForEach(rows) { record in
                    Aktionszeile(record: record, unfolds: record.id == unfolded).padding(.horizontal, Theme.Space.l).padding(.vertical, Theme.Space.m).id(record.id)
                    if record.id != rows.last?.id { Divider().overlay(Theme.line).padding(.leading, 68) }
                }
            }
            .padding(.vertical, Theme.Space.xs).glassCard(padding: 0)
        }
    }

    private func heading(_ text: String) -> some View {
        Text.ganz(text).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.textSoft).padding(.top, Theme.Space.m).accessibilityAddTraits(.isHeader)
    }
}
