import LichtstandKit
import LichtstandUI
import SwiftUI

/// Suche und Filter der Übungsliste.
struct UebungsFilter: Equatable {
    var query = "", muscle: Muscle?, equipment: Equipment?

    var isActive: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty || muscle != nil || equipment != nil }

    func matches(_ search: ExerciseSearch) -> [Exercise] { search.matches(query, muscle: muscle, equipment: equipment) }
}

/// Durchsuchbare Liste aller Übungen, zuletzt benutzte zuerst. Die Zeilen baut die aufrufende Seite.
private struct UebungsListe<Row: View>: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @Binding var filter: UebungsFilter
    let create: () -> Void
    @ViewBuilder let row: (Exercise) -> Row

    /// Eigene Kennung: Stünde dieselbe Übung zweimal mit derselben Kennung im Stapel, bliebe ihre Zeile unten leer.
    private struct Recent: Identifiable { let exercise: Exercise; var id: String { "zuletzt-\(exercise.id)" } }

    /// Wird nur neu gebaut, wenn sich die eigenen Übungen ändern.
    @State private var search = ExerciseSearch()
    @State private var position = ScrollPosition(edge: .top)

    private var recent: [Recent] {
        var seen = Set<String>()
        let ids = model.finishedSessions.sorted { $0.start > $1.start }.prefix(12).flatMap(\.blocks).map(\.exerciseID).filter { seen.insert($0).inserted }
        return ids.prefix(8).compactMap { model.exercise($0) }.map(Recent.init)
    }

    var body: some View {
        let matches = filter.matches(search)
        // Einmal je Aufbau: Dafür werden alle Trainings sortiert.
        let recent = filter.isActive ? [] : recent
        let showsRecent = !recent.isEmpty
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                if showsRecent {
                    SectionHeader("Zuletzt benutzt")
                    ForEach(recent) { item in row(item.exercise) }
                }
                results(matches, below: showsRecent)
                if matches.isEmpty { noResult }
            }
            .padding(.horizontal, Theme.Space.l).padding(.bottom, Theme.Space.xxl)
        }
        .safeAreaBar(edge: .top) {
            HStack(spacing: Theme.Space.s) { muscles; devices }
                .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, Theme.Space.l)
                .padding(.bottom, typeSize.isAccessibilitySize ? Theme.Space.m : 0)
                .background { if typeSize.isAccessibilitySize { fade } }
        }
        .onChange(of: model.data.customExercises, initial: true) { _, custom in search = ExerciseSearch(custom: custom) }
        // Neue Suche, neuer Anfang: Sonst stünde man mitten oder am Ende der Treffer.
        .scrollPosition($position)
        .onChange(of: filter) { position.scrollTo(edge: .top) }
        .scrollDismissesKeyboard(.immediately)
        .searchable(text: $filter.query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Name, Muskel, Gerät")
    }

    /// In sehr großer Schrift schiene die angeschnittene Zeile sonst fast hell unter den Filtern durch.
    private var fade: some View {
        LinearGradient(stops: [.init(color: Theme.page, location: 0.6), .init(color: Theme.page.opacity(0), location: 1)], startPoint: .top, endPoint: .bottom)
    }

    /// Ohne Filter nach Buchstaben, mit Muskelfilter der Hauptmuskel zuerst. Jede Überschrift zählt nur ihren Abschnitt.
    @ViewBuilder private func results(_ matches: [Exercise], below recent: Bool) -> some View {
        if !filter.isActive {
            // Abstand nur unter „Zuletzt benutzt“, sonst springt die erste Karte beim Filtern.
            SectionHeader("Alle Übungen") { count(matches) }.padding(.top, recent ? Theme.Space.s : 0)
            ForEach(search.sections(matches)) { section in
                Text(section.id).font(.footnote.weight(.semibold)).foregroundStyle(Theme.textSoft).padding(.top, Theme.Space.xs).accessibilityAddTraits(.isHeader)
                ForEach(section.exercises) { exercise in row(exercise) }
            }
        } else {
            let main = filter.muscle.map { muscle in matches.filter { $0.primary.contains(muscle) } } ?? matches
            let also = filter.muscle.map { muscle in matches.filter { !$0.primary.contains(muscle) } } ?? []
            if !main.isEmpty {
                SectionHeader("Treffer") { count(main) }
                ForEach(main) { exercise in row(exercise) }
            }
            if !also.isEmpty {
                SectionHeader("Auch beteiligt") { count(also) }.padding(.top, main.isEmpty ? 0 : Theme.Space.s)
                ForEach(also) { exercise in row(exercise) }
            }
        }
    }

    private func count(_ list: [Exercise]) -> some View { Text("\(list.count)").monospacedDigit() }

    @ViewBuilder private var noResult: some View {
        EmptyNote(symbol: "magnifyingglass", title: "Keine passende Übung", text: "Ändere die Suche oder lege die Übung selbst\u{00A0}an.", actionTitle: "Eigene Übung anlegen", action: create)
        if filter.muscle != nil || filter.equipment != nil {
            Button("Filter zurücksetzen") { filter.muscle = nil; filter.equipment = nil }.buttonStyle(TextButtonStyle()).frame(maxWidth: .infinity)
        }
    }

    private var muscles: some View {
        Menu {
            Picker("Muskel", selection: $filter.muscle) {
                Text("Alle Muskeln").tag(Muscle?.none)
                ForEach(Muscle.allCases) { item in Text(item.name).tag(Muscle?.some(item)) }
            }
        } label: { capsule(filter.muscle?.name ?? "Muskel", isOn: filter.muscle != nil) }
    }

    private var devices: some View {
        Menu {
            Picker("Gerät", selection: $filter.equipment) {
                Text("Alle Geräte").tag(Equipment?.none)
                ForEach(Equipment.allCases, id: \.self) { item in Text(item.name).tag(Equipment?.some(item)) }
            }
        } label: { capsule(filter.equipment?.name ?? "Gerät", isOn: filter.equipment != nil) }
    }

    private func capsule(_ text: String, isOn: Bool) -> some View {
        HStack(spacing: 6) { Text(text).lineLimit(1); Image(systemName: "chevron.down").imageScale(.small).accessibilityHidden(true) }
            .font(.footnote.weight(.semibold)).foregroundStyle(isOn ? Theme.onAccent : Theme.text)
            .padding(.horizontal, 14).padding(.vertical, 6).frame(minHeight: 35).background(isOn ? Theme.selected : Theme.card, in: .capsule)
            .frame(minHeight: 44).contentShape(.rect)
    }
}

