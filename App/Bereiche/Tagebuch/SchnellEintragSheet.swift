import LichtstandKit
import LichtstandUI
import SwiftUI

private enum SchnellBlatt: String, CaseIterable, Identifiable {
    case water, caffeine, meal, training, weight, mood
    var id: String { rawValue }

    var title: String {
        switch self {
        case .water: "Wasser"
        case .caffeine: "Koffein"
        case .meal: "Mahlzeit"
        case .training: "Training"
        case .weight: "Gewicht"
        case .mood: "Stimmung"
        }
    }
    var symbol: String {
        switch self {
        case .water: "drop.fill"
        case .caffeine: "cup.and.saucer.fill"
        case .meal: "fork.knife"
        case .training: "figure.run"
        case .weight: "scalemass.fill"
        case .mood: "face.smiling.inverse"
        }
    }
    var color: Color {
        switch self {
        case .water: Theme.water
        case .caffeine: Theme.goldEdge
        case .meal: Theme.food
        case .training: Theme.accent
        case .weight: Theme.today
        case .mood: Theme.neutral
        }
    }
}

/// Das offene Blatt mit seinem Tag. Er bleibt, auch über Mitternacht.
private struct SchnellZiel: Identifiable {
    let sheet: SchnellBlatt, day: DayKey
    var id: String { "\(sheet.rawValue) \(day)" }
}

/// Schnell etwas festhalten, von jeder Seite aus.
struct SchnellEintragSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var target: SchnellZiel?
    @State private var hint: TagebuchHinweis?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    TagebuchRaster(columns: 3) {
                        ForEach(SchnellBlatt.allCases) { item in
                            Button { open(item) } label: { TagebuchKachel(item.title, symbol: item.symbol, color: item.color) }
                        }
                    }
                    quick(.water, open: .water)
                    quick(.caffeine, open: .caffeine)
                }
                .padding(Theme.Space.l)
            }
            .navigationTitle("Eintragen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { dismiss() } } }
            .pageBackground()
            .sheet(item: $target) { target in destination(target.sheet, on: target.day) }
        }
        .tagebuchHinweis($hint)
    }

    /// Übliche Mengen eines Getränks, darunter der Stand von heute.
    private func quick(_ drink: Drink, open target: SchnellBlatt) -> some View {
        let amount = model.drunk(drink, on: model.day)
        return VStack(alignment: .leading, spacing: 11) {
            SectionHeader(drink.title) { Button { open(target) } label: { LinkText("Andere Menge") }.accessibilityLabel("Andere Menge \(drink.title)") }
            TagebuchSchnellmengen(drink: drink) { add(drink, $0) }
            ViewThatFits(in: .horizontal) {
                HStack { total(drink, amount); Spacer(); undo(drink, isShown: amount > 0) }
                VStack(alignment: .leading, spacing: 0) { total(drink, amount); undo(drink, isShown: amount > 0) }
            }
            .frame(minHeight: 44)
        }
    }

    private func total(_ drink: Drink, _ amount: Double) -> some View {
        Text.ganz(amount > 0 ? "Heute \(Format.number(amount)) \(TagebuchGetraenk.unit(drink))" : "Heute noch nichts")
            .font(.footnote.weight(.medium).monospacedDigit()).foregroundStyle(Theme.textSoft)
    }

    @ViewBuilder private func undo(_ drink: Drink, isShown: Bool) -> some View {
        if isShown {
            Button { Task { hint = await model.undoDrink(drink, on: model.day) } } label: {
                Label { LinkText("Letzten Eintrag löschen") } icon: { Image(systemName: "arrow.uturn.backward") }
            }
            .buttonStyle(TextButtonStyle(alignment: .trailing)).font(.footnote.weight(.medium)).foregroundStyle(Theme.textSoft)
        }
    }

    private func add(_ drink: Drink, _ amount: Double) {
        Task { hint = await model.addDrink(drink, amount, on: model.day) }
    }

    @ViewBuilder private func destination(_ item: SchnellBlatt, on day: DayKey) -> some View {
        switch item {
        case .water: TagebuchTrinkBlatt(drink: .water, day: day)
        case .caffeine: TagebuchTrinkBlatt(drink: .caffeine, day: day)
        case .meal: EssenEintragenView(slot: TagebuchDatum.currentSlot(), day: day)
        case .training: TrainingEintragenView()
        case .weight: SchnellGewichtView(day: day) { addWeight($0, on: day) }
        case .mood: TagebuchSkalaBlatt(name: "Stimmung", day: day, selected: mood(on: day), isMood: true) { saveMood($0, on: day) }
        }
    }

    private func open(_ sheet: SchnellBlatt) { target = SchnellZiel(sheet: sheet, day: model.day) }

    private func mood(on day: DayKey) -> Int? { model.moodTag.flatMap { model.entry($0.id, on: day) }.map { Int($0.value) } }

    private func saveMood(_ value: Int?, on day: DayKey) {
        if let value {
            model.saveMood(value, on: day)
        } else if let tag = model.moodTag {
            model.setEntry(tag.id, on: day, value: nil)
        }
        hint = TagebuchHinweis(text: value == nil ? "Stimmung gelöscht" : "Stimmung eingetragen")
    }

    private func addWeight(_ kg: Double, on day: DayKey) {
        Task {
            await model.addWeight(kg, at: TagebuchDatum.moment(on: day, hour: 8))
            if let message = model.takeNotice() { hint = TagebuchHinweis(text: message, isError: true) }
            else { hint = TagebuchHinweis(text: "\(Format.number(kg, digits: 1)) kg eingetragen") }
        }
    }
}

