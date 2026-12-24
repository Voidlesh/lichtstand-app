import Accessibility
import LichtstandAktionen
import LichtstandKit
import LichtstandUI
import SwiftUI

/// „Was ich mir merke“: alle Zeilen, die der Assistent über die Person kennt.
struct GedaechtnisView: View {
    @Environment(AppModel.self) private var model
    @State private var edited: Bearbeitet?
    @State private var asksToDeleteAll = false

    private var book: MemoryBook { model.data.memories }
    private var isOn: Bool { model.data.settings.usesMemory }

    var body: some View {
        Form {
            Section {
                Toggle("Gedächtnis nutzen", isOn: Binding(get: { isOn }, set: { on in model.update(\.settings, recompute: false) { $0.usesMemory = on } })).foregroundStyle(Theme.text)
            } footer: {
                Text(isOn ? "Claude kennt diese Zeilen in jedem neuen Gespräch und kann sich Neues merken. Labor, Zyklus, Blutzucker, Blutdruck und Wecker bleiben immer draußen."
                          : "Ausgeschaltet merkt sich der Assistent nichts Neues. Was hier steht, bleibt gespeichert, geht aber nicht mehr an Claude.")
            }
            .listRowBackground(Theme.card)
            lines
            Section {
                Button { edited = Bearbeitet(memory: nil) } label: { FarbLabel("Zeile hinzufügen", "plus", Theme.accent) }.disabled(book.lines.count >= Memory.most).formularZeile()
                NavigationLink { GedaechtnisImport() } label: { FarbLabel("Text aus einer anderen KI", "doc.on.clipboard", Theme.sleep) }.formularZeile()
                if !book.lines.isEmpty {
                    Button { asksToDeleteAll = true } label: { FarbLabel("Alles löschen", "trash.fill", Theme.alert) }.formularZeile()
                        .confirmationDialog("Alles Gemerkte löschen?", isPresented: $asksToDeleteAll, titleVisibility: .visible) {
                            Button("Alles löschen", role: .destructive) { forget(Set(book.lines.map(\.number))) }
                        } message: { Text("Das lässt sich nicht rückgängig machen.") }
                }
            } footer: { Text("Ein laufendes Gespräch kennt Gelöschtes noch. Das nächste kennt es nicht mehr.") }
            .listRowBackground(Theme.card)
        }
        .lichtForm()
        .navigationTitle("Was ich mir merke").navigationBarTitleDisplayMode(.inline)
        .sheet(item: $edited) { ZeileBearbeiten(memory: $0.memory) }
    }

    @ViewBuilder private var lines: some View {
        if book.lines.isEmpty {
            Section {
                EmptyNote(symbol: "brain.head.profile", title: "Noch nichts gemerkt", text: "Sag dem Assistenten zum Beispiel: „Merk dir, dass ich morgens trainiere.“ Oder schreib hier selbst eine Zeile.")
                    .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
            }
        } else {
            Section {
                ForEach(book.lines.reversed()) { memory in
                    Button { edited = Bearbeitet(memory: memory) } label: { row(memory) }.buttonStyle(.plain).formularZeile().accessibilityHint("Öffnet die Zeile zum Bearbeiten")
                        .swipeActions(edge: .trailing) { Button("Löschen", systemImage: "trash", role: .destructive) { forget([memory.number]) } }
                }
            } header: { Text(book.lines.count == 1 ? "1 Zeile" : "\(book.lines.count) Zeilen") } footer: {
                if book.lines.count >= Memory.most { Text(Memory.Problem.full.text) }
            }
            .listRowBackground(Theme.card)
        }
    }

    private func row(_ memory: Memory) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(memory.text).foregroundStyle(Theme.text)
            Text("\(memory.isOwn ? "Von dir" : "Vom Assistenten"), \(KoerperText.date(DayKey(memory.date)))").font(.footnote).foregroundStyle(Theme.textSoft)
            // Kann nur vorkommen, wenn eine neue Fassung mehr Wörter schützt.
            if PrivateWords.hide(memory: memory.text) { Text("Bleibt auf diesem iPhone, weil es um geschützte Werte geht.").font(.footnote).foregroundStyle(Theme.textSoft) }
        }
        .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, Theme.Space.xs).contentShape(.rect).accessibilityElement(children: .combine)
    }

    private func forget(_ numbers: Set<Int>) { model.forgetMemories(numbers) }

    private struct Bearbeitet: Identifiable { let memory: Memory?; var id: Int { memory?.number ?? 0 } }
}

