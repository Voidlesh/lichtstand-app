import LichtstandKit
import LichtstandUI
import SwiftUI

/// Laufendes Krafttraining. Vollbild mit eigenem NavigationStack.
struct KraftView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var control: KraftSteuerung
    @State private var sheet: KraftSheet?
    @State private var asksDiscard = false
    @State private var blockToRemove: UUID?
    @FocusState private var focus: SatzFeld?

    init(session: StrengthSession) { _control = State(initialValue: KraftSteuerung(session: session)) }

    var body: some View {
        NavigationStack {
            ScrollView { content.padding(.horizontal, Theme.Space.l).padding(.top, Theme.Space.s).padding(.bottom, Theme.Space.xxl) }
                .scrollDismissesKeyboard(.interactively)
                .pageBackground(Theme.strength, strength: 0.10)
                .navigationTitle(control.session.title).navigationBarTitleDisplayMode(.inline)
                .toolbar { bar; keyboard }
                .safeAreaInset(edge: .bottom) { if focus == nil { KraftPausenleiste(control: control).padding(.horizontal, Theme.Space.l).padding(.bottom, Theme.Space.s) } }
        }
        .interactiveDismissDisabled()
        .sensoryFeedback(.success, trigger: control.restEndedCount)
        .sensoryFeedback(.impact, trigger: control.checkedCount)
        .onAppear { control.attach(model); setVisible(true) }
        .onDisappear { control.saveNow(); setVisible(false) }
        .onChange(of: scenePhase) { _, phase in if phase != .active { control.saveNow() } }
        .sheet(item: $sheet) { sheet in sheetContent(sheet) }
    }

    /// Während des Trainings bleibt der Bildschirm an und das Pausenende kommt als haptisches Signal.
    private func setVisible(_ visible: Bool) {
        UIApplication.shared.isIdleTimerDisabled = visible
        KraftMitteilung.isTrainingVisible = visible
    }

    // MARK: Inhalt

    private var content: some View {
        VStack(alignment: .leading, spacing: 10) {
            KraftKopf(session: control.session, done: control.doneSets, total: control.doneSets + control.openSets).padding(.bottom, Theme.Space.s)
            if control.session.blocks.isEmpty {
                EmptyNote(symbol: "dumbbell", title: "Noch keine Übung", text: "Füg deine erste Übung hinzu. Werte vom letzten Mal stehen dann schon drin.",
                          actionTitle: "Übung hinzufügen") { sheet = .add }
            } else {
                ForEach(Array(control.session.blocks.enumerated()), id: \.element.id) { index, block in card(block, at: index) }
                Button(ganz: "Übung hinzufügen", systemImage: "plus") { sheet = .add }.buttonStyle(.trainingNebenBreit).padding(.vertical, Theme.Space.xs)
            }
            noteField
            TrainingHauptknopf("Training beenden", symbol: "flag.checkered") { focus = nil; sheet = .finish }.padding(.top, Theme.Space.s)
            Button(ganz: "Training verwerfen", role: .destructive) { asksDiscard = true }
                .buttonStyle(TextButtonStyle())
                .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.alert).frame(maxWidth: .infinity)
                .confirmationDialog("Training verwerfen?", isPresented: $asksDiscard, titleVisibility: .visible) {
                    Button("Verwerfen", role: .destructive) { control.discard(); dismiss() }
                } message: { Text("Alle Sätze dieser Einheit gehen verloren.") }
        }
    }

    private func card(_ block: ExerciseBlock, at index: Int) -> some View {
        KraftBlockKarte(
            block: Binding(get: { control.block(block.id) ?? block }, set: { control.replace($0) }),
            exercise: model.exercise(block.exerciseID), last: control.lastSets[block.exerciseID] ?? [], isLive: true,
            position: index, count: control.session.blocks.count, focus: $focus,
            perform: { perform($0, on: block.id) })
            .confirmationDialog("Übung entfernen?", isPresented: removeShown(block.id), titleVisibility: .visible) {
                Button("Entfernen", role: .destructive) { control.edit { $0.blocks.removeBlock(block.id) } }
            } message: { Text("Abgehakte Sätze dieser Übung gehen verloren.") }
    }

    private func removeShown(_ id: UUID) -> Binding<Bool> { Binding(get: { blockToRemove == id }, set: { if !$0 { blockToRemove = nil } }) }

    private var noteField: some View {
        TextField(leise: "Notiz zum Training", text: Binding(get: { control.session.note }, set: { new in control.edit { $0.note = new } }), axis: .vertical)
            .foregroundStyle(Theme.text).glassCard().tippKasten()
    }

    // MARK: Leisten

    @ToolbarContentBuilder private var bar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button { control.saveNow(); dismiss() } label: { Image(systemName: "chevron.down") }.accessibilityLabel("Verkleinern, Training läuft weiter")
        }
        ToolbarItem(placement: .confirmationAction) { Button("Beenden") { focus = nil; sheet = .finish } }
    }

    private var weightStep: Double {
        guard let focus, let block = control.session.blocks.block(containing: focus.setID) else { return 2.5 }
        return model.exercise(block.exerciseID)?.trainingWeightStep ?? 2.5
    }

    private var keyboard: some ToolbarContent {
        TrainingTastatur(field: focus, stepText: stepText, showsPlates: showsPlates,
                         step: { up in step(up) },
                         plates: { openPlates() },
                         next: { focus = focus.flatMap { control.session.blocks.field(after: $0) } },
                         done: { finishTyping() })
    }
    /// Schließt die Tastatur auch dann, wenn eine Notiz den Fokus hat.
    private func finishTyping() {
        focus = nil
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }
    private var stepText: String {
        guard let focus, let block = control.session.blocks.block(containing: focus.setID) else { return "" }
        return TrainingSets.stepText(focus, block: block, weightStep: weightStep)
    }
    private var showsPlates: Bool {
        guard let focus, focus.part == .weight, let block = control.session.blocks.block(containing: focus.setID) else { return false }
        return model.exercise(block.exerciseID)?.equipment == .barbell
    }
    private func step(_ up: Bool) {
        guard let field = focus else { return }
        let amount = weightStep
        control.edit { $0.blocks.step(field, up: up, weightStep: amount) }
    }
    private func openPlates() {
        guard let field = focus, let set = control.session.blocks.flatMap(\.sets).first(where: { $0.id == field.setID }) else { return }
        focus = nil
        sheet = .plates(set.weightKg)
    }

    // MARK: Aktionen

    private func perform(_ action: KraftAktion, on id: UUID) {
        switch action {
        case .toggle(let setID):
            if case .needsAmount(let field) = control.toggle(setID, in: id) { focus = field } else { focus = nil }
        case .addSet:
            let timed = control.block(id).map { TrainingSets.isTimed($0, model.exercise($0.exerciseID)) } ?? false
            control.edit { $0.blocks.addSet(to: id, timed: timed) }
        case .moveUp: control.edit { $0.blocks.shift(id, by: -1) }
        case .moveDown: control.edit { $0.blocks.shift(id, by: 1) }
        case .reorder: focus = nil; sheet = .reorder
        case .linkNext: control.edit { $0.blocks.linkWithNext(id) }
        case .unlink: control.edit { $0.blocks.unlink(id) }
        case .replace: sheet = .replace(id)
        case .remove:
            if control.block(id)?.sets.contains(where: \.done) == true { blockToRemove = id } else { control.edit { $0.blocks.removeBlock(id) } }
        case .detail: if let block = control.block(id) { sheet = .detail(block.exerciseID) }
        case .plates(let weight): focus = nil; sheet = .plates(weight)
        }
    }

    @ViewBuilder private func sheetContent(_ sheet: KraftSheet) -> some View {
        switch sheet {
        case .add: UebungsAuswahl(title: "Übungen", allowsMany: true) { control.add($0) }
        case .replace(let id):
            UebungsAuswahl(title: "Übung ersetzen", allowsMany: false) { if let exercise = $0.first { control.replaceExercise(in: id, with: exercise) } }
        case .detail(let id): UebungDetailSheet(exerciseID: id)
        case .plates(let weight): ScheibenRechner(weight: weight)
        case .reorder: TrainingReihenfolge(blocks: control.session.blocks) { blocks in control.edit { $0.blocks = blocks } }
        case .finish: KraftAbschluss(control: control, close: { self.sheet = nil; dismiss() })
        }
    }
}

