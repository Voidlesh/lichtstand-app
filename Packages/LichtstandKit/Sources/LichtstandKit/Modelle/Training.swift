import Foundation

public enum Muscle: String, Codable, Sendable, CaseIterable, Identifiable {
    case chest, upperBack, lats, lowerBack, shoulders, biceps, triceps, forearms, abs, obliques, glutes, quads, hamstrings, adductors, calves
    public var id: String { rawValue }
}

public enum Equipment: String, Codable, Sendable, CaseIterable { case barbell, dumbbell, machine, cable, bodyweight, kettlebell, band, other }

public struct Exercise: Codable, Sendable, Identifiable, Hashable {
    public var id: String                    // stabil, z. B. "barbell-back-squat"
    public var name: String
    public var primary: [Muscle], secondary: [Muscle]
    public var equipment: Equipment
    public var isTimed: Bool                 // Halteübung: Sekunden statt Wiederholungen
    public var hint: String                  // eigene Ausführungshilfe, 1–2 Sätze
    public init(id: String, name: String, primary: [Muscle], secondary: [Muscle] = [], equipment: Equipment, isTimed: Bool = false, hint: String = "") {
        self.id = id; self.name = name; self.primary = primary; self.secondary = secondary
        self.equipment = equipment; self.isTimed = isTimed; self.hint = hint
    }
}

public enum SetKind: String, Codable, Sendable, CaseIterable { case warmup, work, drop, failure }

public struct StrengthSet: Codable, Sendable, Identifiable, Hashable {
    public var id: UUID, kind: SetKind, weightKg: Double, reps: Int, seconds: Int?, done: Bool
    public init(id: UUID = UUID(), kind: SetKind = .work, weightKg: Double = 0, reps: Int = 0, seconds: Int? = nil, done: Bool = false) {
        self.id = id; self.kind = kind; self.weightKg = weightKg; self.reps = reps; self.seconds = seconds; self.done = done
    }
}

public struct ExerciseBlock: Codable, Sendable, Identifiable, Hashable {
    public var id: UUID, exerciseID: String, sets: [StrengthSet], restSeconds: Int, note: String
    /// Blöcke mit gleicher Nummer bilden einen Supersatz.
    public var supersetGroup: Int?
    public init(id: UUID = UUID(), exerciseID: String, sets: [StrengthSet], restSeconds: Int = 120, note: String = "", supersetGroup: Int? = nil) {
        self.id = id; self.exerciseID = exerciseID; self.sets = sets; self.restSeconds = restSeconds; self.note = note; self.supersetGroup = supersetGroup
    }
}

public struct Routine: Codable, Sendable, Identifiable, Hashable {
    public var id: UUID, name: String, blocks: [ExerciseBlock], note: String
    public var textsFromAI: [String]?
    public init(id: UUID = UUID(), name: String, blocks: [ExerciseBlock] = [], note: String = "") { self.id = id; self.name = name; self.blocks = blocks; self.note = note }
}

public struct StrengthSession: Codable, Sendable, Identifiable, Hashable {
    public var id: UUID, routineID: UUID?, title: String, start: Date, end: Date?, blocks: [ExerciseBlock], effort: Double?, note: String
    public var textsFromAI: [String]?
    public init(id: UUID = UUID(), routineID: UUID? = nil, title: String, start: Date = Date(), end: Date? = nil, blocks: [ExerciseBlock] = [], effort: Double? = nil, note: String = "") {
        self.id = id; self.routineID = routineID; self.title = title; self.start = start; self.end = end; self.blocks = blocks; self.effort = effort; self.note = note
    }
    /// Bewegte Last aller erledigten Arbeitssätze in kg (ohne Aufwärmsätze).
    public var volumeKg: Double {
        blocks.flatMap(\.sets).filter { $0.done && $0.kind != .warmup }.reduce(0) { $0 + $1.weightKg * Double($1.reps) }
    }
}

public struct PlannedWorkout: Codable, Sendable, Identifiable, Hashable {
    public var id: UUID, weekday: Int /* 1 = Montag … 7 = Sonntag */, title: String, kind: WorkoutKind, routineID: UUID?, targetMinutes: Int, isDone: Bool
    public var textsFromAI: [String]?
    public init(id: UUID = UUID(), weekday: Int, title: String, kind: WorkoutKind, routineID: UUID? = nil, targetMinutes: Int = 60, isDone: Bool = false) {
        self.id = id; self.weekday = weekday; self.title = title; self.kind = kind; self.routineID = routineID; self.targetMinutes = targetMinutes; self.isDone = isDone
    }
}

public struct TrainingPlan: Codable, Sendable, Identifiable, Hashable {
    public enum Status: String, Codable, Sendable, CaseIterable { case draft, active, paused, finished }
    public var id: UUID, name: String, goal: String, start: DayKey /* Montag */, weeks: [[PlannedWorkout]], status: Status
    public var textsFromAI: [String]?
    public init(id: UUID = UUID(), name: String, goal: String = "", start: DayKey, weeks: [[PlannedWorkout]], status: Status = .draft) {
        self.id = id; self.name = name; self.goal = goal; self.start = start; self.weeks = weeks; self.status = status
    }
    /// 0-basierte Planwoche für einen Tag, `nil` außerhalb des Plans.
    public func weekIndex(for day: DayKey) -> Int? {
        let d = day.days(since: start); guard d >= 0, d / 7 < weeks.count else { return nil }; return d / 7
    }
}
