import Foundation

public struct JournalTag: Codable, Sendable, Identifiable, Hashable {
    public enum Input: Codable, Sendable, Hashable { case yesNo, amount(unit: String, step: Double), scale /* 1–5 */ }
    public enum Daypart: String, Codable, Sendable, CaseIterable { case morning, day, evening }
    public var id: String, name: String, symbol: String /* SF Symbol */, input: Input, daypart: Daypart, isPinned: Bool, isActive: Bool, isCustom: Bool
    /// Eigener Eintrag, den der Nutzer einzeln für eine KI freigegeben hat.
    public var isShared: Bool
    public init(id: String, name: String, symbol: String, input: Input = .yesNo, daypart: Daypart = .day, isPinned: Bool = false, isActive: Bool = true, isCustom: Bool = false, isShared: Bool = false) {
        self.id = id; self.name = name; self.symbol = symbol; self.input = input; self.daypart = daypart
        self.isPinned = isPinned; self.isActive = isActive; self.isCustom = isCustom; self.isShared = isShared
    }

    // Ältere Dateien kennen `isShared` nicht: Dann ist nichts freigegeben.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id); name = try c.decode(String.self, forKey: .name); symbol = try c.decode(String.self, forKey: .symbol)
        input = try c.decode(Input.self, forKey: .input); daypart = try c.decode(Daypart.self, forKey: .daypart)
        isPinned = try c.decode(Bool.self, forKey: .isPinned); isActive = try c.decode(Bool.self, forKey: .isActive); isCustom = try c.decode(Bool.self, forKey: .isCustom)
        isShared = try c.decodeIfPresent(Bool.self, forKey: .isShared) ?? false
    }
}

/// Ein Wert je Tag und Eintrag. ja/nein: 1/0. Kein Eintrag heißt „nicht beantwortet“.
public struct JournalEntry: Codable, Sendable, Identifiable, Hashable {
    public var day: DayKey, tagID: String, value: Double, updated: Date
    public var id: String { "\(day)-\(tagID)" }
    public init(day: DayKey, tagID: String, value: Double, updated: Date = Date()) { self.day = day; self.tagID = tagID; self.value = value; self.updated = updated }
}

public struct Nutrients: Codable, Sendable, Hashable {
    /// Nebenwerte, die bei Lebensmitteln oft nicht angegeben sind.
    public enum Extra: String, Codable, Sendable, CaseIterable { case fiber, sugar, saturatedFat, salt }

    public var kcal = 0.0, protein = 0.0, carbs = 0.0, fat = 0.0, fiber = 0.0, sugar = 0.0, saturatedFat = 0.0, salt = 0.0
    /// Was hier oder bei mindestens einem Bestandteil der Summe fehlt, sortiert. `nil` bei älteren Einträgen: Dort heißt 0 „nicht angegeben“.
    public var gaps: [Extra]?
    public init(kcal: Double = 0, protein: Double = 0, carbs: Double = 0, fat: Double = 0, fiber: Double = 0, sugar: Double = 0, saturatedFat: Double = 0, salt: Double = 0, gaps: [Extra]? = nil) {
        self.gaps = gaps
        self.kcal = kcal; self.protein = protein; self.carbs = carbs; self.fat = fat; self.fiber = fiber; self.sugar = sugar; self.saturatedFat = saturatedFat; self.salt = salt
    }
    public static func + (a: Self, b: Self) -> Self {
        .init(kcal: a.kcal + b.kcal, protein: a.protein + b.protein, carbs: a.carbs + b.carbs, fat: a.fat + b.fat, fiber: a.fiber + b.fiber, sugar: a.sugar + b.sugar, saturatedFat: a.saturatedFat + b.saturatedFat, salt: a.salt + b.salt,
              gaps: Extra.allCases.filter { a.lacks($0) || b.lacks($0) })
    }
    public static func * (a: Self, f: Double) -> Self {
        .init(kcal: a.kcal * f, protein: a.protein * f, carbs: a.carbs * f, fat: a.fat * f, fiber: a.fiber * f, sugar: a.sugar * f, saturatedFat: a.saturatedFat * f, salt: a.salt * f, gaps: a.gaps)
    }
}

public struct Food: Codable, Sendable, Identifiable, Hashable {
    public var id: String, name: String, brand: String?, per100g: Nutrients, servingGrams: Double?
    public var textsFromAI: [String]?
    public init(id: String = UUID().uuidString, name: String, brand: String? = nil, per100g: Nutrients, servingGrams: Double? = nil) {
        self.id = id; self.name = name; self.brand = brand; self.per100g = per100g; self.servingGrams = servingGrams
    }
}

public enum MealSlot: String, Codable, Sendable, CaseIterable { case breakfast, lunch, dinner, snack }

public struct MealEntry: Codable, Sendable, Identifiable, Hashable {
    public var id: UUID, date: Date, slot: MealSlot, food: Food, grams: Double
    public init(id: UUID = UUID(), date: Date = Date(), slot: MealSlot, food: Food, grams: Double) { self.id = id; self.date = date; self.slot = slot; self.food = food; self.grams = grams }
    public var nutrients: Nutrients { food.per100g * (grams / 100) }
    /// Die Nährwerte hat ein Sprachmodell geschätzt. Steht deshalb überall dabei, auch nach dem Eintragen.
    public var isEstimated: Bool { food.brand == EstimateCheck.label }
}
