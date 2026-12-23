import Foundation

public extension Muscle {
    var name: String {
        switch self {
        case .chest: return "Brust"
        case .upperBack: return "Oberer Rücken"
        case .lats: return "Latissimus"
        case .lowerBack: return "Unterer Rücken"
        case .shoulders: return "Schultern"
        case .biceps: return "Bizeps"
        case .triceps: return "Trizeps"
        case .forearms: return "Unterarme"
        case .abs: return "Bauch"
        case .obliques: return "Seitlicher Bauch"
        case .glutes: return "Gesäß"
        case .quads: return "Oberschenkel vorn"
        case .hamstrings: return "Oberschenkel hinten"
        case .adductors: return "Adduktoren"
        case .calves: return "Waden"
        }
    }

    /// Name eines SF Symbols für die Muskelgruppe.
    var symbol: String {
        switch self {
        case .chest: return "figure.strengthtraining.traditional"
        case .upperBack, .lats, .lowerBack: return "figure.rower"
        case .shoulders: return "figure.arms.open"
        case .biceps, .triceps, .forearms: return "dumbbell.fill"
        case .abs, .obliques: return "figure.core.training"
        case .glutes: return "figure.step.training"
        case .quads, .hamstrings, .adductors, .calves: return "figure.strengthtraining.functional"
        }
    }
}

public extension Equipment {
    var name: String {
        switch self {
        case .barbell: return "Langhantel"
        case .dumbbell: return "Kurzhantel"
        case .machine: return "Maschine"
        case .cable: return "Kabelzug"
        case .bodyweight: return "Körpergewicht"
        case .kettlebell: return "Kettlebell"
        case .band: return "Widerstandsband"
        case .other: return "Anderes Gerät"
        }
    }
}

public extension WorkoutKind {
    var name: String {
        switch self {
        case .strength: return "Krafttraining"
        case .running: return "Laufen"
        case .cycling: return "Radfahren"
        case .walking: return "Gehen"
        case .hiking: return "Wandern"
        case .swimming: return "Schwimmen"
        case .rowing: return "Rudern"
        case .hiit: return "Intervalltraining"
        case .handball: return "Handball"
        case .football: return "Fußball"
        case .tennis: return "Tennis"
        case .yoga: return "Yoga"
        case .core: return "Rumpftraining"
        case .mobility: return "Beweglichkeit"
        case .other: return "Anderes Training"
        }
    }

    /// Name eines SF Symbols.
    var symbol: String {
        switch self {
        case .strength: return "figure.strengthtraining.traditional"
        case .running: return "figure.run"
        case .cycling: return "figure.outdoor.cycle"
        case .walking: return "figure.walk"
        case .hiking: return "figure.hiking"
        case .swimming: return "figure.pool.swim"
        case .rowing: return "figure.rower"
        case .hiit: return "figure.highintensity.intervaltraining"
        case .handball: return "figure.handball"
        case .football: return "figure.soccer"
        case .tennis: return "figure.tennis"
        case .yoga: return "figure.yoga"
        case .core: return "figure.core.training"
        case .mobility: return "figure.flexibility"
        case .other: return "figure.mixed.cardio"
        }
    }
}

public extension MealSlot {
    var name: String {
        switch self {
        case .breakfast: return "Frühstück"
        case .lunch: return "Mittagessen"
        case .dinner: return "Abendessen"
        case .snack: return "Snack"
        }
    }
}

public extension SleepStage {
    var name: String {
        switch self {
        case .awake: return "Wach"
        case .rem: return "REM"
        case .core: return "Kernschlaf"
        case .deep: return "Tiefschlaf"
        case .asleep: return "Schlaf"
        case .inBed: return "Im Bett"
        }
    }
}
