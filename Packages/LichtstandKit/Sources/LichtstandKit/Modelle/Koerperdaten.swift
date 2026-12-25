import Foundation

public enum SleepStage: String, Codable, Sendable, CaseIterable { case awake, rem, core, deep, asleep, inBed
    /// `asleep` steht für Schlaf ohne Phasenangabe (ältere Uhren, andere Apps).
    public var isAsleep: Bool { self != .awake && self != .inBed }
}

public struct SleepSegment: Codable, Sendable, Hashable {
    public var start: Date, end: Date, stage: SleepStage
    public init(start: Date, end: Date, stage: SleepStage) { self.start = start; self.end = end; self.stage = stage }
    public var minutes: Double { max(0, end.timeIntervalSince(start) / 60) }
}

public struct SleepSession: Codable, Sendable, Identifiable, Hashable {
    public var id: UUID, segments: [SleepSegment], isNap: Bool
    /// Zeitzone, in der geschlafen wurde, z. B. „Europe/Berlin“. `nil` = nicht mitgeliefert, dann gilt die des Geräts.
    public var timeZoneID: String?
    /// `segments` sind zeitlich sortiert und überlappen nicht.
    public init(id: UUID = UUID(), segments: [SleepSegment], isNap: Bool = false, timeZoneID: String? = nil) {
        self.id = id; self.segments = segments.sorted { $0.start < $1.start }; self.isNap = isNap; self.timeZoneID = timeZoneID
    }
    public var start: Date { segments.first?.start ?? .distantPast }
    public var end: Date { segments.last?.end ?? .distantPast }
    public func minutes(_ stage: SleepStage) -> Double { segments.filter { $0.stage == stage }.reduce(0) { $0 + $1.minutes } }
    public var asleepMinutes: Double { segments.filter(\.stage.isAsleep).reduce(0) { $0 + $1.minutes } }
    public var inBedMinutes: Double { max(asleepMinutes, end.timeIntervalSince(start) / 60) }
    public var hasStages: Bool { segments.contains { $0.stage == .deep || $0.stage == .rem } }
    /// Zeiten zwischen den Abschnitten, für die keine Quelle etwas aufgezeichnet hat, z. B. eine Pause mitten in der Nacht.
    public var gaps: [(start: Date, end: Date)] {
        zip(segments, segments.dropFirst()).filter { $1.start > $0.end }.map { (start: $0.end, end: $1.start) }
    }
    /// Kalender mit der Zeitzone, in der geschlafen wurde. Nach einer Reise bleibt 7 Uhr so 7 Uhr.
    func local(_ calendar: Calendar) -> Calendar {
        guard let zone = timeZoneID.flatMap(TimeZone.init(identifier:)) else { return calendar }
        var result = calendar; result.timeZone = zone; return result
    }
}

public struct Sample: Codable, Sendable, Hashable {
    public var date: Date, value: Double
    public init(_ date: Date, _ value: Double) { self.date = date; self.value = value }
}

/// Getränke, die sich einzeln eintragen und zurücknehmen lassen. Wasser in ml, Koffein in mg.
public enum Drink: String, Sendable {
    case water, caffeine
    public var title: String { self == .water ? "Wasser" : "Koffein" }
}

public enum WorkoutKind: String, Codable, Sendable, CaseIterable, Identifiable {
    case strength, running, cycling, walking, hiking, swimming, rowing, hiit, handball, football, tennis, yoga, core, mobility, other
    public var id: String { rawValue }
    public var isStrength: Bool { self == .strength || self == .core }
    public var isCardio: Bool { [.running, .cycling, .walking, .hiking, .swimming, .rowing, .hiit, .handball, .football, .tennis].contains(self) }
}

public struct Workout: Codable, Sendable, Identifiable, Hashable {
    public var id: UUID, kind: WorkoutKind, start: Date, end: Date
    public var title: String?
    public var textsFromAI: [String]?
    public var energyKcal: Double?, distanceMeters: Double?
    /// Pulsverlauf während des Trainings; leer, wenn keine Uhr getragen wurde.
    public var heartRate: [Sample]
    /// Gefühlte Anstrengung 1–10. Pflicht bei nachgetragenen Trainings ohne Puls.
    public var effort: Double?
    /// Pulsabfall eine Minute nach Belastungsende.
    public var heartRateRecovery: Double?
    public var strengthSessionID: UUID?
    /// In Lichtstand nachgetragen, nicht von einer Uhr gemessen.
    public var isManual: Bool
    /// Durchschnittspuls laut Apple Health. Bei älteren Trainings der einzige Pulswert, ihr Verlauf wird nicht geladen.
    public var recordedAverageHeartRate: Double?

