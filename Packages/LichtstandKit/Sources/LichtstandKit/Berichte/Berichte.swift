import Foundation

// Ausgaben des Rechenkerns. Oberflächen lesen nur diese Typen und rechnen selbst nichts nach.
// Texte sind fertige deutsche Sätze. `nil` heißt „zu wenig Daten“ und wird als Leerzustand gezeigt.

/// Einordnung eines Werts. Bewusst nur drei Stufen plus „unbekannt“.
public enum Standing: String, Codable, Sendable { case good, okay, attention, unknown }

/// Ein Bestandteil eines Scores, damit jede Zahl erklärbar ist.
public struct ScorePart: Codable, Sendable, Identifiable, Hashable {
    public var id: String, name: String
    public var points: Double            // 0…100, wie gut dieser Teil für sich ist
    public var weight: Double            // Anteil am Score, Summe aller Teile = 1
    public var valueText: String         // z. B. "6 Std. 25 Min."
    public var comparison: String?       // z. B. "28 Min. unter deinem Bedarf"
    public var standing: Standing
    public init(id: String, name: String, points: Double, weight: Double, valueText: String, comparison: String? = nil, standing: Standing) {
        self.id = id; self.name = name; self.points = points; self.weight = weight; self.valueText = valueText; self.comparison = comparison; self.standing = standing
    }
}

public struct SleepReport: Codable, Sendable {
    public var score: Double             // 0…100
    public var standing: Standing, headline: String
    public var parts: [ScorePart]
    public var asleepMinutes: Double, inBedMinutes: Double, needMinutes: Double
    public var debtMinutes: Double       // gewichtetes Defizit der letzten 14 Nächte, ≥ 0
    public var napMinutes: Double
    public var efficiency: Double        // 0…1
    public var latencyMinutes: Double?
    public var awakenings: Int
    public var stageMinutes: [SleepStage: Double]
    public var bedtime: Date, wakeTime: Date
    public var tonight: TonightPlan
}

/// Empfehlung für die kommende Nacht.
public struct TonightPlan: Codable, Sendable {
    public var needMinutes: Double, bedtime: Date, wakeTime: Date
    public var reasons: [String]         // z. B. "+25 Min. wegen Belastung"
    /// Beide Uhrzeiten kommen vom Wecker. Dann bleiben sie in der App und stehen in keinem Text, der an ein Sprachmodell gehen kann.
    public var followsAlarm: Bool
}

public struct RecoveryReport: Codable, Sendable {
    /// Alle Namen der Bestandteile. Sie stehen als Aufzählung im Vertrag, ein neuer braucht dort die nächste Nummer.
    public enum PartName: String, Sendable, CaseIterable {
        case hrv = "Variabilität (HRV)", sleepingHeartRate = "Puls im Schlaf", restingHeartRate = "Ruhepuls", sleep = "Schlaf"
        case respiration = "Atemfrequenz", temperature = "Handgelenktemperatur", oxygen = "Sauerstoffsättigung"
    }
    public var score: Double, standing: Standing, headline: String
    public var parts: [ScorePart]
    /// 0…1: wie viel der Vergleichsbasis vorhanden ist (volle Basis = 1).
    public var baselineCoverage: Double
}

/// Ziel der Belastung mit den Worten dafür, überall gleich.
public struct LoadTarget: Sendable, Equatable {
    public let low: Double, high: Double
    public init(low: Double, high: Double) { self.low = min(low, high); self.high = max(low, high) }
    public var range: ClosedRange<Double> { low...high }
    /// „Ziel 45 bis 65“ oder, wenn es nur eine Obergrenze gibt, „Höchstens 35“.
    public var text: String { low <= 0 ? "Höchstens \(Text.number(high))" : "Ziel \(Text.number(low)) bis \(Text.number(high))" }
}

public struct LoadReport: Codable, Sendable {
    public var score: Double             // 0…100, wächst über den Tag
    public var targetLow: Double, targetHigh: Double
    public var standing: Standing, headline: String
    public var cardio: Double            // Rohpunkte Herz-Kreislauf (TRIMP)
    public var muscular: Double          // Rohpunkte Muskelarbeit
    public var everyday: Double          // Rohpunkte Alltag (Schritte, aktive Energie außerhalb von Trainings)
    public var zoneMinutes: [Double]     // Index 0 = Zone 1 … 4 = Zone 5
    public var curve: [Sample]           // Score im Tagesverlauf, stündlich

