import Foundation
import Testing
@testable import LichtstandKit

@Suite struct TagebuchEssenTests {
    /// Alkohol an jedem dritten Tag, die folgende Nacht hat niedrigere HRV.
    func insights(effect: Double, days: Int = 80, every: Int = 3) -> [JournalInsight] {
        let isWith: (Int) -> Bool = { $0 % every == 0 }
        let records = history(days) { _, r in
            let noise = Double((r.day.number * 37) % 11) - 5
            r.overnightHRV = 60 + noise * 0.8 - (isWith(r.day.number - 1) ? effect : 0)
        }
        let journal = (1..<days).map { offset -> JournalEntry in let d = DayKey(number: lastDay.number - offset); return JournalEntry(day: d, tagID: "alcohol", value: isWith(d.number) ? 2 : 0) }
        return run(records, journal: journal).insights
    }

    @Test func wirkungAufDieFolgendeNacht() {
        let hrv = insights(effect: 12).first { $0.outcome == .hrv }!
        #expect(abs(hrv.difference + 12) < 1.5); #expect(!hrv.isHelpful); #expect(hrv.certainty > 0.95 && hrv.certainty <= 0.99)
        #expect(hrv.daysWith >= 5 && hrv.daysWithout >= 5); #expect(hrv.differenceText.contains("niedriger"))
        #expect(!hrv.differenceText.contains("weil") && !hrv.differenceText.contains("durch"))
    }

    @Test func kleineEffekteUndWenigeTageNicht() {
        #expect(insights(effect: 0).isEmpty); #expect(insights(effect: 1).isEmpty)
        #expect(insights(effect: 12, days: 12).isEmpty)
    }

    @Test func skalaUndMengen() {
        #expect(Insights.isWith(3, input: .scale) == nil); #expect(Insights.isWith(5, input: .scale) == true); #expect(Insights.isWith(1, input: .scale) == false)
        #expect(Insights.isWith(2, input: .amount(unit: "Gläser", step: 1)) == true); #expect(Insights.isWith(0, input: .yesNo) == false)
    }

    @Test func welchReferenz() {
        // Tabellenwerte der t-Verteilung.
        #expect(abs(Maths.twoSidedP(t: 2.228, df: 10) - 0.05) < 0.0002); #expect(abs(Maths.twoSidedP(t: 1.96, df: 1e6) - 0.05) < 0.0002)
        #expect(abs(Maths.twoSidedP(t: 12.706, df: 1) - 0.05) < 0.0002); #expect(abs(Maths.twoSidedP(t: 0, df: 5) - 1) < 1e-9)
        // Von Hand: Mittel 3 und 6, Varianzen 2,5 und 10, je n = 5: t = −3 / √(0,5 + 2) = −1,8974, df = 6,25 / (0,0625 + 1) = 5,882.
        let w = Maths.welch([1, 2, 3, 4, 5], [2, 4, 6, 8, 10])!
        #expect(abs(w.t + 1.8974) < 0.0001); #expect(abs(w.degreesOfFreedom - 5.882) < 0.001)
        #expect(Maths.welch([5, 5, 5], [5, 5, 5])!.pValue.isFinite)
    }

    func meal(_ food: Food, _ grams: Double, _ hour: Double = 12) -> MealEntry { MealEntry(date: at(lastDay, hour), slot: .lunch, food: food, grams: grams) }

    @Test func qualitaetErstAbEinemDrittel() {
        let food = Food(name: "Test", per100g: Nutrients(kcal: 100, protein: 8, carbs: 12, fat: 2, fiber: 2, sugar: 1, saturatedFat: 0.5, salt: 0.1))
        var p = adult; p.kcalGoal = 2400
        func report(_ meals: [MealEntry]) -> NutritionReport { run(history(5), profile: p, meals: meals).days[lastDay]!.nutrition! }
        #expect(report([]).qualityScore == nil); #expect(report([meal(food, 700)]).qualityScore == nil)
        let good = report([meal(food, 900)]); #expect(good.qualityScore! > 90); #expect(good.totals.kcal == 900); #expect(good.goal.kcal == 2400)
        let sweets = Food(name: "Süß", per100g: Nutrients(kcal: 400, protein: 3, carbs: 80, fat: 8, fiber: 0.5, sugar: 70, saturatedFat: 6, salt: 0.5))
        #expect(report([meal(sweets, 300)]).qualityScore! < 45)
        // Nicht angegebene Nährwerte fallen weg.
        let sparse = Food(name: "Karg", per100g: Nutrients(kcal: 100, protein: 8, carbs: 12, fat: 2))
        #expect(report([meal(sparse, 900)]).qualityScore == nil)
    }

