import Foundation

/// Rohe Antwort eines Sprachmodells zu einer Beschreibung oder einem Foto. Nährwerte je 100 g, `nil` heißt unbekannt.
public struct MealEstimate: Codable, Sendable, Equatable {
    public struct Item: Codable, Sendable, Equatable {
        public var name: String, grams: Double, kcal: Double, protein: Double, carbs: Double, fat: Double
        public var fiber: Double?, sugar: Double?, saturatedFat: Double?, salt: Double?
        public init(name: String, grams: Double, kcal: Double, protein: Double, carbs: Double, fat: Double,
                    fiber: Double? = nil, sugar: Double? = nil, saturatedFat: Double? = nil, salt: Double? = nil) {
            self.name = name; self.grams = grams; self.kcal = kcal; self.protein = protein; self.carbs = carbs; self.fat = fat
            self.fiber = fiber; self.sugar = sugar; self.saturatedFat = saturatedFat; self.salt = salt
        }
    }
    public var isFood: Bool, items: [Item]
    public init(isFood: Bool, items: [Item]) { self.isFood = isFood; self.items = items }
}

/// Eine geprüfte Zutat, die der Nutzer noch ändern oder verwerfen kann.
public struct EstimatedFood: Sendable, Identifiable, Equatable {
    /// `own`: eigenes Lebensmittel oder Gericht, `basic`: Grundliste, `estimate`: Werte vom Modell, `edited`: vom Nutzer geändert.
    public enum Source: Sendable { case own, basic, estimate, edited }
    public let id: UUID
    public var food: Food, grams: Double, source: Source
    public init(id: UUID = UUID(), food: Food, grams: Double, source: Source) { self.id = id; self.food = food; self.grams = grams; self.source = source }

    /// Übernimmt geänderte Werte als eigene Kopie, damit Grundliste und eigene Lebensmittel unberührt bleiben.
    public mutating func replace(with changed: Food) {
        food = Food(id: EstimateCheck.foodID(changed.name), name: changed.name, brand: changed.brand, per100g: changed.per100g, servingGrams: changed.servingGrams)
        food.textsFromAI = changed.textsFromAI
        source = .edited
    }
}

/// Prüft die Antwort eines Sprachmodells und nimmt bekannte Nährwerte, wo es sie gibt.
public enum EstimateCheck {
    public static let maximumItems = 20, maximumGrams = 3000.0
    /// Steht als Marke am Eintrag, damit er auch später als Schätzung zu erkennen ist.
    public static let label = "Schätzung"

    public struct Result: Sendable {
        public var items: [EstimatedFood]
        /// Zutaten, die wegen unmöglicher Werte oder der Obergrenze fehlen.
        public var dropped: Int
    }

    public static func review(_ estimate: MealEstimate, own: [Food], basics: [Food] = BasicFoods.all) -> Result {
        guard estimate.isFood else { return Result(items: [], dropped: 0) }
        let known = own.map { (food: $0, source: EstimatedFood.Source.own) } + basics.map { (food: $0, source: EstimatedFood.Source.basic) }
        let items = estimate.items.prefix(maximumItems).compactMap { item -> EstimatedFood? in
            let name = item.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !words(name).isEmpty, name.count <= 80, item.grams.isFinite, item.grams > 0, item.grams <= maximumGrams else { return nil }
            let values = nutrients(item), grams = item.grams >= 1 ? item.grams.rounded() : item.grams
            let match = known.first { entry in
                guard matches(name, entry.food.name) else { return false }
                // Roher Reis hat fast dreimal so viele Kalorien wie gekochter. Bei solchem Abstand ist etwas anderes gemeint.
                guard entry.source == .basic, let values else { return true }
                return abs(entry.food.per100g.kcal - values.kcal) <= max(40, 0.5 * entry.food.per100g.kcal)
            }
            if let match { return EstimatedFood(food: match.food, grams: grams, source: match.source) }
            return values.map { EstimatedFood(food: Food(id: foodID(name), name: name, brand: label, per100g: $0), grams: grams, source: .estimate) }
        }
        return Result(items: items, dropped: estimate.items.count - items.count)
    }

    /// `nil`, wenn die Hauptwerte so nicht stimmen können. Unmögliche Nebenwerte gelten als unbekannt.
    static func nutrients(_ item: MealEstimate.Item) -> Nutrients? {
        let main = [item.protein, item.carbs, item.fat]
        guard item.kcal.isFinite, (0...900).contains(item.kcal), main.allSatisfy({ $0.isFinite && (0...100).contains($0) }), main.reduce(0, +) <= 105 else { return nil }
        // Ballaststoffe und Zuckeralkohole liefern weniger Energie, deshalb darf die Angabe deutlich unter der Summe liegen.
        let energy = 4 * item.protein + 4 * item.carbs + 9 * item.fat
        guard item.kcal >= 0.5 * energy - 20 else { return nil }
        var gaps: [Nutrients.Extra] = []
        func part(_ extra: Nutrients.Extra, _ value: Double?, atMost limit: Double) -> Double {
            if let value, value.isFinite, value >= 0, value <= limit { return value }
            gaps.append(extra)
            return 0
        }
        let fiber = part(.fiber, item.fiber, atMost: 60), sugar = part(.sugar, item.sugar, atMost: item.carbs)
        let saturated = part(.saturatedFat, item.saturatedFat, atMost: item.fat), salt = part(.salt, item.salt, atMost: 100)
        return Nutrients(kcal: item.kcal, protein: item.protein, carbs: item.carbs, fat: item.fat, fiber: fiber, sugar: sugar, saturatedFat: saturated, salt: salt, gaps: gaps)
    }

    /// Gleicher Name ergibt gleiche Kennung, damit sich wiederholte Schätzungen in der Liste ersetzen.
    static func foodID(_ name: String) -> String { Food.estimatePrefix + words(name).joined(separator: "-") }

    /// Vergleicht nur ganze Namen: „Käse“ ist nicht „Gouda“, aber „gekochte Eier“ sind „Ei, gekocht“ und „Milch“ ist „Milch 1,5 %“.
    static func matches(_ name: String, _ known: String) -> Bool {
        let wanted = Set(words(name))
        guard !wanted.isEmpty else { return false }
        if wanted == Set(words(known)) { return true }
        let head = known.components(separatedBy: ", ").first ?? known
        return wanted == Set(words(head).filter { !$0.contains(where: \.isNumber) })
    }

    private static let preparations = ["gekocht", "gebraten", "gebacken", "gedunstet", "getrocknet", "gemischt", "paniert"]

    /// Kleingeschriebene Wortstämme ohne Umlaute und Mehrzahlendung.
    static func words(_ name: String) -> [String] {
        let plain = name.lowercased().replacingOccurrences(of: "ß", with: "ss").folding(options: .diacriticInsensitive, locale: nil)
        return plain.split { !$0.isLetter && !$0.isNumber }.map(String.init).map { word in
            if let known = preparations.first(where: word.hasPrefix) { return known }
            if word == "eier" { return "ei" }
            guard word.count > 4 else { return word }
            for ending in ["en", "n", "e"] where word.hasSuffix(ending) { return String(word.dropLast(ending.count)) }
            return word
        }
    }
}
