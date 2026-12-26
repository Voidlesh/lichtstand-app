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
    @State private var doomed: Memory?

    private var book: MemoryBook { model.data.memories }
    private var isOn: Bool { model.data.settings.usesMemory }

    var body: some View {
        Form {
            Section {
                Toggle(ganz: "Gedächtnis nutzen", isOn: Binding(get: { isOn }, set: { on in model.update(\.settings, recompute: false) { $0.usesMemory = on } })).foregroundStyle(Theme.text)
            } footer: {
                if book.lines.isEmpty {
                    Text.ganz(isOn ? "Was sich der Assistent merkt oder du hier aufschreibst, kennt Claude in jedem neuen Gespräch. Zu Labor, Zyklus, Blutzucker, Blutdruck und Wecker merkt sich Lichtstand nichts, wenn es das erkennt."
                              : "Ausgeschaltet merkt sich der Assistent nichts Neues.")
                } else {
                    Text.ganz(isOn ? "Claude kennt diese Zeilen in jedem neuen Gespräch und kann sich Neues merken. Zu Labor, Zyklus, Blutzucker, Blutdruck und Wecker merkt sich Lichtstand nichts, wenn es das erkennt. Alles erkennt es nicht, lies deine Zeilen also durch."
                              : "Ausgeschaltet merkt sich der Assistent nichts Neues, und nichts davon geht mehr an Claude. Die Zeilen bleiben gespeichert. Gespräche, die sie schon kennen, kannst du nur noch lesen.")
                }
            }
            .listRowBackground(Theme.card)
            lines
            Section {
                Button { edited = Bearbeitet(memory: nil) } label: { FarbLabel("Zeile hinzufügen", "plus", Theme.accent) }.disabled(book.lines.count >= Memory.most).formularZeile()
                NavigationLink { GedaechtnisImport() } label: { FarbLabel("Text aus einer anderen KI", "doc.on.clipboard", Theme.sleep) }.formularZeile()
                if !book.lines.isEmpty {
                    Button { asksToDeleteAll = true } label: { FarbLabel("Alles löschen", "trash.fill", Theme.alert) }.formularZeile()
                        .rueckfrage("Alles Gemerkte löschen?", isPresented: $asksToDeleteAll) {
                            Button("Alles löschen", role: .destructive) { model.forgetAllMemories() }
                            Button("Abbrechen", role: .cancel) { asksToDeleteAll = false }
                        } message: { Text("Das lässt sich nicht rückgängig machen. Es verschwindet auch aus „Änderungen“.") }
                }
            } footer: {
                if !book.lines.isEmpty { Text.ganz("Was du löschst oder änderst, geht so nicht mehr an Claude. Gespräche, die es schon kennen, kannst du danach nur noch lesen.") }
            }
            .listRowBackground(Theme.card)
        }
        .unterLeisteAusblenden().lichtForm()
        .navigationTitle("Was ich mir merke").navigationBarTitleDisplayMode(.inline)
        .sheet(item: $edited) { ZeileBearbeiten(memory: $0.memory) }
        .rueckfrage("Zeile löschen?", isPresented: Binding(get: { doomed != nil }, set: { if !$0 { doomed = nil } }), presenting: doomed) { memory in
            Button("Löschen", role: .destructive) { model.forgetMemories([memory.number]) }
            Button("Abbrechen", role: .cancel) { doomed = nil }
        } message: { memory in Text("\(memory.quoted) lässt sich danach nicht zurückholen.") }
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
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            // Ohne die Rolle: Sonst verschwände die Zeile schon vor der Rückfrage.
                            Button("Löschen", systemImage: "trash") { doomed = memory }.tint(Theme.alert)
                        }
                }
            } header: { Text.ganz(book.lines.count == 1 ? "1 Zeile" : "\(book.lines.count) Zeilen") } footer: {
                if book.lines.count >= Memory.most { Text.ganz(Memory.Problem.full.text) }
            }
            .listRowBackground(Theme.card)
        }
    }

    private func row(_ memory: Memory) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text.ganz(memory.text).foregroundStyle(Theme.text)
            Text.ganz("\(memory.isOwn ? "Von dir" : "Vom Assistenten"), \(KoerperText.date(DayKey(memory.date)))").font(.footnote).foregroundStyle(Theme.textSoft)
            // Kann nur vorkommen, wenn eine neue Fassung mehr Wörter schützt.
            if PrivateWords.hide(memory: memory.text) { Text.ganz("Bleibt auf diesem iPhone, weil es um geschützte Werte geht.").font(.footnote).foregroundStyle(Theme.textSoft) }
        }
        .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, Theme.Space.xs).contentShape(.rect).accessibilityElement(children: .combine)
    }

    private struct Bearbeitet: Identifiable { let memory: Memory?; var id: Int { memory?.number ?? 0 } }
}

extension AppModel {
    /// Selbst gelöscht: Es verschwindet auch aus „Änderungen“, damit es nirgends stehen bleibt.
    func forgetMemories(_ numbers: Set<Int>) {
        update(\.memories, recompute: false) { book in for number in numbers { book.remove(number) } }
        updateChanges { $0.forget(memories: numbers) }
        removeCopies(of: ["memories", "changes"])      // der Text steht auch in „Änderungen“
    }

