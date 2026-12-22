import LichtstandKit
import LichtstandUI
import SwiftUI

/// Alle Pläne und Vorlagen.
struct PlaeneView: View {
    @Environment(AppModel.self) private var model
    @State private var editing: TrainingPlan?
    @State private var templates: [TrainingPlan] = []

    private var plans: [TrainingPlan] {
        let order: [TrainingPlan.Status] = [.active, .paused, .draft, .finished]
        return order.flatMap { status in model.data.plans.filter { $0.status == status } }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.l) {
                SectionHeader("Deine Pläne")
                if plans.isEmpty {
                    EmptyNote(symbol: "calendar", title: "Noch kein Plan", text: "Starte eine Vorlage weiter unten oder stell dir deine Wochen selbst zusammen.",
                              actionTitle: "Eigenen Plan erstellen") { editing = Self.empty() }
                }
                ForEach(plans) { plan in
                    NavigationLink { PlanDetailView(planID: plan.id) } label: { row(plan, detail: "\(plan.status.trainingName) · \(progress(plan))") }.buttonStyle(.plain)
                }
                SectionHeader("Vorlagen")
                if templates.isEmpty { Text("Es gibt gerade keine Vorlagen.").font(.subheadline).foregroundStyle(Theme.textSoft) }
                ForEach(templates) { plan in
                    NavigationLink { PlanVorlageView(template: plan) } label: { row(plan, detail: "\(TrainingText.count(plan.weeks.count, "Woche", "Wochen")) · \(plan.goal)") }.buttonStyle(.plain)
                }
            }
            .padding(Theme.Space.l)
        }
        .trainingScreen()
        .navigationTitle("Pläne").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) { Button { editing = Self.empty() } label: { Image(systemName: "plus") }.accessibilityLabel("Eigenen Plan erstellen") }
        }
        .sheet(item: $editing) { plan in PlanEditor(plan: plan) }
        .onAppear { if templates.isEmpty { templates = StarterPlans.all(start: DayKey.today.trainingMonday) } }
    }

    private func row(_ plan: TrainingPlan, detail: String) -> some View {
        TrainingZeile(symbol: "calendar", title: plan.name, detail: detail) { TrainingPfeil() }.glassCard(interactive: true)
    }
    private func progress(_ plan: TrainingPlan) -> String {
        let units = plan.trainingUnits
        return "\(model.completedUnits(in: plan).count) von \(TrainingText.count(units.count, "Einheit", "Einheiten")) erledigt"
    }
    static func empty() -> TrainingPlan { TrainingPlan(name: "", start: DayKey.today.trainingMonday, weeks: [[]]) }
}

/// Auswahl des Startmontags: diese und die nächsten Wochen.
struct PlanStartwahl: View {
    @Binding var start: DayKey
    private var mondays: [DayKey] {
        let monday = DayKey.today.trainingMonday
        return Array(Set((0..<8).map { monday.adding($0 * 7) } + [start])).sorted()
    }
    var body: some View {
        Picker(selection: $start) { ForEach(mondays) { day in Text(label(day)).tag(day) } } label: { Text("Beginnt am Montag").foregroundStyle(Theme.text) }
            .pickerStyle(.menu).frame(minHeight: 44)
    }
    private func label(_ day: DayKey) -> String {
        let monday = DayKey.today.trainingMonday, date = TrainingText.shortDate(day.start())
        return day == monday ? "\(date), diese Woche" : day == monday.adding(7) ? "\(date), nächste Woche" : date
    }
}

