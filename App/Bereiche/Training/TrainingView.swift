import LichtstandKit
import LichtstandUI
import SwiftUI

/// Hauptseite Fitness.
struct TrainingView: View {
    @Environment(AppModel.self) private var model
    @State private var flow = TrainingAblauf()
    @State private var day = DayKey.today
    @State private var picksDay = false
    @State private var page: Unterseite?

    /// Seiten aus dem Menü oben rechts.
    private enum Unterseite: Hashable { case exercises, routines, plans }

    var body: some View {
        @Bindable var flow = flow
        return NavigationStack {
            TrainingSeite { content }
                .refreshable { await model.refresh(); Kartenvorrat.shared.refresh(model, isPulled: true) }
                .trainingScreen()
                .shownPage(.training)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { bar }
                .navigationDestination(item: $page) { page in destination(page) }
        }
        .environment(flow)
        .fullScreenCover(item: $flow.running) { session in KraftView(session: session) }
        .sheet(item: $flow.entry) { preset in TrainingEintragenView(vorgabe: preset) }
        .sheet(isPresented: $picksDay) { TrainingTagesauswahl(day: $day) }
        // Hängt an der ganzen Navigation, damit die Frage auch beim Start aus einer Unterseite erscheint.
        .rueckfrage("Es läuft noch ein Training", isPresented: conflictShown, presenting: flow.conflict) { start in
            Button("Weitermachen") { flow.resume(model) }
            Button("Verwerfen und neu beginnen", role: .destructive) { flow.begin(start, model: model) }
            Button("Abbrechen", role: .cancel) { flow.conflict = nil }
        } message: { _ in Text("„\(model.openSession?.title ?? "")“ ist noch nicht beendet.") }
        .onChange(of: model.day) { old, new in day = day.following(from: old, to: new) }
    }

    @ToolbarContentBuilder private var bar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) { Button("Tag wählen", systemImage: "calendar") { picksDay = true } }
        ToolbarItem(placement: .topBarTrailing) {
            MehrMenu {
                Button("Übungen", systemImage: "figure.strengthtraining.traditional") { page = .exercises }
                Button("Routinen", systemImage: "list.bullet.rectangle") { page = .routines }
                Button("Pläne", systemImage: "calendar.badge.clock") { page = .plans }
                Button("Training nachtragen", systemImage: "plus") { flow.entry = TrainingEintragVorgabe(day: min(day, .today)) }
            }
        }
    }

    @ViewBuilder private func destination(_ page: Unterseite) -> some View {
        switch page { case .exercises: UebungenView(); case .routines: RoutinenView(); case .plans: PlaeneView() }
    }

    @ViewBuilder private var content: some View {
        VStack(spacing: 14) {
            PageTitle("Fitness", alignment: .center)
            TrainingTagesleiste(day: $day)
        }
        .padding(.bottom, Theme.Space.s)
        notes
        FremdeKarten(areas: [.training])
        HinweisStapel(items: Kartenvorrat.shared.items(model.trainingBriefings(on: day), on: .fitness, day: day, model)).id(day)
        TrainingPlanAbschnitt(day: day)
        TrainingTag(day: day)
        TrainingRoutinen()
        // Ohne Apple Health und ohne eigene Einträge bleiben die Auswertungen weg, statt drei leere Karten zu zeigen.
        if !model.needsHealthAccess || model.output.training != nil { TrainingStandKarte(report: model.output.training) }
        if !model.needsHealthAccess || !model.finishedSessions.isEmpty {
            TrainingMuskelKarte(report: model.output.strength)
            TrainingVolumenKarte(report: model.output.strength)
        }
    }

    @ViewBuilder private var notes: some View {
        if let open = model.openSession { TrainingWeitermachen(session: open) { flow.resume(model) } }
        if case .failed(let reason) = model.phase {
            EmptyNote(symbol: "exclamationmark.triangle", title: "Apple Health antwortet nicht", text: reason, actionTitle: "Erneut versuchen") { Task { await model.refresh() } }
        }
        if model.needsHealthAccess { TrainingHealthHinweis() }
    }

    private var conflictShown: Binding<Bool> { Binding(get: { flow.conflict != nil }, set: { if !$0 { flow.conflict = nil } }) }
}