    /// Auch, was der Assistent schon vergessen hatte oder erst vorgeschlagen hat.
    func forgetAllMemories() {
        update(\.memories, recompute: false) { $0.removeAll() }
        updateChanges { $0.forgetAllMemories() }
        removeCopies(of: ["memories", "changes"])      // der Text steht auch in „Änderungen“
    }
}

/// Eine Zeile schreiben oder ändern.
private struct ZeileBearbeiten: View {
    let memory: Memory?
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var text: String
    @State private var problem: Memory.Problem?
    @State private var asksToDelete = false
    @FocusState private var isTyping: Bool

    init(memory: Memory?) { self.memory = memory; _text = State(initialValue: memory?.text ?? "") }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(leise: "Zum Beispiel: Ich trainiere am liebsten morgens.", text: $text, axis: .vertical).lineLimit(3...8).focused($isTyping).accessibilityLabel("Zeile").schreibzeileSichtbar(text)
                        .onChange(of: text) { problem = nil }
                        .tippZeile($isTyping)
                } footer: {
                    if let problem {
                        Label { Text.ganz(problem.text).foregroundStyle(Theme.text) } icon: { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.attention) }.labelStyle(ZeichenUeberText())
                    } else { Text.ganz("\(text.unicodeScalars.count) von \(Memory.longest) Zeichen") }
                }
                .listRowBackground(Theme.card)
                if let memory {
                    Button { asksToDelete = true } label: { FarbLabel("Zeile löschen", "trash.fill", Theme.alert) }.formularZeile().listRowBackground(Theme.card)
                        .confirmationDialog("Zeile löschen?", isPresented: $asksToDelete, titleVisibility: .visible) {
                            Button("Löschen", role: .destructive) { model.forgetMemories([memory.number]); dismiss() }
                        } message: { Text("Das lässt sich nicht rückgängig machen.") }
                }
            }
            .unterLeisteAusblenden().lichtForm()
            .navigationTitle(memory == nil ? "Neue Zeile" : "Zeile ändern").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Sichern", action: save) }
            }
            .onAppear { isTyping = memory == nil }
        }
        .blattHoehe([.medium, .large]).presentationDragIndicator(.visible)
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
struct GedaechtnisImport: View {
    @Environment(AppModel.self) private var model
    @Environment(AppRouter.self) private var router
    @State private var text: String
    @State private var showsAll = false
    @FocusState private var isTyping: Bool

    init(text: String = "") { _text = State(initialValue: text) }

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
                    TextField(leise: "Text hier einfügen", text: $text, axis: .vertical).lineLimit(6...12).focused($isTyping).accessibilityLabel("Text aus einer anderen KI").schreibzeileSichtbar(text).tippZeile($isTyping)
                } header: { Text.ganz("Was weiß die andere KI über dich?") } footer: { Text.ganz(note(found)) }
                .listRowBackground(Theme.card)
                if !found.kept.isEmpty { sent(found) }
                Section {
                    Button(ganz: "Vorschläge holen") { if let question = found.question { router.ask(question, inNewTalk: true) } }
                        .buttonStyle(.main).disabled(found.question == nil).listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
                } footer: { Text.ganz("Der Text geht in einem neuen Gespräch an Claude. Gemerkt wird erst, was du dort übernimmst.") }
            }
        }
        .unterLeisteAusblenden().lichtForm()
        .navigationTitle("Text einfügen").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            // Die Eingabetaste macht hier einen Absatz, und auf dem kleinen iPhone verdeckt die Tastatur „Vorschläge holen“. Oben wie in „Persönlichkeit“.
            if isTyping { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { isTyping = false } } }
        }
    }

    /// Genau der Text, der hinausgeht. Eine Wortliste findet nie alles, deshalb liest der Mensch ihn vorher.
    private func sent(_ found: MemoryImport) -> some View {
        Section {
            Text.ganz(showsAll ? found.kept : found.preview ?? found.kept).font(.subheadline).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("import-bereinigt")
            if found.preview != nil {
                Button(ganz: showsAll ? "Weniger zeigen" : "Ganzen Text zeigen") { showsAll.toggle() }.foregroundStyle(Theme.accent).formularZeile()
            }
        } header: { Text.ganz("Das geht an Claude") } footer: {
            Text.ganz("Erkennt Lichtstand etwas zu Labor, Zyklus, Blutzucker, Blutdruck oder Wecker, lässt es das und den Rest des Absatzes weg. Alles erkennt es nicht. Lies den Text durch und lösche oben, was nicht mitgehen soll.")
        }
        .listRowBackground(Theme.card)
    }

    private func note(_ found: MemoryImport) -> String {
        guard !text.isEmpty else { return "Bitte die andere KI zum Beispiel: „Schreib als Liste auf, was du über mich weißt.“ Füge ihre Antwort hier ein." }
        var parts: [String] = []
        if found.hidden > 0 { parts.append("\(found.hidden == 1 ? "1\u{A0}Stelle bleibt" : "\(found.hidden)\u{A0}Stellen bleiben") hier, weil es dort um geschützte Werte wie Labor, Zyklus oder Wecker geht.") }
        if found.isCut { parts.append("Der Text ist zu lang, nur der Anfang geht mit.") }
        return parts.isEmpty ? "\(found.kept.count) Zeichen gehen mit." : parts.joined(separator: " ")
    }
}
