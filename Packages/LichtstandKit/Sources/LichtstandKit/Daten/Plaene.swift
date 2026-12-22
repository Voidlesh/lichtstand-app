import Foundation

/// Vier fertige Routinen zum Loslegen. Gewichte sind 0, bis der Nutzer sein eigenes einträgt.
public enum StarterRoutines {
    static let fullBodyA = UUID(uuidString: "6C1A0001-4C49-4348-5453-54414E440001")!
    static let fullBodyB = UUID(uuidString: "6C1A0001-4C49-4348-5453-54414E440002")!
    static let ballSport = UUID(uuidString: "6C1A0001-4C49-4348-5453-54414E440003")!
    static let coreMobility = UUID(uuidString: "6C1A0001-4C49-4348-5453-54414E440004")!

    public static let all: [Routine] = [
        Routine(id: fullBodyA, name: "Ganzkörper A", blocks: [
            block("barbell-back-squat", 3, 6, rest: 180, warmups: 2), block("barbell-bench-press", 3, 6, rest: 180, warmups: 2), block("barbell-row", 3, 8, rest: 120),
            block("lateral-raise", 2, 12, rest: 75), hold("plank", 3, 40, rest: 60),
        ], note: "Zwei bis drei Wiederholungen im Tank lassen. Schaffst du alle Sätze, beim nächsten Mal 2,5 kg mehr."),
        Routine(id: fullBodyB, name: "Ganzkörper B", blocks: [
            block("romanian-deadlift", 3, 8, rest: 180, warmups: 2), block("overhead-press", 3, 6, rest: 150, warmups: 1), block("lat-pulldown", 3, 10, rest: 120),
            block("bulgarian-split-squat", 2, 10, rest: 90), block("dumbbell-curl", 2, 12, rest: 75, superset: 1), block("rope-pushdown", 2, 12, rest: 75, superset: 1),
        ], note: "Bei der bulgarischen Kniebeuge gelten die Wiederholungen je Bein."),
        Routine(id: ballSport, name: "Ballsport Athletik", blocks: [
            block("box-jump", 3, 5, rest: 120), block("front-squat", 3, 5, rest: 180, warmups: 2), block("nordic-hamstring-curl", 2, 5, rest: 120),
            block("landmine-press", 3, 8, rest: 90), block("rotational-medicine-ball-throw", 3, 6, rest: 75), block("cable-external-rotation", 2, 15, rest: 60),
            hold("copenhagen-plank", 2, 20, rest: 60),
        ], note: "Sprünge und Würfe zuerst und frisch, die Qualität zählt. Seitige Übungen je Seite."),
        Routine(id: coreMobility, name: "Rumpf und Schulter", blocks: [
            block("dead-bug", 3, 10, rest: 45), hold("side-plank", 3, 30, rest: 45), block("pallof-press", 3, 12, rest: 45), block("face-pull", 3, 15, rest: 60),
            block("band-pull-apart", 2, 20, rest: 45), block("back-extension", 2, 12, rest: 60),
        ], note: "Passt an lockere Tage und dauert rund 25 Minuten."),
    ]

    private static func block(_ id: String, _ sets: Int, _ reps: Int, rest: Int, warmups: Int = 0, superset: Int? = nil) -> ExerciseBlock {
        ExerciseBlock(exerciseID: id, sets: (0..<warmups).map { _ in StrengthSet(kind: .warmup, reps: 8) } + (0..<sets).map { _ in StrengthSet(reps: reps) }, restSeconds: rest, supersetGroup: superset)
    }
    private static func hold(_ id: String, _ sets: Int, _ seconds: Int, rest: Int) -> ExerciseBlock {
        ExerciseBlock(exerciseID: id, sets: (0..<sets).map { _ in StrengthSet(seconds: seconds) }, restSeconds: rest)
    }
}