    public init(id: UUID = UUID(), kind: WorkoutKind, start: Date, end: Date, title: String? = nil, energyKcal: Double? = nil,
                distanceMeters: Double? = nil, heartRate: [Sample] = [], effort: Double? = nil, heartRateRecovery: Double? = nil,
                strengthSessionID: UUID? = nil, isManual: Bool = false, recordedAverageHeartRate: Double? = nil) {
        self.id = id; self.kind = kind; self.start = start; self.end = end; self.title = title; self.energyKcal = energyKcal
        self.distanceMeters = distanceMeters; self.heartRate = heartRate; self.effort = effort
        self.heartRateRecovery = heartRateRecovery; self.strengthSessionID = strengthSessionID; self.isManual = isManual
        self.recordedAverageHeartRate = recordedAverageHeartRate
    }
    public var minutes: Double { max(0, end.timeIntervalSince(start) / 60) }
    public var averageHeartRate: Double? { heartRate.isEmpty ? recordedAverageHeartRate : heartRate.map(\.value).reduce(0, +) / Double(heartRate.count) }
    public var maxHeartRate: Double? { heartRate.map(\.value).max() }
}

/// Alles, was an einem Kalendertag gemessen wurde. `nil` heißt „nicht gemessen“, nie 0.
public struct DayRecord: Codable, Sendable, Identifiable {
    public var day: DayKey
    public var id: DayKey { day }
    public var sleep: SleepSession?          // Hauptschlaf, der an diesem Tag endet
    public var naps: [SleepSession] = []
    public var workouts: [Workout] = []
    public var heartRate: [Sample] = []      // Mittel je 5 Minuten, ganzer Tag
    public var hrv: [Sample] = []            // SDNN in ms, einzelne Messungen des Tages (auch nachts)
    public var overnightHRV: Double?         // Median während des Hauptschlafs
    public var overnightHeartRate: Double?   // Mittel während des Hauptschlafs
    public var restingHeartRate: Double?
    public var respiratoryRate: Double?      // Atemzüge/min im Schlaf
    public var oxygenSaturation: Double?     // 0…1, im Schlaf
    public var wristTemperature: Double?     // °C, absolut, im Schlaf
    public var steps: Double?
    /// Schritte je Viertelstunde (Datum = Beginn). Trennt Bewegung von Stress; `nil` = nicht geliefert, dann zählt nur der Puls.
    public var stepSamples: [Sample]?
    public var distanceMeters: Double?
    public var activeKcal: Double?
    public var basalKcal: Double?
    public var exerciseMinutes: Double?
    public var standHours: Double?
    public var daylightMinutes: Double?
    public var vo2Max: Double?
    public var walkingHeartRate: Double?
    public var walkingSpeed: Double?         // m/s
    public var weightKg: Double?
    public var bodyFat: Double?              // 0…1
    public var leanMassKg: Double?
    public var systolic: Double?
    public var diastolic: Double?
    public var bloodGlucose: Double?         // Tagesmittel in mg/dl
    public var waterMl: Double?
    public var caffeineMg: Double?
    /// Einzelne Koffein-Einträge in mg mit Uhrzeit; `nil` = nur die Tagessumme ist bekannt.
    public var caffeineSamples: [Sample]?
    public init(day: DayKey) { self.day = day }

    public mutating func add(_ drink: Drink, _ amount: Double, at date: Date) {
        switch drink {
        case .water: waterMl = (waterMl ?? 0) + amount
        case .caffeine:
            // Fehlten Uhrzeiten bisher, bleibt es bei der Tagessumme: Eine halbe Liste würde den Rest verschweigen.
            if caffeineMg == nil || caffeineSamples != nil { caffeineSamples = (caffeineSamples ?? []) + [Sample(date, amount)] }
            caffeineMg = (caffeineMg ?? 0) + amount
        }
    }

    public mutating func remove(_ drink: Drink, _ entry: Sample) {
        switch drink {
        case .water: waterMl = waterMl.map { max(0, $0 - entry.value) }
        case .caffeine:
            caffeineMg = caffeineMg.map { max(0, $0 - entry.value) }
            if let index = caffeineSamples?.lastIndex(where: { abs($0.date.timeIntervalSince(entry.date)) < 1 && abs($0.value - entry.value) < 0.01 }) {
                caffeineSamples?.remove(at: index)
            }
        }
    }
}

public enum Sex: String, Codable, Sendable, CaseIterable { case female, male, unspecified }

public struct UserProfile: Codable, Sendable, Equatable {
    public var name = ""
    public var birthDate: Date?
    public var sex: Sex = .unspecified
    public var heightCm: Double?
    public var maxHeartRateOverride: Double?
    /// Persönlicher Schlafbedarf in Minuten; `nil` = automatisch nach Alter und Verlauf.
    public var sleepNeedOverride: Double?
    public var waterGoalMl: Double = 2500
    public var kcalGoal: Double?             // nil = automatisch aus Verbrauch
    public var proteinPerKg: Double = 1.6
    public var weightGoalKg: Double?         // nil = kein Gewichtsziel
    public init() {}

    public func age(on date: Date = Date(), calendar: Calendar = .current) -> Double? {
        birthDate.map { date.timeIntervalSince($0) / (365.2425 * 86_400) }
    }
}