enum KraftSheet: Identifiable {
    case add, replace(UUID), detail(String), plates(Double), reorder, finish
    var id: String {
        switch self {
        case .add: "add"
        case .replace(let id): "replace-\(id)"
        case .detail(let id): "detail-\(id)"
        case .plates: "plates"
        case .reorder: "reorder"
        case .finish: "finish"
        }
    }
}

extension Exercise {
    /// Übliche Sprünge je Gerät.
    var trainingWeightStep: Double {
        switch equipment { case .barbell, .machine, .cable: 2.5; case .dumbbell, .kettlebell: 2; case .bodyweight, .band, .other: 1 }
    }
}

extension TrainingSets {
    static func stepText(_ field: SatzFeld, block: ExerciseBlock, weightStep: Double) -> String {
        if field.part == .weight { return TrainingText.weight(weightStep) }
        return block.sets.first { $0.id == field.setID }?.seconds == nil ? "1" : "5"
    }
}

/// Laufende Zeit groß in der Mitte, darunter Sätze und bewegtes Gewicht.
private struct KraftKopf: View {
    let session: StrengthSession, done: Int, total: Int
    var body: some View {
        VStack(spacing: Theme.Space.l) {
            Text(session.start, style: .timer).scaledFigure(54, relativeTo: .largeTitle).foregroundStyle(Theme.text)
                .lineLimit(1).minimumScaleFactor(0.5).multilineTextAlignment(.center).frame(maxWidth: .infinity)
                .accessibilityLabel("Dauer").accessibilityValue(Text(session.start, style: .timer))
            VStack(spacing: 14) {
                TrainingWerte(values: [TrainingWerte.Wert("Sätze", "\(done)", unit: "von \(total)"), TrainingWerte.Wert("Übungen", "\(session.blocks.count)"), TrainingWerte.Wert("Volumen", Format.number(session.volumeKg), unit: "kg")])
                LevelBar(value: total == 0 ? 0 : Double(done) / Double(total), color: Theme.good, height: 6)
            }
            .glassCard()
        }
    }
}