/// Name, Muskeln und Gerät einer Übung.
private struct UebungsName: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let exercise: Exercise
    var body: some View {
        HStack(spacing: Theme.Space.m) {
            // In sehr großer Schrift braucht der Name den Platz.
            if !typeSize.isAccessibilitySize, let muscle = exercise.primary.first {
                Image(systemName: muscle.symbol).font(.system(size: 16)).foregroundStyle(Theme.textSoft)
                    .frame(width: 34, height: 34).background(Theme.cardStrong, in: .circle).accessibilityHidden(true)
            }
            texts
        }
    }

    private var texts: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(exercise.name).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text)
            // „Eigene“ unterscheidet sie von einer gleichnamigen aus dem Katalog.
            Text(((exercise.id.hasPrefix("eigen-") ? ["Eigene"] : []) + exercise.primary.map(\.name) + [exercise.equipment.name]).joined(separator: "\u{00A0}· ")).font(.footnote).foregroundStyle(Theme.textSoft)
        }
        .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Alle Übungen zum Nachschlagen: Ausführung, Bestwerte, Verlauf.
struct UebungenView: View {
    @State private var filter = UebungsFilter()
    @State private var createsOwn = false

    var body: some View {
        UebungsListe(filter: $filter, create: { createsOwn = true }) { exercise in
            NavigationLink { UebungDetailView(exerciseID: exercise.id) } label: {
                HStack(spacing: Theme.Space.m) { UebungsName(exercise: exercise); ArrowBox() }.rowCard()
            }
            .buttonStyle(.card)
        }
        .trainingScreen()
        .navigationTitle("Übungen").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) { Button { createsOwn = true } label: { Image(systemName: "plus") }.accessibilityLabel("Eigene Übung anlegen") }
        }
        .navigationDestination(isPresented: $createsOwn) { EigeneUebungView(name: filter.query, muscle: filter.muscle, equipment: filter.equipment) { _ in } }
    }
}

