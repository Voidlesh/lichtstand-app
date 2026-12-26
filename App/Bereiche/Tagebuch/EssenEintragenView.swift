import LichtstandKit
import LichtstandUI
import SwiftUI

private enum EssenSuchStand {
    case idle, loading, done([Food]), failed(String)
}

private struct EssenAnfrage: Equatable {
    var text: String
    var id = UUID()
}

private enum EssenBlatt: Identifiable {
    case scanner, newFood, editFood(Food), newRecipe, editRecipe(Recipe), estimate

    var id: String {
        switch self {
        case .scanner: "scanner"
        case .newFood: "newFood"
        case .editFood(let food): food.id
        case .newRecipe: "newRecipe"
        case .editRecipe(let recipe): recipe.foodID
        case .estimate: "estimate"
        }
    }
}

/// Essen suchen, scannen, schätzen oder anlegen. Wird als Sheet gezeigt.
struct EssenEintragenView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let day: DayKey
    /// Gesetzt, wenn eine Zutat für ein Gericht oder eine Schätzung gesucht wird statt einer Mahlzeit.
    private let ingredient: ((Food, Double) -> Void)?
    private let title: String
    @State private var slot: MealSlot
    @State private var query = ""
    @State private var request: EssenAnfrage?
    @State private var online = EssenSuchStand.idle
    @State private var picked: Food?
    /// Im Blatt gewähltes Lebensmittel. Erst wenn das Blatt zu ist, öffnet sich die Mengenseite.
    @State private var chosen: Food?
    @State private var sheet: EssenBlatt?
    @State private var pendingDelete: Food?
    @State private var hint: TagebuchHinweis?

    init(slot: MealSlot, day: DayKey) {
        self.day = day
        ingredient = nil; title = "Essen eintragen"
        _slot = State(initialValue: slot)
    }

    init(title: String = "Zutat hinzufügen", ingredient: @escaping (Food, Double) -> Void) {
        day = .today
        self.ingredient = ingredient; self.title = title
        _slot = State(initialValue: .snack)
    }

    private var isIngredient: Bool { ingredient != nil }
    private var trimmed: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            List {
                Group {
                    actions
                    localSections
                    if !trimmed.isEmpty { onlineSection }
                    Section {
                        Text.ganz("Onlinesuche und Barcodes: Open Food Facts (Open Database License).")
                            .font(.footnote)
                            .foregroundStyle(Theme.textFaint)
                    }
                }
                .listRowBackground(Theme.card)
            }
            .lichtForm(Theme.food)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Lebensmittel suchen")
            .onSubmit(of: .search) { searchOnline() }
            .onChange(of: query) {
                request = nil
                online = .idle
            }
            .task(id: request) { await runSearch() }
            .toolbar { closeButton }
            .navigationDestination(item: $picked) { food in
                EssenMengeView(food: food, slot: isIngredient ? nil : $slot) { grams in add(food, grams: grams) }
            }
            .sheet(item: $sheet, onDismiss: openChosen) { item in destination(item) }
            .confirmationDialog(deleteTitle, isPresented: deleteShown, titleVisibility: .visible, presenting: pendingDelete) { food in
                Button("„\(food.name)“ löschen", role: .destructive) { delete(food) }
            } message: { food in
                Text(food.origin == .recipe ? "Schon eingetragene Mahlzeiten bleiben erhalten." : "Schon eingetragene Mahlzeiten und deine Gerichte bleiben erhalten.")
            }
        }
        .tagebuchHinweis($hint)
    }

    @ToolbarContentBuilder private var closeButton: some ToolbarContent {
        if isIngredient {
            ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
        } else {
            ToolbarItem(placement: .confirmationAction) { Button("Fertig") { dismiss() } }
        }
    }

    @ViewBuilder private func destination(_ item: EssenBlatt) -> some View {
        switch item {
        case .scanner:
            EssenBarcodeView { food in
                chosen = food
                sheet = nil
            }
        case .newFood:
            EssenEigenesView(name: trimmed) { food in
                model.saveFood(food)
                chosen = food
            }
        case .editFood(let food):
            EssenEigenesView(food: food) { changed in
                model.saveFood(changed)
                hint = TagebuchHinweis(text: "\(changed.name) geändert")
            }
        case .newRecipe:
            EssenGerichtView(name: trimmed) { recipe in chosen = recipe.food }
        case .editRecipe(let recipe):
            EssenGerichtView(recipe: recipe) { changed in hint = TagebuchHinweis(text: "\(changed.name) geändert") }
        case .estimate:
            EssenSchaetzungView(slot: slot, day: day) { count in
                hint = TagebuchHinweis(text: count == 1 ? "1 Zutat eingetragen" : "\(count) Zutaten eingetragen")
            }
        }
    }

    private func openChosen() {
        picked = chosen
        chosen = nil
    }

    @ViewBuilder private var actions: some View {
        if isIngredient {
            Section {
                Button(ganz: "Barcode scannen", systemImage: "barcode.viewfinder") { sheet = .scanner }.formularZeile()
                Button(ganz: "Eigenes Lebensmittel anlegen", systemImage: "square.and.pencil") { sheet = .newFood }.formularZeile()
            }
        } else {
            Section {
                MenueFeld(title: "Mahlzeit", selection: $slot, options: MealSlot.allCases.map { ($0, $0.name) })
            } footer: {
                Text.ganz("Eintrag für \(TagebuchDatum.inSentence(day, today: model.day))")
            }
            Section {
                TagebuchRaster(columns: 2) {
                    way("Schätzen", "Text oder Foto", "sparkles", Theme.food) { sheet = .estimate }
                    way("Barcode", "Scannen", "barcode.viewfinder", Theme.today) { sheet = .scanner }
                    way("Lebensmittel", "Selbst anlegen", "square.and.pencil", Theme.accent) { sheet = .newFood }
                    way("Gericht", "Selbst anlegen", "frying.pan.fill", Theme.strength) { sheet = .newRecipe }
                }
                .listRowInsets(EdgeInsets())
            }
            .listRowBackground(Color.clear)
        }
    }

    private func way(_ title: String, _ note: String, _ symbol: String, _ color: Color, open: @escaping () -> Void) -> some View {
        Button(action: open) { TagebuchKachel(title, note: note, symbol: symbol, color: color) }
    }

    // MARK: Auf dem Gerät

    private var recipes: [Food] { isIngredient ? [] : model.data.recipes.compactMap(\.food) }
    private var own: [Food] { model.data.foods.filter { $0.origin == .own } }
    /// Gerichte stehen schon in ihrer eigenen Liste.
    private var recent: [Food] { model.data.foods.filter { $0.origin != .own && $0.origin != .recipe } }

    /// Die Grundliste ohne das, was schon unter „Zuletzt benutzt“ steht.
    private var basics: [Food] {
        let used = Set(model.data.foods.map(\.id))
        return BasicFoods.all.filter { !used.contains($0.id) }
    }

    private func matches(_ food: Food) -> Bool {
        food.name.localizedStandardContains(trimmed) || (food.brand?.localizedStandardContains(trimmed) ?? false)
    }

    @ViewBuilder private var localSections: some View {
        if trimmed.isEmpty {
            if !recipes.isEmpty { Section(ganz: "Deine Gerichte") { rows(recipes) } }
            if !own.isEmpty { Section(ganz: "Deine Lebensmittel") { rows(own) } }
            if !recent.isEmpty { Section(ganz: "Zuletzt benutzt") { rows(Array(recent.prefix(15))) } }
            Section(ganz: "Grundlebensmittel") { rows(basics) }
        } else {
            let found = Array((recipes + own + recent + basics).filter(matches).prefix(30))
            Section(ganz: "Auf dem Gerät") {
                if found.isEmpty {
                    Text.ganz("Nichts Passendes gespeichert.").foregroundStyle(Theme.textSoft)
                } else {
                    rows(found)
                }
            }
        }
    }

    private var deleteTitle: String { pendingDelete?.origin == .recipe ? "Gericht löschen?" : "Lebensmittel löschen?" }
    private var deleteShown: Binding<Bool> { Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }) }

    private func edit(_ food: Food) {
        if food.origin == .own { sheet = .editFood(food) }
        else if let recipe = model.data.recipes.first(where: { $0.foodID == food.id }) { sheet = .editRecipe(recipe) }
    }

    private func delete(_ food: Food) {
        if let recipe = model.data.recipes.first(where: { $0.foodID == food.id }) { model.deleteRecipe(recipe) } else { model.deleteFood(food) }
        hint = TagebuchHinweis(text: "\(food.name) gelöscht")
    }

    private var onlineSection: some View {
        Section("Online") {
            switch online {
            case .idle:
                Button(ganz: "Online suchen", systemImage: "globe") { searchOnline() }
            case .loading:
                HStack(spacing: Theme.Space.m) {
                    ProgressView()
                    Text.ganz("Suche läuft").foregroundStyle(Theme.textSoft)
                }
            case .done(let foods):
                if foods.isEmpty {
                    Text.ganz("Nichts gefunden. Versuch einen anderen Begriff oder lege das Lebensmittel selbst an.").foregroundStyle(Theme.textSoft)
                } else {
                    rows(foods)
                }
            case .failed(let message):
                Text.ganz("Suche fehlgeschlagen: \(message)").foregroundStyle(Theme.textSoft)
                Button(ganz: "Erneut versuchen", systemImage: "arrow.clockwise") { searchOnline() }
            }
        }
    }

    private func rows(_ foods: [Food]) -> some View {
        ForEach(foods) { food in
            HStack(spacing: Theme.Space.s) {
                Button {
                    picked = food
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text.ganz(food.name).foregroundStyle(Theme.text)
                        Text.ganz(subtitle(food)).font(.footnote).foregroundStyle(Theme.textSoft)
                    }
                    .fixedSize(horizontal: false, vertical: true).tapArea(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
                if food.origin == .own || food.origin == .recipe { menu(food) }
            }
            .kuerzungswache().formularZeile()
        }
    }

    private func menu(_ food: Food) -> some View {
        Menu {
            Button("Bearbeiten", systemImage: "pencil") { edit(food) }
            Button("Löschen", systemImage: "trash", role: .destructive) { pendingDelete = food }
        } label: {
            Image(systemName: "ellipsis").foregroundStyle(Theme.textSoft).tapSquare()
        }
        .accessibilityLabel("\(food.name): Aktionen")
    }

    private func subtitle(_ food: Food) -> String {
        if food.origin == .recipe, let portion = food.servingGrams {
            return "\(Format.number((food.per100g * (portion / 100)).kcal)) kcal je Portion"
        }
        let energy = "\(Format.number(food.per100g.kcal)) kcal je 100 g"
        guard let brand = food.brand, !brand.isEmpty else { return energy }
        return "\(brand) · \(energy)"
    }

    private func searchOnline() {
        guard !trimmed.isEmpty else { return }
        request = EssenAnfrage(text: trimmed)
    }

    /// Wartet kurz, damit mehrfaches Auslösen nur eine Anfrage ergibt.
    private func runSearch() async {
        guard let request else { return }
        online = .loading
        do {
            try await Task.sleep(for: .milliseconds(500))
            let foods = try await FoodSearch.online(request.text)
            guard !Task.isCancelled else { return }
            online = .done(foods)
        } catch {
            guard !Task.isCancelled else { return }
            online = .failed(error.localizedDescription)
        }
    }

    private func add(_ food: Food, grams: Double) {
        if let ingredient {
            ingredient(food, grams)
            dismiss()
            return
        }
        let date = TagebuchDatum.moment(on: day, hour: TagebuchDatum.hour(for: slot))
        model.addMeal(MealEntry(date: date, slot: slot, food: food, grams: grams))
        picked = nil
        hint = TagebuchHinweis(text: "\(food.name) eingetragen")
    }
}