/// Schwebende Glasleiste: Pause als Ring mit Restzeit, sonst ein Hinweis. Unsichtbar, wenn nichts anliegt.
private struct KraftPausenleiste: View {
    let control: KraftSteuerung
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if let rest = control.rest {
            TimelineView(.periodic(from: .now, by: 1)) { context in timer(rest, now: context.date) }
        } else if let hint = control.hint {
            Text.ganz(hint).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text).multilineTextAlignment(.center).frame(maxWidth: .infinity, minHeight: 24)
                .padding(Theme.Space.m).glassEffect(.regular, in: .capsule)
        }
    }

    private func timer(_ rest: KraftPause, now: Date) -> some View {
        let remaining = rest.remaining(at: now)
        return VStack(spacing: Theme.Space.s) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Theme.Space.m) { ring(rest, remaining); Spacer(minLength: 0); buttons }
                VStack(spacing: Theme.Space.m) { ring(rest, remaining); buttons }.frame(maxWidth: .infinity)
            }
            if control.notificationsDenied {
                Text.ganz("Mitteilungen sind aus. Das Pausenende siehst du nur hier.").font(.caption).foregroundStyle(Theme.textSoft)
            }
        }
        .padding(Theme.Space.m)
        .glassEffect(.regular, in: .rect(cornerRadius: 34))
    }

    private func ring(_ rest: KraftPause, _ remaining: TimeInterval) -> some View {
        let scale = typeSize.frameScale
        return MiniRing(rest.total > 0 ? remaining / rest.total : 0, color: Theme.strength, lineWidth: 6)
            .overlay {
                VStack(spacing: 0) {
                    Text.ganz(TrainingText.clock(Int(remaining.rounded(.up)))).font(.figure(22 * scale)).foregroundStyle(Theme.text)
                    Text("Pause").font(.system(size: 11 * scale, weight: .medium)).foregroundStyle(Theme.textSoft)
                }
                .lineLimit(1).minimumScaleFactor(0.6).padding(9)
            }
            .frame(width: 84 * scale, height: 84 * scale).accessibilityElement(children: .combine)
    }

    private var buttons: some View {
        HStack(spacing: Theme.Space.s) {
            Button { control.extendRest(by: -15) } label: { step("−15") }.accessibilityLabel("15 Sekunden kürzer")
            Button { control.extendRest(by: 15) } label: { step("+15") }.accessibilityLabel("15 Sekunden länger")
            Button { control.stopRest() } label: {
                Text("Weiter").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.onAccent).lineLimit(1)
                    .padding(.horizontal, 18).frame(minHeight: 48).background(Theme.selected, in: .capsule).contentShape(.capsule)
            }
            .accessibilityLabel("Pause überspringen")
        }
        .buttonStyle(.card)
    }

    private func step(_ text: String) -> some View {
        Text(text).font(.subheadline.weight(.semibold).monospacedDigit()).foregroundStyle(Theme.text).lineLimit(1)
            .padding(.horizontal, Theme.Space.s).frame(minWidth: 48, minHeight: 48).background(Theme.cardStrong, in: .capsule).contentShape(.capsule)
    }
}

