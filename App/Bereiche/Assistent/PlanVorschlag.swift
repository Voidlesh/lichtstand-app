import LichtstandAktionen
import LichtstandKit
import LichtstandUI
import SwiftUI

/// Eine wartende Änderung: was sie täte, „Übernehmen“ und „Verwerfen“. Bei Planänderungen und Vorschlägen fürs Gedächtnis lässt sich
/// jede Zeile abwählen, eine Mahlzeit geht erst auf die Prüfseite. Gezeigt wird immer das Ergebnis der App, nie der Text eines Modells.
struct PlanVorschlag: View {
    @Environment(AppModel.self) private var model
    let record: ChangeRecord
    /// Nur im Gespräch bekannt. Termine schreiben oft andere, deshalb kann ein Vorschlag danach von dort kommen.
    var hasReadCalendar = false
    @State private var skipped: Set<Int> = []
    @State private var isBusy = false
    @State private var problem: String?
    @State private var isChecking = false

    var body: some View {
        let memory = model.actions.memoryReview(record, skipping: skipped)
        let review = model.actions.review(record, skipping: skipped), left = ignored(review).union(memory?.rows.filter { $0.problem != nil }.map(\.id) ?? [])
        let preview = model.actions.preview(record, skipping: left)
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            HStack(alignment: .top, spacing: Theme.Space.m) {
                Aktionssymbol(record: record)
                VStack(alignment: .leading, spacing: 2) {
                    Text.tidy(title(review, preview)).font(.headline).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                    Text("Vorschlag: \(record.authorName), \(TagebuchDatum.inSentence(DayKey(record.date), today: model.day)), \(Format.time(record.date)) Uhr").font(.footnote).foregroundStyle(Theme.textSoft)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let note = record.note { hint(note) }
            if hasReadCalendar { hint("Der Assistent hat vorher Termine gelesen. Prüfe, ob du das willst.") }
            if let review { VStack(alignment: .leading, spacing: 0) { ForEach(review.changes) { row($0, isOn: !left.contains($0.id)) } } }
            if let memory {
                Text(memory.rows.allSatisfy { left.contains($0.id) } ? "Noch nichts gemerkt. Alles ist abgewählt." : memory.rows.count > 1 ? "Noch nichts gemerkt. Tippe an, was ich weglassen soll." : "Noch nichts gemerkt.").font(.subheadline.weight(.medium)).foregroundStyle(Theme.text)
                VStack(alignment: .leading, spacing: 0) { ForEach(memory.rows) { row in memoryRow(row, isOn: !left.contains(row.id)) } }
            }
            switch preview {
            case .success(let outcome):
                if record.target != nil, outcome.needsConfirmation { hint(record.source.isOwnAI ? "Das hat sich danach geändert. Beim Übernehmen geht die jetzige Fassung verloren." : "Du hast das danach selbst geändert. Beim Übernehmen geht das verloren.") }
                Vorschlagsinhalt(edits: outcome.edits)
            // Ist alles abgewählt, sagt das schon die Liste.
            case .failure(let failure): if left.count < review?.changes.count ?? memory?.rows.count ?? .max { hint(failure.userText) }
            }
            if let problem { hint(problem) }
            if isMeal {
                Button("Prüfen") { isChecking = true }.buttonStyle(.main).disabled(isBusy || preview.isFailure)
            } else if isHopeless(review) {
                hint("Davon lässt sich nichts mehr übernehmen.")
            } else {
                Button { accept(left) } label: {
                    // Vor dem Übernehmen fragt Lichtstand den Server, das kann dauern.
                    if isBusy, record.outside != nil { ProgressView().tint(Theme.onAccent).accessibilityLabel("Wird geprüft") } else { Text(memory.map { memoryTitle($0, left) } ?? acceptTitle(review, left)) }
                }
                .buttonStyle(.main).disabled(isBusy || preview.isFailure)
                if startsNewPlan { second("Als Entwurf sichern") { accept(left, asDraft: true) }.disabled(isBusy || preview.isFailure) }
            }
            second("Verwerfen") { decline() }.disabled(isBusy)
        }
        .fixedSize(horizontal: false, vertical: true)
        .glassCard(featured: true)
        .sheet(isPresented: $isChecking) { EssenSchaetzungView(checking: record, meals: preview.meals) }
    }

    /// Alles daran ist inzwischen anders. Dann bleibt nur „Verwerfen“.
    private func isHopeless(_ review: PlanReview?) -> Bool { review.map { !$0.changes.isEmpty && $0.changes.allSatisfy { $0.issue?.isUserConflict == true } } ?? false }
    private var isMeal: Bool { record.actionID == "log_meal" }
    /// Ein neuer Plan, der gleich starten soll. Nur dann ist „Als Entwurf sichern“ etwas anderes als „Übernehmen“.
    private var startsNewPlan: Bool { record.actionID == "create_plan" && record.arguments?["active"]?.flag == true }

    /// Von jetzt, denn „gestern“ von vorgestern stimmt nicht mehr.
    private func title(_ review: PlanReview?, _ preview: Result<ActionOutcome, ActionFailure>) -> String {
        if let review { return "Plan „\(review.before.name)“ ändern" }
        if record.actionID == "remember" { return "Soll ich mir das merken?" }
        if record.actionID == "forget" { return "Soll ich das vergessen?" }
        return (try? preview.get())?.proposal ?? record.summary
    }

    /// „3 Einheiten übernehmen“, die Zahl folgt den Haken.
    private func acceptTitle(_ review: PlanReview?, _ left: Set<Int>) -> String {
        guard let taken = review?.changes.filter({ !left.contains($0.id) }), !taken.isEmpty else { return "Übernehmen" }
        let isUnits = taken.allSatisfy(\.isUnit)
        return "\(taken.count) " + (isUnits ? taken.count == 1 ? "Einheit" : "Einheiten" : taken.count == 1 ? "Änderung" : "Änderungen") + " übernehmen"
    }

    private func second(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text).frame(maxWidth: .infinity) }
            .buttonStyle(TextButtonStyle()).padding(.vertical, -Theme.Space.xs)
    }

    /// Was der Nutzer inzwischen selbst geändert hat, ist nie angehakt.
    private func ignored(_ review: PlanReview?) -> Set<Int> {
        skipped.union(review?.changes.filter { $0.issue?.isUserConflict == true }.map(\.id) ?? [])
    }

    private func row(_ change: PlanChange, isOn: Bool) -> some View {
        let isBlocked = change.issue?.isUserConflict == true
        return Button { if skipped.remove(change.id) == nil { skipped.insert(change.id) } } label: {
            HStack(alignment: .top, spacing: Theme.Space.m) {
                choice(isOn: isOn, isBlocked: isBlocked)
                VStack(alignment: .leading, spacing: 2) {
                    Text(change.shown.tidyUnits.replacingOccurrences(of: " →", with: "\u{00A0}→").replacingOccurrences(of: "Woche ", with: "Woche\u{00A0}")).accessibilityLabel(change.shown).font(.subheadline).foregroundStyle(isOn ? Theme.text : Theme.textSoft).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                    if isBlocked { Text(record.source.isOwnAI ? "Inzwischen geändert. Die jetzige Fassung bleibt." : "Inzwischen von dir geändert. Deine Fassung bleibt.").font(.footnote.weight(.medium)).foregroundStyle(Theme.attention) }
                    else if isOn, let issue = change.issue { Text(issue.userText).font(.footnote).foregroundStyle(Theme.attention) }
                }
                .multilineTextAlignment(.leading).padding(.top, 2)
            }
            .padding(.vertical, Theme.Space.s).frame(minHeight: 44).contentShape(.rect)
        }
        .buttonStyle(.plain).allowsHitTesting(!isBlocked && !isBusy)
        .accessibilityAddTraits(isOn ? .isSelected : []).accessibilityHint(isBlocked ? "" : "Doppeltippen zum An- oder Abwählen")
    }

    /// Nur umrandet: Ein voller grüner Haken heißt überall „erledigt“, und hier ist noch nichts geschehen.
    private func choice(isOn: Bool, isBlocked: Bool) -> some View {
        Image(systemName: isOn ? "checkmark.circle" : isBlocked ? "minus.circle" : "circle").font(.title3).foregroundStyle(isOn ? Theme.text : Theme.textFaint)
    }

    private func memoryTitle(_ review: MemoryReview, _ left: Set<Int>) -> String {
        let count = review.rows.filter { !left.contains($0.id) }.count
        return count == 0 ? "Übernehmen" : count == 1 ? "1 Zeile übernehmen" : "\(count) Zeilen übernehmen"
    }

    /// Was nicht geht, steht mit seinem Grund da und lässt sich nicht anhaken.
    private func memoryRow(_ row: MemoryReview.Row, isOn: Bool) -> some View {
        let problem = row.problem
        return Button { if skipped.remove(row.id) == nil { skipped.insert(row.id) } } label: {
            HStack(alignment: .top, spacing: Theme.Space.m) {
                choice(isOn: isOn, isBlocked: problem != nil)
                VStack(alignment: .leading, spacing: 2) {
                    if !row.text.isEmpty { Text(row.text).font(.subheadline).foregroundStyle(isOn ? Theme.text : Theme.textSoft).fixedSize(horizontal: false, vertical: true) }
                    if let problem { Text(problem.text).font(.footnote).foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true) }
                }
                .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 2)
            }
            .padding(.vertical, Theme.Space.s).frame(minHeight: 44).contentShape(.rect)
        }
        .buttonStyle(.plain).allowsHitTesting(problem == nil && !isBusy).accessibilityElement(children: .combine)
        .accessibilityAddTraits(isOn ? .isSelected : []).accessibilityHint(problem == nil ? "Doppeltippen zum An- oder Abwählen" : "")
    }

    private func hint(_ text: String) -> some View {
        Label { Text(text).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading) } icon: { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.attention) }.font(.subheadline)
    }

    private func accept(_ left: Set<Int>, asDraft: Bool = false) {
        isBusy = true; problem = nil
        Task {
            defer { isBusy = false }
            switch await model.actions.accept(record.id, skipping: left, asDraft: asDraft) {
            case .failed(let text, _): problem = text
            case .done(let done): Gespraeche.shared.noted(asDraft ? .savedAsDraft : .accepted, done, model)
            case .waiting, .changedSince: break
            }
        }
    }

    private func decline() {
        isBusy = true
        Task {
            await model.actions.decline(record.id)
            Gespraeche.shared.noted(.declined, record, model)
            isBusy = false
        }
    }
}

