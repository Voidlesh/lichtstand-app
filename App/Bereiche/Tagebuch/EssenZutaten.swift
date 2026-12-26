import LichtstandKit
import LichtstandUI
import SwiftUI

// Bausteine für Listen aus mehreren Lebensmitteln: Gerichte und Schätzungen.

/// Name und Angaben darunter, der einzige Weg dazu in einer Listenzeile (`Scripts/pruefe.sh`).
struct LebensmittelName: View {
    let name: String, note: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text.ganz(name).foregroundStyle(Theme.text)
            if let note { Text.ganz(note).font(.footnote).foregroundStyle(Theme.textSoft) }
        }
        // Der Stapel teilte die Höhe der Zeile sonst zwischen Name und Werten auf, und der Name endete mit „…“, obwohl darunter Platz war.
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// Ein Lebensmittel mit änderbarer Menge. Eine ungültige Eingabe setzt die Menge auf 0, damit sie nicht gespeichert werden kann.
struct EssenZutatZeile<Actions: View>: View {
    let food: Food
    let note: String?
    @Binding var grams: Double
    @ViewBuilder let actions: () -> Actions
    @State private var text: String

    init(food: Food, note: String?, grams: Binding<Double>, @ViewBuilder actions: @escaping () -> Actions) {
        self.food = food
        self.note = note
        self.actions = actions
        _grams = grams
        _text = State(initialValue: TagebuchZahl.input(grams.wrappedValue))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            HStack(spacing: Theme.Space.s) {
                LebensmittelName(name: food.name, note: note).accessibilityElement(children: .combine)
                Spacer(minLength: 0)
                Menu(content: actions) {
                    Image(systemName: "ellipsis").foregroundStyle(Theme.textSoft).tapSquare()
                }
                .accessibilityLabel("\(food.name): Aktionen")
            }
            TagebuchZahlFeld(title: "Menge", unit: "g", text: $text)
            Text.ganz(values).font(.footnote.monospacedDigit()).foregroundStyle(grams > 0 ? Theme.textSoft : Theme.attention).fixedSize(horizontal: false, vertical: true)
        }
        .onChange(of: text) { grams = TagebuchZahl.grams(text) ?? 0 }
    }

    private var values: String {
        guard grams > 0 else { return "Gib eine Menge bis höchstens 5.000 g ein." }
        return EssenWerte.short(food.per100g * (grams / 100))
    }
}

enum EssenWerte {
    /// Einzeiler für Listen. Kommas statt „·“: Am Zeilenende steht sonst ein Punkt allein.
    static func short(_ values: Nutrients) -> String {
        let parts = [("Protein", values.protein), ("Kohlenhydrate", values.carbs), ("Fett", values.fat)].map { "\($0.0)\u{A0}\(gram($0.1))" }
        return (["\(Format.number(values.kcal))\u{A0}kcal"] + parts).joined(separator: ", ")
    }
    /// Je Zutat und in der Summe gleich gerundet, sonst ergeben 7 g und 0 g scheinbar 7,6 g.
    static func gram(_ value: Double) -> String { "\(Format.number(value, digits: 1))\u{A0}g" }
}

/// Nährwerte: oben Kalorien und Makros, darunter der Rest. Was keine Zutat angibt, steht als „–“, und fehlt es bei einer, steht „mindestens“ davor.
struct EssenWerteListe: View {
    let values: Nutrients
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        head
        ValueLine("Zucker", extra(\.sugar))
        ValueLine("Gesättigte Fette", extra(\.saturatedFat))
        ValueLine("Ballaststoffe", extra(\.fiber))
        ValueLine("Salz", extra(\.salt))
    }

    private var head: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Space.s)) : AnyLayout(HStackLayout(alignment: .top, spacing: Theme.Space.s))
        return VStack(alignment: .leading, spacing: Theme.Space.m) {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text.ganz(Format.number(values.kcal)).scaledFigure(32).foregroundStyle(Theme.text).contentTransition(.numericText())
                Text("kcal").font(.body.weight(.medium)).foregroundStyle(Theme.textSoft)
            }
            .accessibilityElement(children: .combine)
            layout {
                macro("Protein", values.protein, Theme.protein)
                macro("Kohlenhydrate", values.carbs, Theme.carbs)
                macro("Fett", values.fat, Theme.fat)
            }
        }
        .padding(.vertical, Theme.Space.xs)
    }

    private func macro(_ name: String, _ value: Double, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text.ganz(EssenWerte.gram(value)).font(.headline.monospacedDigit()).foregroundStyle(Theme.text)
            Text.ganz(name).font(.footnote.weight(.semibold)).foregroundStyle(color)
        }
        .lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }

    private func extra(_ path: KeyPath<Nutrients, Double>) -> String { values.known(path) == nil ? "–" : "\(values.amount(path, digits: 1)) g" }
}

extension AppModel {
    /// Legt ein eigenes Lebensmittel an oder ersetzt es an seiner Stelle.
    func saveFood(_ food: Food) {
        update(\.foods, recompute: false) { list in
            if let index = list.firstIndex(where: { $0.id == food.id }) { list[index] = food } else { list.insert(food, at: 0) }
        }
    }

    /// Entfernt ein Lebensmittel aus den Listen. Eingetragene Mahlzeiten und Gerichte haben ihre eigene Kopie.
    func deleteFood(_ food: Food) {
        update(\.foods, recompute: false) { $0.removeAll { $0.id == food.id } }
    }

    func saveRecipe(_ recipe: Recipe) {
        update(\.recipes, recompute: false) { list in
            if let index = list.firstIndex(where: { $0.id == recipe.id }) { list[index] = recipe } else { list.insert(recipe, at: 0) }
        }
        // Steht das Gericht schon unter „zuletzt benutzt“, soll dort nicht der alte Stand bleiben.
        update(\.foods, recompute: false) { list in
            if let food = recipe.food, let index = list.firstIndex(where: { $0.id == food.id }) { list[index] = food }
        }
    }

    func deleteRecipe(_ recipe: Recipe) {
        update(\.recipes, recompute: false) { $0.removeAll { $0.id == recipe.id } }
        update(\.foods, recompute: false) { $0.removeAll { $0.id == recipe.foodID } }
    }
}