/// Zusammenfassung vor dem Sichern.
struct KraftAbschluss: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let control: KraftSteuerung, close: () -> Void
    @State private var effort: Double?
    @State private var note: String
    @State private var end: Date
    private let openedAt = Date()

    init(control: KraftSteuerung, close: @escaping () -> Void) {
        self.control = control; self.close = close
        _note = State(initialValue: control.session.note); _end = State(initialValue: control.suggestedEnd)
    }

    private var result: StrengthSession { control.result(end: end, effort: effort, note: note) }

    var body: some View {
        NavigationStack {
            TrainingSeite {
                if control.doneSets == 0 { nothingDone } else { summary(result) }
            }
            .scrollDismissesKeyboard(.interactively)
            .trainingScreen()
            .navigationTitle(control.doneSets == 0 ? "Training beenden" : "Geschafft").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Zurück") { dismiss() } } }
        }
    }

    @ViewBuilder private var nothingDone: some View {
        EmptyNote(symbol: "checkmark.circle", title: "Noch kein Satz abgehakt",
                  text: "Gespeichert werden nur erledigte Sätze. Geh zurück und hak sie ab, oder verwirf die Einheit.",
                  actionTitle: "Zurück zum Training") { dismiss() }
        Button(ganz: "Einheit verwerfen", role: .destructive) { control.discard(); close() }
            .buttonStyle(TextButtonStyle()).foregroundStyle(Theme.alert).frame(maxWidth: .infinity)
    }

    @ViewBuilder private func summary(_ done: StrengthSession) -> some View {
        let sets = done.blocks.flatMap(\.sets).count, minutes = (done.end ?? end).timeIntervalSince(done.start) / 60
        VStack(spacing: Theme.Space.m) {
            TrainingSymbol("checkmark", color: Theme.good, size: 72)
            PageTitle(done.title, subtitle: Format.duration(minutes), alignment: .center)
        }
        TrainingWerte(values: [TrainingWerte.Wert("Sätze", "\(sets)"), TrainingWerte.Wert("Übungen", "\(done.blocks.count)"), TrainingWerte.Wert("Volumen", Format.number(done.volumeKg), unit: "kg")]).glassCard()
        bests(model.newBests(in: done))
        TrainingAbschnitt("Anstrengung") { TrainingAnstrengung(value: $effort).glassCard() }
        TrainingAbschnitt("Ende und Notiz") {
            VStack(alignment: .leading, spacing: Theme.Space.m) {
                DatePicker("Ende", selection: $end, in: done.start...max(done.start, openedAt), displayedComponents: [.date, .hourAndMinute]).foregroundStyle(Theme.text).tint(Theme.accent)
                if openedAt.timeIntervalSince(end) > 60 {
                    Text.ganz("Das Ende liegt vor jetzt. Ohne eigene Änderung ist es dein letzter abgehakter Satz.").font(.footnote).foregroundStyle(Theme.textSoft)
                }
            }
            .glassCard()
            TextField(leise: "Notiz zum Training", text: $note, axis: .vertical).foregroundStyle(Theme.text).glassCard().tippKasten()
        }
        VStack(spacing: Theme.Space.m) {
            if control.openSets > 0 {
                Text.ganz("\(TrainingText.count(control.openSets, "offener Satz wird", "offene Sätze werden")) nicht gespeichert.").font(.footnote).foregroundStyle(Theme.textSoft)
            }
            TrainingHauptknopf("Training sichern", symbol: "checkmark") { control.finish(result); close() }
        }
    }

    @ViewBuilder private func bests(_ list: [TrainingBest]) -> some View {
        if !list.isEmpty {
            TrainingAbschnitt("Neue Bestwerte") {
                VStack(alignment: .leading, spacing: Theme.Space.m) {
                    ForEach(list) { best in TrainingZeile(symbol: "trophy.fill", title: best.name, detail: best.text, color: Theme.strength) }
                }
                .glassCard()
            }
        }
    }
}

