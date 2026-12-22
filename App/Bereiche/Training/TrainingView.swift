import LichtstandKit
import LichtstandUI
import SwiftUI

/// Hauptseite Training.
struct TrainingView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @State private var flow = TrainingAblauf()
    @State private var day = DayKey.today
    @State private var knownToday = DayKey.today

    var body: some View {
        @Bindable var flow = flow
        return NavigationStack {
            ScrollView { content.padding(.horizontal, Theme.Space.l).padding(.bottom, Theme.Space.xxl) }
                .refreshable { await model.refresh() }
                .trainingScreen()
                .toolbar { HauptToolbar() }
        }
        .environment(flow)
        .fullScreenCover(item: $flow.running) { session in KraftView(session: session) }
        .sheet(item: $flow.entry) { preset in TrainingEintragenView(vorgabe: preset) }
        .onChange(of: scenePhase) { _, phase in if phase == .active { rollOver() } }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            Text("Training").font(.pageTitle).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
                .confirmationDialog("Es läuft noch ein Training", isPresented: conflictShown, titleVisibility: .visible) {
                    Button("Weitermachen") { flow.resume(model) }
                    Button("Verwerfen und neu beginnen", role: .destructive) { if let start = flow.conflict { flow.begin(start, model: model) } }
                } message: { Text("„\(model.openSession?.title ?? "")“ ist noch nicht beendet.") }
            if case .failed(let reason) = model.phase {
                EmptyNote(symbol: "exclamationmark.triangle", title: "Apple Health antwortet nicht", text: reason, actionTitle: "Erneut versuchen") { Task { await model.refresh() } }
            }
            if model.needsHealthAccess { TrainingHealthHinweis() }
            if let open = model.openSession { TrainingWeitermachen(session: open) { flow.resume(model) } }
            TrainingWochenleiste(day: $day)
            TrainingTag(day: day)
            TrainingPlanKarte(day: day)
            TrainingRoutinen()
            // Ohne Apple Health und ohne eigene Einträge bleiben die Auswertungen weg, statt drei leere Karten zu zeigen.
            if !model.needsHealthAccess || model.output.training != nil { TrainingStandKarte(report: model.output.training) }
            if !model.needsHealthAccess || !model.finishedSessions.isEmpty {
                TrainingMuskelKarte(report: model.output.strength)
                TrainingVolumenKarte(report: model.output.strength)
            }
        }
    }

    private var conflictShown: Binding<Bool> { Binding(get: { flow.conflict != nil }, set: { if !$0 { flow.conflict = nil } }) }

    /// Nach Mitternacht nicht auf dem gestrigen „Heute“ stehen bleiben.
    private func rollOver() {
        guard knownToday != .today else { return }
        if day == knownToday { day = .today }
        knownToday = .today
    }
}

/// Dezenter Hinweis: Eigene Trainings gehen auch ohne Apple Health.
private struct TrainingHealthHinweis: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Trainings von deiner Uhr erscheinen hier, sobald Lichtstand Apple Health lesen darf.")
                .font(.footnote).foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true)
            Button("Zugriff erlauben") { Task { await model.requestHealthAccess() } }
                .buttonStyle(TextButtonStyle(alignment: .leading)).font(.footnote.weight(.semibold)).foregroundStyle(Theme.load)
        }
    }
}

/// Offene Einheit fortsetzen, auch nach einem Neustart der App.
private struct TrainingWeitermachen: View {
    let session: StrengthSession, resume: () -> Void
    private var sets: [StrengthSet] { session.blocks.flatMap(\.sets) }
    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            HStack(alignment: .firstTextBaseline) {
                Text(session.title).font(.sectionTitle).foregroundStyle(Theme.text)
                Spacer()
                Text(session.start, style: .timer).font(.body.monospacedDigit()).foregroundStyle(Theme.load).multilineTextAlignment(.trailing).frame(maxWidth: 90, alignment: .trailing)
            }
            Text("Läuft noch, \(sets.filter(\.done).count) von \(TrainingText.count(sets.count, "Satz", "Sätzen")) erledigt.").font(.subheadline).foregroundStyle(Theme.textSoft)
            TrainingHauptknopf("Weitermachen", symbol: "play.fill", action: resume)
        }
        .glassCard()
    }
}

