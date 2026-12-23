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
        TrainingSeite {
            TrainingAbschnitt("Deine Pläne") {
                if plans.isEmpty {
                    EmptyNote(symbol: "calendar", title: "Noch kein Plan", text: "Starte eine Vorlage weiter unten oder stell dir deine Wochen selbst zusammen.",
                              actionTitle: "Eigenen Plan erstellen") { editing = Self.empty() }
                }
                ForEach(plans) { plan in
                    NavigationLink { PlanDetailView(planID: plan.id) } label: {
                        if plan.status == .active { PlanKarte(plan: plan, day: .today, showsWeeks: true) } else { row(plan, detail: "\(plan.status.trainingName), \(progress(plan))") }
                    }
                    .buttonStyle(.card)
                }
            }
            TrainingAbschnitt("Vorlagen") {
                if templates.isEmpty { Text("Es gibt gerade keine Vorlagen.").font(.subheadline).foregroundStyle(Theme.textSoft) }
                ForEach(templates) { plan in
                    NavigationLink { PlanVorlageView(template: plan) } label: { row(plan, detail: "\(TrainingText.count(plan.weeks.count, "Woche", "Wochen")). \(plan.goal)") }.buttonStyle(.card)
                }
            }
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
        let kind = plan.trainingMainKind
        return TrainingZeile(symbol: kind.trainingSymbol, title: plan.name, detail: detail, detailLines: 3, color: kind.trainingColor) { TrainingPfeil() }.glassCard()
    }
    private func progress(_ plan: TrainingPlan) -> String {
        let units = plan.trainingUnits
        return "\(model.completedUnits(in: plan).count) von \(TrainingText.count(units.count, "Einheit", "Einheiten")) erledigt"
    }
    static func empty() -> TrainingPlan { TrainingPlan(name: "", start: DayKey.today.trainingMonday, weeks: [[]]) }
}

extension TrainingPlan {
    /// Häufigste Sportart, gibt dem Plan Symbol und Farbe.
    var trainingMainKind: WorkoutKind {
        let counts = Dictionary(grouping: trainingUnits, by: \.kind).mapValues(\.count)
        return counts.max { ($0.value, $0.key.rawValue) < ($1.value, $1.key.rawValue) }?.key ?? .strength
    }
}

/// Laufender Plan mit Ring für die Woche des Tages. `showsWeeks` zeigt darunter alle Wochen.
struct PlanKarte: View {
    @Environment(AppModel.self) private var model
    let plan: TrainingPlan, day: DayKey
    var showsWeeks = false

    var body: some View {
        let completed = model.completedUnits(in: plan), week = plan.weekIndex(for: day).map { plan.weeks[$0] } ?? []
        let done = week.filter { completed.contains($0.id) }.count
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            HStack(spacing: 15) {
                SegmentRing(done: done, total: week.count, symbol: plan.trainingMainKind.trainingSymbol).frame(width: 44, height: 44)
                VStack(alignment: .leading, spacing: 2) {
                    label
                    Text(plan.name).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text)
                    Text(detail(done: done, total: week.count)).font(.footnote).foregroundStyle(Theme.textSoft)
                }
                .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                TrainingPfeil()
            }
            if showsWeeks { PlanWochenbalken(plan: plan, completed: completed) }
        }
        .glassCard().accessibilityElement(children: .combine)
    }

    @ViewBuilder private var label: some View {
        let font = Font.footnote.weight(.semibold)
        if let index = plan.weekIndex(for: day) {
            Text(TrainingText.week(index)).font(font).foregroundStyle(Theme.good)
        } else if day < plan.start {
            Text("Startet noch").font(font).foregroundStyle(Theme.textSoft)
        } else {
            Text("Zeitraum vorbei").font(font).foregroundStyle(Theme.attention)
        }
    }

    private func detail(done: Int, total: Int) -> String {
        if plan.weekIndex(for: day) != nil { return total == 0 ? "Ruhewoche" : "\(done)/\(total) Trainings abgeschlossen" }
        return day < plan.start ? "Beginnt am \(TrainingText.fullDate(plan.start.start()))" : "Lief bis \(TrainingText.longDate(plan.trainingLastDay.start())). Tippe, um ihn zu beenden."
    }
}

/// Ein Balken je Woche, gefüllt mit dem Anteil der erledigten Einheiten. Die laufende Woche ist hervorgehoben.
struct PlanWochenbalken: View {
    let plan: TrainingPlan, completed: Set<UUID>

    private var current: Int? { plan.status == .active ? plan.weekIndex(for: .today) : nil }
    private func done(_ week: [PlannedWorkout]) -> Int { week.filter { completed.contains($0.id) }.count }

