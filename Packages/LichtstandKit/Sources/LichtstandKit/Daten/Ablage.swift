import Foundation

/// Eine Sammlung: Dateiname, Anzeigename und wie sie gelesen, geschrieben und exportiert wird.
public struct CollectionFile {
    public let file: String, title: String
    /// Name der Eigenschaft in `UserCollections`, zugleich der Schlüssel in der Exportdatei.
    let key: String
    public let encode: (UserCollections) throws -> Data
    /// Liefert, ob alles gelesen ist. Sonst fehlt beim nächsten Sichern, was diese Fassung nicht kennt.
    public let decode: (Data, inout UserCollections) throws -> Bool
    let export: (UserCollections, inout KeyedEncodingContainer<ExportKey>) throws -> Void
    /// Wechselt mit jeder Änderung. `nil`: Ob sich etwas geändert hat, zeigt erst der Vergleich des Inhalts.
    public let stamp: (UserCollections) -> UUID?
    /// Nur bei vertraulichen von Belang: Dann gibt es auch keine Datei.
    let isEmpty: (UserCollections) -> Bool
    /// Vertraulich: steht nie im Export und in keiner Sicherung, und eine beschädigte Datei wird gelöscht statt aufgehoben.
    public let isConfidential: Bool

    init<Value: Codable>(_ file: String, _ title: String, _ key: String, _ path: WritableKeyPath<UserCollections, Value>, stamp: ((Value) -> UUID)? = nil,
                         isEmpty: @escaping (Value) -> Bool = { _ in false }, isConfidential: Bool = false, export convert: @escaping (Value) -> any Encodable = { $0 }) {
        self.file = file + ".json"; self.title = title; self.key = key; self.isConfidential = isConfidential
        self.isEmpty = { collections in isEmpty(collections[keyPath: path]) }
        self.stamp = { collections in stamp?(collections[keyPath: path]) }
        encode = { collections in
            let encoder = JSONEncoder(); encoder.outputFormatting = .sortedKeys
            return try encoder.encode(collections[keyPath: path])
        }
        decode = { data, collections in
            let decoder = JSONDecoder(), losses = ReadingLosses()
            decoder.userInfo[ReadingLosses.key] = losses
            collections[keyPath: path] = try decoder.decode(Value.self, from: data)
            return losses.count == 0
        }
        export = { collections, container in if !isConfidential { try container.encode(convert(collections[keyPath: path]), forKey: ExportKey(key)) } }
    }
}

public extension UserCollections {
    static let foodsFile = "lebensmittel"

    /// Alle Sammlungen. Speichern, Laden und Export gehen genau diese Liste durch.
    static var files: [CollectionFile] {
        [
            CollectionFile("einstellungen", "Einstellungen", "settings", \.settings),
            CollectionFile("profil", "Profil", "profile", \.profile),
            CollectionFile("tags", "Journal-Fragen", "tags", \.tags),
            CollectionFile("tagebuch", "Journal", "journal", \.journal),
            CollectionFile("mahlzeiten", "Mahlzeiten", "meals", \.meals),
            CollectionFile(foodsFile, "Lebensmittel", "foods", \.foods),
            CollectionFile("gerichte", "Eigene Gerichte", "recipes", \.recipes),
            CollectionFile("vorlagen", "Trainingsvorlagen", "routines", \.routines),
            CollectionFile("uebungen", "Eigene Übungen", "customExercises", \.customExercises),
            CollectionFile("krafttrainings", "Krafttrainings", "sessions", \.sessions),
            CollectionFile("plaene", "Trainingspläne", "plans", \.plans),
            CollectionFile("nachgetragen", "Nachgetragene Trainings", "manualWorkouts", \.manualWorkouts),
            // UUID als Schlüssel schriebe JSON als Liste, im Export soll es lesbar sein.
            CollectionFile("anstrengung", "Anstrengung", "efforts", \.efforts) { efforts in
                Dictionary(uniqueKeysWithValues: efforts.map { ($0.key.uuidString, $0.value) })
            },
            CollectionFile("messwerte", "Getränke und Gewicht", "localValues", \.localValues),
            CollectionFile("wecker", "Wecker", "wakeAlarm", \.wakeAlarm),
            CollectionFile("laborwerte", "Laborwerte", "labResults", \.labResults),
            CollectionFile("eigene-laborwerte", "Eigene Laborwerte", "labMarkers", \.labMarkers),
            CollectionFile("zyklus", "Zyklus-Einträge", "cycle", \.cycle),
            CollectionFile("gedaechtnis", "Was der Assistent sich merkt", "memories", \.memories),
            CollectionFile("gespraeche", "Gespräche mit dem Assistenten", "conversations", \.conversations, stamp: \.stamp) { $0.readable },
            CollectionFile("vertraulich", "Vertrauliche Gespräche", "confidential", \.confidential, stamp: \.stamp, isEmpty: { $0.all.isEmpty }, isConfidential: true),
            CollectionFile("check-ins", "Check-ins", "checkIns", \.checkIns),
            // Zuletzt: Bricht das Sichern vorher ab, steht die Änderung noch auf „läuft“ und der nächste Start holt sie nach.
            CollectionFile("aenderungen", "Änderungen durch Assistent und KI", "changes", \.lastingChanges),
            // Danach: Hat die Person eben zugestimmt, steht die Änderung schon oben, bevor sie hier verschwindet.
            CollectionFile("vertraulicher-korb", "Körbe vertraulicher Gespräche", "confidentialBaskets", \.confidentialBaskets, isEmpty: \.isEmpty, isConfidential: true),
        ]
    }
}

/// Inhalt der Exportdatei: alle eigenen Sammlungen, auf Wunsch mit den Tageswerten aus Apple Health.
public struct UserExport: Encodable, Sendable {
    let own: UserCollections, days: [DayRecord]?, created: Date

    public init(_ data: UserData, records: [DayKey: DayRecord]? = nil, created: Date = Date()) {
        own = data.own; self.created = created
        days = data.isDemo ? nil : records.map { $0.values.sorted { $0.day < $1.day } }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: ExportKey.self)
        try container.encode("Lichtstand", forKey: ExportKey("app"))
        try container.encode(1, forKey: ExportKey("format"))
        try container.encode(created, forKey: ExportKey("created"))
        for file in UserCollections.files { try file.export(own, &container) }
        try container.encodeIfPresent(days, forKey: ExportKey("days"))
    }

    public func json() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        encoder.nonConformingFloatEncodingStrategy = .convertToString(positiveInfinity: "inf", negativeInfinity: "-inf", nan: "nan")
        return try encoder.encode(self)
    }
}

struct ExportKey: CodingKey {
    let stringValue: String
    var intValue: Int? { nil }
    init(_ name: String) { stringValue = name }
    init?(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { nil }
}