    /// Bei niedriger Erholung oder mehreren auffälligen Vitalwerten gibt es kein Ziel, das zu erreichen wäre:
    /// `targetLow` ist dann 0 und `targetHigh` die Obergrenze.
    public var isLimitOnly: Bool { targetLow <= 0 }
    public var target: LoadTarget { LoadTarget(low: targetLow, high: targetHigh) }

    /// Lage zum Zielbereich. `standing` allein verrät sie nicht: `.okay` steht für „darunter“ und für „knapp darüber“.
    public enum TargetPosition: Sendable { case below, within, above }
    /// Verglichen wird gerundet, so wie die Zahlen angezeigt werden.
    public var targetPosition: TargetPosition {
        let shown = score.rounded()
        return shown > targetHigh.rounded() ? .above : shown < targetLow.rounded() ? .below : .within
    }
}

public struct StressReport: Codable, Sendable {
    public var current: Double?, average: Double, highest: Double, lowest: Double   // 0…100
    public var standing: Standing, headline: String
    public var updated: Date?
    public var curve: [Sample]           // je 15 Minuten; Trainings sind ausgelassen
    public var minutesLow: Double, minutesMedium: Double, minutesHigh: Double
    /// Der Wert, den alle Oberflächen zeigen: die frische Messung, sonst das Tagesmittel.
    public var shown: Double { current ?? average }
    public var showsAverage: Bool { current == nil }
    /// Grenzen der Stufen „mittel“ und „hoch“.
    public static let mediumStart = 40.0, highStart = 70.0
}

public struct EnergyReport: Codable, Sendable {
    public var current: Double           // 0…100
    public var start: Double             // Stand um Mitternacht, mit dem der Tag beginnt
    public var atWake: Double
    /// Geladen und verbraucht seit Mitternacht: `start + charged − drained = current`.
    public var charged: Double, drained: Double
    public var headline: String
    public var curve: [Sample]           // gemessen, je 30 Minuten
    public var forecast: [Sample]        // Rest des Tages, geschätzt

    /// Dieselbe Rechnung in ganzen Punkten, so gerundet, dass sie auch angezeigt aufgeht.
    public var balance: (start: Int, charged: Int, drained: Int, current: Int) {
        let from = Int(start.rounded()), to = Int(current.rounded())
        let up = max(Int(charged.rounded()), to - from)
        return (from, up, up - (to - from), to)
    }
}

public struct VitalReport: Codable, Sendable, Identifiable {
    public enum Kind: String, Codable, Sendable, CaseIterable { case restingHeartRate, hrv, respiratoryRate, oxygenSaturation, wristTemperature, sleepDuration }
    public var id: Kind { kind }
    public var kind: Kind, name: String, unit: String
    public var value: Double?, low: Double?, high: Double?   // persönlicher Normalbereich
    public var standing: Standing
    public var history: [Sample]         // letzte 30 Tage
}

public struct TrainingStatusReport: Codable, Sendable {
    public enum Phase: String, Codable, Sendable, CaseIterable { case building, maintaining, peaking, recovering, overreaching, detraining }
    public var fitness: Double           // chronische Last, 42 Tage
    public var fatigue: Double           // akute Last, 7 Tage
    public var form: Double              // fitness − fatigue
    public var ratio: Double?            // akut : chronisch
    public var phase: Phase, headline: String
    public var fitnessCurve: [Sample], fatigueCurve: [Sample]
    public var dailyLoad: [Sample]
    public var focusLow: Double, focusHigh: Double, focusAnaerobic: Double   // Anteile der letzten 28 Tage, Summe 1
}

