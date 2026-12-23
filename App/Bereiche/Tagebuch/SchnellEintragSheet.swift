import LichtstandKit
import LichtstandUI
import SwiftUI

private enum SchnellBlatt: String, Identifiable {
    case meal, training, weight, mood, water, caffeine
    var id: String { rawValue }
}

/// Schnell etwas festhalten, von jeder Seite aus.
struct SchnellEintragSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var sheet: SchnellBlatt?
    @State private var hint: TagebuchHinweis?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.l) {
                    Text("Eintragen").font(.pageTitle).foregroundStyle(Theme.text).accessibilityAddTraits(.isHeader)
                    GlassEffectContainer(spacing: Theme.Space.m) {
                        VStack(alignment: .leading, spacing: Theme.Space.m) {
                            water
                            caffeine
                            more
                        }
                    }
                }
                .padding(Theme.Space.l)
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { dismiss() } } }
            .nightBackground()
            .sheet(item: $sheet) { item in destination(item) }
        }
        .tagebuchHinweis($hint)
    }

    private var columns: [GridItem] { [GridItem(.adaptive(minimum: 140), spacing: Theme.Space.m)] }

    @ViewBuilder private var water: some View {
        SectionHeader("Wasser") {
            Text("Heute \(Format.number(model.record(.today)?.waterMl ?? 0)) ml")
        }
        LazyVGrid(columns: columns, spacing: Theme.Space.m) {
            tile("150 ml", "Kleines Glas", "drop", Theme.sleep) { addWater(150) }
            tile("250 ml", "Glas", "drop.halffull", Theme.sleep) { addWater(250) }
            tile("500 ml", "Flasche", "drop.fill", Theme.sleep) { addWater(500) }
            tile("Andere", "Menge wählen", "plus", Theme.sleep) { sheet = .water }
        }
        undo(.water, shown: (model.record(.today)?.waterMl ?? 0) > 0)
    }

    @ViewBuilder private var caffeine: some View {
        SectionHeader("Koffein") {
            Text("Heute \(Format.number(model.record(.today)?.caffeineMg ?? 0)) mg")
        }
        LazyVGrid(columns: columns, spacing: Theme.Space.m) {
            ForEach(TagebuchKoffein.all) { drink in
                tile(drink.name, "\(Format.number(drink.mg)) mg", drink.symbol, Theme.load) { addCaffeine(drink.mg) }
            }
            tile("Andere", "Menge in mg", "plus", Theme.load) { sheet = .caffeine }
        }
        undo(.caffeine, shown: (model.record(.today)?.caffeineMg ?? 0) > 0)
    }

    @ViewBuilder private var more: some View {
        SectionHeader("Mehr")
        LazyVGrid(columns: columns, spacing: Theme.Space.m) {
            tile("Mahlzeit", "Essen suchen", "fork.knife", Theme.recovery) { sheet = .meal }
            tile("Training", "Nachtragen", "figure.run", Theme.recovery) { sheet = .training }
            tile("Gewicht", "Wiegen festhalten", "scalemass", Theme.recovery) { sheet = .weight }
            tile("Stimmung", "Wie geht es dir?", "face.smiling", Theme.recovery) { sheet = .mood }
        }
    }

    @ViewBuilder private func undo(_ drink: Drink, shown: Bool) -> some View {
        if shown {
            Button {
                Task {
                    let amount = await model.removeLast(drink, on: .today)
                    report("\(Format.number(amount ?? 0)) \(drink == .water ? "ml" : "mg") \(drink.title) gelöscht")
                }
            } label: {
                Label("Letzten Eintrag löschen", systemImage: "arrow.uturn.backward")
                    .font(.footnote).foregroundStyle(Theme.textSoft).frame(minHeight: 44).contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
    }

    private func tile(_ title: String, _ subtitle: String, _ symbol: String, _ color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: Theme.Space.xs) {
                Image(systemName: symbol).font(.title2).foregroundStyle(color).frame(height: 30).accessibilityHidden(true)
                Text(title).font(.headline).foregroundStyle(Theme.text)
                Text(subtitle).font(.footnote).foregroundStyle(Theme.textSoft)
            }
            .frame(minHeight: 88, alignment: .topLeading)
            .glassCard(radius: Theme.Radius.card, interactive: true)
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder private func destination(_ item: SchnellBlatt) -> some View {
        switch item {
        case .meal: EssenEintragenView(slot: TagebuchDatum.currentSlot(), day: .today)
        case .training: TrainingEintragenView()
        case .weight:
            SchnellGewichtView { kg in addWeight(kg) }
        case .mood:
            SchnellStimmungView { value in
                model.saveMood(value)
                hint = TagebuchHinweis(text: "Stimmung eingetragen")
            }
        case .water:
            SchnellMengeView.water { addWater($0) }
        case .caffeine:
            SchnellMengeView.caffeine { addCaffeine($0) }
        }
    }

    private func addWater(_ ml: Double) {
        Task {
            await model.addWater(ml)
            report("\(Format.number(ml)) ml Wasser eingetragen")
        }
    }

    private func addCaffeine(_ mg: Double) {
        Task {
            await model.addCaffeine(mg)
            report("\(Format.number(mg)) mg Koffein eingetragen")
        }
    }

    private func addWeight(_ kg: Double) {
        Task {
            await model.addWeight(kg)
            report("\(Format.number(kg, digits: 1)) kg eingetragen")
        }
    }

    private func report(_ success: String) {
        if let message = model.takeNotice() { hint = TagebuchHinweis(text: message, isError: true) }
        else { hint = TagebuchHinweis(text: success) }
    }
}

/// Eigene Menge für Wasser oder Koffein.
struct SchnellMengeView: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    let unit: String
    let range: ClosedRange<Double>
    let step: Double
    let save: (Double) -> Void
    @State private var value: Double

    static func water(save: @escaping (Double) -> Void) -> Self {
        Self(title: "Wasser", unit: "ml", start: 330, range: 10...3000, step: 10, save: save)
    }
    static func caffeine(save: @escaping (Double) -> Void) -> Self {
        Self(title: "Koffein", unit: "mg", start: 100, range: 5...600, step: 5, save: save)
    }

    init(title: String, unit: String, start: Double, range: ClosedRange<Double>, step: Double, save: @escaping (Double) -> Void) {
        self.title = title
        self.unit = unit
        self.range = range
        self.step = step
        self.save = save
        _value = State(initialValue: start)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: Theme.Space.xl) {
                Text("\(Format.number(value)) \(unit)").font(.figure(48)).foregroundStyle(Theme.text).contentTransition(.numericText())
                Slider(value: $value, in: range, step: step)
                    .accessibilityLabel("\(title) in \(unit)")
                    .accessibilityValue("\(Format.number(value)) \(unit)")
                Stepper("Feinwahl", value: $value, in: range, step: step).labelsHidden()
            }
            .padding(Theme.Space.xl)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .nightBackground(strength: 0.14)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Eintragen") {
                        save(value)
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium])
    }
}