/// Welche Scheiben auf jede Seite der Stange kommen.
struct ScheibenRechner: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("training.stange") private var bar = 20.0
    @AppStorage("training.scheiben") private var stored = "25;20;15;10;5;2.5;1.25"
    @State private var weight: Double
    @FocusState private var focus: SatzFeld?
    @State private var field = SatzFeld(setID: UUID(), part: .weight)
    private static let sizes: [Double] = [25, 20, 15, 10, 5, 2.5, 1.25, 0.5]
    private static let bars: [Double] = [20, 15, 10, 7.5]

    init(weight: Double) { _weight = State(initialValue: weight) }

    private var available: [Double] { stored.split(separator: ";").compactMap { Double($0) }.sorted(by: >) }
    private var plates: [Double] { weight > bar ? StrengthMath.plates(for: weight, bar: bar, available: available).sorted(by: >) : [] }
    private var reached: Double { bar + 2 * plates.reduce(0, +) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    target
                    result
                    choices
                }
                .padding(Theme.Space.l)
            }
            .scrollDismissesKeyboard(.interactively)
            .trainingScreen(Theme.strength)
            .navigationTitle("Scheiben").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Schließen") { dismiss() } }
                TrainingTastatur(field: focus, stepText: "2,5", showsPlates: false, step: { up in weight = min(max(weight + (up ? 2.5 : -2.5), 0), 999) },
                                 plates: { focus = nil }, next: { focus = nil }, done: { focus = nil })
            }
        }
        .blattHoehe([.medium, .large])
    }

    private var target: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            HStack {
                Text.ganz("Zielgewicht").foregroundStyle(Theme.text)
                Spacer()
                TrainingZahlenfeld(value: $weight, decimals: true, maximum: 999, label: "Zielgewicht in Kilogramm", focus: $focus, field: field).frame(width: 110)
                Text("kg").foregroundStyle(Theme.textSoft)
            }
            Picker("Stange", selection: $bar) { ForEach(Self.bars, id: \.self) { size in Text.ganz("\(TrainingText.weight(size)) kg").tag(size) } }
                .pickerStyle(.segmented).accessibilityLabel("Gewicht der Stange")
        }
        .glassCard()
    }

    @ViewBuilder private var result: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            if weight < bar {
                Text.ganz("Das Ziel ist leichter als die Stange.").foregroundStyle(Theme.text)
            } else if plates.isEmpty {
                Text.ganz(weight == bar ? "Nur die Stange, keine Scheiben." : "Mit den gewählten Scheiben geht nur die leere Stange.").foregroundStyle(Theme.text)
            } else {
                Text("Je Seite").font(.footnote).foregroundStyle(Theme.textSoft)
                sleeve
                Text.ganz(plates.map { TrainingText.weight($0) }.joined(separator: " + ") + " kg").scaledFigure(24).foregroundStyle(Theme.text)
            }
            if weight > bar, abs(reached - weight) > 0.001 {
                Text.ganz("Genau geht es nicht. Damit kommst du auf \(TrainingText.weight(reached)) kg.").font(.subheadline).foregroundStyle(Theme.attention)
            }
        }
        .glassCard()
    }

    private var sleeve: some View {
        HStack(spacing: 3) {
            Capsule().fill(Theme.textFaint).frame(width: 34, height: 8)
            ForEach(Array(plates.enumerated()), id: \.offset) { _, plate in
                RoundedRectangle(cornerRadius: 4).fill(Theme.strength.opacity(0.45 + min(plate, 25) / 50)).frame(width: plate >= 10 ? 16 : 10, height: 28 + min(plate, 25) * 2)
            }
            Capsule().fill(Theme.textFaint).frame(width: 22, height: 8)
        }
        .frame(height: 82).accessibilityHidden(true)
    }

    private var choices: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            Text.ganz("Vorhandene Scheiben").font(.headline).foregroundStyle(Theme.text)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 72), spacing: Theme.Space.s)], spacing: Theme.Space.s) {
                ForEach(Self.sizes, id: \.self) { size in plateToggle(size) }
            }
        }
        .glassCard()
    }

    private func plateToggle(_ size: Double) -> some View {
        let isOn = available.contains(size)
        return TrainingWahl(TrainingText.weight(size), isOn: isOn) {
            let next = isOn ? available.filter { $0 != size } : available + [size]
            stored = next.sorted(by: >).map { String($0) }.joined(separator: ";")
        }
        .accessibilityLabel("Scheibe \(TrainingText.weight(size)) Kilogramm")
    }
}