public struct BioAgeReport: Codable, Sendable {
    public struct Marker: Codable, Sendable, Identifiable {
        public enum Group: String, Codable, Sendable, CaseIterable { case sleep, activity, fitness, body, habits }
        /// Alle Namen, die es gibt. Sie stehen als Aufzählung im Vertrag, ein neuer braucht dort die nächste Nummer.
        public enum Name: String, Sendable, CaseIterable {
            case sleepDuration = "Schlafdauer", sleepRegularity = "Schlafregelmäßigkeit", steps = "Schritte", moderateMinutes = "Moderate Bewegung", vigorousMinutes = "Intensive Bewegung"
            case strengthTraining = "Krafttraining", vo2Max = "VO₂max", restingHeartRate = "Ruhepuls", bodyFat = "Körperfett", leanMass = "Magermasse", alcohol = "Alkohol", smoking = "Rauchen"
        }
        public var id: String, group: Group, name: String, valueText: String, targetText: String
        public var years: Double         // negativ = verjüngt
        public var isMeasured: Bool
    }
    public var chronological: Double, biological: Double
    public var delta: Double { biological - chronological }
    public var confidence: Double        // 0…1
    public var confidenceNote: String
    public var markers: [Marker]
    public var weekChange: Double?
    public var history: [Sample]         // ein Wert je Woche
    public var asOf: DayKey, nextUpdate: DayKey
}

public struct JournalInsight: Codable, Sendable, Identifiable {
    public enum Outcome: String, Codable, Sendable, CaseIterable { case recovery, sleep, hrv, restingHeartRate, deepSleep }
    public var id: String { "\(tagID)-\(outcome.rawValue)" }
    public var tagID: String, tagName: String, outcome: Outcome
    public var difference: Double        // mit − ohne, in Einheit des Ergebnisses
    public var differenceText: String
    public var daysWith: Int, daysWithout: Int
    public var certainty: Double         // 0…1
    public var isHelpful: Bool
}

public struct NutritionReport: Codable, Sendable {
    public var totals: Nutrients, goal: Nutrients
    public var burnedKcal: Double?       // aktiv + Grundumsatz
    public var qualityScore: Double?     // 0…100, nil ohne Mahlzeiten
    public var parts: [ScorePart]
    public var waterMl: Double, waterGoalMl: Double, caffeineMg: Double
    /// Geschätztes Koffein im Körper im Tagesverlauf (Halbwertszeit 5 h).
    public var caffeineCurve: [Sample]
}

public struct ExerciseProgress: Codable, Sendable, Identifiable {
    public var id: String { exerciseID }
    public var exerciseID: String
    public var bestOneRepMax: Double?    // Epley, kg
    public var oneRepMaxCurve: [Sample], volumeCurve: [Sample]
    public var lastSets: [StrengthSet]
}

public struct StrengthReport: Codable, Sendable {
    /// Arbeitssätze je Muskel in den letzten 7 Tagen (Nebenmuskel zählt halb).
    public var weeklySets: [Muscle: Double]
    /// 0…1: geschätzter Erholungsstand je Muskel.
    public var muscleFreshness: [Muscle: Double]
    public var weeklyVolume: [Sample]    // letzte 12 Wochen
}

/// Kurzer Hinweis für die Startseite, regelbasiert und offline.
public struct Briefing: Codable, Sendable, Identifiable {
    public enum Topic: String, Codable, Sendable { case morning, sleep, recovery, load, stress, vitals, training, journal }
    public var id: String, topic: Topic, title: String, text: String, date: Date
    /// Zusammenhang, aus dem der Text stammt. Danach richtet sich, ob er an ein Sprachmodell darf.
    public var insight: JournalInsight?
    /// Rät zur Vorsicht oder bittet um einen Eintrag. So ein Hinweis steht immer da, auch wenn der Assistent zum selben Thema etwas schreibt.
    public var isWarning = false
}

/// Alles zu einem Tag.
public struct DayReport: Codable, Sendable, Identifiable {
    public var id: DayKey { day }
    public var day: DayKey
    public var sleep: SleepReport?, recovery: RecoveryReport?, load: LoadReport?
    public var stress: StressReport?, energy: EnergyReport?
    public var vitals: [VitalReport]
    public var nutrition: NutritionReport?
    public var briefings: [Briefing]
    /// Auffällige Vitalwerte der Nacht. Die Schlafdauer zählt nicht mit, sie hat einen eigenen Wert.
    public var unusualVitals: [VitalReport] { vitals.filter { $0.standing == .attention && $0.kind != .sleepDuration } }
}

