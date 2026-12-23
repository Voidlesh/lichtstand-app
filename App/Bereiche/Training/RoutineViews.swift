import LichtstandKit
import LichtstandUI
import SwiftUI

/// Alle Routinen: starten, anlegen, bearbeiten, duplizieren, löschen.
struct RoutinenView: View {
    @Environment(AppModel.self) private var model
    @Environment(TrainingAblauf.self) private var flow
    @State private var editing: Routine?
    @State private var toDelete: Routine?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                if model.data.routines.isEmpty {
                    EmptyNote(symbol: "list.bullet.rectangle", title: "Noch keine Routine", text: "Leg fest, welche Übungen zusammengehören. Danach startest du mit einem Tipp.",
                              actionTitle: "Routine anlegen") { editing = Routine(name: "") }
                }
                ForEach(model.data.routines) { routine in card(routine) }
            }
            .padding(Theme.Space.l)
        }
        .trainingScreen()
        .navigationTitle("Routinen").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) { Button { editing = Routine(name: "") } label: { Image(systemName: "plus") }.accessibilityLabel("Routine anlegen") }
        }
        .sheet(item: $editing) { routine in RoutineEditor(routine: routine) }
    }

    private func card(_ routine: Routine) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 14) {
                TrainingSymbol("figure.strengthtraining.traditional", color: Theme.strength, size: 44)
                VStack(alignment: .leading, spacing: 3) {
                    Text(routine.name).font(.headline).foregroundStyle(Theme.text)
                    Text(model.summary(of: routine)).font(.footnote).foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true)
                    if !routine.note.isEmpty { Text(routine.note).font(.footnote).foregroundStyle(Theme.textFaint) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Menu {
                    Button("Bearbeiten", systemImage: "pencil") { editing = routine }
                    Button("Duplizieren", systemImage: "plus.square.on.square") { duplicate(routine) }
                    Button("Löschen", systemImage: "trash", role: .destructive) { toDelete = routine }
                } label: { Image(systemName: "ellipsis").font(.body.weight(.semibold)).foregroundStyle(Theme.textSoft).frame(width: 44, height: 44).contentShape(.rect) }
                .accessibilityLabel("Optionen für \(routine.name)")
            }
            Button("Starten", systemImage: "play.fill") { flow.start(TrainingStart(title: routine.name, routineID: routine.id), model: model) }
                .buttonStyle(.trainingNebenBreit).accessibilityLabel("\(routine.name) starten")
        }
        .glassCard()
        .confirmationDialog("„\(routine.name)“ löschen?", isPresented: Binding(get: { toDelete?.id == routine.id }, set: { if !$0 { toDelete = nil } }), titleVisibility: .visible) {
            Button("Löschen", role: .destructive) { model.update(\.routines, recompute: false) { $0.removeAll { $0.id == routine.id } } }
        } message: { Text(deleteMessage(routine)) }
    }

    private func deleteMessage(_ routine: Routine) -> String {
        let isPlanned = model.data.plans.contains { plan in plan.status != .finished && plan.trainingUnits.contains { $0.routineID == routine.id } }
        return isPlanned ? "Ein Plan benutzt sie. Diese Einheiten starten danach ohne Übungen. Gespeicherte Trainings bleiben." : "Gespeicherte Trainings bleiben."
    }

    private func duplicate(_ routine: Routine) {
        var copy = routine
        copy.id = UUID(); copy.name = "\(routine.name) (Kopie)"
        for b in copy.blocks.indices {
            copy.blocks[b].id = UUID()
            for s in copy.blocks[b].sets.indices { copy.blocks[b].sets[s].id = UUID() }
        }
        model.update(\.routines, recompute: false) { list in
            let i = list.firstIndex { $0.id == routine.id } ?? list.count - 1
            list.insert(copy, at: min(i + 1, list.count))
        }
    }
}

extension AppModel {
    func summary(of routine: Routine) -> String {
        routine.blocks.isEmpty ? "Noch ohne Übungen" : routine.blocks.map { "\($0.sets.count) × \(exerciseName($0.exerciseID))" }.joined(separator: ", ")
    }
}