extension AppModel {
    /// Selbst gelöscht: Es verschwindet auch aus „Änderungen“, damit es nirgends stehen bleibt.
    func forgetMemories(_ numbers: Set<Int>) {
        update(\.memories, recompute: false) { book in for number in numbers { book.remove(number) } }
        updateChanges { $0.forget(memories: numbers) }
    }
}

/// Eine Zeile schreiben oder ändern.
private struct ZeileBearbeiten: View {
    let memory: Memory?
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var text: String
    @State private var problem: Memory.Problem?
    @FocusState private var isTyping: Bool

    init(memory: Memory?) { self.memory = memory; _text = State(initialValue: memory?.text ?? "") }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(leise: "Zum Beispiel: Ich trainiere am liebsten morgens.", text: $text, axis: .vertical).lineLimit(3...8).focused($isTyping).accessibilityLabel("Zeile")
                        .onChange(of: text) { problem = nil }
                } footer: {
                    if let problem {
                        Label { Text(problem.text).foregroundStyle(Theme.text) } icon: { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.attention) }
                    } else { Text("\(text.unicodeScalars.count) von \(Memory.longest) Zeichen") }
                }
                .listRowBackground(Theme.card)
                if let memory {
                    Button { model.forgetMemories([memory.number]); dismiss() } label: { FarbLabel("Zeile löschen", "trash.fill", Theme.alert) }.formularZeile().listRowBackground(Theme.card)
                }
            }
            .lichtForm()
            .navigationTitle(memory == nil ? "Neue Zeile" : "Zeile ändern").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Sichern", action: save) }
            }
            .onAppear { isTyping = memory == nil }
        }
        .presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
    }

    private func save() {
        let new = text, now = Date(), book = model.data.memories
        do throws(Memory.Problem) { _ = try book.checked(new, replacing: memory?.number) } catch {
            problem = error
            AccessibilityNotification.Announcement(error.text).post()
            return
        }
        // Eben geprüft, scheitern kann es nicht mehr.
        model.update(\.memories, recompute: false) { book in
            if let memory { try? book.change(memory.number, to: new, at: now) } else { _ = try? book.add(new, at: now, isOwn: true) }
        }
        dismiss()
    }
}

/// Text aus einer anderen KI einfügen. Der Assistent schlägt daraus Zeilen vor, übernommen wird im Gespräch.
private struct GedaechtnisImport: View {
    @Environment(AppModel.self) private var model
    @Environment(AppRouter.self) private var router
    @State private var text = ""

    var body: some View {
        let found = MemoryImport(text)
        Form {
            if model.coach != .claude {
                EmptyNote(symbol: "sparkles", title: "Dafür brauchst du Claude", text: "Zeilen aus einem Text heraussuchen kann nur Claude. Wähle es unter „Assistent“ aus oder schreib die Zeilen selbst.")
                    .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
            } else if !model.data.settings.usesMemory {
                EmptyNote(symbol: "brain.head.profile", title: "Das Gedächtnis ist aus", text: "Schalte es eine Seite zurück ein, dann kann der Assistent sich etwas merken.")
                    .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
            } else {
                Section {
                    TextField(leise: "Text hier einfügen", text: $text, axis: .vertical).lineLimit(6...12).accessibilityLabel("Text aus einer anderen KI")
                } header: { Text("Was weiß sie über dich?") } footer: { Text(note(found)) }
                .listRowBackground(Theme.card)
                Section {
                    Button("Vorschläge holen") { if let question = found.question { router.ask(question, inNewTalk: true) } }
                        .buttonStyle(.main).disabled(found.question == nil).listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
                } footer: { Text("Der Text geht in einem neuen Gespräch an Claude. Gemerkt wird erst, was du dort übernimmst.") }
            }
        }
        .lichtForm()
        .navigationTitle("Text einfügen").navigationBarTitleDisplayMode(.inline)
    }

    private func note(_ found: MemoryImport) -> String {
        guard !text.isEmpty else { return "Bitte die andere KI zum Beispiel: „Schreib als Liste auf, was du über mich weißt.“ Füge ihre Antwort hier ein." }
        var parts: [String] = []
        if found.hidden > 0 { parts.append("\(found.hidden == 1 ? "1 Stelle bleibt" : "\(found.hidden) Stellen bleiben") hier, weil es um geschützte Werte wie Labor, Zyklus oder Wecker geht.") }
        if found.isCut { parts.append("Der Text ist zu lang, nur der Anfang geht mit.") }
        return parts.isEmpty ? "\(found.kept.count) Zeichen gehen mit." : parts.joined(separator: " ")
    }
}
