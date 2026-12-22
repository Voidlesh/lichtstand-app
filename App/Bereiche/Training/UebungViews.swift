import LichtstandKit
import LichtstandUI
import SwiftUI

/// Übungen suchen, filtern und auswählen. Als Sheet mit eigenem NavigationStack.
struct UebungsAuswahl: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let title: String, allowsMany: Bool, choose: ([Exercise]) -> Void
    @State private var query = ""
    @State private var muscle: Muscle?
    @State private var equipment: Equipment?
    @State private var chosen: [String] = []
    @State private var createsOwn = false

    private var isFiltered: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty || muscle != nil || equipment != nil }

    private var matches: [Exercise] {
        let words = query.split(separator: " ").map(String.init)
        return model.exercises.filter { exercise in
            if let muscle, !exercise.primary.contains(muscle), !exercise.secondary.contains(muscle) { return false }
            if let equipment, exercise.equipment != equipment { return false }
            let text = ([exercise.name] + exercise.primary.map(\.name)).joined(separator: " ")
            return words.allSatisfy { text.localizedStandardContains($0) }
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private var recent: [Exercise] {
        var seen = Set<String>()
        let ids = model.finishedSessions.sorted { $0.start > $1.start }.prefix(12).flatMap(\.blocks).map(\.exerciseID).filter { seen.insert($0).inserted }
        return ids.prefix(8).compactMap { model.exercise($0) }
    }

    var body: some View {
        NavigationStack {
            List {
                filters.listRowBackground(Color.clear).listRowInsets(EdgeInsets()).listRowSeparator(.hidden)
                if !isFiltered, !recent.isEmpty {
                    Section("Zuletzt benutzt") { ForEach(recent) { exercise in row(exercise) } }
                }
                Section(isFiltered ? "Treffer" : "Alle Übungen") {
                    ForEach(matches) { exercise in row(exercise) }
                    if matches.isEmpty { nothingFound }
                }
            }
            .scrollContentBackground(.hidden)
            .trainingScreen()
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Übung oder Muskel")
            .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
            .toolbar { bar }
            .navigationDestination(isPresented: $createsOwn) {
                EigeneUebungView(name: query, muscle: muscle, equipment: equipment) { exercise in
                    if allowsMany { chosen.append(exercise.id) } else { choose([exercise]); dismiss() }
                }
            }
        }
        .tint(Theme.load)
    }

    @ToolbarContentBuilder private var bar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
        ToolbarItem(placement: .primaryAction) {
            Button { createsOwn = true } label: { Image(systemName: "plus") }.accessibilityLabel("Eigene Übung anlegen")
        }
        if allowsMany, !chosen.isEmpty {
            ToolbarItem(placement: .confirmationAction) { Button("\(chosen.count) hinzufügen") { choose(chosen.compactMap { model.exercise($0) }); dismiss() } }
        }
    }

    private var filters: some View {
        HStack(spacing: Theme.Space.s) {
            Menu {
                Picker("Muskel", selection: $muscle) {
                    Text("Alle Muskeln").tag(Muscle?.none)
                    ForEach(Muscle.allCases) { item in Text(item.name).tag(Muscle?.some(item)) }
                }
            } label: { Label(muscle?.name ?? "Muskel", systemImage: "line.3.horizontal.decrease").frame(minHeight: 32) }
            Menu {
                Picker("Gerät", selection: $equipment) {
                    Text("Alle Geräte").tag(Equipment?.none)
                    ForEach(Equipment.allCases, id: \.self) { item in Text(item.name).tag(Equipment?.some(item)) }
                }
            } label: { Label(equipment?.name ?? "Gerät", systemImage: "dumbbell").frame(minHeight: 32) }
            Spacer()
        }
        .buttonStyle(.glass).padding(.vertical, Theme.Space.xs)
    }

    private var nothingFound: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            Text("Keine passende Übung gefunden.").foregroundStyle(Theme.text)
            Button("Eigene Übung anlegen") { createsOwn = true }.buttonStyle(.glass).controlSize(.large)
        }
        .padding(.vertical, Theme.Space.s).listRowBackground(Theme.card)
    }

    private func row(_ exercise: Exercise) -> some View {
        let isOn = chosen.contains(exercise.id)
        return HStack {
            Button { pick(exercise) } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(exercise.name).foregroundStyle(Theme.text)
                        Text((exercise.primary.map(\.name) + [exercise.equipment.name]).joined(separator: " · ")).font(.footnote).foregroundStyle(Theme.textSoft)
                    }
                    Spacer()
                    if isOn { Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.load) }
                }
                .frame(minHeight: 44).contentShape(.rect)
            }
            .buttonStyle(.plain).accessibilityAddTraits(isOn ? .isSelected : [])
            NavigationLink { UebungDetailView(exerciseID: exercise.id) } label: { EmptyView() }
                .frame(width: 44).accessibilityLabel("Ausführung und Verlauf von \(exercise.name)")
        }
        .listRowBackground(Theme.card)
    }

    private func pick(_ exercise: Exercise) {
        guard allowsMany else { choose([exercise]); dismiss(); return }
        if let i = chosen.firstIndex(of: exercise.id) { chosen.remove(at: i) } else { chosen.append(exercise.id) }
    }
}