/// Gewicht eines Tages. Schlägt den letzten bis dahin bekannten Wert vor.
struct SchnellGewichtView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var day = DayKey.today
    let save: (Double) -> Void
    @State private var text = ""

    private var weight: Double? { TagebuchZahl.parse(text).flatMap { $0 >= 20 && $0 <= 350 ? $0 : nil } }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TagebuchZahlFeld(title: "Gewicht", unit: "kg", text: $text)
                } footer: {
                    Text("Zwischen 20 und 350 kg.")
                }
                .listRowBackground(Theme.card)
            }
            .lichtForm()
            .navigationTitle("Gewicht")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Eintragen") {
                        if let weight { save(weight) }
                        dismiss()
                    }
                    .disabled(weight == nil)
                }
            }
        }
        .presentationDetents([.medium])
        .onAppear {
            let last = model.records.values.filter { $0.weightKg != nil && $0.day <= day }.max { $0.day < $1.day }?.weightKg
            if let last { text = TagebuchZahl.input((last * 10).rounded() / 10) }
        }
    }
}

private struct SchnellStimmungView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let save: (Int) -> Void

    private var current: Int? {
        guard let tag = model.moodTag, let entry = model.entry(tag.id, on: .today) else { return nil }
        return Int(entry.value)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: Theme.Space.l) {
                Text("Wie geht es dir heute?").font(.sectionTitle).foregroundStyle(Theme.text)
                TagebuchSkalaWahl(name: "Stimmung", selected: current, isMood: true) { picked in
                    if let picked { save(picked) }
                    dismiss()
                }
            }
            .padding(Theme.Space.l)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .nightBackground(strength: 0.14)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } } }
        }
        .presentationDetents([.medium])
    }
}