/// Eigene Trainings gehen auch ohne Apple Health, die der Uhr nicht.
private struct TrainingHealthHinweis: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        Button { Task { await model.requestHealthAccess() } } label: {
            TrainingZeile(symbol: "heart.fill", title: "Zugriff erlauben", detail: "Dann erscheinen hier auch die Trainings deiner Uhr.") { TrainingPfeil() }.glassCard()
        }
        .buttonStyle(.card)
    }
}

/// Offene Einheit fortsetzen, auch nach einem Neustart der App.
private struct TrainingWeitermachen: View {
    let session: StrengthSession, resume: () -> Void
    private var sets: [StrengthSet] { session.blocks.flatMap(\.sets) }
    private var done: Int { sets.filter(\.done).count }
    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            HStack(spacing: 14) {
                MiniRing(sets.isEmpty ? 0 : Double(done) / Double(sets.count), color: Theme.strength).frame(width: 44, height: 44)
                    .overlay { Image(systemName: "figure.strengthtraining.traditional").foregroundStyle(Theme.strength).font(.system(size: 18)).accessibilityHidden(true) }
                VStack(alignment: .leading, spacing: 2) {
                    Text.ganz("Läuft gerade").font(.footnote.weight(.semibold)).foregroundStyle(Theme.strength)
                    Text.ganz(session.title).font(.headline).foregroundStyle(Theme.text)
                    Text.ganz("\(done) von \(TrainingText.count(sets.count, "Satz", "Sätzen")) erledigt").font(.footnote).foregroundStyle(Theme.textSoft)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Text(session.start, style: .timer).scaledFigure(20, relativeTo: .headline).foregroundStyle(Theme.text).multilineTextAlignment(.trailing).frame(maxWidth: 96, alignment: .trailing)
            }
            TrainingHauptknopf("Weitermachen", symbol: "play.fill", action: resume)
        }
        .glassCard(featured: true)
    }
}

// MARK: Tage

/// Wischbare Tage. Der Tag in der Mitte ist gewählt: durch Antippen oder sobald die Leiste nach dem Wischen steht.
private struct TrainingTagesleiste: View {
    @Binding var day: DayKey
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var isSpoken
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Startet leer, weil `scrollPosition(id:)` einen Startwert nicht übernimmt.
    @State private var centered: DayKey?

    /// Gleich viele Tage vor und nach heute, damit die Mitte der Leiste beim Öffnen heute ist.
    static let days: [DayKey] = { let today = DayKey.today; return (-364...364).map { today.adding($0) } }()

    var body: some View {
        GeometryReader { geo in strip(margin: max(0, (geo.size.width - TrainingTagKapsel.width * typeSize.frameScale) / 2)) }
            .frame(height: TrainingTagKapsel.height(typeSize.frameScale))
            .mask { LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.15), .init(color: .black, location: 0.85), .init(color: .clear, location: 1)], startPoint: .leading, endPoint: .trailing) }
            .padding(.horizontal, -Theme.Space.l)
            .sensoryFeedback(.selection, trigger: day)
            .onAppear { if centered == nil { centered = day } }
            .onChange(of: day) { _, new in if centered != new { withAnimation(reduceMotion ? nil : .smooth) { centered = new } } }
    }

    private func strip(margin: CGFloat) -> some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 9) {
                ForEach(Self.days) { item in TrainingTagKapsel(day: item, isSelected: item == day) { day = item }.id(item) }
            }
            .scrollTargetLayout()
        }
        .scrollIndicators(.hidden)
        .contentMargins(.horizontal, margin, for: .scrollContent)
        .scrollTargetBehavior(.viewAligned(limitBehavior: .never))
        .scrollPosition(id: $centered, anchor: .center)
        .defaultScrollAnchor(.center)
        .onScrollPhaseChange { _, phase in
            // VoiceOver verschiebt die Leiste beim Vorlesen, dort wählt nur das Antippen.
            if phase == .idle, !isSpoken, let centered, centered != day { day = centered }
        }
    }
}

/// Ein Tag: Wochentag, Zahl und was geplant oder erledigt ist. Darüber ein Strich, beim gewählten Tag das Dreieck.
private struct TrainingTagKapsel: View {
    static let width: CGFloat = 47
    static func height(_ scale: CGFloat) -> CGFloat { 18 + 89 * scale }
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    let day: DayKey, isSelected: Bool, select: () -> Void

