import Foundation
import Testing
@testable import LichtstandKit

@Suite struct GerichteTests {
    let oats = Food(id: "a", name: "Haferflocken", per100g: Nutrients(kcal: 370, protein: 13, carbs: 59, fat: 7, fiber: 10))
    let milk = Food(id: "b", name: "Milch", per100g: Nutrients(kcal: 50, protein: 3.5, carbs: 5, fat: 1.5))

    @Test func summenUndPortionen() {
        let recipe = Recipe(name: "Porridge", portions: 2, ingredients: [.init(food: oats, grams: 100), .init(food: milk, grams: 300)])
        #expect(recipe.totalGrams == 400); #expect(recipe.total.kcal == 520); #expect(recipe.portionGrams == 200); #expect(recipe.perPortion.kcal == 260)
        let food = recipe.food!
        #expect(food.name == "Porridge" && food.servingGrams == 200 && food.origin == .recipe && food.id == recipe.foodID)
        #expect(abs(food.per100g.kcal - 130) < 1e-9); #expect(abs(food.per100g.fiber - 2.5) < 1e-9)
        // Eine eingetragene Portion hat genau die Werte einer Portion.
        let meal = MealEntry(slot: .breakfast, food: food, grams: food.servingGrams!)
        #expect(abs(meal.nutrients.kcal - 260) < 1e-9); #expect(abs(meal.nutrients.protein - recipe.perPortion.protein) < 1e-9)
    }

    @Test func fehlendeAngabenBleibenUnbekannt() {
        let food = Recipe(name: "Porridge", ingredients: [.init(food: oats, grams: 50), .init(food: milk, grams: 200)]).food!
        #expect(food.per100g.known(\.salt) == nil && food.per100g.known(\.sugar) == nil); #expect(food.per100g.known(\.fiber) != nil)
    }