/// Routine anlegen oder bearbeiten. Arbeitet auf einer Kopie, gesichert wird erst mit „Sichern“.
struct RoutineEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    private let original: Routine
    @State private var draft: Routine
    @State private var sheet: KraftSheet?
    @State private var asksDiscard = false
    @FocusState private var focus: SatzFeld?

    init(routine: Routine) { original = routine; _draft = State(initialValue: routine) }

    private var cleanName: String { draft.name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            ScrollView { content.padding(Theme.Space.l) }
                .scrollDismissesKeyboard(.interactively)
                .trainingScreen()
                .navigationTitle(original.name.isEmpty ? "Neue Routine" : "Routine bearbeiten").navigationBarTitleDisplayMode(.inline)
                .toolbar { bar; keyboard }
        }
        .tint(Theme.accent)
        .interactiveDismissDisabled(draft != original)
        .sheet(item: $sheet) { sheet in sheetContent(sheet) }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: Theme.Space.m) {
                TextField("Name der Routine", text: $draft.name).font(.title3.weight(.semibold)).frame(minHeight: 44)
                Divider().overlay(Theme.line)
                TextField("Notiz", text: $draft.note, axis: .vertical).font(.subheadline).frame(minHeight: 44)
            }
            .foregroundStyle(Theme.text).glassCard()
            ForEach(Array(draft.blocks.enumerated()), id: \.element.id) { index, block in card(block, at: index) }
            if draft.blocks.isEmpty {
                EmptyNote(symbol: "dumbbell", title: "Noch keine Übung", text: "Wähle die Übungen aus. Sätze, Gewicht und Pause stellst du danach ein.",
                          actionTitle: "Übungen hinzufügen") { sheet = .add }
            } else {
                Button("Übung hinzufügen", systemImage: "plus") { sheet = .add }.buttonStyle(.trainingNebenBreit)
                Text("Beim Start stehen deine Werte vom letzten Mal drin. Die Zahlen hier gelten, solange es noch keine gibt.").font(.footnote).foregroundStyle(Theme.textSoft)
            }
        }
    }

    private func card(_ block: ExerciseBlock, at index: Int) -> some View {
        KraftBlockKarte(
            block: Binding(get: { draft.blocks.first { $0.id == block.id } ?? block },
                           set: { new in if let i = draft.blocks.firstIndex(where: { $0.id == block.id }) { draft.blocks[i] = new } }),
            exercise: model.exercise(block.exerciseID), last: [], isLive: false, position: index, count: draft.blocks.count, focus: $focus,
            perform: { perform($0, on: block) })
    }

    @ToolbarContentBuilder private var bar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("Abbrechen") { if draft == original { dismiss() } else { asksDiscard = true } }
                .confirmationDialog("Änderungen verwerfen?", isPresented: $asksDiscard, titleVisibility: .visible) {
                    Button("Verwerfen", role: .destructive) { dismiss() }
                }
        }
        ToolbarItem(placement: .confirmationAction) { Button("Sichern", action: save).disabled(cleanName.isEmpty || draft.blocks.isEmpty) }
    }

    private var focused: (block: ExerciseBlock, exercise: Exercise?)? {
        guard let focus, let block = draft.blocks.block(containing: focus.setID) else { return nil }
        return (block, model.exercise(block.exerciseID))
    }
    private var weightStep: Double { focused?.exercise?.trainingWeightStep ?? 2.5 }

    private var keyboard: some ToolbarContent {
        TrainingTastatur(field: focus, stepText: stepText, showsPlates: focus?.part == .weight && focused?.exercise?.equipment == .barbell,
                         step: { up in if let field = focus { draft.blocks.step(field, up: up, weightStep: weightStep) } },
                         plates: { openPlates() },
                         next: { focus = focus.flatMap { draft.blocks.field(after: $0) } },
                         done: { finishTyping() })
    }
    private var stepText: String {
        guard let focus, let block = focused?.block else { return "" }
        return TrainingSets.stepText(focus, block: block, weightStep: weightStep)
    }
    private func openPlates() {
        guard let field = focus, let set = draft.blocks.flatMap(\.sets).first(where: { $0.id == field.setID }) else { return }
        focus = nil; sheet = .plates(set.weightKg)
    }
    /// Schließt die Tastatur auch dann, wenn Name oder Notiz den Fokus haben.
    private func finishTyping() {
        focus = nil
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    private func perform(_ action: KraftAktion, on block: ExerciseBlock) {
        switch action {
        case .toggle: break // Haken gibt es nur im laufenden Training.
        case .addSet: draft.blocks.addSet(to: block.id, timed: TrainingSets.isTimed(block, model.exercise(block.exerciseID)))
        case .moveUp: draft.blocks.shift(block.id, by: -1)
        case .moveDown: draft.blocks.shift(block.id, by: 1)
        case .reorder: focus = nil; sheet = .reorder
        case .linkNext: draft.blocks.linkWithNext(block.id)
        case .unlink: draft.blocks.unlink(block.id)
        case .replace: sheet = .replace(block.id)
        case .remove: draft.blocks.removeBlock(block.id)
        case .detail: sheet = .detail(block.exerciseID)
        case .plates(let weight): focus = nil; sheet = .plates(weight)
        }
    }

    @ViewBuilder private func sheetContent(_ sheet: KraftSheet) -> some View {
        switch sheet {
        case .add, .finish:
            UebungsAuswahl(title: "Übungen hinzufügen", allowsMany: true) { list in draft.blocks.append(contentsOf: list.map { model.newBlock(for: $0) }) }
        case .replace(let id):
            UebungsAuswahl(title: "Übung ersetzen", allowsMany: false) { list in
                guard let exercise = list.first, let i = draft.blocks.firstIndex(where: { $0.id == id }) else { return }
                let group = draft.blocks[i].supersetGroup
                draft.blocks[i] = model.newBlock(for: exercise)
                draft.blocks[i].supersetGroup = group
            }
        case .detail(let id): UebungDetailSheet(exerciseID: id)
        case .plates(let weight): ScheibenRechner(weight: weight)
        case .reorder: TrainingReihenfolge(blocks: draft.blocks) { draft.blocks = $0 }
        }
    }

    private func save() {
        var routine = draft
        routine.name = cleanName
        model.update(\.routines, recompute: false) { list in
            if let i = list.firstIndex(where: { $0.id == routine.id }) { list[i] = routine } else { list.append(routine) }
        }
        dismiss()
    }
}
