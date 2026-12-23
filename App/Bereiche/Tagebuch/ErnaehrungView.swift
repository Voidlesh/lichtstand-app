import LichtstandKit
import LichtstandUI
import SwiftUI

/// Essen und Trinken des gewählten Tages.
struct ErnaehrungView: View {
    @Environment(AppModel.self) private var model
    @State private var addSlot: ErnaehrungZiel?
    @State private var editMeal: MealEntry?
    @State private var showGoals = false
    @State private var hint: TagebuchHinweis?

    private var day: DayKey { model.selectedDay }
    private var report: NutritionReport? { model.report(day)?.nutrition }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.l) {
                Text("Ernährung").font(.pageTitle).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
                Text(TagebuchDatum.title(day)).font(.subheadline).foregroundStyle(Theme.textSoft)
                content
            }
            .padding(Theme.Space.l)
        }
        .nightBackground(Theme.recovery)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Ziele anpassen", systemImage: "target") { showGoals = true }
            }
        }
        .sheet(item: $addSlot) { target in EssenEintragenView(slot: target.slot, day: day) }
        .sheet(item: $editMeal) { meal in ErnaehrungMengeAendern(meal: meal) }
        .sheet(isPresented: $showGoals) { ErnaehrungZieleSheet() }
        .tagebuchHinweis($hint)
    }

    @ViewBuilder private var content: some View {
        switch model.phase {
        case .loading:
            ProgressView("Ernährung wird geladen").frame(maxWidth: .infinity).padding(Theme.Space.xxl)
        case .failed(let message):
            EmptyNote(symbol: "exclamationmark.triangle", title: "Laden fehlgeschlagen", text: message, actionTitle: "Erneut versuchen") {
                Task { await model.refresh() }
            }
            dayContent
        case .ready:
            dayContent
        }
    }

    /// Mahlzeiten liegen in Lichtstand selbst und bleiben auch nach einem Ladefehler benutzbar.
    @ViewBuilder private var dayContent: some View {
        summary
        meals
        quality
        SectionHeader("Trinken")
        TagebuchTrinken(day: day, hint: $hint)
        ErnaehrungKoffein(day: day)
    }

    @ViewBuilder private var summary: some View {
        if let report {
            ErnaehrungUebersicht(report: report)
        } else {
            EmptyNote(symbol: "fork.knife", title: "Noch keine Tageswerte",
                      text: "Trag deine erste Mahlzeit ein, dann siehst du Kalorien und Makros.",
                      actionTitle: "Essen eintragen") { addSlot = ErnaehrungZiel(slot: TagebuchDatum.currentSlot()) }
        }
    }

    @ViewBuilder private var meals: some View {
        let entries = model.meals(on: day)
        ForEach(MealSlot.allCases, id: \.self) { slot in
            ErnaehrungMahlzeit(slot: slot, entries: entries.filter { $0.slot == slot },
                               add: { addSlot = ErnaehrungZiel(slot: slot) }, edit: { editMeal = $0 })
        }
    }

    @ViewBuilder private var quality: some View {
        SectionHeader("Qualität")
        if let report, let score = report.qualityScore {
            VStack(alignment: .leading, spacing: Theme.Space.l) {
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.xs) {
                    Text(Format.number(score)).font(.figure(40)).foregroundStyle(Theme.text)
                    Text("von 100").font(.footnote).foregroundStyle(Theme.textFaint)
                }
                .accessibilityElement(children: .combine)
                ForEach(report.parts) { part in
                    ScorePartRow(neutral(part), color: Theme.sleep)
                }
            }
            .glassCard()
        } else {
            EmptyNote(symbol: "leaf", title: "Noch keine Bewertung", text: missingQuality)
        }
    }

    /// Welche der beiden Bedingungen der Rechnung noch fehlt.
    private var missingQuality: String {
        let rule = "Bewertet wird ab einem Drittel deines Kalorienziels."
        guard let report, report.totals.kcal > 0 else { return "\(rule) Dafür müssen mindestens zwei dieser Werte angegeben sein: Protein, Ballaststoffe, Zucker, gesättigte Fette, Salz." }
        let open = report.kcalUntilQuality
        if open > 0 { return "\(rule) Es fehlen noch etwa \(Format.number(open.rounded(.up))) kcal." }
        return "Nötig sind mindestens zwei dieser Werte: Protein, Ballaststoffe, Zucker, gesättigte Fette, Salz. Deine Lebensmittel von diesem Tag geben zu wenige davon an."
    }

    /// Beim Essen keine Warnfarben.
    private func neutral(_ part: ScorePart) -> ScorePart {
        var copy = part
        if copy.standing == .attention { copy.standing = .okay }
        return copy
    }
}