private extension ActionFailure {
    var isUserConflict: Bool { if case .conflict = self { true } else { false } }
}
private extension Result where Success == ActionOutcome {
    var isFailure: Bool { if case .failure = self { true } else { false } }
    var meals: [MealEntry] { (try? get())?.edits.compactMap { if case .meal(nil, let meal) = $0 { meal } else { nil } } ?? [] }
}

// MARK: Inhalt

/// Was in einer Änderung steckt, so ausführlich, dass man ihr zustimmen kann.
struct Vorschlagsinhalt: View {
    let edits: [Edit]
    @Environment(AppModel.self) private var model

    var body: some View {
        ForEach(edits.indices, id: \.self) { index in
            switch edits[index] {
            case .plan(nil, let plan?): Planinhalt(plan: plan)
            case .plan(let before?, let after?) where before.status == .active && after.status == .paused && edits.count > 1:
                Text(verbatim: "„\(before.name)“ pausiert dann.").font(.subheadline).foregroundStyle(Theme.textSoft)
            // Beim Starten und Fortsetzen verschiebt sich der Plan auf diese Woche.
            case .plan(let before?, let after?) where after.status == .active && before.status == .paused:
                note("Geht dann diese Woche mit Woche\u{A0}\(max(0, model.day.days(since: after.start)) / 7 + 1) weiter.")
            case .plan(let before?, let after?) where after.status == .active && before.status == .draft && before.start != after.start:
                note("Beginnt dann diese Woche, nicht am \(TrainingText.shortDay(before.start)).")
            case .routine(_, let routine?): Routineninhalt(routine: routine)
            case .drink(let value, isAdded: true): when(DayKey(value.date), value.date)
            case .workout(nil, let workout?): when(DayKey(workout.start), workout.start)
            case .journal(let day, _, let before, _):
                when(day, nil)
                if before != nil { Text("Dafür gibt es schon eine Antwort. Sie wird dabei ersetzt oder geleert.").font(.subheadline).foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true) }
            case .memory(let before?, nil): Text(before.text).font(.subheadline).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true)
            case .checkIn(_, let checkIn?), .checkIn(let checkIn?, nil): CheckInInhalt(checkIn: checkIn)
            default: EmptyView()
            }
        }
        let meals = edits.compactMap { edit -> MealEntry? in if case .meal(nil, let meal) = edit { meal } else { nil } }
        if let first = meals.first {
            when(DayKey(first.date), first.date)
            Mahlzeitinhalt(meals: meals)
        }
    }

    private func note(_ text: String) -> some View { Text.ganz(text).font(.subheadline).foregroundStyle(Theme.textSoft).fixedSize(horizontal: false, vertical: true) }
    private func when(_ day: DayKey, _ time: Date?) -> some View {
        Label("Eintrag für \(TagebuchDatum.inSentence(day, today: model.day))\(time.map { ", \(Format.time($0))\u{A0}Uhr" } ?? "")", systemImage: "calendar").font(.subheadline.weight(.medium)).foregroundStyle(Theme.text)
    }
}