    private enum Mark { case done(WorkoutKind), planned(WorkoutKind), missed(WorkoutKind), rest, open }

    var body: some View {
        let mark = self.mark
        return Button(action: select) {
            VStack(spacing: 0) {
                pointer.frame(height: 18, alignment: .top)
                capsule(mark)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(TrainingText.day(day)), \(spoken(mark))")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    @ViewBuilder private var pointer: some View {
        if isSelected {
            Image(systemName: "triangle.fill").resizable().frame(width: 10, height: 8).rotationEffect(.degrees(180)).foregroundStyle(Ramp.load.end)
        } else {
            Capsule().fill(Theme.textFaint.opacity(0.4)).frame(width: 1, height: 8)
        }
    }

    private func capsule(_ mark: Mark) -> some View {
        let scale = typeSize.frameScale
        return VStack(spacing: 3 * scale) {
            Text.ganz(String(TrainingText.weekdaysShort[day.trainingWeekday - 1].prefix(1))).font(.system(size: 13 * scale, weight: .semibold)).foregroundStyle(Theme.textSoft)
            Text.ganz("\(day.day)").font(.system(size: 15.5 * scale, weight: .semibold).monospacedDigit()).foregroundStyle(numberColor).padding(.bottom, 3)
            ActivityDot(dot(mark), size: 32 * scale)
        }
        .frame(width: Self.width * scale, height: 89 * scale)
        .background(Theme.cardStrong, in: .rect(cornerRadius: 24 * scale, style: .continuous))
    }

    private var numberColor: Color { day == .today ? Theme.today : day < .today ? Theme.text : Theme.textSoft }

    private var mark: Mark {
        let units = model.plannedUnits(on: day), activities = model.trainingActivities(on: day), completed = model.completedUnits(on: day)
        // Offenes geht vor: Ein Spaziergang hakt die geplante Krafteinheit nicht ab.
        if let unit = units.first(where: { !completed.contains($0.id) }) { return day < .today ? .missed(unit.kind) : .planned(unit.kind) }
        if let first = activities.first { return .done(first.kind) }
        if let unit = units.first { return .done(unit.kind) }
        // Ruhetag: im Plan frei, oder vergangen ohne Training.
        return day < .today || model.activePlan?.weekIndex(for: day) != nil ? .rest : .open
    }

    private func dot(_ mark: Mark) -> ActivityDot.State {
        switch mark {
        case .done(let kind): .done(symbol: kind.trainingSymbol, color: kind.trainingColor)
        case .planned(let kind): .planned(symbol: kind.trainingSymbol, color: kind.trainingColor)
        case .missed(let kind): .missed(symbol: kind.trainingSymbol)
        case .rest, .open: day > .today ? .plannedRest : .rest
        }
    }

    private func spoken(_ mark: Mark) -> String {
        switch mark {
        case .done: "Training erledigt"
        case .planned: "Training geplant"
        case .missed: "geplant, noch offen"
        case .rest: "Ruhetag"
        case .open: "nichts geplant"
        }
    }
}

/// Kalender hinter dem Knopf oben links.
private struct TrainingTagesauswahl: View {
    @Binding var day: DayKey
    @Environment(\.dismiss) private var dismiss

    private var range: ClosedRange<Date> {
        let days = TrainingTagesleiste.days, today = Date()
        return (days.first?.start() ?? today)...(days.last?.start() ?? today)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                DatePicker("Tag", selection: Binding(get: { day.start() }, set: { day = DayKey($0); dismiss() }), in: range, displayedComponents: .date)
                    .datePickerStyle(.graphical).labelsHidden().environment(\.locale, TrainingText.german).tint(Theme.accent).padding(.horizontal, Theme.Space.l)
            }
            .navigationTitle("Tag wählen").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Schließen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Heute") { day = .today; dismiss() } }
            }
        }
        .blattHoehe([.medium, .large])
    }
}

// MARK: Plan

/// Laufender Plan mit dem Fortschritt der Woche, in der der gewählte Tag liegt.
private struct TrainingPlanAbschnitt: View {
    @Environment(AppModel.self) private var model
    let day: DayKey

