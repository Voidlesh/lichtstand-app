#if DEBUG
import LichtstandAktionen
import LichtstandKit

extension Kanarienprobe {
    /// Selbst vergebene Namen, die etwas Geschütztes nennen: Plan, Ziel, Einheit, Routine, Übung und Mahlzeit. Vorher und nachher tragen sie
    /// verschiedene geschützte Namen. Auch eine Kennung, in die der Name eingeht, fiele so auf.
    static let namen = Kanarienprobe(
        clear: { rename("Menstruation", in: $0) },
        fill: { model in rename("Pille Zwirbel", in: model); return !model.data.meals.isEmpty && !model.data.plans.isEmpty },
        arrived: { model in model.data.plans.contains { $0.trainingUnits.contains { $0.title.contains("Zwirbel") } } },
        words: ["Zwirbel"])

    @MainActor private static func rename(_ name: String, in model: AppModel) {
        model.update(\.plans, recompute: false) { plans in
            for plan in plans.indices {
                plans[plan].name = "\(name) Plan"; plans[plan].goal = "\(name) Ziel"
                for week in plans[plan].weeks.indices { for unit in plans[plan].weeks[week].indices { plans[plan].weeks[week][unit].title = "\(name) Einheit" } }
            }
        }
        model.update(\.routines, recompute: false) { for index in $0.indices { $0[index].name = "\(name) Routine" } }
        model.update(\.customExercises, recompute: false) { for index in $0.indices { $0[index].name = "\(name) Übung" } }
        model.update(\.meals, recompute: false) { for index in $0.indices { $0[index].food.name = "\(name) Essen"; $0[index].food.brand = nil } }
    }
}
#endif