/// Vorschau einer Vorlage mit Start.
struct PlanVorlageView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let template: TrainingPlan
    @State private var start = DayKey.today.trainingMonday
    @State private var asksReplace = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.l) {
                Text(template.name).font(.pageTitle).foregroundStyle(Theme.text)
                if !template.goal.isEmpty { Text(template.goal).foregroundStyle(Theme.textSoft) }
                HStack { Text("Beginnt am Montag").foregroundStyle(Theme.text); Spacer(); PlanStartwahl(start: $start).labelsHidden() }.glassCard()
                TrainingHauptknopf("Plan starten", symbol: "play.fill") { if model.activePlan == nil { begin() } else { asksReplace = true } }
                    .confirmationDialog("Aktiven Plan wechseln?", isPresented: $asksReplace, titleVisibility: .visible) { Button("Wechseln") { begin() } } message: {
                        Text("„\(model.activePlan?.name ?? "")“ wird pausiert. Du kannst ihn später fortsetzen.")
                    }
                PlanWochen(plan: template, isInteractive: false)
            }
            .padding(Theme.Space.l)
        }
        .trainingScreen()
        .navigationBarTitleDisplayMode(.inline)
    }

    private func begin() {
        model.savePlan(template.trainingCopy(start: start, status: .active))
        dismiss()
    }
}

extension TrainingPlan {
    /// Neuer Plan mit denselben Einheiten, alle offen.
    func trainingCopy(start: DayKey, status: Status) -> TrainingPlan {
        let fresh = weeks.map { week in
            week.map { PlannedWorkout(weekday: $0.weekday, title: $0.title, kind: $0.kind, routineID: $0.routineID, targetMinutes: $0.targetMinutes) }
        }
        return TrainingPlan(name: name, goal: goal, start: start, weeks: fresh, status: status)
    }
}

/// Wochen eines Plans mit allen Einheiten.
struct PlanWochen: View {
    @Environment(AppModel.self) private var model
    let plan: TrainingPlan, isInteractive: Bool

    var body: some View {
        let completed = isInteractive ? model.completedUnits(in: plan) : []
        ForEach(Array(plan.weeks.enumerated()), id: \.offset) { index, week in
            SectionHeader("Woche \(index + 1)") { if isInteractive { Text(dates(index)) } }
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                if week.isEmpty { Text("Keine Einheiten").font(.subheadline).foregroundStyle(Theme.textSoft) }
                ForEach(week.sorted { $0.weekday < $1.weekday }) { unit in row(unit, isCompleted: completed.contains(unit.id)) }
            }
            .glassCard()
        }
    }

    private func dates(_ index: Int) -> String {
        "\(TrainingText.shortDate(plan.trainingDay(week: index, weekday: 1).start())) bis \(TrainingText.shortDate(plan.trainingDay(week: index, weekday: 7).start()))"
    }

    private func row(_ unit: PlannedWorkout, isCompleted: Bool) -> some View {
        TrainingZeile(symbol: unit.kind.symbol, title: unit.title, detail: TrainingText.joined([TrainingText.weekday(unit.weekday), Format.duration(Double(unit.targetMinutes))])) {
            if isInteractive { PlanHaken(unit: unit, planID: plan.id, isCompleted: isCompleted) }
        }
    }
}

/// Einheit von Hand als erledigt markieren. Hat ein Training sie schon erledigt, steht der Haken fest.
struct PlanHaken: View {
    @Environment(AppModel.self) private var model
    let unit: PlannedWorkout, planID: UUID, isCompleted: Bool

    var body: some View {
        if isCompleted, !unit.isDone {
            mark(true).accessibilityElement().accessibilityLabel("\(unit.title) durch ein Training erledigt")
        } else { button }
    }

    private func mark(_ isOn: Bool) -> some View {
        Image(systemName: isOn ? "checkmark.circle.fill" : "circle").font(.title2).foregroundStyle(isOn ? Theme.good : Theme.textFaint)
            .frame(width: 44, height: 44).contentShape(.rect)
    }

    private var button: some View {
        Button { model.setUnit(unit.id, in: planID, done: !unit.isDone) } label: {
            mark(unit.isDone)
        }
        .buttonStyle(.plain).sensoryFeedback(.selection, trigger: unit.isDone)
        .accessibilityLabel("\(unit.title) erledigt").accessibilityAddTraits(unit.isDone ? .isSelected : [])
    }
}