    var body: some View {
        TrainingAbschnitt("Trainingspläne") {
            NavigationLink { PlaeneView() } label: { LinkText("Alle anzeigen") }
        } content: {
            if let plan = model.activePlan {
                NavigationLink { PlanDetailView(planID: plan.id) } label: { PlanKarte(plan: plan, day: day) }.buttonStyle(.card)
                GeaendertVon(planID: plan.id)
            } else {
                NavigationLink { PlaeneView() } label: { choose }.buttonStyle(.card)
            }
        }
    }

    private var choose: some View {
        HStack(spacing: 15) {
            SegmentRing(done: 0, total: 3, symbol: "calendar", color: Theme.accent).frame(width: 44, height: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text.ganz("Plan wählen").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text)
                Text.ganz("Er sagt dir, was wann dran ist.").font(.footnote).foregroundStyle(Theme.textSoft)
            }
            .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
            TrainingPfeil()
        }
        .glassCard()
    }
}

// MARK: Tag

/// Geplante Einheiten und Aktivitäten des gewählten Tages.
private struct TrainingTag: View {
    @Environment(AppModel.self) private var model
    @Environment(TrainingAblauf.self) private var flow
    let day: DayKey

    var body: some View {
        let units = model.plannedUnits(on: day), activities = model.trainingActivities(on: day), completed = model.completedUnits(on: day)
        TrainingAbschnitt(title) { trailing } content: {
            if let plan = model.activePlan { ForEach(units) { unit in planned(unit, plan: plan, isCompleted: completed.contains(unit.id)) } }
            ForEach(activities) { workout in
                NavigationLink { TrainingDetailView(workout: workout) } label: { TrainingAktivitaet(workout: workout) }.buttonStyle(.card)
            }
            if units.isEmpty, activities.isEmpty { rest }
        }
    }

    private var title: String {
        if day == .today { return "Heutige Aktivität" }
        return day == DayKey.today.adding(-1) || day == DayKey.today.adding(1) ? TrainingText.day(day) : TrainingText.shortDay(day)
    }

    private var trailing: some View {
        HStack(spacing: 2) {
            if day == .today { WetterKapsel() }
            if day <= .today {
                Button { flow.entry = TrainingEintragVorgabe(day: day) } label: { TrainingPlus() }.accessibilityLabel("Training eintragen").padding(.trailing, -5)
            }
        }
    }

    private var restTitle: String {
        if day < .today || model.activePlan?.weekIndex(for: day) != nil { return "Ruhetag" }
        return day == .today ? "Noch kein Training" : "Nichts geplant"
    }

    /// Kein Training: gestrichelt, weil der Tag noch Platz hat.
    private var rest: some View {
        HStack(spacing: 14) {
            ActivityDot(day > .today ? .plannedRest : .rest, size: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text.ganz(restTitle).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.textSoft)
                if day <= .today { Text.ganz("Ohne Uhr trainiert? Trag es über das Plus ein.").font(.footnote).foregroundStyle(Theme.textFaint) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(Theme.Space.l).frame(minHeight: 84)
        .overlay { RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).strokeBorder(Theme.line, style: StrokeStyle(lineWidth: 1, dash: [5, 4])) }
        .accessibilityElement(children: .combine)
    }

    private func look(_ kind: WorkoutKind, isCompleted: Bool) -> (dot: ActivityDot.State, word: String, color: Color) {
        let color = kind.trainingColor, symbol = kind.trainingSymbol
        if isCompleted { return (.done(symbol: symbol, color: color), "Erledigt", Theme.good) }
        if day < .today { return (.missed(symbol: symbol), "Offen", Theme.textSoft) }
        return (.planned(symbol: symbol, color: color), "Geplant", color)
    }

    private func planned(_ unit: PlannedWorkout, plan: TrainingPlan, isCompleted: Bool) -> some View {
        let look = self.look(unit.kind, isCompleted: isCompleted)
        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                ActivityDot(look.dot, size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text.ganz(look.word).font(.footnote.weight(.semibold)).foregroundStyle(look.color)
                    Text.ganz(unit.title).font(.headline).foregroundStyle(Theme.text)
                    Text.ganz(Format.duration(Double(unit.targetMinutes))).font(.footnote).foregroundStyle(Theme.textSoft)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                PlanHaken(unit: unit, planID: plan.id, isCompleted: isCompleted)
            }
            if !isCompleted, day <= .today || unit.kind.isStrength {
                TrainingHauptknopf(unit.kind.isStrength ? "Starten" : "Eintragen", symbol: unit.kind.isStrength ? "play.fill" : "plus") { flow.start(unit, plan: plan, day: day, model: model) }
            }
        }
        .glassCard()
    }
}

