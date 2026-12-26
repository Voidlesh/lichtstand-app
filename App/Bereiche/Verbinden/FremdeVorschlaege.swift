import Foundation
import LichtstandAktionen
import LichtstandKit
import LichtstandUI
import SwiftUI

/// Was eine verbundene KI in einem Bereich ändern möchte. Eine Karte je KI und Bereich, egal wie viele Vorschläge warten.
struct Vorschlagsgruppe: Identifiable {
    let source: ChangeRecord.Source, area: ShareArea
    var records: [ChangeRecord]
    var id: String { "\(area.rawValue) \(sourceID)" }
    private var sourceID: String { if case .connection(let id, _) = source { id.uuidString } else { "" } }

    /// `areas`: nur diese Bereiche, `nil` heißt alle.
    @MainActor static func waiting(_ model: AppModel, in areas: [ShareArea]?) -> [Vorschlagsgruppe] {
        let log = model.data.changes
        var found: [Vorschlagsgruppe] = []
        for record in log where record.state == .waiting && record.outside != nil {
            guard let area = Inbox.area(of: record, in: log), areas?.contains(area) != false else { continue }
            if let i = found.firstIndex(where: { $0.area == area && $0.source.isSame(as: record.source) }) { found[i].records.append(record) }
            else { found.append(Vorschlagsgruppe(source: record.source, area: area, records: [record])) }
        }
        return found
    }

    /// Der Name des Dienstes kommt von Lichtstand, nie von der KI selbst.
    private var name: String { let name = records.first?.authorName ?? ""; return name.hasPrefix("Programm") ? "Ein \(name)" : name }

    var title: String {
        let actions = Set(records.map(\.actionID)), isOne = records.count == 1
        let wish = switch actions.count == 1 ? actions.first : nil {
        case "change_plan": isOne ? "deinen Plan ändern" : "deine Pläne ändern"
        case "create_plan": isOne ? "einen Plan anlegen" : "Pläne anlegen"
        case "set_plan_status": isOne ? "einen Plan starten oder anhalten" : "Pläne starten oder anhalten"
        case "save_routine": isOne ? "eine Routine sichern" : "Routinen sichern"
        case "log_meal": isOne ? "eine Mahlzeit eintragen" : "Mahlzeiten eintragen"
        case "undo_change": "etwas zurücknehmen"
        default: switch area { case .training: "dein Training ändern"; case .journal: "dein Journal ändern"; default: "etwas eintragen" }
        }
        return "\(name) möchte \(wish)"
    }

    /// „3 Einheiten“ bei einer Planänderung, sonst der Vorschlag selbst oder ihre Zahl.
    @MainActor func detail(_ model: AppModel) -> String {
        guard records.count == 1, let record = records.first else { return "\(records.count)\u{A0}Vorschläge" }
        guard let rows = model.actions.review(record)?.changes, !rows.isEmpty else { return record.summary }
        return rows.counted.replacingOccurrences(of: " ", with: "\u{A0}")
    }
}

/// Karten „Claude möchte deinen Plan ändern“, oben im betroffenen Bereich. Ohne Vorschlag bleibt der Platz leer.
struct FremdeKarten: View {
    @Environment(AppModel.self) private var model
    @Environment(AppRouter.self) private var router
    let areas: [ShareArea]
    @State private var opened: Vorschlagsgruppe?
    @State private var isOpen = false

    var body: some View {
        let groups = Vorschlagsgruppe.waiting(model, in: areas)
        // Auch leer da, bis das Blatt ganz zu ist: Sonst ginge es mit der letzten Karte zu, bevor man das Ergebnis sieht.
        if !groups.isEmpty || isOpen {
            VStack(spacing: Theme.Space.m) {
                ForEach(groups) { group in
                    Button { opened = group; isOpen = true } label: { Vorschlagszeile(group: group).glassCard(featured: true) }
                        .buttonStyle(.card).accessibilityHint("Zeigt, was sich ändern würde")
                }
            }
            .sheet(item: $opened, onDismiss: { isOpen = false; router.closed() }) { VorschlaegeBlatt(group: $0) }
            .onChange(of: router.next?.id) { _, next in if next != nil { opened = nil } }
        }
    }
}

/// Dieselben Karten als Zeilen einer Liste, für alle Bereiche.
struct FremdeZeilen: View {
    @Environment(AppModel.self) private var model
    @Binding var opened: Vorschlagsgruppe?

