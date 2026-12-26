import LichtstandKit
import LichtstandUI
import SwiftUI

/// Eigenes Gericht anlegen oder ändern.
struct EssenGerichtView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let isNew: Bool
    let save: (Recipe) -> Void
    @State private var recipe: Recipe
    @State private var showSearch = false
    @State private var confirmsDelete = false

    /// `recipe` leer lassen, um ein neues Gericht mit diesem Namen anzulegen.
    init(recipe: Recipe? = nil, name: String = "", save: @escaping (Recipe) -> Void) {
        isNew = recipe == nil
        self.save = save
        _recipe = State(initialValue: recipe ?? Recipe(name: name))
    }

    private var name: String { recipe.name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var isComplete: Bool { !name.isEmpty && !recipe.ingredients.isEmpty && recipe.ingredients.allSatisfy { $0.grams > 0 } }

    var body: some View {
        NavigationStack {
            Form {
                general
                ingredients
                result
                if !isNew { deletion }
            }
            .lichtForm(Theme.food)
            .navigationTitle(isNew ? "Neues Gericht" : "Gericht")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Sichern") { store() }.disabled(!isComplete) }
            }
            .sheet(isPresented: $showSearch) {
                EssenEintragenView(ingredient: { food, grams in
                    recipe.ingredients.append(Recipe.Ingredient(food: food, grams: grams))
                })
            }
            .interactiveDismissDisabled(!recipe.ingredients.isEmpty)
        }
    }

    private var general: some View {
        Section {
            TextField(leise: "Name", text: $recipe.name).formularZeile()
            Stepper(value: $recipe.portions, in: 1...50) {
                Text.ganz(recipe.portions == 1 ? "Ergibt 1 Portion" : "Ergibt \(recipe.portions) Portionen")
            }
        }
        .listRowBackground(Theme.card)
    }

    private var ingredients: some View {
        Section {
            ForEach($recipe.ingredients) { $item in
                EssenZutatZeile(food: item.food, note: item.food.brand, grams: $item.grams) {
                    Button("Entfernen", systemImage: "trash", role: .destructive) { remove(item.id) }
                }
            }
            Button(ganz: "Zutat hinzufügen", systemImage: "plus") { showSearch = true }.labelStyle(ZeichenUeberText()).formularZeile()
        } header: {
            Text("Zutaten")
        } footer: {
            Text.ganz("Gib die Mengen für das ganze Gericht an, nicht für eine Portion.")
        }
        .listRowBackground(Theme.card)
    }

    @ViewBuilder private var result: some View {
        if recipe.totalGrams > 0 {
            Section {
                EssenWerteListe(values: recipe.perPortion)
            } header: {
                Text.ganz("Je Portion (\(Format.number(recipe.portionGrams)) g)")
            } footer: {
                Text.ganz("Das Gewicht ist die Summe der Zutaten. Verkocht Wasser, trag lieber Portionen statt Gramm ein. „–“ heißt, dass keine Zutat diesen Wert angibt.")
            }
            .listRowBackground(Theme.card)
        }
    }

    private var deletion: some View {
        Section {
            Button(ganz: "Gericht löschen", systemImage: "trash", role: .destructive) { confirmsDelete = true }
                .foregroundStyle(Theme.alert).tint(Theme.alert).formularZeile()
                .confirmationDialog("Gericht löschen?", isPresented: $confirmsDelete, titleVisibility: .visible) {
                    Button("„\(recipe.name)“ löschen", role: .destructive) {
                        model.deleteRecipe(recipe)
                        dismiss()
                    }
                } message: {
                    Text("Schon eingetragene Mahlzeiten bleiben erhalten.")
                }
        } footer: {
            Text.ganz("Änderungen gelten für neue Einträge. Schon eingetragene Mahlzeiten behalten ihre Werte.")
        }
        .listRowBackground(Theme.card)
    }

    private func remove(_ id: UUID) { recipe.ingredients.removeAll { $0.id == id } }

    private func store() {
        recipe.name = name
        model.saveRecipe(recipe)
        save(recipe)
        dismiss()
    }
}