/// Aktivität als Karte: Sportart, Titel, Zeit und die drei wichtigsten Werte.
private struct TrainingAktivitaet: View {
    let workout: Workout

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                TrainingSymbol(workout.kind.trainingSymbol, color: workout.kind.trainingColor, size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text.ganz(workout.title ?? workout.kind.name).font(.headline).foregroundStyle(Theme.text)
                    Text.ganz("\(Format.time(workout.start)) bis \(Format.clock(workout.end))").font(.footnote.monospacedDigit()).foregroundStyle(Theme.textSoft)
                }
                .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                TrainingPfeil()
            }
            TrainingWerte(values: values)
        }
        .glassCard().accessibilityElement(children: .combine)
    }

    private var values: [TrainingWerte.Wert] {
        [TrainingWerte.Wert("Dauer", Format.duration(workout.minutes)), value("Puls", workout.averageHeartRate, unit: "S/min"), value("Anstrengung", workout.effort, unit: "von 10")]
    }

    private func value(_ label: String, _ number: Double?, unit: String) -> TrainingWerte.Wert {
        guard let number else { return TrainingWerte.Wert(label, "–") }
        return TrainingWerte.Wert(label, Format.number(number), unit: unit)
    }
}

// MARK: Routinen

private struct TrainingRoutinen: View {
    @Environment(AppModel.self) private var model
    @Environment(TrainingAblauf.self) private var flow

    var body: some View {
        TrainingAbschnitt("Routinen") {
            NavigationLink { RoutinenView() } label: { LinkText("Verwalten") }
        } content: {
            TrainingKacheln {
                ForEach(model.data.routines) { routine in
                    tile(routine.name, detail: detail(routine), symbol: "figure.strengthtraining.traditional", color: Theme.strength) {
                        flow.start(TrainingStart(title: routine.name, routineID: routine.id), model: model)
                    }
                }
                tile("Freies Training", detail: "Ohne Vorlage", symbol: "plus", color: Theme.accent) { flow.start(TrainingStart(title: "Freies Training"), model: model) }
            }
        }
    }

    private func detail(_ routine: Routine) -> String {
        let sets = routine.blocks.reduce(0) { $0 + $1.sets.count }
        return "\(TrainingText.count(routine.blocks.count, "Übung", "Übungen")), \(TrainingText.count(sets, "Satz", "Sätze"))"
    }

    private func tile(_ title: String, detail: String, symbol: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) { RoutineKachel(title: title, detail: detail, symbol: symbol, color: color) }
            .buttonStyle(.card).accessibilityLabel("\(title) starten").accessibilityValue(detail)
    }
}

private struct RoutineKachel: View {
    let title: String, detail: String, symbol: String, color: Color
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            HStack {
                TrainingSymbol(symbol, color: color)
                Spacer()
                Image(systemName: "play.fill").font(.system(size: 13)).foregroundStyle(Theme.text).frame(width: 33, height: 33).background(Theme.cardStrong, in: .circle)
            }
            VStack(alignment: .leading, spacing: 2) {
                name.font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text)
                Text.ganz(detail).font(.footnote).foregroundStyle(Theme.textSoft).lineLimit(typeSize.isAccessibilitySize ? nil : 1).minimumScaleFactor(0.75)
            }
            .multilineTextAlignment(.leading)
        }
        .glassCard(padding: 14)
    }

    /// Immer zwei Zeilen hoch, damit alle Kacheln gleich groß sind.
    @ViewBuilder private var name: some View {
        if typeSize.isAccessibilitySize { Text.ganz(title) } else { Text.ganz(title).lineLimit(2, reservesSpace: true) }
    }
}