    var body: some View {
        ForEach(Vorschlagsgruppe.waiting(model, in: nil)) { group in
            Button { opened = group } label: { Vorschlagszeile(group: group) }
                .buttonStyle(.plain).accessibilityHint("Zeigt, was sich ändern würde")
        }
    }

    static func hasAny(_ model: AppModel) -> Bool { !Vorschlagsgruppe.waiting(model, in: nil).isEmpty }
}

private struct Vorschlagszeile: View {
    @Environment(AppModel.self) private var model
    let group: Vorschlagsgruppe

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Space.m) {
            if let first = group.records.first { Aktionssymbol(record: first) }
            VStack(alignment: .leading, spacing: 2) {
                Text.ganz(group.title).font(.headline).foregroundStyle(Theme.text)
                Text.ganz(group.detail(model)).font(.subheadline).foregroundStyle(Theme.textSoft)
                Text.ganz("Ansehen").font(.subheadline.weight(.semibold)).underline().foregroundStyle(Theme.text).padding(.top, Theme.Space.xs)
            }
            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(minHeight: 44).contentShape(.rect).accessibilityElement(children: .combine)
    }
}

/// Alle Vorschläge einer Karte. Was entschieden ist, bleibt bis zum Schließen als Zeile stehen, mit „Rückgängig“. Das Blatt ist so hoch wie sein Inhalt.
struct VorschlaegeBlatt: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    private let source: ChangeRecord.Source, area: ShareArea
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var shown: [UUID]
    @State private var contentHeight: CGFloat = 0
    @State private var headHeight: CGFloat = 0

    private var detents: Set<PresentationDetent> { typeSize.isAccessibilitySize ? [.large] : contentHeight > 0 ? [.height(contentHeight + headHeight)] : [.medium] }

    init(group: Vorschlagsgruppe) {
        source = group.source; area = group.area
        _shown = State(initialValue: group.records.map(\.id))
    }

    var body: some View {
        let waiting = Vorschlagsgruppe.waiting(model, in: [area]).first { $0.source.isSame(as: source) }?.records.map(\.id) ?? []
        let records = shown.compactMap { id in model.data.changes.first { $0.id == id } }
        NavigationStack {
            ScrollView {
                VStack(spacing: Theme.Space.l) {
                    ForEach(records) { record in
                        if record.state == .waiting { PlanVorschlag(record: record) } else { Aktionszeile(record: record).glassCard() }
                    }
                    if records.isEmpty { Text.ganz("Hier wartet nichts mehr auf dich.").foregroundStyle(Theme.textSoft).frame(maxWidth: .infinity) }
                    if waiting.isEmpty { Button("Fertig") { dismiss() }.buttonStyle(.main) }
                }
                .padding(Theme.Space.l)
                .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { contentHeight = $0 }
            }
            .onGeometryChange(for: CGFloat.self, of: { $0.safeAreaInsets.top }) { headHeight = $0 }
            .scrollBounceBehavior(.basedOnSize)
            .unterLeisteAusblenden().umbruchwache().pageBackground(Theme.load, trailing: Theme.sleep)
            .navigationTitle(records.count == 1 ? "Vorschlag" : "Vorschläge").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Schließen", systemImage: "xmark") { dismiss() } } }
        }
        .presentationDetents(detents)
        // Kommt etwas dazu, während das Blatt offen ist, steht es darunter.
        .onChange(of: waiting) { _, new in shown += new.filter { !shown.contains($0) } }
    }
}

/// Zeile unter einem Plan, den eine verbundene KI zuletzt geändert hat.
struct GeaendertVon: View {
    @Environment(AppModel.self) private var model
    let planID: UUID
    @State private var isBusy = false
    @State private var asksToReset = false
    @State private var problem: String?
    /// Kurz nach „Rückgängig“ steht hier „Zurückgenommen“. Sonst verschwände die Zeile ohne ein Wort.
    @State private var isUndone = false
    /// Die Seite „Änderungen“ dazu. Solange sie offen ist, bleibt diese Ansicht da, auch wenn dort jemand die Änderung zurücknimmt.
    @State private var opened: UUID?

