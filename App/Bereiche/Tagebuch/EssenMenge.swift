import LichtstandKit
import LichtstandUI
import SwiftUI

/// Menge in Gramm oder Portionen wählen und eintragen. Ohne `slot` ist es eine Zutat.
struct EssenMengeView: View {
    let food: Food
    let slot: Binding<MealSlot>?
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
                if let slot { MenueFeld(title: "Mahlzeit", selection: slot, options: MealSlot.allCases.map { ($0, $0.name) }) }
            } header: {
                Text.ganz([food.name, food.brand].compactMap { $0 }.joined(separator: " · "))
            }
            .listRowBackground(Theme.card)
            Section(ganz: "Nährwerte für diese Menge") {
                if let grams {
                    EssenWerteListe(values: food.per100g * (grams / 100))
                } else {
                    Text.ganz("Gib eine Menge bis höchstens 5.000 g ein.").foregroundStyle(Theme.textSoft)
                }
            }
            .listRowBackground(Theme.card)
        }
        .lichtForm(Theme.food)
        .navigationTitle(slot == nil ? "Zutat" : "Menge")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(slot == nil ? "Hinzufügen" : "Eintragen") { if let grams { add(grams) } }.disabled(grams == nil)
            }
        }
        .onAppear {
            usesServings = serving != nil
            text = serving != nil ? "1" : "100"
        }
        .onChange(of: usesServings) { _, servings in text = servings ? "1" : TagebuchZahl.input(serving ?? 100) }
    }
}

/// Lebensmittel mit Werten je 100 g anlegen oder ändern. Gespeichert wird in `save`.
struct EssenEigenesView: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    let save: (Food) -> Void
    private let id: String?
    /// Was eine verbundene KI geschrieben hat, bleibt ihres, bis der Name anders lautet.
    private let textsFromAI: [String]?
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
        title = "Lebensmittel"
        self.save = save
        id = nil; textsFromAI = nil
        _name = State(initialValue: name)
    }

    init(food: Food, title: String = "Lebensmittel", save: @escaping (Food) -> Void) {
        self.title = title
        self.save = save
        id = food.id; textsFromAI = food.textsFromAI
        let values = food.per100g
        func text(_ path: KeyPath<Nutrients, Double>) -> State<String> {
            State(initialValue: values.known(path).map { TagebuchZahl.input($0, digits: 3) } ?? "")
        }
        _name = State(initialValue: food.name)
        _brand = State(initialValue: food.brand ?? "")
        _kcal = State(initialValue: TagebuchZahl.input(values.kcal, digits: 1))
        _protein = text(\.protein)
        _carbs = text(\.carbs)
        _fat = text(\.fat)
        _fiber = text(\.fiber)
        _sugar = text(\.sugar)
        _saturated = text(\.saturatedFat)
        _salt = text(\.salt)
        _serving = State(initialValue: food.servingGrams.map { TagebuchZahl.input($0, digits: 1) } ?? "")
    }

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var energy: Double? { TagebuchZahl.parse(kcal).flatMap { $0 <= 900 ? $0 : nil } }

    /// Alle Werte, oder `nil`, solange ein Feld etwas Unmögliches enthält.
    private var values: Nutrients? {
        guard let energy, let protein = grams(protein), let carbs = grams(carbs), let fat = grams(fat), let fiber = grams(fiber),
              let sugar = grams(sugar), let saturated = grams(saturated), let salt = grams(salt) else { return nil }
        let gaps = [(Nutrients.Extra.fiber, self.fiber), (.sugar, self.sugar), (.saturatedFat, self.saturated), (.salt, self.salt)].filter { $0.1.trimmingCharacters(in: .whitespaces).isEmpty }.map(\.0)
        return Nutrients(kcal: energy, protein: protein, carbs: carbs, fat: fat, fiber: fiber, sugar: sugar, saturatedFat: saturated, salt: salt, gaps: gaps)
    }

    /// Portionsgewicht: `.some(nil)` ohne Angabe, `nil` bei einer ungültigen.
    private var portion: Double?? {
        if serving.trimmingCharacters(in: .whitespaces).isEmpty { return .some(nil) }
        return TagebuchZahl.grams(serving).map { .some($0) }
    }

    private var isComplete: Bool { !trimmedName.isEmpty && values != nil && portion != nil }

    var body: some View {
        NavigationStack {
            Form {
                Section(ganz: "Lebensmittel") {
                    TextField(leise: "Name", text: $name)
                    TextField(leise: "Marke (freiwillig)", text: $brand)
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
                    Text.ganz("Name und Energie (bis 900 kcal) sind nötig, die übrigen Werte gehen bis 100 g. Leere Felder gelten als nicht angegeben.")
                }
                .listRowBackground(Theme.card)
                Section(ganz: "Portion (freiwillig)") {
                    TagebuchZahlFeld(title: "Gewicht", unit: "g", text: $serving)
                }
                .listRowBackground(Theme.card)
            }
            .lichtForm(Theme.food)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Sichern") { create() }.disabled(!isComplete) }
            }
        }
    }

    private func create() {
        guard let values, let portion else { return }
        let maker = brand.trimmingCharacters(in: .whitespacesAndNewlines)
        var food = Food(id: id ?? UUID().uuidString, name: trimmedName, brand: maker.isEmpty ? nil : maker, per100g: values, servingGrams: portion)
        food.textsFromAI = textsFromAI
        save(food)
        dismiss()
    }

    /// Leer zählt hier als 0, bei den Nebenwerten steht es zusätzlich in `gaps`.
    private func grams(_ text: String) -> Double? {
        if text.trimmingCharacters(in: .whitespaces).isEmpty { return 0 }
        return TagebuchZahl.parse(text).flatMap { $0 <= 100 ? $0 : nil }
    }
}