/// Übungen suchen, filtern und auswählen. Als Sheet mit eigenem NavigationStack.
struct UebungsAuswahl: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let title: String, allowsMany: Bool, choose: ([Exercise]) -> Void
    @State private var filter = UebungsFilter()
    @State private var chosen: [String] = []
    @State private var createsOwn = false

    var body: some View {
        NavigationStack {
            UebungsListe(filter: $filter, create: { createsOwn = true }) { exercise in row(exercise) }
                // „hinzufügen“ bleibt auch während der Suche erreichbar.
                .searchPresentationToolbarBehavior(.avoidHidingContent)
                .safeAreaBar(edge: .bottom) { addButton }
                .trainingScreen()
                .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
                .toolbar { bar }
                .navigationDestination(isPresented: $createsOwn) {
                    EigeneUebungView(name: filter.query, muscle: filter.muscle, equipment: filter.equipment) { exercise in
                        if allowsMany { chosen.append(exercise.id) } else { choose([exercise]); dismiss() }
                    }
                }
        }
        .sensoryFeedback(.selection, trigger: chosen)
    }

    @ToolbarContentBuilder private var bar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
        ToolbarItem(placement: .primaryAction) {
            Button { createsOwn = true } label: { Image(systemName: "plus") }.accessibilityLabel("Eigene Übung anlegen")
        }
    }

    /// Eigener Knopf unten, auch über der Tastatur.
    @ViewBuilder private var addButton: some View {
        if allowsMany, !chosen.isEmpty {
            Button("\(chosen.count) hinzufügen") { choose(chosen.compactMap { model.exercise($0) }); dismiss() }
                .buttonStyle(.main).padding(.horizontal, Theme.Space.l).padding(.vertical, Theme.Space.s)
        }
    }

    private func row(_ exercise: Exercise) -> some View {
        let isOn = chosen.contains(exercise.id)
        return HStack(spacing: Theme.Space.s) {
            Button { pick(exercise) } label: {
                HStack(spacing: Theme.Space.m) {
                    if allowsMany { mark(isOn) }
                    UebungsName(exercise: exercise)
                }
                .frame(minHeight: 44).contentShape(.rect)
            }
            .buttonStyle(.card).accessibilityAddTraits(isOn ? .isSelected : [])
            NavigationLink { UebungDetailView(exerciseID: exercise.id) } label: { ArrowBox().frame(width: 44, height: 44).contentShape(.rect) }
                .buttonStyle(.plain).accessibilityLabel("Ausführung und Verlauf von \(exercise.name)")
        }
        .rowCard()
    }

    private func mark(_ isOn: Bool) -> some View {
        Image(systemName: isOn ? "checkmark.circle.fill" : "circle").font(.title3).foregroundStyle(isOn ? Theme.good : Theme.textFaint).accessibilityHidden(true)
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
        // Ein unveränderter Name bleibt erlaubt, auch wenn der Katalog inzwischen eine gleichnamige Übung mitbringt.
        if cleanName != existing?.name, model.exercises.contains(where: { $0.id != existing?.id && $0.name.localizedCaseInsensitiveCompare(cleanName) == .orderedSame }) { return "Eine Übung mit diesem Namen gibt es schon." }
        return primary.isEmpty ? "Wähle mindestens einen Hauptmuskel." : nil
    }

    var body: some View {
        Form {
            Section("Name") { TextField(leise: "z. B. Rudern mit Handtuch", text: $name) }.listRowBackground(Theme.card)
            Section {
                MenueFeld(title: "Gerät", selection: $equipment, options: Equipment.allCases.map { ($0, $0.name) })
                Toggle("Halteübung (Sekunden statt Wiederholungen)", isOn: $isTimed)
            }
            .listRowBackground(Theme.card)
            Section("Hauptmuskeln") { grid($primary, excluding: secondary) }.listRowBackground(Theme.card)
            Section("Nebenmuskeln") { grid($secondary, excluding: primary) }.listRowBackground(Theme.card)
            Section("Ausführung") { TextField(leise: "Worauf willst du achten?", text: $hint, axis: .vertical) }.listRowBackground(Theme.card)
            if let problem { Text(problem).font(.footnote).foregroundStyle(Theme.attention).listRowBackground(Color.clear) }
        }
        .scrollContentBackground(.hidden).tint(Theme.accent)
        .trainingScreen()
        .navigationTitle(existing == nil ? "Eigene Übung" : "Übung bearbeiten").navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Sichern", action: save).disabled(problem != nil) } }
    }

    private func grid(_ selection: Binding<Set<Muscle>>, excluding other: Set<Muscle>) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: Theme.Space.s)], spacing: Theme.Space.s) {
            ForEach(Muscle.allCases.filter { !other.contains($0) }) { muscle in
                let isOn = selection.wrappedValue.contains(muscle)
                TrainingWahl(muscle.name, isOn: isOn) { if isOn { selection.wrappedValue.remove(muscle) } else { selection.wrappedValue.insert(muscle) } }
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
        TrainingSeite {
            if let exercise = model.exercise(exerciseID) { info(exercise) }
            history(entries, progress: model.progress(exerciseID))
            if isCustom { deleteButton }
        }
        .trainingScreen(Theme.strength)
        // Der Name steht vollständig in der Karte, in der Leiste wäre er abgeschnitten.
        .navigationTitle(model.exercise(exerciseID) == nil ? model.exerciseName(exerciseID) : "Übung").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if isCustom, let exercise = model.exercise(exerciseID) {
                ToolbarItem(placement: .primaryAction) { NavigationLink("Bearbeiten") { EigeneUebungView(editing: exercise) } }
            }
        }
    }

    private func info(_ exercise: Exercise) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(exercise.name).font(.title3.weight(.semibold)).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
            HStack(spacing: 14) {
                TrainingSymbol(exercise.primary.first?.symbol ?? "dumbbell.fill", color: Theme.strength, size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text(exercise.primary.map(\.name).joined(separator: ", ")).font(.headline).foregroundStyle(Theme.text)
                    Text(exercise.equipment.name).font(.footnote).foregroundStyle(Theme.textSoft)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .accessibilityElement(children: .combine)
            if !exercise.hint.isEmpty { Text(exercise.hint).font(.subheadline).foregroundStyle(Theme.text).lineSpacing(3).fixedSize(horizontal: false, vertical: true) }
            if !exercise.secondary.isEmpty { ValueLine("Nebenmuskeln", exercise.secondary.map(\.name).joined(separator: ", ")).font(.subheadline) }
        }
        .glassCard()
    }

    @ViewBuilder private func history(_ entries: [Entry], progress: ExerciseProgress) -> some View {
        if entries.isEmpty {
            EmptyNote(symbol: "chart.xyaxis.line", title: "Noch kein Verlauf", text: "Sobald du einen Satz dieser Übung abhakst und das Training sicherst, siehst du hier deine Entwicklung.")
        } else {
            if let best = progress.bestOneRepMax, best > 0 { maximum(best, curve: progress.oneRepMaxCurve) }
            if progress.volumeCurve.count > 1, progress.volumeCurve.contains(where: { $0.value > 0 }) {
                TrainingAbschnitt("Volumen je Training") { TrainingVerlauf(samples: progress.volumeCurve, unit: "kg", name: "Volumen", digits: 0).glassCard() }
            }
            let best = bestAmounts(entries)
            if best.samples.count > 1 {
                TrainingAbschnitt(best.name) { TrainingVerlauf(samples: best.samples, unit: best.unit, name: best.name, digits: 0).glassCard() }
            }
            TrainingAbschnitt("Letzte Einheiten") { ForEach(entries.prefix(10)) { entry in entryCard(entry) } }
        }
    }

    private func maximum(_ best: Double, curve: [Sample]) -> some View {
        TrainingAbschnitt("Geschätztes Maximum") {
            TrainingInfo(title: "Geschätztes Maximum", text: "So viel würdest du nach deinen Sätzen einmal schaffen. Es ist eine Schätzung, kein Test.")
        } content: {
            VStack(alignment: .leading, spacing: Theme.Space.l) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(Format.number(best, digits: 1)).scaledFigure(32).foregroundStyle(Theme.text)
                    Text("kg").font(.body.weight(.medium)).foregroundStyle(Theme.textSoft)
                }
                .accessibilityElement(children: .combine)
                if curve.count > 1 { TrainingVerlauf(samples: curve, unit: "kg", name: "Geschätztes Maximum", digits: 1) }
            }
            .glassCard()
        }
    }

    private func entryCard(_ entry: Entry) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(TrainingText.fullDate(entry.date)).font(.footnote).foregroundStyle(Theme.textSoft)
            Text(entry.sets.map { TrainingText.result($0) }.joined(separator: ", ")).font(.subheadline.weight(.semibold).monospacedDigit()).foregroundStyle(Theme.text)
        }
        .padding(.vertical, Theme.Space.xs).rowCard().accessibilityElement(children: .combine)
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
            .buttonStyle(TextButtonStyle()).foregroundStyle(Theme.alert).frame(maxWidth: .infinity)
            .confirmationDialog("Übung löschen?", isPresented: $asksDelete, titleVisibility: .visible) {
                Button("Löschen", role: .destructive) { model.update(\.customExercises) { $0.removeAll { $0.id == exerciseID } }; dismiss() }
            } message: { Text("Gespeicherte Sätze bleiben und heißen dann „\(TrainingText.unknownExercise)“.") }
    }
}