/// Eigene Übung anlegen oder bearbeiten.
struct EigeneUebungView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    private let existing: Exercise?, saved: (Exercise) -> Void
    @State private var name: String
    @State private var primary: Set<Muscle>
    @State private var secondary: Set<Muscle>
    @State private var equipment: Equipment
    @State private var isTimed: Bool
    @State private var hint: String

    init(name: String = "", muscle: Muscle? = nil, equipment: Equipment? = nil, saved: @escaping (Exercise) -> Void) {
        existing = nil; self.saved = saved
        _name = State(initialValue: name.trimmingCharacters(in: .whitespaces)); _primary = State(initialValue: Set(muscle.map { [$0] } ?? []))
        _secondary = State(initialValue: []); _equipment = State(initialValue: equipment ?? .barbell)
        _isTimed = State(initialValue: false); _hint = State(initialValue: "")
    }
    init(editing exercise: Exercise) {
        existing = exercise; saved = { _ in }
        _name = State(initialValue: exercise.name); _primary = State(initialValue: Set(exercise.primary)); _secondary = State(initialValue: Set(exercise.secondary))
        _equipment = State(initialValue: exercise.equipment); _isTimed = State(initialValue: exercise.isTimed); _hint = State(initialValue: exercise.hint)
    }

    private var cleanName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var problem: String? {
        if cleanName.isEmpty { return "Gib der Übung einen Namen." }
        if model.exercises.contains(where: { $0.id != existing?.id && $0.name.localizedCaseInsensitiveCompare(cleanName) == .orderedSame }) { return "Eine Übung mit diesem Namen gibt es schon." }
        return primary.isEmpty ? "Wähle mindestens einen Hauptmuskel." : nil
    }

    var body: some View {
        Form {
            Section("Name") { TextField("z. B. Kreuzheben am Defizit", text: $name) }.listRowBackground(Theme.card)
            Section {
                Picker("Gerät", selection: $equipment) { ForEach(Equipment.allCases, id: \.self) { item in Text(item.name).tag(item) } }
                Toggle("Halteübung (Sekunden statt Wiederholungen)", isOn: $isTimed)
            }
            .listRowBackground(Theme.card)
            Section("Hauptmuskeln") { grid($primary, excluding: secondary) }.listRowBackground(Theme.card)
            Section("Nebenmuskeln") { grid($secondary, excluding: primary) }.listRowBackground(Theme.card)
            Section("Ausführung") { TextField("Worauf willst du achten?", text: $hint, axis: .vertical) }.listRowBackground(Theme.card)
            if let problem { Text(problem).font(.footnote).foregroundStyle(Theme.recovery).listRowBackground(Color.clear) }
        }
        .scrollContentBackground(.hidden)
        .trainingScreen()
        .navigationTitle(existing == nil ? "Eigene Übung" : "Übung bearbeiten").navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Sichern", action: save).disabled(problem != nil) } }
    }

    private func grid(_ selection: Binding<Set<Muscle>>, excluding other: Set<Muscle>) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: Theme.Space.s)], spacing: Theme.Space.s) {
            ForEach(Muscle.allCases.filter { !other.contains($0) }) { muscle in
                let isOn = selection.wrappedValue.contains(muscle)
                Button { if isOn { selection.wrappedValue.remove(muscle) } else { selection.wrappedValue.insert(muscle) } } label: {
                    Text(muscle.name).font(.subheadline).foregroundStyle(isOn ? Theme.onAccent : Theme.text).frame(maxWidth: .infinity, minHeight: 44)
                        .background(RoundedRectangle(cornerRadius: Theme.Radius.small).fill(isOn ? Theme.load : Theme.cardStrong))
                }
                .buttonStyle(.plain).accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .padding(.vertical, Theme.Space.xs)
    }

    private func save() {
        guard problem == nil else { return }
        let exercise = Exercise(
            id: existing?.id ?? "eigen-\(UUID().uuidString)", name: cleanName, primary: Muscle.allCases.filter { primary.contains($0) },
            secondary: Muscle.allCases.filter { secondary.contains($0) }, equipment: equipment, isTimed: isTimed,
            hint: hint.trimmingCharacters(in: .whitespacesAndNewlines))
        model.update(\.customExercises) { list in
            if let i = list.firstIndex(where: { $0.id == exercise.id }) { list[i] = exercise } else { list.append(exercise) }
        }
        saved(exercise)
        dismiss()
    }
}

/// Übungsdetail als Sheet, z. B. aus dem laufenden Training.
struct UebungDetailSheet: View {
    @Environment(\.dismiss) private var dismiss
    let exerciseID: String
    var body: some View {
        NavigationStack {
            UebungDetailView(exerciseID: exerciseID)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Schließen") { dismiss() } } }
        }
        .tint(Theme.load)
    }
}

