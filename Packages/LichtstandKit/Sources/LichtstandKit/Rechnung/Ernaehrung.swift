import Foundation

enum NutritionModel {
    /// Anteil des Kalorienziels, ab dem die Qualität bewertet wird.
    static let scoreFrom = 1.0 / 3
    static let caffeineHalfLife = 5.0

    struct Context {
        var weight: Double?
        var burned: [Double]
        var age: Double?
        var previousCaffeine: [Sample]
    }

    /// Kalorienziel: eigenes Ziel, sonst Verbrauch der letzten 14 Tage, sonst Grundumsatz nach Mifflin-St Jeor × 1,5.
    static func goal(profile: UserProfile, context: Context) -> Nutrients {
        let reference = profile.sex == .male ? 2500.0 : profile.sex == .female ? 2000 : 2250
        let height = profile.heightCm.flatMap { (80...250).contains($0) ? $0 : nil }
        var kcal = reference
        if let own = profile.kcalGoal, own.isFinite, own > 0 { kcal = own } else {
            if context.burned.count >= 3, let m = Maths.mean(context.burned) { kcal = m } else if let w = context.weight, let h = height, let a = context.age {
                kcal = (10 * w + 6.25 * h - 5 * a + (profile.sex == .male ? 5 : profile.sex == .female ? -161 : -78)) * 1.5
            }
            if let target = profile.weightGoalKg, let w = context.weight { kcal += target < w - 1 ? -300 : target > w + 1 ? 250 : 0 }
            kcal = (Maths.clamp(kcal, 1400, 5000) / 10).rounded() * 10
        }
        let weight = context.weight ?? height.map { 23 * pow($0 / 100, 2) } ?? 72
        let protein = min(weight * Maths.clamp(profile.proteinPerKg, 0.5, 4), kcal * 0.4 / 4).rounded(), fat = (kcal * 0.30 / 9).rounded()
        return Nutrients(kcal: kcal, protein: protein, carbs: max(0, (kcal - protein * 4 - fat * 9) / 4).rounded(), fat: fat, fiber: max(30, (kcal * 0.0125).rounded()),
                         sugar: (kcal * 0.045).rounded(), saturatedFat: (kcal * 0.10 / 9).rounded(), salt: 6)
    }

    static func report(_ day: DayContext, profile: UserProfile, context: Context) -> NutritionReport {
        let goal = goal(profile: profile, context: context)
        let totals = day.meals.reduce(Nutrients()) { $0 + $1.nutrients }
        let parts = totals.kcal >= goal.kcal * scoreFrom ? parts(totals, goal: goal) : []
        let burned: Double? = day.record.activeKcal.flatMap { a in day.record.basalKcal.map { a + $0 } }
        return NutritionReport(totals: totals, goal: goal, burnedKcal: burned, qualityScore: parts.isEmpty ? nil : parts.score, parts: parts,
                               waterMl: day.record.waterMl ?? 0, waterGoalMl: profile.waterGoalMl,
                               caffeineMg: day.record.caffeineMg ?? day.intakes.reduce(0) { $0 + $1.value },
                               caffeineCurve: caffeineCurve(day.intakes, before: context.previousCaffeine, day: day))
    }

    /// Bewertet die Zusammensetzung im Verhältnis zu den gegessenen Kalorien, damit der Wert auch mittags schon stimmt.
    /// Ein Nährwert, der in keinem Lebensmittel angegeben ist (Summe genau 0), fällt weg.
    static func parts(_ t: Nutrients, goal: Nutrients) -> [ScorePart] {
        guard t.kcal > 0, goal.kcal > 0 else { return [] }
        let eaten = t.kcal / goal.kcal
        var parts: [ScorePart] = []
        func more(_ id: String, _ name: String, _ value: Double, _ target: Double, _ weight: Double) {
            guard value > 0, target > 0 else { return }
            parts.append(ScorePart(id, name, points: Maths.curve(value / (target * eaten), [(0, 0), (0.5, 50), (0.8, 85), (1, 100)]), weight: weight,
                                   value: "\(Text.number(value)) g", comparison: "Ziel \(Text.number(target)) g am Tag"))
        }
        func less(_ id: String, _ name: String, _ value: Double, _ limit: Double, _ weight: Double, digits: Int = 0) {
            guard value > 0, limit > 0 else { return }
            parts.append(ScorePart(id, name, points: Maths.curve(value / (limit * eaten), [(0.7, 100), (1, 80), (1.5, 40), (2.5, 0)]), weight: weight,
                                   value: "\(Text.number(value, digits)) g", comparison: "höchstens \(Text.number(limit, digits)) g am Tag"))
        }
        more("protein", "Protein", t.protein, goal.protein, 0.25)
        more("fiber", "Ballaststoffe", t.fiber, goal.fiber, 0.25)
        less("sugar", "Zucker", t.sugar, goal.sugar, 0.20)
        less("saturatedFat", "Gesättigte Fette", t.saturatedFat, goal.saturatedFat, 0.15)
        less("salt", "Salz", t.salt, goal.salt, 0.15, digits: 1)
        return parts.count >= 2 ? parts.balanced() : []
    }

    static func remaining(_ intakes: [Sample], at date: Date) -> Double {
        intakes.reduce(0) { sum, i in
            let hours = date.timeIntervalSince(i.date) / 3600
            return hours < 0 ? sum : sum + i.value * pow(0.5, hours / caffeineHalfLife)
        }
    }

    /// Je 30 Minuten über den ganzen Tag, inklusive Rest vom Vortag.
    static func caffeineCurve(_ intakes: [Sample], before: [Sample], day: DayContext) -> [Sample] {
        let all = before + intakes
        guard !intakes.isEmpty || remaining(before, at: day.start) >= 5 else { return [] }
        return stride(from: 0, through: day.end.timeIntervalSince(day.start), by: 1800).map { offset in
            let t = day.start.addingTimeInterval(offset)
            return Sample(t, remaining(all, at: t))
        }
    }
}

extension DayContext {
    /// Koffein mit Uhrzeit. Ist nur die Tagessumme bekannt, gilt die Annahme: je zur Hälfte 1 und 6 Stunden nach dem Aufstehen.
    var intakes: [Sample] {
        if let own = record.caffeineSamples { return own }
        guard let total = record.caffeineMg, total > 0 else { return [] }
        let wake = night?.wake ?? start.addingTimeInterval(7 * 3600)
        let first = min(wake.addingTimeInterval(3600), limit), second = wake.addingTimeInterval(6 * 3600)
        return second <= limit ? [Sample(first, total / 2), Sample(second, total / 2)] : [Sample(first, total)]
    }
}