/// Ziel, Beginn und die Einheiten der gewählten Woche.
private struct Planinhalt: View {
    @Environment(AppModel.self) private var model
    let plan: TrainingPlan
    @State private var shown = 0

    var body: some View {
        let week = plan.weeks.indices.contains(shown) ? plan.weeks[shown] : []
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            VStack(alignment: .leading, spacing: 2) {
                if !plan.goal.isEmpty { Text.tidy(plan.goal).font(.subheadline).foregroundStyle(Theme.text) }
                Text.tidy("\(TrainingText.count(plan.weeks.count, "Woche", "Wochen")) ab \(TrainingText.shortDay(plan.start))").font(.footnote).foregroundStyle(Theme.textSoft)
            }
            if plan.weeks.count > 1 { weeks }
            VStack(alignment: .leading, spacing: Theme.Space.m) {
                Text.tidy(TrainingText.week(shown, of: plan)).font(.footnote.weight(.semibold)).foregroundStyle(Theme.textSoft)
                if week.isEmpty { Text("Ruhewoche ohne Einheiten").font(.subheadline).foregroundStyle(Theme.textSoft) }
                ForEach(week.sorted { $0.weekday < $1.weekday }) { unit in
                    TrainingZeile(symbol: unit.kind.trainingSymbol, title: unit.title.tidyUnits, detail: detail(unit).tidyUnits, color: unit.kind.trainingColor).accessibilityElement(children: .combine)
                }
            }
        }
    }

    private var weeks: some View {
        ScrollView(.horizontal) {
            HStack(spacing: Theme.Space.s) {
                ForEach(plan.weeks.indices, id: \.self) { index in
                    let isOn = index == shown
                    Button { shown = index } label: {
                        Text("\(index + 1)").font(.subheadline.weight(.semibold).monospacedDigit()).foregroundStyle(isOn ? Theme.onAccent : Theme.text)
                            .frame(width: 44, height: 44).background(isOn ? Theme.selected : Theme.cardStrong, in: .circle)
                    }
                    .buttonStyle(.plain).accessibilityLabel("Woche \(index + 1)").accessibilityAddTraits(isOn ? .isSelected : [])
                }
            }
        }
        .scrollIndicators(.hidden).frame(height: 44).dynamicTypeSize(...DynamicTypeSize.xxLarge).sensoryFeedback(.selection, trigger: shown)
    }

    private func detail(_ unit: PlannedWorkout) -> String {
        let routine = unit.routineID.flatMap { id in model.data.routines.first { $0.id == id }?.name }
        return TrainingText.joined([TrainingText.weekday(unit.weekday), Format.duration(Double(unit.targetMinutes))] + (routine.map { ["Routine \($0)"] } ?? []))
    }
}