    var body: some View {
        HStack(spacing: plan.weeks.count > 16 ? 2 : 6) {
            ForEach(Array(plan.weeks.enumerated()), id: \.offset) { index, week in column(index, week) }
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Fortschritt je Woche").accessibilityValue(spoken)
    }

    private func column(_ index: Int, _ week: [PlannedWorkout]) -> some View {
        let share = week.isEmpty ? 0 : Double(done(week)) / Double(week.count), isCurrent = index == current
        return VStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Theme.track)
                .overlay { GeometryReader { geo in Theme.accent.frame(height: geo.size.height * share).frame(maxHeight: .infinity, alignment: .bottom) } }
                .clipShape(.rect(cornerRadius: 7, style: .continuous))
                .overlay { if isCurrent { RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Theme.accent, lineWidth: 1.5) } }
                .frame(height: 40)
            if plan.weeks.count <= 16 {
                Text("\(index + 1)").font(.caption2.weight(isCurrent ? .bold : .medium).monospacedDigit()).foregroundStyle(isCurrent ? Theme.text : Theme.textFaint)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var spoken: String {
        plan.weeks.enumerated().map { "Woche \($0.offset + 1): \(done($0.element)) von \($0.element.count)" }.joined(separator: ", ")
    }
}

/// Kopf einer Planseite: Zeichen, Stand, Name und Ziel in der Mitte.
private struct PlanKopf<Mark: View>: View {
    let word: String, color: Color, name: String, goal: String
    @ViewBuilder let mark: () -> Mark
    var body: some View {
        VStack(spacing: Theme.Space.m) {
            mark().frame(width: 88, height: 88)
            VStack(spacing: 4) {
                Text(word).font(.subheadline.weight(.semibold)).foregroundStyle(color)
                PageTitle(name, alignment: .center)
                if !goal.isEmpty { Text(goal).font(.subheadline).foregroundStyle(Theme.textSoft).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true) }
            }
        }
        .frame(maxWidth: .infinity).padding(.horizontal, Theme.Space.s).padding(.bottom, Theme.Space.xs)
    }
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
        let kind = template.trainingMainKind
        return TrainingSeite {
            PlanKopf(word: TrainingText.count(template.weeks.count, "Woche", "Wochen"), color: kind.trainingColor, name: template.name, goal: template.goal) {
                TrainingSymbol(kind.trainingSymbol, color: kind.trainingColor, size: 88)
            }
            VStack(spacing: Theme.Space.m) {
                HStack { Text("Beginnt am Montag").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text); Spacer(); PlanStartwahl(start: $start).labelsHidden() }.rowCard()
                TrainingHauptknopf("Plan starten", symbol: "play.fill") { if model.activePlan == nil { begin() } else { asksReplace = true } }
                    .confirmationDialog("Aktiven Plan wechseln?", isPresented: $asksReplace, titleVisibility: .visible) { Button("Wechseln") { begin() } } message: {
                        Text("„\(model.activePlan?.name ?? "")“ wird pausiert. Du kannst ihn später fortsetzen.")
                    }
            }
            PlanWochen(plan: template, isInteractive: false)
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
            TrainingAbschnitt(TrainingText.week(index)) {
                if isInteractive { Text(dates(index)) }
            } content: {
                VStack(alignment: .leading, spacing: Theme.Space.m) {
                    if week.isEmpty { Text("Ruhewoche ohne Einheiten").font(.subheadline).foregroundStyle(Theme.textSoft) }
                    ForEach(week.sorted { $0.weekday < $1.weekday }) { unit in row(unit, isCompleted: completed.contains(unit.id)) }
                }
                .glassCard()
            }
        }
    }

    private func dates(_ index: Int) -> String {
        "\(TrainingText.shortDate(plan.trainingDay(week: index, weekday: 1).start())) bis \(TrainingText.shortDate(plan.trainingDay(week: index, weekday: 7).start()))"
    }

    private func row(_ unit: PlannedWorkout, isCompleted: Bool) -> some View {
        TrainingZeile(symbol: unit.kind.trainingSymbol, title: unit.title, detail: TrainingText.joined([TrainingText.weekday(unit.weekday), Format.duration(Double(unit.targetMinutes))]), color: unit.kind.trainingColor) {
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
        TrainingSeite {
            if let plan { content(plan) } else {
                EmptyNote(symbol: "calendar", title: "Plan nicht gefunden", text: "Er wurde gelöscht.", actionTitle: "Zurück") { dismiss() }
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

    @ViewBuilder private func content(_ plan: TrainingPlan) -> some View {
        let completed = model.completedUnits(in: plan), index = plan.status == .active ? plan.weekIndex(for: .today) : nil
        PlanKopf(word: index.map { TrainingText.week($0, of: plan) } ?? plan.status.trainingName, color: index == nil ? Theme.textSoft : Theme.good, name: plan.name, goal: plan.goal) {
            ring(plan, week: index.map { plan.weeks[$0] }, completed: completed)
        }
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            ValueLine("Erledigt", "\(completed.count) von \(TrainingText.count(plan.trainingUnits.count, "Einheit", "Einheiten"))").font(.subheadline.weight(.semibold))
            PlanWochenbalken(plan: plan, completed: completed)
            Text("\(TrainingText.longDate(plan.start.start())) bis \(TrainingText.longDate(plan.trainingLastDay.start()))").font(.footnote).foregroundStyle(Theme.textSoft)
        }
        .glassCard()
        mainAction(plan)
        PlanWochen(plan: plan, isInteractive: plan.status == .active || plan.status == .paused)
    }

    /// Im laufenden Plan die Einheiten dieser Woche, sonst die ganz erledigten Wochen.
    private func ring(_ plan: TrainingPlan, week: [PlannedWorkout]?, completed: Set<UUID>) -> some View {
        let symbol = plan.trainingMainKind.trainingSymbol
        let fullWeeks = plan.weeks.filter { week in !week.isEmpty && week.allSatisfy { completed.contains($0.id) } }.count
        let done = week.map { $0.filter { completed.contains($0.id) }.count } ?? fullWeeks
        return SegmentRing(done: done, total: week?.count ?? plan.weeks.count, symbol: symbol, lineWidth: 7)
    }

    @ViewBuilder private func mainAction(_ plan: TrainingPlan) -> some View {
        switch plan.status {
        case .active:
            HStack(spacing: Theme.Space.m) {
                Button("Pausieren", systemImage: "pause.fill") { var next = plan; next.status = .paused; model.savePlan(next) }
                Button("Beenden", systemImage: "flag.checkered") { asksFinish = true }
            }
            .buttonStyle(.trainingNebenBreit)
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
            TrainingSeite { content }
                .scrollDismissesKeyboard(.interactively)
                .trainingScreen()
                .navigationTitle(original.name.isEmpty ? "Neuer Plan" : "Plan bearbeiten").navigationBarTitleDisplayMode(.inline)
                .toolbar { bar }
        }
        .tint(Theme.accent)
        .interactiveDismissDisabled(draft != original)
        .sheet(item: $unit) { item in
            PlanEinheitEditor(entwurf: item, save: { store($0, week: item.week) }, remove: item.isNew ? nil : { draft.weeks[item.week].removeAll { $0.id == item.unit.id } })
        }
    }

    @ViewBuilder private var content: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            TextField("Name des Plans", text: $draft.name).font(.title3.weight(.semibold)).frame(minHeight: 44)
            Divider().overlay(Theme.line)
            TextField("Ziel, z. B. drei Mal Kraft pro Woche", text: $draft.goal, axis: .vertical).font(.subheadline).frame(minHeight: 44)
            Divider().overlay(Theme.line)
            HStack { Text("Beginnt am Montag"); Spacer(); PlanStartwahl(start: $draft.start).labelsHidden() }.font(.subheadline)
        }
        .foregroundStyle(Theme.text).glassCard()
        ForEach(draft.weeks.indices, id: \.self) { index in week(index) }
        VStack(spacing: Theme.Space.m) {
            Button("Woche hinzufügen", systemImage: "plus") { draft.weeks.append([]) }.buttonStyle(.trainingNebenBreit).disabled(draft.weeks.count >= 52)
            Text("Tage ohne Einheit sind Ruhetage.").font(.footnote).foregroundStyle(Theme.textSoft)
        }
    }

    private func week(_ index: Int) -> some View {
        TrainingAbschnitt(TrainingText.week(index)) {
            Menu {
                Button("Woche duplizieren", systemImage: "plus.square.on.square") { duplicateWeek(index) }
                if draft.weeks.count > 1 { Button("Woche löschen", systemImage: "trash", role: .destructive) { draft.weeks.remove(at: index) } }
            } label: { Image(systemName: "ellipsis").frame(width: 44, height: 44).contentShape(.rect) }
            .accessibilityLabel("Optionen für Woche \(index + 1)")
        } content: {
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                ForEach(1...7, id: \.self) { weekday in day(weekday, week: index) }
            }
            .glassCard()
        }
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
                        HStack(spacing: 10) {
                            TrainingSymbol(item.kind.trainingSymbol, color: item.kind.trainingColor, size: 30)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(item.title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text)
                                Text(Format.duration(Double(item.targetMinutes))).font(.footnote).foregroundStyle(Theme.textSoft)
                            }
                            .multilineTextAlignment(.leading)
                        }
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(.rect)
                    }
                    .buttonStyle(.plain).accessibilityHint("Einheit bearbeiten")
                }
            }
            Spacer(minLength: 0)
            Button { unit = PlanEinheitEntwurf(week: week, unit: PlannedWorkout(weekday: weekday, title: "", kind: .strength), isNew: true) } label: {
                Image(systemName: "plus").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text).frame(width: 33, height: 33).background(Theme.cardStrong, in: .circle)
                    .frame(width: 44, height: 44).contentShape(.rect)
            }
            .buttonStyle(.plain).accessibilityLabel("Einheit am \(TrainingText.weekday(weekday)) hinzufügen")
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
                    Button("Einheit löschen", role: .destructive) { remove(); dismiss() }.foregroundStyle(Theme.alert).listRowBackground(Theme.card)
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
        .tint(Theme.accent)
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