/// Ein eigener Plan: Stand, Steuerung, Wochen.
struct PlanDetailView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let planID: UUID
    @State private var editing: TrainingPlan?
    @State private var asksFinish = false
    @State private var asksDelete = false
    @State private var asksReplace = false

    private var plan: TrainingPlan? { model.data.plans.first { $0.id == planID } }

    var body: some View {
        ScrollView {
            if let plan { content(plan).padding(Theme.Space.l) } else {
                EmptyNote(symbol: "calendar", title: "Plan nicht gefunden", text: "Er wurde gelöscht.", actionTitle: "Zurück") { dismiss() }.padding(Theme.Space.l)
            }
        }
        .trainingScreen()
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { if let plan { ToolbarItem(placement: .primaryAction) { menu(plan) } } }
        .sheet(item: $editing) { plan in PlanEditor(plan: plan) }
        .confirmationDialog("Plan beenden?", isPresented: $asksFinish, titleVisibility: .visible) {
            Button("Beenden") { if var plan { plan.status = .finished; model.savePlan(plan) } }
        } message: { Text("Offene Einheiten bleiben offen. Deine Trainings bleiben gespeichert.") }
    }

    private func content(_ plan: TrainingPlan) -> some View {
        let units = plan.trainingUnits, done = model.completedUnits(in: plan).count
        return VStack(alignment: .leading, spacing: Theme.Space.l) {
            VStack(alignment: .leading, spacing: Theme.Space.xs) {
                Text(plan.name).font(.pageTitle).foregroundStyle(Theme.text)
                if !plan.goal.isEmpty { Text(plan.goal).foregroundStyle(Theme.textSoft) }
            }
            VStack(alignment: .leading, spacing: Theme.Space.m) {
                TileGrid {
                    StatTile("Status", value: plan.status.trainingName)
                    StatTile("Erledigt", value: "\(done) / \(units.count)")
                }
                LevelBar(value: units.isEmpty ? 0 : Double(done) / Double(units.count), color: Theme.load)
                Text("\(TrainingText.fullDate(plan.start.start())) bis \(TrainingText.fullDate(plan.trainingLastDay.start()))").font(.footnote).foregroundStyle(Theme.textSoft)
            }
            .glassCard()
            mainAction(plan)
            PlanWochen(plan: plan, isInteractive: plan.status == .active || plan.status == .paused)
        }
    }

    @ViewBuilder private func mainAction(_ plan: TrainingPlan) -> some View {
        switch plan.status {
        case .active:
            HStack(spacing: Theme.Space.m) {
                Button("Pausieren", systemImage: "pause.fill") { var next = plan; next.status = .paused; model.savePlan(next) }
                Button("Beenden", systemImage: "flag.checkered") { asksFinish = true }
            }
            .buttonStyle(.glass).controlSize(.large)
        case .paused: startButton("Fortsetzen", plan)
        case .draft: startButton("Plan starten", plan)
        case .finished: startButton("Von vorn beginnen", plan)
        }
    }

    private func startButton(_ title: String, _ plan: TrainingPlan) -> some View {
        TrainingHauptknopf(title, symbol: "play.fill") { if model.activePlan == nil { activate(plan) } else { asksReplace = true } }
            .disabled(plan.trainingUnits.isEmpty)
            .confirmationDialog("Aktiven Plan wechseln?", isPresented: $asksReplace, titleVisibility: .visible) { Button("Wechseln") { activate(plan) } } message: {
                Text("„\(model.activePlan?.name ?? "")“ wird pausiert.")
            }
    }

    private func activate(_ plan: TrainingPlan) {
        switch plan.status {
        case .paused: model.resumePlan(plan)
        case .draft:
            var next = plan
            next.status = .active; next.start = max(plan.start, DayKey.today.trainingMonday)
            model.savePlan(next)
        case .finished:
            model.savePlan(plan.trainingCopy(start: DayKey.today.trainingMonday, status: .active))
            dismiss()
        case .active: break
        }
    }

    private func menu(_ plan: TrainingPlan) -> some View {
        Menu {
            Button("Bearbeiten", systemImage: "pencil") { editing = plan }
            Button("Löschen", systemImage: "trash", role: .destructive) { asksDelete = true }
        } label: { Image(systemName: "ellipsis") }
        .accessibilityLabel("Optionen für den Plan")
        .confirmationDialog("Plan löschen?", isPresented: $asksDelete, titleVisibility: .visible) {
            Button("Löschen", role: .destructive) { model.update(\.plans, recompute: false) { $0.removeAll { $0.id == planID } }; dismiss() }
        } message: { Text("Deine Trainings und Routinen bleiben.") }
    }
}