// MARK: Woche

/// Wischbare Wochen. Jeder Tag zeigt, ob etwas geplant, erledigt oder Ruhe ist.
/// Überschrift, Pfeile und Streifen hängen alle an `week`. Es startet leer, weil `scrollPosition(id:)` einen Startwert nicht übernimmt.
private struct TrainingWochenleiste: View {
    @Binding var day: DayKey
    @State private var week: DayKey?

    private static let weeksBefore = 52, weeksAfter = 26
    private let mondays: [DayKey] = {
        let monday = DayKey.today.trainingMonday
        return (-Self.weeksBefore...Self.weeksAfter).map { monday.adding($0 * 7) }
    }()
    /// Anteil der Strecke, an dem die laufende Woche steht.
    private let currentPlace = UnitPoint(x: Double(Self.weeksBefore) / Double(Self.weeksBefore + Self.weeksAfter), y: 0.5)

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            HStack(spacing: 0) {
                Text(title).font(.sectionTitle).foregroundStyle(Theme.text)
                Spacer()
                if day != .today || week != DayKey.today.trainingMonday { Button("Heute") { day = .today; show(DayKey.today.trainingMonday) }.buttonStyle(TextButtonStyle()).font(.subheadline).foregroundStyle(Theme.load).padding(.trailing, Theme.Space.s) }
                step("chevron.left", label: "Vorige Woche", by: -7)
                step("chevron.right", label: "Nächste Woche", by: 7)
            }
            ScrollView(.horizontal) {
                LazyHStack(spacing: 0) { ForEach(mondays) { monday in TrainingWoche(monday: monday, day: $day).containerRelativeFrame(.horizontal).id(monday) } }
                    .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging).scrollPosition(id: $week).defaultScrollAnchor(currentPlace).scrollIndicators(.hidden)
            .fixedSize(horizontal: false, vertical: true)
        }
        .onAppear { if week == nil { week = day.trainingMonday } }
        .onChange(of: day) { _, new in if week != new.trainingMonday { show(new.trainingMonday) } }
    }

    private var title: String {
        let week = self.week ?? day.trainingMonday
        switch week.days(since: DayKey.today.trainingMonday) {
        case 0: return "Diese Woche"
        case -7: return "Letzte Woche"
        case 7: return "Nächste Woche"
        default: return "\(TrainingText.shortDate(week.start())) bis \(TrainingText.shortDate(week.adding(6).start()))"
        }
    }
    private func show(_ monday: DayKey) { withAnimation(.smooth) { week = monday } }
    private func step(_ symbol: String, label: String, by days: Int) -> some View {
        let target = (week ?? day.trainingMonday).adding(days)
        return Button { show(target) } label: { Image(systemName: symbol).frame(width: 44, height: 44).contentShape(.rect) }
            .accessibilityLabel(label).disabled(!mondays.contains(target))
    }
}

private struct TrainingWoche: View {
    let monday: DayKey
    @Binding var day: DayKey
    var body: some View {
        HStack(spacing: Theme.Space.xs) {
            ForEach(0..<7, id: \.self) { offset in
                let item = monday.adding(offset)
                TrainingTagZelle(day: item, isSelected: item == day) { day = item }
            }
        }
    }
}

private struct TrainingTagZelle: View {
    @Environment(AppModel.self) private var model
    let day: DayKey, isSelected: Bool, select: () -> Void

    private enum Mark { case done(String), planned(String), missed(String), rest, none }