/// Gewicht eines Tages. Schlägt den letzten bis dahin bekannten Wert vor.
struct SchnellGewichtView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let day: DayKey
    let save: (Double) -> Void
    @State private var text = ""

    private var weight: Double? { TagebuchZahl.parse(text).flatMap { $0 >= 20 && $0 <= 350 ? $0 : nil } }

    var body: some View {
        TagebuchBlatt(title: "Gewicht") {
            Text.ganz(TagebuchDatum.title(day, today: model.day)).font(.subheadline.weight(.medium)).foregroundStyle(Theme.textSoft).padding(.top, Theme.Space.l)
            HStack(spacing: Theme.Space.m) {
                TagebuchRundknopf(label: "Weniger", symbol: "minus") { change(-0.1) }.disabled(weight == nil)
                VStack(spacing: 0) {
                    TextField(leise: "–", text: $text).keyboardType(.decimalPad).multilineTextAlignment(.center)
                        .scaledFigure(44, relativeTo: .largeTitle).foregroundStyle(Theme.text).minimumScaleFactor(0.5)
                        .accessibilityLabel("Gewicht in kg")
                    Text("kg").font(.subheadline.weight(.medium)).foregroundStyle(Theme.textSoft).accessibilityHidden(true)
                }
                .frame(maxWidth: .infinity)
                TagebuchRundknopf(label: "Mehr", symbol: "plus") { change(0.1) }.disabled(weight == nil)
            }
            if weight == nil {
                Text.ganz("Gib ein Gewicht zwischen 20 und 350 kg ein.").font(.footnote).foregroundStyle(Theme.textSoft).multilineTextAlignment(.center)
            } else {
                Text.ganz("Tippe auf die Zahl, um sie direkt einzugeben.").font(.footnote).foregroundStyle(Theme.textFaint).multilineTextAlignment(.center)
            }
        } actions: {
            Button("Eintragen") {
                if let weight { save(weight) }
                dismiss()
            }
            .buttonStyle(.main).disabled(weight == nil)
        }
        .onAppear {
            let last = model.records.values.filter { $0.weightKg != nil && $0.day <= day }.max { $0.day < $1.day }?.weightKg
            if let last { text = TagebuchZahl.input((last * 10).rounded() / 10) }
        }
    }

    private func change(_ amount: Double) {
        guard let weight else { return }
        text = TagebuchZahl.input(min(max(((weight + amount) * 10).rounded() / 10, 20), 350))
    }
}