/// Plan erstellen oder bearbeiten.
struct PlanEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    private let original: TrainingPlan
    @State private var draft: TrainingPlan
    @State private var unit: PlanEinheitEntwurf?
    @State private var asksDiscard = false

    init(plan: TrainingPlan) { original = plan; _draft = State(initialValue: plan) }

    private var cleanName: String { draft.name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            ScrollView { content.padding(Theme.Space.l) }
                .scrollDismissesKeyboard(.interactively)
                .trainingScreen()
                .navigationTitle(original.name.isEmpty ? "Neuer Plan" : "Plan bearbeiten").navigationBarTitleDisplayMode(.inline)
                .toolbar { bar }
        }
        .tint(Theme.load)
        .interactiveDismissDisabled(draft != original)
        .sheet(item: $unit) { item in
            PlanEinheitEditor(entwurf: item, save: { store($0, week: item.week) }, remove: item.isNew ? nil : { draft.weeks[item.week].removeAll { $0.id == item.unit.id } })
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            VStack(alignment: .leading, spacing: Theme.Space.m) {
                TextField("Name des Plans", text: $draft.name).font(.title3.weight(.medium)).frame(minHeight: 44)
                Divider().overlay(Theme.line)
                TextField("Ziel, z. B. drei Mal Kraft pro Woche", text: $draft.goal, axis: .vertical).font(.subheadline).frame(minHeight: 44)
                Divider().overlay(Theme.line)
                HStack { Text("Beginnt am Montag"); Spacer(); PlanStartwahl(start: $draft.start).labelsHidden() }
            }
            .foregroundStyle(Theme.text).glassCard()
            ForEach(draft.weeks.indices, id: \.self) { index in week(index) }
            Button("Woche hinzufügen", systemImage: "plus") { draft.weeks.append([]) }.buttonStyle(.glass).controlSize(.large).frame(maxWidth: .infinity).disabled(draft.weeks.count >= 52)
            Text("Tage ohne Einheit sind Ruhetage.").font(.footnote).foregroundStyle(Theme.textSoft)
        }
    }

    @ViewBuilder private func week(_ index: Int) -> some View {
        SectionHeader("Woche \(index + 1)") {
            Menu {
                Button("Woche duplizieren", systemImage: "plus.square.on.square") { duplicateWeek(index) }
                if draft.weeks.count > 1 { Button("Woche löschen", systemImage: "trash", role: .destructive) { draft.weeks.remove(at: index) } }
            } label: { Image(systemName: "ellipsis").frame(width: 44, height: 44).contentShape(.rect) }
            .accessibilityLabel("Optionen für Woche \(index + 1)")
        }
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            ForEach(1...7, id: \.self) { weekday in day(weekday, week: index) }
        }
        .glassCard()
    }

    private func day(_ weekday: Int, week: Int) -> some View {
        let units = draft.weeks.indices.contains(week) ? draft.weeks[week].filter { $0.weekday == weekday } : []
        return HStack(alignment: .top, spacing: Theme.Space.m) {
            Text(TrainingText.weekdaysShort[weekday - 1]).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.textSoft).frame(width: 28, height: 44, alignment: .leading)
                .accessibilityLabel(TrainingText.weekday(weekday))
            VStack(alignment: .leading, spacing: Theme.Space.xs) {
                if units.isEmpty { Text("Ruhetag").font(.subheadline).foregroundStyle(Theme.textFaint).frame(minHeight: 44) }
                ForEach(units) { item in
                    Button { unit = PlanEinheitEntwurf(week: week, unit: item, isNew: false) } label: {
                        Label("\(item.title), \(Format.duration(Double(item.targetMinutes)))", systemImage: item.kind.symbol).foregroundStyle(Theme.text)
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(.rect)
                    }
                    .buttonStyle(.plain).accessibilityHint("Einheit bearbeiten")
                }
            }
            Spacer(minLength: 0)
            Button { unit = PlanEinheitEntwurf(week: week, unit: PlannedWorkout(weekday: weekday, title: "", kind: .strength), isNew: true) } label: {
                Image(systemName: "plus").frame(width: 44, height: 44).contentShape(.rect)
            }
            .accessibilityLabel("Einheit am \(TrainingText.weekday(weekday)) hinzufügen")
        }
    }

    @ToolbarContentBuilder private var bar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("Abbrechen") { if draft == original { dismiss() } else { asksDiscard = true } }
                .confirmationDialog("Änderungen verwerfen?", isPresented: $asksDiscard, titleVisibility: .visible) { Button("Verwerfen", role: .destructive) { dismiss() } }
        }
        ToolbarItem(placement: .confirmationAction) { Button("Sichern", action: save).disabled(cleanName.isEmpty || draft.trainingUnits.isEmpty) }
    }

    private func duplicateWeek(_ index: Int) {
        let copy = draft.weeks[index].map { PlannedWorkout(weekday: $0.weekday, title: $0.title, kind: $0.kind, routineID: $0.routineID, targetMinutes: $0.targetMinutes) }
        draft.weeks.insert(copy, at: index + 1)
    }

    private func store(_ item: PlannedWorkout, week: Int) {
        if let i = draft.weeks[week].firstIndex(where: { $0.id == item.id }) { draft.weeks[week][i] = item } else { draft.weeks[week].append(item) }
        draft.weeks[week].sort { $0.weekday < $1.weekday }
    }

    private func save() {
        var plan = draft
        plan.name = cleanName
        model.savePlan(plan)
        dismiss()
    }
}