    @Test func zieleAusVerbrauchUndGewicht() {
        let n = run(history(20) { $1.weightKg = 80 }).days[lastDay]!.nutrition!
        #expect(n.goal.kcal == 2500); #expect(n.goal.protein == 128); #expect(n.burnedKcal == 2500)
        #expect(abs(n.goal.protein * 4 + n.goal.carbs * 4 + n.goal.fat * 9 - 2500) < 10)
    }

    @Test func gewichtszielAendertDasBerechneteZiel() throws {
        func kcal(goal: Double?, own: Double? = nil) -> Double {
            var p = adult; p.weightGoalKg = goal; p.kcalGoal = own
            return run(history(20) { $1.weightKg = 80 }, profile: p).days[lastDay]!.nutrition!.goal.kcal
        }
        #expect(kcal(goal: 75) == 2200 && kcal(goal: 60) == 2200); #expect(kcal(goal: 85) == 2750); #expect(kcal(goal: 80.8) == 2500 && kcal(goal: nil) == 2500)
        #expect(kcal(goal: 75, own: 1200) == 1200)
        // Profile von früher kennen das Feld nicht.
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(adult)) as? [String: Any])
        json["weightGoalKg"] = nil
        #expect(try JSONDecoder().decode(UserProfile.self, from: JSONSerialization.data(withJSONObject: json)) == adult)
    }

    @Test func koffeinHalbiertSichInFuenfStunden() {
        #expect(abs(NutritionModel.remaining([Sample(at(lastDay, 8), 200)], at: at(lastDay, 13)) - 100) < 1e-9)
        let n = run(history(5) { if $0 == 0 { $1.caffeineSamples = [Sample(at(lastDay, 8), 200)]; $1.caffeineMg = 200; $1.waterMl = 750 } }).days[lastDay]!.nutrition!
        #expect(n.caffeineMg == 200); #expect(n.waterMl == 750); #expect(abs(n.caffeineCurve.first { $0.date == at(lastDay, 18) }!.value - 50) < 1e-9)
        #expect(n.caffeineCurve.first!.value == 0)
        #expect(run(history(5)).days[lastDay]!.nutrition!.caffeineCurve.isEmpty)
        // Nur Tagessumme: Der Verlauf ist geschätzt, die Summe stimmt.
        let sum = run(history(5) { if $0 == 0 { $1.caffeineMg = 160 } }).days[lastDay]!.nutrition!
        #expect(sum.caffeineMg == 160 && !sum.caffeineCurve.isEmpty)
    }

    @Test func getraenkEintragen() {
        var r = DayRecord(day: lastDay)
        r.add(.water, 250, at: at(lastDay, 9)); r.add(.water, 500, at: at(lastDay, 10)); r.add(.caffeine, 80, at: at(lastDay, 9))
        #expect(r.waterMl == 750 && r.caffeineMg == 80 && r.caffeineSamples == [Sample(at(lastDay, 9), 80)])
        // Ist nur eine Summe ohne Uhrzeiten bekannt, entsteht keine halbe Liste.
        var old = DayRecord(day: lastDay); old.caffeineMg = 100; old.add(.caffeine, 80, at: at(lastDay, 9))
        #expect(old.caffeineMg == 180 && old.caffeineSamples == nil)
    }

    @Test func getraenkZuruecknehmen() {
        var r = DayRecord(day: lastDay)
        r.add(.water, 250, at: at(lastDay, 9)); r.add(.caffeine, 80, at: at(lastDay, 9)); r.add(.caffeine, 60, at: at(lastDay, 11))
        r.remove(.caffeine, Sample(at(lastDay, 9), 80)); r.remove(.water, Sample(at(lastDay, 9), 400))
        #expect(r.caffeineMg == 60 && r.caffeineSamples == [Sample(at(lastDay, 11), 60)]); #expect(r.waterMl == 0)
    }
}