/// Ausführung, Bestwerte und Verlauf einer Übung.
struct UebungDetailView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let exerciseID: String
    @State private var asksDelete = false

    private struct Entry: Identifiable { let id: UUID, date: Date, sets: [StrengthSet] }

    private var isCustom: Bool { model.data.customExercises.contains { $0.id == exerciseID } }
    private var entries: [Entry] {
        model.finishedSessions.sorted { $0.start > $1.start }.compactMap { session in
            let sets = TrainingSets.counted(session.blocks, exerciseID: exerciseID)
            return sets.isEmpty ? nil : Entry(id: session.id, date: session.start, sets: sets)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.l) {
                if let exercise = model.exercise(exerciseID) { info(exercise) }
                history(entries, progress: model.progress(exerciseID))
                if isCustom { deleteButton }
            }
            .padding(Theme.Space.l)
        }
        .trainingScreen()
        .navigationTitle(model.exerciseName(exerciseID)).navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if isCustom, let exercise = model.exercise(exerciseID) {
                ToolbarItem(placement: .primaryAction) { NavigationLink("Bearbeiten") { EigeneUebungView(editing: exercise) } }
            }
        }
    }

    private func info(_ exercise: Exercise) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            if !exercise.hint.isEmpty { Text(exercise.hint).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true) }
            LabeledContent("Hauptmuskeln", value: exercise.primary.map(\.name).joined(separator: ", "))
            if !exercise.secondary.isEmpty { LabeledContent("Nebenmuskeln", value: exercise.secondary.map(\.name).joined(separator: ", ")) }
            LabeledContent("Gerät", value: exercise.equipment.name)
        }
        .font(.subheadline).foregroundStyle(Theme.textSoft).glassCard()
    }

    @ViewBuilder private func history(_ entries: [Entry], progress: ExerciseProgress) -> some View {
        if entries.isEmpty {
            EmptyNote(symbol: "chart.xyaxis.line", title: "Noch kein Verlauf", text: "Sobald du einen Satz dieser Übung abhakst und das Training sicherst, siehst du hier deine Entwicklung.")
        } else {
            if let best = progress.bestOneRepMax, best > 0 {
                SectionHeader("Geschätztes Maximum") { Text("\(Format.number(best, digits: 1)) kg") }
                VStack(alignment: .leading, spacing: Theme.Space.s) {
                    if progress.oneRepMaxCurve.count > 1 { TrainingVerlauf(samples: progress.oneRepMaxCurve, unit: "kg", name: "Geschätztes Maximum", digits: 1) }
                    Text("So viel würdest du nach deinen Sätzen einmal schaffen. Es ist eine Schätzung, kein Test.").font(.footnote).foregroundStyle(Theme.textSoft)
                }
                .glassCard()
            }
            if progress.volumeCurve.count > 1, progress.volumeCurve.contains(where: { $0.value > 0 }) {
                SectionHeader("Volumen je Training")
                TrainingVerlauf(samples: progress.volumeCurve, unit: "kg", name: "Volumen", digits: 0).glassCard()
            }
            let best = bestAmounts(entries)
            if best.samples.count > 1 {
                SectionHeader(best.name)
                TrainingVerlauf(samples: best.samples, unit: best.unit, name: best.name, digits: 0).glassCard()
            }
            SectionHeader("Letzte Einheiten")
            VStack(alignment: .leading, spacing: Theme.Space.m) {
                ForEach(entries.prefix(10)) { entry in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(TrainingText.fullDate(entry.date)).font(.footnote).foregroundStyle(Theme.textSoft)
                        Text(entry.sets.map { TrainingText.result($0) }.joined(separator: ", ")).foregroundStyle(Theme.text)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .glassCard()
        }
    }

    /// Für Halteübungen und Übungen ohne Zusatzgewicht zählt der beste Satz statt des Maximums.
    private func bestAmounts(_ entries: [Entry]) -> (name: String, unit: String, samples: [Sample]) {
        let sets = entries.flatMap(\.sets)
        if sets.contains(where: { $0.seconds != nil }) {
            return ("Längster Satz", "Sekunden", entries.reversed().compactMap { entry in entry.sets.compactMap(\.seconds).max().map { Sample(entry.date, Double($0)) } })
        }
        guard sets.allSatisfy({ $0.weightKg == 0 }) else { return ("", "", []) }
        return ("Bester Satz", "Wiederholungen", entries.reversed().compactMap { entry in entry.sets.map(\.reps).max().map { Sample(entry.date, Double($0)) } })
    }

    private var deleteButton: some View {
        Button("Übung löschen", role: .destructive) { asksDelete = true }
            .foregroundStyle(Theme.attention).frame(maxWidth: .infinity, minHeight: 44)
            .confirmationDialog("Übung löschen?", isPresented: $asksDelete, titleVisibility: .visible) {
                Button("Löschen", role: .destructive) { model.update(\.customExercises) { $0.removeAll { $0.id == exerciseID } }; dismiss() }
            } message: { Text("Gespeicherte Sätze bleiben und heißen dann „\(TrainingText.unknownExercise)“.") }
    }
}