struct PlanEinheitEntwurf: Identifiable {
    var id: UUID { unit.id }
    let week: Int, unit: PlannedWorkout, isNew: Bool
}

/// Eine Einheit des Plans: Tag, Art, Routine, Dauer.
private struct PlanEinheitEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let save: (PlannedWorkout) -> Void, remove: (() -> Void)?
    @State private var unit: PlannedWorkout
    private let isNew: Bool

    init(entwurf: PlanEinheitEntwurf, save: @escaping (PlannedWorkout) -> Void, remove: (() -> Void)?) {
        self.save = save; self.remove = remove; isNew = entwurf.isNew; _unit = State(initialValue: entwurf.unit)
    }

    private var routine: Routine? { model.data.routines.first { $0.id == unit.routineID } }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Tag", selection: $unit.weekday) { ForEach(1...7, id: \.self) { day in Text(TrainingText.weekday(day)).tag(day) } }
                    Picker("Art", selection: $unit.kind) { ForEach(WorkoutKind.allCases) { kind in Label(kind.name, systemImage: kind.symbol).tag(kind) } }
                    if unit.kind.isStrength {
                        Picker("Routine", selection: $unit.routineID) {
                            Text("Ohne Routine").tag(UUID?.none)
                            ForEach(model.data.routines) { item in Text(item.name).tag(UUID?.some(item.id)) }
                        }
                    }
                    Stepper("Dauer: \(Format.duration(Double(unit.targetMinutes)))", value: $unit.targetMinutes, in: 10...300, step: 5)
                }
                .listRowBackground(Theme.card)
                Section { TextField(fallbackTitle, text: $unit.title) } header: { Text("Titel") } footer: { Text("Leer lassen, um „\(fallbackTitle)“ zu benutzen.") }
                    .listRowBackground(Theme.card)
                if let remove {
                    Button("Einheit löschen", role: .destructive) { remove(); dismiss() }.foregroundStyle(Theme.attention).listRowBackground(Theme.card)
                }
            }
            .scrollContentBackground(.hidden)
            .trainingScreen()
            .navigationTitle(isNew ? "Neue Einheit" : "Einheit").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Übernehmen", action: apply) }
            }
        }
        .tint(Theme.load)
    }

    private var fallbackTitle: String { unit.kind.isStrength ? routine?.name ?? unit.kind.name : unit.kind.name }

    private func apply() {
        var result = unit
        result.title = unit.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if result.title.isEmpty { result.title = fallbackTitle }
        if !result.kind.isStrength { result.routineID = nil }
        save(result)
        dismiss()
    }
}
