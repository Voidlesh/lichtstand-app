import Foundation

/// Eine Zeile unter „Was ich mir merke“.
public struct Memory: Codable, Sendable, Identifiable, Equatable {
    /// Laufende Nummer, wird nie ein zweites Mal vergeben. Der Assistent kennt die Zeile als „m7“.
    public let number: Int
    public var text: String, date: Date
    /// Von der Person selbst geschrieben, nicht vom Assistenten vorgeschlagen.
    public var isOwn: Bool
    public init(number: Int, text: String, date: Date, isOwn: Bool) { self.number = number; self.text = text; self.date = date; self.isOwn = isOwn }
    public var id: Int { number }
    public var code: String { "m\(number)" }
    /// In einem Satz der App, ohne den eigenen Schlusspunkt: „Ich trainiere morgens“ gemerkt.
    public var quoted: String { "„\(text.hasSuffix(".") && !text.hasSuffix("..") ? String(text.dropLast()) : text)“" }

    /// `longest` zählt Codepunkte wie das Schema der Aktion.
    public static let most = 50, longest = 200, mostAtOnce = 10
    /// Steht in einem wartenden Vorschlag anstelle einer privaten Zeile. Ohne Buchstaben, also selbst nie zu merken, aber gültig nach dem Schema.
    public static let withheld = "–"

    public enum Problem: Error, Equatable, Sendable {
        case empty, tooLong, full, known(Memory), hidden
        public var text: String {
            switch self {
            case .empty: "Schreib erst etwas hinein."
            case .tooLong: "Höchstens \(Memory.longest) Zeichen je Zeile."
            case .full: "Mehr als \(Memory.most) Zeilen merke ich mir nicht. Lösche zuerst eine."
            case .known: "Das merke ich mir schon."
            case .hidden: "Zu Zyklus, Blutwerten, Blutzucker, Blutdruck und Wecker merke ich mir nichts. Diese Zeile wird nicht gespeichert."
            }
        }
    }

    /// Eine Zeile ohne Umbrüche und doppelte Leerzeichen.
    public static func tidied(_ text: String) -> String { text.split(whereSeparator: \.isWhitespace).joined(separator: " ") }

    /// Sagen zwei Texte dasselbe? Groß und klein, Leerzeichen und Satzzeichen am Rand zählen nicht. Der eine Vergleich für „steht schon da“
    /// und für Vorschläge in Gesprächen. Anders formulierte Sätze erkennt er nicht.
    public static func compared(_ text: String) -> String { tidied(text).trimmingCharacters(in: edges).lowercased() }
    private static let edges = CharacterSet(charactersIn: " .,;:!?…-–—•*\"'„“”‚‘’»«()")
}

public extension [Memory] {
    /// Ob eine dieser Zeilen nicht mehr genau so unter `allowed` steht.
    func isOutdated(by allowed: [Memory]) -> Bool { contains { old in !allowed.contains { $0.number == old.number && $0.text == old.text } } }
    mutating func add(_ new: [Memory]) { for one in new where !contains(where: { $0.number == one.number && $0.text == one.text }) { append(one) } }
}

/// Das ganze Gedächtnis. `last` ist die höchste je vergebene Nummer und wird auch beim Löschen nie kleiner: Sonst träfe „vergiss m7“
/// aus einem älteren Gespräch eine andere Zeile.
public struct MemoryBook: Codable, Sendable, Equatable {
    public private(set) var lines: [Memory] = []
    private var last = 0
    public init() {}

    /// Prüft eine neue oder geänderte Zeile. Der eine Weg für Assistent, Eingabefeld und Übernahme aus einer anderen KI.
    public func checked(_ typed: String, replacing number: Int? = nil) throws(Memory.Problem) -> String {
        let text = Memory.tidied(typed)
        guard text.contains(where: { $0.isLetter || $0.isNumber }) else { throw .empty }
        guard text.unicodeScalars.count <= Memory.longest else { throw .tooLong }
        guard !PrivateWords.hide(memory: text) else { throw .hidden }
        let others = lines.filter { $0.number != number }
        if let same = others.first(where: { Memory.compared($0.text) == Memory.compared(text) }) { throw .known(same) }
        guard others.count < Memory.most else { throw .full }
        return text
    }

    @discardableResult
    public mutating func add(_ typed: String, at date: Date, isOwn: Bool) throws(Memory.Problem) -> Memory {
        let memory = Memory(number: last + 1, text: try checked(typed), date: date, isOwn: isOwn)
        put(memory, for: memory.number)
        return memory
    }
    public mutating func change(_ number: Int, to typed: String, at date: Date) throws(Memory.Problem) {
        let text = try checked(typed, replacing: number)
        put(Memory(number: number, text: text, date: date, isOwn: true), for: number)
    }
    public mutating func remove(_ number: Int) { put(nil, for: number) }
    public mutating func removeAll() { lines = [] }

    /// Bringt eine Zeile auf den Stand `memory`, `nil` löscht sie.
    mutating func put(_ memory: Memory?, for number: Int) {
        lines.removeAll { $0.number == number }
        if let memory { lines.append(memory); lines.sort { $0.number < $1.number } }
        last = max(last, number)
    }
    /// Vergibt keine Nummer bis hierher mehr.
    mutating func reserve(upTo number: Int) { last = Swift.max(last, number) }
    public subscript(number: Int) -> Memory? { lines.first { $0.number == number } }

    /// Was hinausgehen darf. Bei jeder Ausgabe neu gefragt: Eine ältere Zeile kann vor einer strengeren Wortliste entstanden sein.
    public var shareable: [Memory] { lines.filter { !PrivateWords.hide(memory: $0.text) } }
}

/// Wie der Assistent spricht. Die Namen kennt der Server.
public enum Persona: String, Codable, Sendable, CaseIterable {
    case friendly, direct, calm, analytic
    /// Länge des eigenen Wunschs „So sollst du mit mir reden“.
    public static let longestWish = 300
}

/// Werte, die der Assistent als Diagramm zeigen kann. Blutzucker und Blutdruck gibt es hier nicht.
public enum ChartMetric: String, Codable, Sendable, CaseIterable {
    case sleepScore = "sleep_score", recovery, load, energy, stress
    case restingHeartRate = "resting_hr", hrv, walkingHeartRate = "walking_hr", vo2Max = "vo2max"
    case sleepDuration = "sleep_duration", respiratoryRate = "respiratory_rate", oxygenSaturation = "spo2", wristTemperature = "wrist_temp"
    case steps, distance, walkingSpeed = "walking_speed", exerciseMinutes = "exercise_min", activeEnergy = "active_kcal", standHours = "stand_hours", daylight
    case weight, bodyFat = "body_fat", leanMass = "lean_mass"

    /// Wächst im Tagesverlauf. Der laufende Tag stünde sonst als Einbruch am Ende.
    public var needsFullDay: Bool {
        switch self {
        case .load, .steps, .stress, .distance, .exerciseMinutes, .activeEnergy, .standHours, .daylight: true
        default: false
        }
    }
    public static let fewestDays = 2
}

/// Ein Diagramm, um das der Assistent gebeten hat. Die Werte liest erst die Ansicht.
public struct ChartRequest: Codable, Sendable, Equatable, Hashable {
    public let metric: ChartMetric, from: DayKey, to: DayKey
    public init(metric: ChartMetric, from: DayKey, to: DayKey) { self.metric = metric; self.from = from; self.to = to }
}