/// Alle Übungen mit Sätzen, Gewicht und Pause.
private struct Routineninhalt: View {
    @Environment(AppModel.self) private var model
    let routine: Routine

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            ForEach(routine.blocks) { block in
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.exercise(block.exerciseID)?.name ?? TrainingText.unknownExercise).font(.subheadline.weight(.medium)).foregroundStyle(Theme.text)
                    let parts = details(block)
                    // Passt nicht alles in eine Zeile, bekommt jede Angabe ihre eigene. Sonst stünde ein Punkt allein am Zeilenende.
                    ViewThatFits(in: .horizontal) {
                        Text.tidy(TrainingText.joined(parts)).lineLimit(1)
                        VStack(alignment: .leading, spacing: 0) { ForEach(parts, id: \.self) { Text.tidy($0) } }
                    }
                    .font(.footnote.monospacedDigit()).foregroundStyle(Theme.textSoft)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func details(_ block: ExerciseBlock) -> [String] {
        let work = block.sets.filter { $0.kind != .warmup }, warmups = block.sets.count - work.count
        let amounts = work.map { set in set.seconds.map { "\($0) Sek." } ?? "\(set.reps)" }, weights = work.map(\.weightKg)
        var parts: [String] = []
        if let first = amounts.first { parts.append(Set(amounts).count == 1 ? "\(work.count) × \(first)" : amounts.joined(separator: ", ")) }
        if let low = weights.min(), let high = weights.max(), high > 0 { parts.append((low == high ? "" : "\(TrainingText.weight(low)) bis ") + "\(TrainingText.weight(high)) kg") }
        if warmups > 0 { parts.append(TrainingText.count(warmups, "Aufwärmsatz", "Aufwärmsätze")) }
        parts.append(TrainingText.rest(block.restSeconds))
        return parts
    }
}

