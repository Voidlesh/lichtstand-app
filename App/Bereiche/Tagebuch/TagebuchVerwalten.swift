import LichtstandKit
import LichtstandUI
import SwiftUI

/// Einträge ein- und ausschalten, anheften, sortieren, anlegen und eigene löschen.
struct TagebuchVerwaltenView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var showNew = false
    @State private var pendingDelete: JournalTag?
    @State private var showsPeriods = false

    private var own: [JournalTag] { model.data.tags.filter(\.isCustom) }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(model.data.tags) { tag in
                        row(tag).deleteDisabled(!tag.isCustom)
                    }
                    .onMove { source, target in
                        model.update(\.tags, recompute: false) { $0.move(fromOffsets: source, toOffset: target) }
                    }
                    .onDelete { offsets in
                        if let index = offsets.first, model.data.tags.indices.contains(index) { pendingDelete = model.data.tags[index] }
                    }
                } footer: {
                    Text("Ziehe die Griffe, um die Reihenfolge zu ändern. Löschen kannst du nur eigene Einträge.")
                }
                .listRowBackground(Theme.card)
                Section {
                    Button("Eigenen Eintrag anlegen", systemImage: "plus") { showNew = true }
                }
                .listRowBackground(Theme.card)
                if !own.isEmpty {
                    Section {
                        ForEach(own) { tag in
                            if PrivateWords.hide(entryNamed: tag.name) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(tag.name).foregroundStyle(Theme.text)
                                    Text(FreigabeText.never).font(.footnote).foregroundStyle(Theme.textSoft)
                                }
                                .accessibilityElement(children: .combine)
                            } else {
                                Toggle(tag.name, isOn: shared(tag)).accessibilityLabel("\(tag.name) für KI freigeben")
                            }
                        }
                    } header: { Text("Für KI freigeben") } footer: { Text(FreigabeText.note) }
                    .listRowBackground(Theme.card)
                }
                Section {
                    Button("Zykluskalender", systemImage: "calendar") { showsPeriods = true }
                }
                .listRowBackground(Theme.card)
            }
            .lichtForm(Theme.accent)
            .environment(\.editMode, .constant(.active))
            .navigationTitle("Einträge verwalten")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { dismiss() } } }
            .sheet(isPresented: $showNew) { TagebuchNeuView() }
            .sheet(isPresented: $showsPeriods) { ZyklusBlatt() }
            .confirmationDialog("Eintrag löschen?", isPresented: deleteShown, titleVisibility: .visible, presenting: pendingDelete) { tag in
                Button("„\(tag.name)“ löschen", role: .destructive) { delete(tag) }
            } message: { _ in
                Text("Auch alle Antworten dazu werden gelöscht.")
            }
        }
    }

    private var deleteShown: Binding<Bool> {
        Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } })
    }

    private func row(_ tag: JournalTag) -> some View {
        HStack(spacing: Theme.Space.m) {
            Text(TagebuchEmoji.of(tag)).opacity(tag.isActive ? 1 : 0.45).accessibilityHidden(true)
            Text(tag.name).foregroundStyle(tag.isActive ? Theme.text : Theme.textFaint)
            Spacer(minLength: 0)
            Button {
                change(tag.id) { $0.isPinned.toggle() }
            } label: {
                Image(systemName: tag.isPinned ? "pin.fill" : "pin")
                    .foregroundStyle(tag.isPinned ? Theme.accent : Theme.textFaint)
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(tag.isPinned ? "\(tag.name) lösen" : "\(tag.name) anheften")
            Toggle("\(tag.name) anzeigen", isOn: active(tag)).labelsHidden()
        }
    }

    private func active(_ tag: JournalTag) -> Binding<Bool> {
        Binding(get: { tag.isActive }, set: { on in change(tag.id) { $0.isActive = on } })
    }

    private func shared(_ tag: JournalTag) -> Binding<Bool> {
        Binding(get: { tag.isShared }, set: { on in change(tag.id) { $0.isShared = on } })
    }

    private func change(_ id: String, _ edit: (inout JournalTag) -> Void) {
        model.update(\.tags, recompute: false) { list in
            if let index = list.firstIndex(where: { $0.id == id }) { edit(&list[index]) }
        }
    }

    private func delete(_ tag: JournalTag) {
        model.update(\.journal, recompute: false) { $0.removeAll { $0.tagID == tag.id } }
        model.update(\.tags) { $0.removeAll { $0.id == tag.id } }
        pendingDelete = nil
    }
}