    var body: some View {
        let mark = self.mark
        return Button(action: select) {
            VStack(spacing: Theme.Space.xs) {
                Text(TrainingText.weekdaysShort[day.trainingWeekday - 1]).font(.caption).foregroundStyle(Theme.textFaint)
                window(mark)
                Text("\(day.day)").font(.footnote.weight(day == .today ? .bold : .regular).monospacedDigit()).foregroundStyle(day == .today ? Theme.load : Theme.textSoft)
            }
            .frame(maxWidth: .infinity).padding(.vertical, Theme.Space.s)
            .background(RoundedRectangle(cornerRadius: Theme.Radius.small).fill(isSelected ? Theme.cardStrong : Color.clear))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(TrainingText.day(day)), \(spoken(mark))")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    private var mark: Mark {
        let units = model.plannedUnits(on: day), activities = model.trainingActivities(on: day), completed = model.completedUnits(on: day)
        if let first = activities.first { return .done(first.kind.symbol) }
        if let unit = units.first(where: { !completed.contains($0.id) }) { return day < .today ? .missed(unit.kind.symbol) : .planned(unit.kind.symbol) }
        if let unit = units.first { return .done(unit.kind.symbol) }
        // Ruhetag: im Plan frei, oder vergangen ohne Training.
        return day < .today || model.activePlan?.weekIndex(for: day) != nil ? .rest : .none
    }

    private func window(_ mark: Mark) -> some View {
        ZStack {
            switch mark {
            case .done(let symbol): ArchShape().fill(Theme.load); Image(systemName: symbol).foregroundStyle(Theme.onAccent)
            case .planned(let symbol): ArchShape().strokeBorder(Theme.load, lineWidth: 1.5); Image(systemName: symbol).foregroundStyle(Theme.load)
            case .missed(let symbol): ArchShape().strokeBorder(Theme.textFaint, style: StrokeStyle(lineWidth: 1, dash: [3, 3])); Image(systemName: symbol).foregroundStyle(Theme.textFaint)
            case .rest: ArchShape().fill(Theme.card); Image(systemName: "moon.zzz").foregroundStyle(Theme.textFaint)
            case .none: ArchShape().fill(Theme.card)
            }
        }
        .font(.caption).dynamicTypeSize(...DynamicTypeSize.xLarge).frame(width: 32, height: 42)
    }

    private func spoken(_ mark: Mark) -> String {
        switch mark {
        case .done: "Training erledigt"
        case .planned: "Training geplant"
        case .missed: "geplant, noch offen"
        case .rest: "Ruhetag"
        case .none: "nichts geplant"
        }
    }
}

// MARK: Tag

/// Hinweise, geplante Einheiten und Aktivitäten des gewählten Tages.
private struct TrainingTag: View {
    @Environment(AppModel.self) private var model
    @Environment(TrainingAblauf.self) private var flow
    let day: DayKey

    var body: some View {
        let units = model.plannedUnits(on: day), activities = model.trainingActivities(on: day), completed = model.completedUnits(on: day)
        SectionHeader(TrainingText.day(day)) {
            if day <= .today { Button("Eintragen", systemImage: "plus") { flow.entry = TrainingEintragVorgabe(day: day) } }
        }
        ForEach((model.report(day)?.briefings ?? []).filter { $0.topic == .training || $0.topic == .load }) { hint in
            VStack(alignment: .leading, spacing: Theme.Space.xs) {
                Text(hint.title).font(.headline).foregroundStyle(Theme.text)
                Text(hint.text).font(.subheadline).foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true)
            }
            .glassCard().accessibilityElement(children: .combine)
        }
        if let plan = model.activePlan { ForEach(units) { unit in planned(unit, plan: plan, isCompleted: completed.contains(unit.id)) } }
        ForEach(activities) { workout in
            NavigationLink { TrainingDetailView(workout: workout) } label: {
                TrainingZeile(symbol: workout.kind.symbol, title: workout.title ?? workout.kind.name, detail: detail(workout)) { TrainingPfeil() }.glassCard(interactive: true)
            }
            .buttonStyle(.plain)
        }
        if units.isEmpty, activities.isEmpty { empty }
    }

    @ViewBuilder private var empty: some View {
        if day > .today {
            EmptyNote(symbol: "moon.zzz", title: "Nichts geplant", text: "An diesem Tag steht keine Einheit in deinem Plan.")
        } else {
            EmptyNote(symbol: "figure.cooldown", title: "Kein Training", text: "Ohne Uhr trainiert? Trag Dauer und Anstrengung ein, dann zählt es zu deiner Belastung.",
                      actionTitle: "Training eintragen") { flow.entry = TrainingEintragVorgabe(day: day) }
        }
    }

