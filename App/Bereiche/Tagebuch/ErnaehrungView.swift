import LichtstandKit
import LichtstandUI
import SwiftUI

private enum ErnaehrungBlatt: Identifiable {
    case add(MealSlot, DayKey), edit(MealEntry), goals, values(NutritionReport), quality(NutritionReport)

    var id: String {
        switch self {
        case .add(let slot, let day): "add-\(slot.rawValue)-\(day)"
        case .edit(let meal): meal.id.uuidString
        case .goals: "goals"
        case .values: "values"
        case .quality: "quality"
        }
    }
}

/// Essen und Trinken des gewählten Tages.
struct ErnaehrungView: View {
    @Environment(AppModel.self) private var model
    @State private var sheet: ErnaehrungBlatt?
    @State private var hint: TagebuchHinweis?

    private var day: DayKey { model.selectedDay }
    private var report: NutritionReport? { model.report(day)?.nutrition }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                PageTitle("Ernährung", subtitle: TagebuchDatum.title(day, today: model.day))
                FremdeKarten(areas: [.nutrition])
                content
            }
            .padding(Theme.Space.l)
        }
        .pageBackground(Theme.food)
        .shownPage(.nutrition)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Ziele anpassen", systemImage: "target") { sheet = .goals }
            }
        }
        .sheet(item: $sheet) { item in destination(item) }
        .tagebuchHinweis($hint)
    }

    @ViewBuilder private func destination(_ item: ErnaehrungBlatt) -> some View {
        switch item {
        case .add(let slot, let day): EssenEintragenView(slot: slot, day: day)
        case .edit(let meal): ErnaehrungMengeAendern(meal: meal)
        case .goals: ErnaehrungZieleSheet()
        case .values(let report): ErnaehrungWerteBlatt(report: report)
        case .quality(let report): ErnaehrungQualitaetBlatt(report: report)
        }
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
        VStack(spacing: 10) { summary }
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader("Mahlzeiten")
            meals
        }
        VStack(alignment: .leading, spacing: 10) { quality }
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader("Trinken")
            TagebuchTrinken(day: day, hint: $hint)
        }
        VStack(alignment: .leading, spacing: 11) { ErnaehrungKoffein(day: day) }
    }

    @ViewBuilder private var summary: some View {
        if let report {
            ErnaehrungUebersicht(report: report)
            Button { sheet = .add(TagebuchDatum.currentSlot(), day) } label: { Label("Essen eintragen", systemImage: "plus") }
                .buttonStyle(.main(Theme.food)).padding(.vertical, 6)
            ErnaehrungNaehrwerte(report: report) { sheet = .values(report) }
            if let burned = report.burnedKcal {
                ErnaehrungBilanz(eaten: report.totals.kcal, burned: burned, isToday: day == .today)
            } else {
                Text("Eine Energiebilanz gibt es, sobald Apple Health deinen Verbrauch für diesen Tag kennt.")
                    .font(.footnote).foregroundStyle(Theme.textFaint).frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            EmptyNote(symbol: "fork.knife", title: "Noch keine Tageswerte",
                      text: "Trag deine erste Mahlzeit ein, dann siehst du Kalorien und Makros.",
                      actionTitle: "Essen eintragen") { sheet = .add(TagebuchDatum.currentSlot(), day) }
        }
    }

    @ViewBuilder private var meals: some View {
        let entries = model.meals(on: day)
        ForEach(MealSlot.allCases, id: \.self) { slot in
            ErnaehrungMahlzeit(slot: slot, entries: entries.filter { $0.slot == slot },
                               add: { sheet = .add(slot, day) }, edit: { sheet = .edit($0) })
        }
    }

    @ViewBuilder private var quality: some View {
        if let report, let score = report.qualityScore {
            SectionHeader("Qualität") {
                HStack(spacing: Theme.Space.m) {
                    Text("\(Format.number(score)) von 100")
                    Button { sheet = .quality(report) } label: { LinkText("Mehr") }.accessibilityLabel("Mehr zur Qualität")
                }
            }
            // Die gerundeten Punkte ergeben zusammen genau den Wert darüber.
            let points = WholeShares.split(report.parts.map { $0.points * $0.weight }, total: Int(score.rounded()))
            ForEach(Array(zip(report.parts, points)), id: \.0.id) { part, points in ErnaehrungBeitrag(part: part, points: points) }
        } else {
            SectionHeader("Qualität")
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
}

/// Eine Tageszeit mit ihren Einträgen.
private struct ErnaehrungMahlzeit: View {
    @Environment(AppModel.self) private var model
    let slot: MealSlot
    let entries: [MealEntry]
    let add: () -> Void
    let edit: (MealEntry) -> Void

    private var note: String {
        entries.isEmpty ? "Noch nichts eingetragen" : "\(Format.number(entries.reduce(0) { $0 + $1.nutrients.kcal })) kcal"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            header
            ForEach(entries) { meal in
                Divider().overlay(Theme.line)
                row(meal)
            }
        }
        .glassCard(padding: Theme.Space.m)
    }

    private var header: some View {
        HStack(spacing: Theme.Space.m) {
            Text(TagebuchEmoji.meal(slot)).font(.system(size: 20)).frame(width: 40, height: 40).background(Theme.cardStrong, in: .circle).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(slot.name).font(.headline).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
                Text(note).font(.footnote.monospacedDigit()).foregroundStyle(Theme.textSoft)
            }
            Spacer(minLength: 0)
            Button(action: add) {
                Image(systemName: "plus").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.text)
                    .frame(width: 33, height: 33).background(Theme.cardStrong, in: .circle)
                    .frame(width: 44, height: 44).contentShape(.rect)
            }
            .buttonStyle(.card)
            .accessibilityLabel("\(slot.name): Essen hinzufügen")
        }
    }

    private func row(_ meal: MealEntry) -> some View {
        HStack(spacing: Theme.Space.s) {
            Button {
                edit(meal)
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(meal.food.name).font(.subheadline.weight(.medium)).foregroundStyle(Theme.text).multilineTextAlignment(.leading)
                    Text("\(TagebuchZahl.text(meal.grams)) g · \(Format.number(meal.nutrients.kcal)) kcal\(meal.isEstimated ? ", geschätzt" : "")")
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(Theme.textSoft)
                }
                .padding(.leading, Theme.Space.xs)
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
