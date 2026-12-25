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
    /// Was eine Zutat nicht angibt, steht in `gaps` und bleibt so auch beim Gericht erkennbar.
    public var food: Food? {
        let weight = totalGrams
        guard weight > 0 else { return nil }
        return Food(id: foodID, name: name, per100g: total * (100 / weight), servingGrams: portionGrams)
    }
}

public extension Nutrients.Extra {
    var path: KeyPath<Nutrients, Double> { switch self { case .fiber: \.fiber; case .sugar: \.sugar; case .saturatedFat: \.saturatedFat; case .salt: \.salt } }
}

public extension Nutrients {
    /// Der Wert, oder `nil`, wenn er nirgends angegeben ist. Bei einer Summe mit Lücken ist es das, was mindestens darin ist.
    func known(_ path: KeyPath<Nutrients, Double>) -> Double? {
        let value = self[keyPath: path]
        if value > 0 { return value }
        guard gaps != nil, let extra = Extra.allCases.first(where: { $0.path == path }), !lacks(extra) else { return nil }
        return 0
    }
    /// Der Wert nur, wenn ihn jeder Bestandteil angibt.
    func complete(_ extra: Extra) -> Double? { lacks(extra) ? nil : known(extra.path) }
    /// „0,4“, „mindestens 0,4“, wenn ihn ein Bestandteil nicht angibt, und „–“, wenn ihn keiner angibt.
    func amount(_ path: KeyPath<Nutrients, Double>, digits: Int = 0) -> String {
        guard let value = known(path) else { return "–" }
        let hasGap = Extra.allCases.contains { $0.path == path && lacks($0) }
        return (hasGap ? "mindestens " : "") + Text.number(value, digits)
    }
    internal func lacks(_ extra: Extra) -> Bool {
        if let gaps { return gaps.contains(extra) }
        // Eine leere Summe und Wasser haben keine Lücken.
        return self[keyPath: extra.path] <= 0 && kcal + protein + carbs + fat > 0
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