struct ErnaehrungZiel: Identifiable {
    let slot: MealSlot
    var id: String { slot.rawValue }
}

/// Kalorien im Bogenfenster und die drei Makros.
private struct ErnaehrungUebersicht: View {
    let report: NutritionReport
    @ScaledMetric private var windowWidth = 96.0

    private var eaten: Double { report.totals.kcal }
    private var goal: Double { report.goal.kcal }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            HStack(spacing: Theme.Space.xl) {
                LightWindow(value: goal > 0 ? min(eaten / goal, 1) * 100 : nil, color: Theme.recovery, showsNumber: false)
                    .frame(width: min(windowWidth, 130), height: min(windowWidth, 130) * 1.35)
                    .accessibilityLabel("Kalorien im Verhältnis zum Ziel")
                calories
            }
            Divider().overlay(Theme.line)
            macro("Protein", report.totals.protein, report.goal.protein, Theme.load)
            macro("Kohlenhydrate", report.totals.carbs, report.goal.carbs, Theme.sleep)
            macro("Fett", report.totals.fat, report.goal.fat, Theme.recovery)
        }
        .glassCard()
    }

    private var calories: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            Text(Format.number(eaten)).font(.figure(40)).foregroundStyle(Theme.text).minimumScaleFactor(0.6).lineLimit(1)
            Text("kcal gegessen").font(.footnote).foregroundStyle(Theme.textSoft)
            if goal > 0 {
                Text("Ziel \(Format.number(goal)) kcal").foregroundStyle(Theme.text)
                Text(eaten <= goal ? "\(Format.number(goal - eaten)) kcal offen" : "\(Format.number(eaten - goal)) kcal über dem Ziel")
                    .font(.footnote)
                    .foregroundStyle(Theme.textSoft)
            }
            Text(report.burnedKcal.map { "Verbraucht \(Format.number($0)) kcal" } ?? "Verbrauch –")
                .font(.footnote)
                .foregroundStyle(Theme.textSoft)
        }
        .accessibilityElement(children: .combine)
    }

    private func macro(_ name: String, _ value: Double, _ target: Double, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(name).foregroundStyle(Theme.text)
                Spacer()
                Text(target > 0 ? "\(Format.number(value)) von \(Format.number(target)) g" : "\(Format.number(value)) g")
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(Theme.textSoft)
            }
            LevelBar(value: target > 0 ? value / target : 0, color: color)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Eine Tageszeit mit ihren Einträgen.
private struct ErnaehrungMahlzeit: View {
    @Environment(AppModel.self) private var model
    let slot: MealSlot
    let entries: [MealEntry]
    let add: () -> Void
    let edit: (MealEntry) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            HStack {
                Text(slot.name).font(.headline).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
                Spacer()
                if !entries.isEmpty {
                    Text("\(Format.number(entries.reduce(0) { $0 + $1.nutrients.kcal })) kcal")
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(Theme.textSoft)
                }
                Button(action: add) {
                    Image(systemName: "plus").frame(width: 30, height: 30)
                }
                .buttonStyle(.glass)
                .accessibilityLabel("\(slot.name): Essen hinzufügen")
            }
            if entries.isEmpty {
                Text("Noch nichts eingetragen").font(.footnote).foregroundStyle(Theme.textFaint)
            }
            ForEach(entries) { meal in
                row(meal)
            }
        }
        .glassCard()
    }

    private func row(_ meal: MealEntry) -> some View {
        HStack(spacing: Theme.Space.s) {
            Button {
                edit(meal)
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(meal.food.name).foregroundStyle(Theme.text).multilineTextAlignment(.leading)
                    Text("\(TagebuchZahl.text(meal.grams)) g · \(Format.number(meal.nutrients.kcal)) kcal")
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(Theme.textSoft)
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Menge ändern")
            Menu {
                Button("Menge ändern", systemImage: "pencil") { edit(meal) }
                Button("Löschen", systemImage: "trash", role: .destructive) { model.deleteMeal(meal) }
            } label: {
                Image(systemName: "ellipsis").foregroundStyle(Theme.textSoft).frame(width: 44, height: 44).contentShape(.rect)
            }
            .accessibilityLabel("\(meal.food.name): Aktionen")
        }
    }
}
