import LichtstandKit
import LichtstandUI
import SwiftUI

/// Menge in Gramm oder Portionen wählen und eintragen.
struct EssenMengeView: View {
    let food: Food
    @Binding var slot: MealSlot
    let add: (Double) -> Void
    @State private var usesServings = false
    @State private var text = "100"

    private var serving: Double? { food.servingGrams.flatMap { $0 > 0 ? $0 : nil } }
    private var unit: String {
        guard usesServings else { return "g" }
        return TagebuchZahl.parse(text) == 1 ? "Portion" : "Portionen"
    }
    private var grams: Double? {
        guard let value = TagebuchZahl.parse(text), value > 0 else { return nil }
        let result = usesServings ? value * (serving ?? 100) : value
        return result <= 5000 ? result : nil
    }

    var body: some View {
        Form {
            Section {
                if let serving {
                    MenueFeld(title: "Einheit", selection: $usesServings,
                              options: [(false, "Gramm"), (true, "Portion (\(TagebuchZahl.text(serving)) g)")])
                }
                TagebuchZahlFeld(title: "Menge", unit: unit, text: $text)
                MenueFeld(title: "Mahlzeit", selection: $slot, options: MealSlot.allCases.map { ($0, $0.name) })
            } header: {
                Text(food.brand ?? "Menge")
            }
            .listRowBackground(Theme.card)
            Section("Nährwerte für diese Menge") {
                if let grams {
                    let values = food.per100g * (grams / 100)
                    line("Energie", "\(Format.number(values.kcal)) kcal")
                    line("Protein", "\(Format.number(values.protein, digits: 1)) g")
                    line("Kohlenhydrate", "\(Format.number(values.carbs, digits: 1)) g")
                    line("Fett", "\(Format.number(values.fat, digits: 1)) g")
                } else {
                    Text("Gib eine Menge bis höchstens 5.000 g ein.").foregroundStyle(Theme.textSoft)
                }
            }
            .listRowBackground(Theme.card)
        }
        .lichtForm()
        .navigationTitle(food.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Eintragen") { if let grams { add(grams) } }.disabled(grams == nil)
            }
        }
        .onAppear {
            usesServings = serving != nil
            text = serving != nil ? "1" : "100"
        }
        .onChange(of: usesServings) { _, servings in text = servings ? "1" : TagebuchZahl.input(serving ?? 100) }
    }

    private func line(_ name: String, _ value: String) -> some View {
        LabeledContent(name, value: value)
    }
}

/// Eigenes Lebensmittel mit Werten je 100 g.
struct EssenEigenesView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let save: (Food) -> Void
    @State private var name: String
    @State private var brand = ""
    @State private var kcal = ""
    @State private var protein = ""
    @State private var carbs = ""
    @State private var fat = ""
    @State private var fiber = ""
    @State private var sugar = ""
    @State private var saturated = ""
    @State private var salt = ""
    @State private var serving = ""

    init(name: String, save: @escaping (Food) -> Void) {
        self.save = save
        _name = State(initialValue: name)
    }

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var energy: Double? { TagebuchZahl.parse(kcal).flatMap { $0 <= 900 ? $0 : nil } }

    var body: some View {
        NavigationStack {
            Form {
                Section("Lebensmittel") {
                    TextField("Name", text: $name)
                    TextField("Marke (freiwillig)", text: $brand)
                }
                .listRowBackground(Theme.card)
                Section {
                    TagebuchZahlFeld(title: "Energie", unit: "kcal", text: $kcal)
                    TagebuchZahlFeld(title: "Protein", unit: "g", text: $protein)
                    TagebuchZahlFeld(title: "Kohlenhydrate", unit: "g", text: $carbs)
                    TagebuchZahlFeld(title: "davon Zucker", unit: "g", text: $sugar)
                    TagebuchZahlFeld(title: "Fett", unit: "g", text: $fat)
                    TagebuchZahlFeld(title: "davon gesättigt", unit: "g", text: $saturated)
                    TagebuchZahlFeld(title: "Ballaststoffe", unit: "g", text: $fiber)
                    TagebuchZahlFeld(title: "Salz", unit: "g", text: $salt)
                } header: {
                    Text("Je 100 g")
                } footer: {
                    Text("Name und Energie (bis 900 kcal) sind nötig. Leere Felder zählen als 0.")
                }
                .listRowBackground(Theme.card)
                Section("Portion (freiwillig)") {
                    TagebuchZahlFeld(title: "Gewicht", unit: "g", text: $serving)
                }
                .listRowBackground(Theme.card)
            }
            .lichtForm()
            .navigationTitle("Eigenes Lebensmittel")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Sichern") { create() }.disabled(trimmedName.isEmpty || energy == nil) }
            }
        }
    }

    private func create() {
        guard let energy else { return }
        let values = Nutrients(kcal: energy, protein: grams(protein), carbs: grams(carbs), fat: grams(fat), fiber: grams(fiber),
                               sugar: grams(sugar), saturatedFat: grams(saturated), salt: grams(salt))
        let maker = brand.trimmingCharacters(in: .whitespacesAndNewlines)
        let food = Food(name: trimmedName, brand: maker.isEmpty ? nil : maker, per100g: values,
                        servingGrams: TagebuchZahl.parse(serving).flatMap { $0 > 0 ? $0 : nil })
        model.update(\.foods, recompute: false) { $0.insert(food, at: 0) }
        save(food)
    }

    private func grams(_ text: String) -> Double { min(TagebuchZahl.parse(text) ?? 0, 100) }
}