/// Jedes Lebensmittel mit Menge und Energie, darunter die Summe.
private struct Mahlzeitinhalt: View {
    let meals: [MealEntry]

    var body: some View {
        let total = meals.reduce(Nutrients()) { $0 + $1.nutrients }
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            ForEach(meals) { meal in row(meal.food.name, "\(Format.number(meal.grams))\u{A0}g · \(Format.number(meal.nutrients.kcal))\u{A0}kcal", isStrong: false) }
            if meals.count > 1 {
                Divider().overlay(Theme.line)
                row("Zusammen", "\(Format.number(total.kcal))\u{A0}kcal", isStrong: true)
            }
            Text("Protein \(Format.number(total.protein))\u{A0}g, Kohlenhydrate \(Format.number(total.carbs))\u{A0}g, Fett \(Format.number(total.fat))\u{A0}g. Alle Werte sind geschätzt.")
                .font(.footnote).foregroundStyle(Theme.textSoft)
        }
    }

    private func row(_ name: String, _ value: String, isStrong: Bool) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline) { label(name, isStrong); Spacer(minLength: Theme.Space.m); amount(value) }
            VStack(alignment: .leading, spacing: 2) { label(name, isStrong); amount(value) }
        }
        .accessibilityElement(children: .combine)
    }
    private func label(_ text: String, _ isStrong: Bool) -> some View { Text(text).font(.subheadline.weight(isStrong ? .semibold : .regular)).foregroundStyle(Theme.text) }
    private func amount(_ text: String) -> some View { Text(text).font(.subheadline.monospacedDigit()).foregroundStyle(Theme.textSoft) }
}