/// Kompakter Stand für Widgets und Watch.
public struct Snapshot: Codable, Sendable, Equatable {
    public var day: DayKey, updated: Date
    public var sleep: Double?, recovery: Double?, load: Double?, targetLow: Double?, targetHigh: Double?
    public var stress: Double?, energy: Double?
    public var sleepMinutes: Double?, needMinutes: Double?
    public var energyCurve: [Sample], stressCurve: [Sample]
    public var headline: String
    public var waterMl: Double, waterGoalMl: Double
    public var bedtime: Date?
    public var target: LoadTarget? { if let targetLow, let targetHigh { LoadTarget(low: targetLow, high: targetHigh) } else { nil } }
    /// Schlafbedarf der kommenden Nacht; `needMinutes` gehört zur letzten Nacht.
    public var tonightNeedMinutes: Double?
    /// `stress` ist das Tagesmittel, weil es keine frische Messung gibt.
    public var stressIsAverage = false
    /// Beispieldaten aus dem Demo-Modus. Widgets und Uhr kennzeichnen sie.
    public var isDemo: Bool
    public init(day: DayKey, updated: Date = Date(), sleep: Double? = nil, recovery: Double? = nil, load: Double? = nil, targetLow: Double? = nil, targetHigh: Double? = nil, stress: Double? = nil, energy: Double? = nil, sleepMinutes: Double? = nil, needMinutes: Double? = nil, energyCurve: [Sample] = [], stressCurve: [Sample] = [], headline: String = "", waterMl: Double = 0, waterGoalMl: Double = 2500, bedtime: Date? = nil, tonightNeedMinutes: Double? = nil, isDemo: Bool = false) {
        self.day = day; self.updated = updated; self.sleep = sleep; self.recovery = recovery; self.load = load; self.targetLow = targetLow; self.targetHigh = targetHigh; self.stress = stress; self.energy = energy; self.sleepMinutes = sleepMinutes; self.needMinutes = needMinutes; self.energyCurve = energyCurve; self.stressCurve = stressCurve; self.headline = headline; self.waterMl = waterMl; self.waterGoalMl = waterGoalMl; self.bedtime = bedtime; self.tonightNeedMinutes = tonightNeedMinutes; self.isDemo = isDemo
    }

    // Ein älterer Stand auf der Platte oder von der anderen Hälfte der App bleibt lesbar.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func number(_ key: CodingKeys) throws -> Double? { try c.decodeIfPresent(Double.self, forKey: key) }
        day = try c.decode(DayKey.self, forKey: .day); updated = try c.decode(Date.self, forKey: .updated)
        sleep = try number(.sleep); recovery = try number(.recovery); load = try number(.load)
        targetLow = try number(.targetLow); targetHigh = try number(.targetHigh)
        stress = try number(.stress); energy = try number(.energy)
        sleepMinutes = try number(.sleepMinutes); needMinutes = try number(.needMinutes); tonightNeedMinutes = try number(.tonightNeedMinutes)
        energyCurve = try c.decodeIfPresent([Sample].self, forKey: .energyCurve) ?? []
        stressCurve = try c.decodeIfPresent([Sample].self, forKey: .stressCurve) ?? []
        headline = try c.decodeIfPresent(String.self, forKey: .headline) ?? ""
        waterMl = try number(.waterMl) ?? 0; waterGoalMl = try number(.waterGoalMl) ?? 2500
        bedtime = try c.decodeIfPresent(Date.self, forKey: .bedtime)
        stressIsAverage = try c.decodeIfPresent(Bool.self, forKey: .stressIsAverage) ?? false
        isDemo = try c.decodeIfPresent(Bool.self, forKey: .isDemo) ?? false
    }
}

public extension SleepReport {
    /// Anteile an der ganzen Nacht in Prozent, wache Zeit eingeschlossen. Zusammen ergeben sie immer 100.
    var stageShares: [SleepStage: Int] {
        let shown = SleepStage.allCases.filter { $0 != .inBed && (stageMinutes[$0] ?? 0) > 0 }
        return Dictionary(uniqueKeysWithValues: zip(shown, WholeShares.split(shown.map { stageMinutes[$0] ?? 0 }, total: 100)))
    }
}