private enum FreigabeText {
    static let note = "Nur freigegebene Einträge kann ein Sprachmodell lesen, auch das auf deinem iPhone. Sonst weiß es nicht, dass es sie gibt."
    static let never = "Solche Einträge gibt Lichtstand nie weiter."
}

private enum TagebuchArt: String, CaseIterable, Identifiable {
    case yesNo = "Ja / Nein", amount = "Menge", scale = "Skala 1–5"
    var id: String { rawValue }
}

/// Neuen Eintrag anlegen.
struct TagebuchNeuView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var symbol = "star"
    @State private var kind = TagebuchArt.yesNo
    @State private var unit = "Stück"
    @State private var stepText = "1"
    @State private var daypart = JournalTag.Daypart.day
    @State private var isShared = false

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var isPrivate: Bool { PrivateWords.hide(entryNamed: trimmedName) }
    private var step: Double? { TagebuchZahl.parse(stepText).flatMap { $0 > 0 ? $0 : nil } }
    private var isValid: Bool {
        !trimmedName.isEmpty && (kind != .amount || (step != nil && !unit.trimmingCharacters(in: .whitespaces).isEmpty))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Name") { TextField(leise: "zum Beispiel Sauna", text: $name) }.listRowBackground(Theme.card)
                Section("Zeichen") { symbolGrid }.listRowBackground(Theme.card)
                Section("Art") {
                    MenueFeld(title: "Art", selection: $kind, options: TagebuchArt.allCases.map { ($0, $0.rawValue) })
                    if kind == .amount {
                        HStack {
                            Text("Einheit")
                            TextField(leise: "Stück", text: $unit).multilineTextAlignment(.trailing)
                        }
                        .formularZeile()
                        TagebuchZahlFeld(title: "Schrittweite", unit: unit, text: $stepText)
                    }
                    MenueFeld(title: "Tageszeit", selection: $daypart, options: JournalTag.Daypart.allCases.map { ($0, $0.title) })
                }
                .listRowBackground(Theme.card)
                Section {
                    if isPrivate { Text(FreigabeText.never).foregroundStyle(Theme.textSoft) } else { Toggle("Für KI freigeben", isOn: $isShared) }
                } footer: { if !isPrivate { Text(FreigabeText.note) } }
                .listRowBackground(Theme.card)
            }
            .lichtForm(Theme.accent)
            .navigationTitle("Neuer Eintrag")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Anlegen") { create() }.disabled(!isValid) }
            }
        }
    }

    private var symbolGrid: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 48))], spacing: Theme.Space.s) {
            ForEach(TagebuchEmoji.choices, id: \.symbol) { item in
                let isOn = symbol == item.symbol
                Button {
                    symbol = item.symbol
                } label: {
                    Text(item.emoji).font(.title3)
                        .frame(width: 46, height: 46)
                        .background(isOn ? Theme.accent.opacity(0.35) : Theme.cardStrong, in: Circle())
                        .overlay { if isOn { Circle().strokeBorder(Theme.accent, lineWidth: 2) } }
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(item.name)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
    }

    private func create() {
        let input: JournalTag.Input
        switch kind {
        case .yesNo: input = .yesNo
        case .amount: input = .amount(unit: unit.trimmingCharacters(in: .whitespaces), step: step ?? 1)
        case .scale: input = .scale
        }
        var tag = JournalTag(id: "custom-\(UUID().uuidString)", name: trimmedName, symbol: symbol, input: input, daypart: daypart, isCustom: true)
        tag.isShared = isShared && !isPrivate
        model.update(\.tags, recompute: false) { $0.append(tag) }
        dismiss()
    }
}
