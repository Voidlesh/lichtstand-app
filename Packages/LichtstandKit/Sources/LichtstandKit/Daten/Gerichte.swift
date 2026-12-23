import Foundation

/// Eigenes Gericht aus mehreren Lebensmitteln. Die Zutaten sind Kopien: Ändert sich ein Lebensmittel später, bleibt das Gericht gleich.
public struct Recipe: Codable, Sendable, Identifiable, Hashable {
    public struct Ingredient: Codable, Sendable, Identifiable, Hashable {
        public var id: UUID, food: Food, grams: Double
        public init(id: UUID = UUID(), food: Food, grams: Double) { self.id = id; self.food = food; self.grams = grams }
        public var nutrients: Nutrients { food.per100g * (weight / 100) }
        var weight: Double { grams.isFinite ? max(grams, 0) : 0 }
    }

    public var id: UUID, name: String, portions: Int, ingredients: [Ingredient]
    public init(id: UUID = UUID(), name: String, portions: Int = 1, ingredients: [Ingredient] = []) {
        self.id = id; self.name = name; self.portions = portions; self.ingredients = ingredients
    }

    public var foodID: String { Food.recipePrefix + id.uuidString }
    public var totalGrams: Double { ingredients.reduce(0) { $0 + $1.weight } }
    public var total: Nutrients { ingredients.reduce(Nutrients()) { $0 + $1.nutrients } }
    public var portionGrams: Double { totalGrams / Double(max(portions, 1)) }
    public var perPortion: Nutrients { total * (1 / Double(max(portions, 1))) }

    /// Das Gericht als normales Lebensmittel mit Werten je 100 g und einer Portionsgröße. `nil`, solange nichts darin ist.
    /// Ein Nährwert, den keine Zutat angibt, bleibt 0 und gilt damit überall in der App als nicht angegeben.
    public var food: Food? {
        let weight = totalGrams
        guard weight > 0 else { return nil }
        return Food(id: foodID, name: name, per100g: total * (100 / weight), servingGrams: portionGrams)
    }
}

public extension Nutrients {
    /// Der Wert, oder `nil`, wenn er nirgends angegeben ist. Lebensmittel speichern eine fehlende Angabe als 0.
    func known(_ path: KeyPath<Nutrients, Double>) -> Double? {
        let value = self[keyPath: path]
        return value > 0 ? value : nil
    }
}

/// Woher ein Lebensmittel stammt, steht am Anfang seiner Kennung. Selbst angelegte haben keinen Vorsatz.
public extension Food {
    enum Origin: Sendable { case own, basic, online, recipe, estimate }
    internal static let recipePrefix = "recipe-", estimatePrefix = "estimate-"

    var origin: Origin {
        if id.hasPrefix("basic-") { return .basic }
        if id.hasPrefix("off-") { return .online }
        if id.hasPrefix(Self.recipePrefix) { return .recipe }
        return id.hasPrefix(Self.estimatePrefix) ? .estimate : .own
    }
}