    private func planned(_ unit: PlannedWorkout, plan: TrainingPlan, isCompleted: Bool) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            TrainingZeile(symbol: unit.kind.symbol, title: unit.title, detail: TrainingText.joined([isCompleted ? "Erledigt" : "Geplant", Format.duration(Double(unit.targetMinutes))])) { PlanHaken(unit: unit, planID: plan.id, isCompleted: isCompleted) }
            if !isCompleted, day <= .today || unit.kind.isStrength {
                TrainingHauptknopf(unit.kind.isStrength ? "Starten" : "Eintragen", symbol: unit.kind.isStrength ? "play.fill" : "plus") { flow.start(unit, plan: plan, day: day, model: model) }
            }
        }
        .glassCard()
    }

    private func detail(_ workout: Workout) -> String {
        var parts = ["\(Format.time(workout.start)) Uhr", Format.duration(workout.minutes)]
        if let average = workout.averageHeartRate { parts.append("Puls \(Format.number(average))") }
        if let effort = workout.effort { parts.append("Anstrengung \(Format.number(effort))") }
        return TrainingText.joined(parts)
    }
}

// MARK: Plan und Routinen

private struct TrainingPlanKarte: View {
    @Environment(AppModel.self) private var model
    let day: DayKey

    var body: some View {
        SectionHeader("Plan") { NavigationLink("Alle Pläne") { PlaeneView() } }
        if let plan = model.activePlan {
            NavigationLink { PlanDetailView(planID: plan.id) } label: { card(plan) }.buttonStyle(.plain)
        } else {
            VStack(spacing: Theme.Space.s) {
                Text("Kein aktiver Plan").font(.headline).foregroundStyle(Theme.text)
                Text("Ein Plan sagt dir, was wann dran ist, und zeigt deinen Fortschritt.").font(.subheadline).foregroundStyle(Theme.textSoft).multilineTextAlignment(.center)
                NavigationLink("Plan wählen") { PlaeneView() }.buttonStyle(.glass).controlSize(.large)
            }
            .frame(maxWidth: .infinity).glassCard(padding: Theme.Space.xl)
        }
    }

    private func card(_ plan: TrainingPlan) -> some View {
        let index = plan.weekIndex(for: day), week = index.map { plan.weeks[$0] } ?? [], completed = model.completedUnits(in: plan), done = week.filter { completed.contains($0.id) }.count
        return VStack(alignment: .leading, spacing: Theme.Space.m) {
            HStack { Text(plan.name).font(.headline).foregroundStyle(Theme.text); Spacer(); TrainingPfeil() }
            if let index {
                ValueLine("Woche \(index + 1) von \(plan.weeks.count)", week.isEmpty ? "Ruhewoche" : "\(done) von \(week.count) erledigt", color: Theme.textSoft).font(.subheadline)
                LevelBar(value: week.isEmpty ? 0 : Double(done) / Double(week.count), color: Theme.load)
            } else {
                Text(day < plan.start ? "Beginnt am \(TrainingText.fullDate(plan.start.start()))." : "Der Plan ging bis \(TrainingText.fullDate(plan.trainingLastDay.start())). Tippe, um ihn zu beenden.")
                    .font(.subheadline).foregroundStyle(Theme.textSoft)
            }
        }
        .glassCard(interactive: true).accessibilityElement(children: .combine)
    }
}

private struct TrainingRoutinen: View {
    @Environment(AppModel.self) private var model
    @Environment(TrainingAblauf.self) private var flow

    var body: some View {
        SectionHeader("Routinen") { NavigationLink("Verwalten") { RoutinenView() } }
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            ForEach(model.data.routines) { routine in
                button(routine.name, detail: routine.blocks.map { model.exerciseName($0.exerciseID) }.joined(separator: ", "), symbol: "dumbbell.fill") {
                    flow.start(TrainingStart(title: routine.name, routineID: routine.id), model: model)
                }
                Divider().overlay(Theme.line)
            }
            button("Freies Training", detail: "Ohne Vorlage, Übungen kommen unterwegs dazu", symbol: "plus") { flow.start(TrainingStart(title: "Freies Training"), model: model) }
        }
        .glassCard()
    }

    private func button(_ title: String, detail: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            TrainingZeile(symbol: symbol, title: title, detail: detail, detailLines: 2) { Image(systemName: "play.fill").foregroundStyle(Theme.load).accessibilityHidden(true) }
        }
        .buttonStyle(.plain).accessibilityHint("Startet das Training")
    }
}
