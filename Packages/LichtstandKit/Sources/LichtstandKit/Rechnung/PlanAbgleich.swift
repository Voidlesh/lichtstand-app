import Foundation

/// Gleicht geplante Einheiten mit aufgezeichneten oder eingetragenen Trainings ab.
///
/// Eine Einheit gilt als erledigt, wenn sie abgehakt ist oder am selben Tag ein Training derselben Art vorliegt.
/// Krafttraining und Rumpftraining zählen beide als Kraft. Jedes Training zählt nur für eine Einheit.
public enum PlanMatching {
    /// Kennungen der erledigten Einheiten eines Tages. `units` und `workouts` müssen vom selben Tag stammen.
    public static func completedUnits(_ units: [PlannedWorkout], workouts: [Workout]) -> Set<UUID> {
        var completed = Set(units.filter(\.isDone).map(\.id))
        var free = workouts.sorted { $0.start < $1.start }

        func take(for unit: PlannedWorkout, where matches: (WorkoutKind, WorkoutKind) -> Bool) -> Bool {
            guard let index = free.firstIndex(where: { matches(unit.kind, $0.kind) }) else { return false }
            free.remove(at: index)
            return true
        }
        let same: (WorkoutKind, WorkoutKind) -> Bool = { $0 == $1 }
        let related: (WorkoutKind, WorkoutKind) -> Bool = { $0.isStrength && $1.isStrength }

        // Abgehakte Einheiten belegen ihr Training zuerst, sonst würde es eine zweite Einheit miterledigen.
        // Genau passende Arten gehen vor, damit Rumpf nicht das Training einer Krafteinheit verbraucht.
        for isDone in [true, false] {
            var open = units.filter { $0.isDone == isDone }
            for matches in [same, related] {
                open = open.filter { unit in
                    guard take(for: unit, where: matches) else { return true }
                    completed.insert(unit.id)
                    return false
                }
            }
        }
        return completed
    }

    /// Kennungen aller erledigten Einheiten eines Plans. `workouts` liefert die Trainings eines Kalendertages.
    public static func completedUnits(in plan: TrainingPlan, workouts: (DayKey) -> [Workout]) -> Set<UUID> {
        var completed: Set<UUID> = []
        for (index, week) in plan.weeks.enumerated() {
            for (weekday, units) in Dictionary(grouping: week, by: \.weekday) {
                let day = plan.start.adding(index * 7 + weekday - 1)
                completed.formUnion(completedUnits(units, workouts: workouts(day)))
            }
        }
        return completed
    }
}