/// Drei Pläne über acht Wochen. Jede vierte Woche entlastet, sonst steigt der Umfang um höchstens rund 12 % je Woche.
public enum StarterPlans {
    public static func all(start: DayKey) -> [TrainingPlan] {
        let monday = start.monday
        return [
            TrainingPlan(name: "Grundkraft", goal: "In acht Wochen in den Grundübungen stärker werden. Steigere das Gewicht um 2,5 kg, sobald du alle Sätze sauber schaffst. In den Entlastungswochen einen Satz je Übung weniger.",
                         start: monday, weeks: strength),
            TrainingPlan(name: "Ballsport Athletik", goal: "Sprungkraft, schnelle Richtungswechsel und stabile Schultern für alle Ballsportarten, neben Teamtraining und Spiel. In Wochen ohne Spiel läufst du stattdessen 30 Minuten locker.",
                         start: monday, weeks: ballSport),
            TrainingPlan(name: "Ausdauerbasis", goal: "Acht Wochen ruhige Kilometer. Lockere Läufe so langsam, dass du dich unterhalten kannst.", start: monday, weeks: endurance),
        ]
    }

    private static var strength: [[PlannedWorkout]] { [50, 55, 60, 40, 60, 65, 70, 45].enumerated().map { week, minutes in
        let easy = week % 4 == 3, first = week % 2 == 0, suffix = easy ? " (Entlastung)" : ""
        func full(_ day: Int, _ isA: Bool) -> PlannedWorkout {
            PlannedWorkout(weekday: day, title: "Ganzkörper \(isA ? "A" : "B")\(suffix)", kind: .strength, routineID: isA ? StarterRoutines.fullBodyA : StarterRoutines.fullBodyB, targetMinutes: minutes)
        }
        return [full(1, first), full(3, !first), full(5, first), PlannedWorkout(weekday: 6, title: "Lockeres Gehen", kind: .walking, targetMinutes: 40)]
    } }

    private static var ballSport: [[PlannedWorkout]] { [45, 50, 55, 35, 55, 60, 60, 35].enumerated().map { week, minutes in
        let easy = week % 4 == 3, suffix = easy ? " (Entlastung)" : ""
        return [
            PlannedWorkout(weekday: 1, title: "Lockerer Lauf", kind: .running, targetMinutes: easy ? 25 : 30),
            PlannedWorkout(weekday: 2, title: "Ballsport Athletik\(suffix)", kind: .strength, routineID: StarterRoutines.ballSport, targetMinutes: minutes),
            PlannedWorkout(weekday: 3, title: easy ? "Teamtraining, locker" : "Teamtraining", kind: .football, targetMinutes: easy ? 60 : 75),
            PlannedWorkout(weekday: 4, title: "Beweglichkeit", kind: .mobility, targetMinutes: 20),
            PlannedWorkout(weekday: 5, title: "Rumpf und Schulter\(suffix)", kind: .core, routineID: StarterRoutines.coreMobility, targetMinutes: easy ? 20 : 25),
            PlannedWorkout(weekday: 7, title: "Spiel", kind: .football, targetMinutes: 60),
        ]
    } }

    private static var endurance: [[PlannedWorkout]] { [(25, 25, 35), (30, 25, 40), (30, 30, 45), (25, 20, 30), (35, 30, 50), (35, 35, 55), (40, 35, 60), (30, 25, 40)].enumerated().map { week, m in
        let easy = week % 4 == 3
        return [
            PlannedWorkout(weekday: 2, title: "Lockerer Lauf", kind: .running, targetMinutes: m.0),
            PlannedWorkout(weekday: 4, title: easy || week < 2 ? "Lockerer Lauf" : "Lauf mit 5 zügigen Minuten", kind: .running, targetMinutes: m.1),
            PlannedWorkout(weekday: 5, title: "Rumpf und Schulter", kind: .core, routineID: StarterRoutines.coreMobility, targetMinutes: easy ? 15 : 25),
            PlannedWorkout(weekday: 7, title: easy ? "Ruhiger Lauf (Entlastung)" : "Langer ruhiger Lauf", kind: .running, targetMinutes: m.2),
        ]
    } }
}