    /// Nur die jüngste Änderung am Plan. Hat danach der Assistent etwas geändert, stünde hier sonst der Falsche.
    private var record: ChangeRecord? {
        let touching = model.data.changes.filter { record in
            record.state == .applied && record.target == nil && record.edits.contains { if case .plan(_, let plan?) = $0 { plan.id == planID } else { false } }
        }
        return touching.max { $0.date < $1.date }.flatMap { $0.source.isOwnAI && $0.canUndo(at: model.clock) ? $0 : nil }
    }

    var body: some View {
        // Kein leerer Platz ohne Änderung. Mit offener Meldung bleibt sie stehen, daran hängt die Meldung.
        if record != nil || problem != nil || isUndone || opened != nil { content }
    }

    private var content: some View {
        VStack(spacing: 0) {
            if isUndone {
                Label { Text.ganz("Zurückgenommen").foregroundStyle(Theme.text) } icon: { Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.good) }
                    .font(.footnote.weight(.medium)).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).padding(.horizontal, Theme.Space.xs)
                    .task { try? await Task.sleep(for: .seconds(4)); isUndone = false }
            } else if let record {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: Theme.Space.m) { origin(record).fixedSize(); Spacer(minLength: 0); undoButton(record).fixedSize() }
                    VStack(alignment: .leading, spacing: 0) { origin(record); undoButton(record) }.frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, Theme.Space.xs)
                .alert("Das hat sich danach geändert. Trotzdem zurücksetzen?", isPresented: $asksToReset) {
                    Button("Zurücksetzen", role: .destructive) { undo(record, force: true) }
                    Button("Abbrechen", role: .cancel) { asksToReset = false }
                } message: { Text.ganz("Alles, was danach geändert wurde, geht dabei verloren.") }
            }
        }
        .navigationDestination(item: $opened) { AenderungenView(unfolded: $0) }
        .alert("Das ging nicht", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK", role: .cancel) { problem = nil }
        } message: { Text.ganz(problem ?? "") }
    }

    private func origin(_ record: ChangeRecord) -> some View {
        Button { opened = record.id } label: {
            Text.ganz("\(isNew(record) ? "Angelegt" : "Geändert") von \(record.authorName), \(SyncText.moment(record.date, today: model.day))").font(.footnote.monospacedDigit()).underline().foregroundStyle(Theme.textSoft).multilineTextAlignment(.leading)
        }
        .buttonStyle(TextButtonStyle(alignment: .leading)).accessibilityHint("Zeigt, was genau geändert wurde")
    }

    private func isNew(_ record: ChangeRecord) -> Bool { record.edits.contains { if case .plan(nil, let plan?) = $0 { plan.id == planID } else { false } } }

    private func undoButton(_ record: ChangeRecord) -> some View {
        Button { undo(record, force: false) } label: { Text.ganz("Rückgängig").font(.footnote.weight(.semibold)).underline().foregroundStyle(isBusy ? Theme.textSoft : Theme.text) }
            .buttonStyle(TextButtonStyle(alignment: .trailing)).disabled(isBusy).accessibilityLabel("Rückgängig: \(record.summary)")
    }

    private func undo(_ record: ChangeRecord, force: Bool) {
        isBusy = true
        Task {
            defer { isBusy = false }
            switch await model.actions.undo(record.id, force: force) {
            case .done: isUndone = true; AccessibilityNotification.Announcement("Zurückgenommen").post()
            case .waiting: break
            case .changedSince: asksToReset = true
            case .failed(let text, _): problem = text
            }
        }
    }
}

/// „Darf ändern“: ein Schalter je Bereich, anfangs alle aus. Nur wo die KI auch lesen darf.
struct AendernSchalter: View {
    let areas: [ShareArea], writing: Set<ShareArea>
    let set: (ShareArea, Bool) -> Void

    var body: some View {
        ForEach(areas, id: \.self) { area in
            Toggle(isOn: Binding(get: { writing.contains(area) }, set: { set(area, $0) })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text.ganz(area.title).foregroundStyle(Theme.text).accessibilityLabel("\(area.title) ändern")
                    Text.ganz(Self.explanation(area)).font(.footnote).foregroundStyle(Theme.textSoft)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private static func explanation(_ area: ShareArea) -> String {
        switch area {
        case .training: "Trainings nachtragen, Routinen anlegen, Pläne vorschlagen"
        case .nutrition: "Getränke eintragen, Mahlzeiten vorschlagen"
        default: "Fragen im Journal beantworten"
        }
    }
}