    /// Fehlt eine Angabe bei einem Bestandteil, ist die Summe nur ein Mindestwert. Eine angegebene 0 ist keine Lücke.
    @Test func summeMitLuecken() throws {
        let roll = MealEstimate.Item(name: "Zwirbelbrot", grams: 100, kcal: 270, protein: 9, carbs: 53, fat: 1.8, fiber: 3, sugar: 0, saturatedFat: 0.4, salt: 1.2)
        let cheese = MealEstimate.Item(name: "Zwirbelkäse", grams: 100, kcal: 400, protein: 28, carbs: 0, fat: 32, sugar: 0)
        let foods = EstimateCheck.review(MealEstimate(isFood: true, items: [roll, cheese]), own: []).items.map(\.food.per100g)
        let sum = foods.reduce(Nutrients()) { $0 + $1 }
        #expect(sum.amount(\.saturatedFat, digits: 1) == "mindestens 0,4" && sum.amount(\.sugar, digits: 1) == "0,0" && sum.amount(\.fat) == "34")
        #expect(foods[1].amount(\.salt) == "–" && foods[0].amount(\.salt, digits: 1) == "1,2" && sum.complete(.salt) == nil && sum.complete(.sugar) == 0)
        #expect(try JSONDecoder().decode(Nutrients.self, from: JSONEncoder().encode(sum)) == sum)
        #expect((sum * 0.5).amount(\.salt, digits: 1) == "mindestens 0,6" && Nutrients().amount(\.salt) == "–")
        // Ältere Einträge kennen keine Lücken: Dort heißt 0 weiter „nicht angegeben“, und die Grundliste ist vollständig.
        let old = try JSONDecoder().decode(Nutrients.self, from: Data(#"{"kcal":100,"protein":8,"carbs":12,"fat":2,"fiber":2,"sugar":0,"saturatedFat":0,"salt":0}"#.utf8))
        #expect(old.amount(\.sugar) == "–" && (old + foods[0]).amount(\.salt, digits: 1) == "mindestens 1,2" && (old + Nutrients()).amount(\.fiber) == "2")
        #expect(BasicFoods.all.allSatisfy { food in Nutrients.Extra.allCases.allSatisfy { food.per100g.complete($0) != nil } })
    }

    @Test func leeresGericht() {
        #expect(Recipe(name: "Leer").food == nil); #expect(Recipe(name: "Leer").perPortion.kcal == 0)
        #expect(Recipe(name: "Null", ingredients: [.init(food: oats, grams: 0)]).food == nil)
        #expect(Recipe(name: "Kaputt", ingredients: [.init(food: oats, grams: .nan), .init(food: oats, grams: -5)]).food == nil)
        #expect(Recipe(name: "Ohne Portionen", portions: 0, ingredients: [.init(food: oats, grams: 100)]).food?.servingGrams == 100)
    }

    @Test func speichernUndLaden() throws {
        let recipe = Recipe(name: "Porridge", portions: 3, ingredients: [.init(food: oats, grams: 80)])
        #expect(try JSONDecoder().decode(Recipe.self, from: JSONEncoder().encode(recipe)) == recipe)
    }

    @Test func herkunft() {
        #expect(oats.origin == .own); #expect(BasicFoods.all.allSatisfy { $0.origin == .basic })
        #expect(Food(id: "off-4000000000000", name: "x", per100g: Nutrients()).origin == .online)
    }
}

@Suite struct EssensschaetzungTests {
    func item(_ name: String, _ grams: Double = 100, kcal: Double = 200, protein: Double = 10, carbs: Double = 20, fat: Double = 8,
              fiber: Double? = nil, sugar: Double? = nil, salt: Double? = nil) -> MealEstimate.Item {
        .init(name: name, grams: grams, kcal: kcal, protein: protein, carbs: carbs, fat: fat, fiber: fiber, sugar: sugar, salt: salt)
    }
    func review(_ items: [MealEstimate.Item], own: [Food] = []) -> EstimateCheck.Result { EstimateCheck.review(MealEstimate(isFood: true, items: items), own: own) }

    @Test func antwortLesen() throws {
        let json = #"{"isFood":true,"items":[{"name":"Ei","grams":58,"kcal":146,"protein":12.6,"carbs":1,"fat":10,"fiber":null,"sugar":1,"saturatedFat":3.2,"salt":null}]}"#
        let estimate = try JSONDecoder().decode(MealEstimate.self, from: Data(json.utf8))
        #expect(estimate.items.first?.grams == 58 && estimate.items.first?.fiber == nil && estimate.items.first?.saturatedFat == 3.2)
    }

    @Test func bekannteWerteGehenVor() throws {
        let result = review([item("Brötchen", 120, kcal: 280), item("gekochte Eier", 58, kcal: 150), item("Käse", 40, kcal: 350, protein: 25, carbs: 0, fat: 28)]).items
        #expect(result.map(\.source) == [.basic, .basic, .estimate]); #expect(result.map(\.food.id).prefix(2) == ["basic-broetchen", "basic-ei"])
        #expect(result[2].food.origin == .estimate && result[2].food.brand == EstimateCheck.label && result[0].grams == 120)
        // Nach dem Eintragen bleibt „geschätzt“ am Eintrag, auch nach dem Speichern.
        let meals = result.map { MealEntry(slot: .lunch, food: $0.food, grams: $0.grams) }
        #expect(meals.map(\.isEstimated) == [false, false, true])
        #expect(try JSONDecoder().decode([MealEntry].self, from: JSONEncoder().encode(meals)).map(\.isEstimated) == [false, false, true])
    }

    @Test func eigeneVorDerGrundliste() {
        let own = Food(name: "Brötchen", per100g: Nutrients(kcal: 500))
        let result = review([item("Brötchen", kcal: 270)], own: [own]).items
        #expect(result.first?.food == own && result.first?.source == .own)
    }

    @Test func nurWirklichGleicheNamen() {
        #expect(EstimateCheck.matches("Milch", "Milch 1,5 %")); #expect(!EstimateCheck.matches("Milch 3,5 %", "Milch 1,5 %")); #expect(EstimateCheck.matches("Tomate", "Tomaten"))
        #expect(EstimateCheck.matches("Reis", "Reis, gekocht")); #expect(!EstimateCheck.matches("Milchreis", "Reis, gekocht")); #expect(!EstimateCheck.matches("Eis", "Ei, gekocht"))
        #expect(!EstimateCheck.matches("Reis mit Butter", "Butter")); #expect(EstimateCheck.matches("Weissbrot", "Weißbrot")); #expect(!EstimateCheck.matches("🍕", "Pizza Margherita"))
        // Roher Reis ist nicht der gekochte aus der Grundliste.
        #expect(review([item("Reis", kcal: 350, protein: 7, carbs: 78, fat: 1)]).items.first?.source == .estimate)
        #expect(review([item("Reis", kcal: 130, protein: 3, carbs: 28, fat: 0)]).items.first?.source == .basic)
    }

    @Test func unmoeglicheWerteFallenWeg() {
        let bad = [item("A", 0), item("B", 5000), item("C", .nan), item("D", kcal: 1200), item("E", protein: 60, carbs: 60), item("F", kcal: 10, fat: 80), item("  "), item("G", kcal: -1)]
        let result = review(bad + [item("Auflauf", 250)])
        #expect(result.items.map(\.food.name) == ["Auflauf"]); #expect(result.dropped == bad.count)
        #expect(review((0..<25).map { item("Zutat \($0)") }).items.count == EstimateCheck.maximumItems); #expect(review((0..<25).map { item("Zutat \($0)") }).dropped == 5)
        // Alkohol liefert Energie ohne Hauptnährstoffe.
        #expect(review([item("Rotwein", 200, kcal: 80, protein: 0, carbs: 2.5, fat: 0)]).items.count == 1)
    }

    @Test func nebenwerteUnbekanntStattUnmoeglich() {
        let food = review([item("Auflauf", fiber: 90, sugar: 50, salt: -1)]).items[0].food
        #expect(food.per100g.known(\.fiber) == nil && food.per100g.known(\.sugar) == nil && food.per100g.known(\.salt) == nil)
        #expect(review([item("Auflauf", fiber: 3, sugar: 5, salt: 1)]).items[0].food.per100g.fiber == 3)
    }

    @Test func keinEssen() {
        #expect(EstimateCheck.review(MealEstimate(isFood: false, items: [item("Tisch")]), own: []).items.isEmpty)
        #expect(review([]).items.isEmpty && review([]).dropped == 0)
    }

    @Test func aenderungIstEineKopie() {
        var first = review([item("Brötchen", kcal: 270)]).items[0]
        var food = first.food; food.per100g.kcal = 300
        first.replace(with: food)
        #expect(first.source == .edited && first.food.origin == .estimate && first.food.per100g.kcal == 300)
    }
}

@Suite struct TagebuchstandTests {
    let tag = DefaultTags.all.first { $0.id == "sauna" }!
    func journal(_ offsets: [Int], _ value: Double) -> [JournalEntry] { offsets.map { JournalEntry(day: DayKey(number: lastDay.number - $0), tagID: "sauna", value: value) } }
    func progress(_ journal: [JournalEntry], records: [DayKey: DayRecord]) -> InsightProgress? {
        InsightProgress.all(tags: [tag], journal: journal, reports: run(records, journal: journal).days, today: lastDay).first
    }

    @Test func zaehltNurDenZeitraumDerRechnung() {
        let result = progress(journal([0, 1, 2, 90, 91, 100], 1) + journal([3, 4], 0), records: history(120))
        #expect(result?.with == 3 && result?.without == 2 && result?.missing == 5)
    }

    @Test func naechteOhneMessungZaehlenNicht() {
        let records = history(60) { offset, r in if offset == 0 { r = DayRecord(day: r.day) } }
        #expect(progress(journal([1, 2], 1), records: records)?.with == 1)
    }

    @Test func genugTageOhneUnterschied() {
        let entries = journal(Array(1...6), 1) + journal(Array(7...12), 0), records = history(60)
        #expect(progress(entries, records: records)?.missing == 0); #expect(run(records, journal: entries).insights.isEmpty)
    }

    @Test func kalorienBisZurBewertung() {
        var p = adult; p.kcalGoal = 2400
        let food = Food(name: "Test", per100g: Nutrients(kcal: 100, protein: 8, carbs: 12, fat: 2, fiber: 2))
        func report(_ grams: Double) -> NutritionReport {
            run(history(5), profile: p, meals: [MealEntry(date: at(lastDay, 12), slot: .lunch, food: food, grams: grams)]).days[lastDay]!.nutrition!
        }
        #expect(abs(report(700).kcalUntilQuality - 100) < 1e-9 && report(700).qualityScore == nil); #expect(report(801).kcalUntilQuality == 0 && report(801).qualityScore != nil)
    }
}
