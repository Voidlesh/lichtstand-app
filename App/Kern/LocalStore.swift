import Foundation
import LichtstandKit

/// Sichert die eigenen Einträge, eine JSON-Datei je Sammlung in der App Group.
/// Als Actor laufen Speicherungen nacheinander; geschrieben wird nur, was sich geändert hat.
actor LocalStore {
    /// Mindestens eine Sammlung war nicht lesbar. `collections` enthält alle übrigen, damit nichts davon verloren geht.
    struct LoadProblem: LocalizedError {
        var collections: UserCollections
        var damaged: [String], locked: [String]
        var errorDescription: String? {
            var parts: [String] = []
            if !damaged.isEmpty { parts.append("Beschädigt: \(LocalStore.listed(damaged)). Die alte Datei bleibt aufgehoben.") }
            if !locked.isEmpty { parts.append("Gerade nicht lesbar: \(LocalStore.listed(locked)). Das wird nicht überschrieben. Schließe die App und öffne sie erneut.") }
            return parts.joined(separator: " ")
        }
    }

    enum SaveProblem: LocalizedError {
        case notRead([String])
        var errorDescription: String? {
            switch self {
            case .notRead(let names): "Beim Start nicht lesbar und deshalb nicht überschrieben: \(LocalStore.listed(names)). Schließe die App und öffne sie erneut."
            }
        }
    }

    private static func listed(_ names: [String]) -> String { names.formatted(.list(type: .and).locale(Locale(identifier: "de_DE"))) }

    /// Eine Sammlung: Dateiname, Anzeigename und wie sie gelesen und geschrieben wird.
    private struct Slot {
        var file: String, title: String
        var encode: (UserCollections) throws -> Data
        var decode: (Data, inout UserCollections) throws -> Void

        init<Value: Codable>(_ file: String, _ title: String, _ path: WritableKeyPath<UserCollections, Value>) {
            self.file = file + ".json"; self.title = title
            encode = { collections in
                let encoder = JSONEncoder(); encoder.outputFormatting = .sortedKeys
                return try encoder.encode(collections[keyPath: path])
            }
            decode = { data, collections in collections[keyPath: path] = try JSONDecoder().decode(Value.self, from: data) }
        }
    }

    private static let foodsFile = "lebensmittel"
    private static var folder: URL { SharedContainer.directory.appendingPathComponent("eigene-daten", isDirectory: true) }

    private let slots: [Slot] = [
        Slot("einstellungen", "Einstellungen", \.settings),
        Slot("profil", "Profil", \.profile),
        Slot("tags", "Tagebuch-Fragen", \.tags),
        Slot("tagebuch", "Tagebuch", \.journal),
        Slot("mahlzeiten", "Mahlzeiten", \.meals),
        Slot(foodsFile, "Lebensmittel", \.foods),
        Slot("vorlagen", "Trainingsvorlagen", \.routines),
        Slot("uebungen", "Eigene Übungen", \.customExercises),
        Slot("krafttrainings", "Krafttrainings", \.sessions),
        Slot("plaene", "Trainingspläne", \.plans),
        Slot("nachgetragen", "Nachgetragene Trainings", \.manualWorkouts),
        Slot("anstrengung", "Anstrengung", \.efforts),
        Slot("messwerte", "Getränke und Gewicht", \.localValues),
    ]
    /// Zuletzt gelesener oder geschriebener Inhalt je Datei.
    private var written: [String: Data] = [:]
    /// Dateien, die da sind, aber nicht gelesen werden konnten. Sie werden nie überschrieben.
    private var unread: Set<String> = []

    init() {}

    func load() async throws -> UserCollections {
        var collections = UserCollections(), damaged: [Slot] = [], locked: [Slot] = []
        written = [:]; unread = []
        for slot in slots {
            let url = Self.folder.appendingPathComponent(slot.file)
            let data: Data
            do { data = try Data(contentsOf: url) } catch {
                if Self.isMissing(error) { continue }      // noch nie gespeichert
                locked.append(slot); unread.insert(slot.file); continue
            }
            do { try slot.decode(data, &collections); written[slot.file] = data } catch { damaged.append(slot) }
        }
        guard !damaged.isEmpty || !locked.isEmpty else { return collections }

        if !damaged.isEmpty {
            let stamp = Self.stamp()
            // Vollständige Kopie, bevor irgendetwas weiter geschrieben wird.
            try? copyIntactFiles(to: "sicherung-\(stamp)")
            for slot in damaged {
                let url = Self.folder.appendingPathComponent(slot.file)
                do { try FileManager.default.moveItem(at: url, to: url.appendingPathExtension("defekt-\(stamp)")) }
                catch { unread.insert(slot.file) }         // Beiseitelegen misslungen: dann eben nie überschreiben.
            }
        }
        throw LoadProblem(collections: collections, damaged: damaged.map(\.title), locked: locked.map(\.title))
    }

    func save(_ collections: UserCollections) async throws {
        try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true,
                                                attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
        var blocked: [String] = []
        var failure: Error?
        for slot in slots {
            do {
                let data = try slot.encode(collections)
                guard written[slot.file] != data else { continue }
                guard !unread.contains(slot.file) else { blocked.append(slot.title); continue }
                try data.write(to: Self.folder.appendingPathComponent(slot.file), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
                written[slot.file] = data
            } catch { failure = failure ?? error }         // Die übrigen Sammlungen trotzdem sichern.
        }
        if let failure { throw failure }
        if !blocked.isEmpty { throw SaveProblem.notRead(blocked) }
    }

    /// Löscht alle eigenen Einträge samt Sicherungen, den Stand für Widgets und Uhr und geplante Erinnerungen.
    func erase() async throws {
        if FileManager.default.fileExists(atPath: Self.folder.path) { try FileManager.default.removeItem(at: Self.folder) }
        written = [:]; unread = []
        await SnapshotPublisher.clear()
        await PhoneLink.shared.forgetPending()
        await Reminders.cancelAll()
    }

    /// Eigene und zuletzt benutzte Lebensmittel für die Suche.
    static func storedFoods() -> [Food] {
        (try? Data(contentsOf: folder.appendingPathComponent(foodsFile + ".json"))).flatMap { try? JSONDecoder().decode([Food].self, from: $0) } ?? []
    }

    private func copyIntactFiles(to name: String) throws {
        let target = Self.folder.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        for file in written.keys { try FileManager.default.copyItem(at: Self.folder.appendingPathComponent(file), to: target.appendingPathComponent(file)) }
    }

    private static func isMissing(_ error: Error) -> Bool {
        let code = (error as? CocoaError)?.code
        return code == .fileReadNoSuchFile || code == .fileNoSuchFile
    }

    private static func stamp() -> String {
        let c = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day, .hour, .minute, .second], from: Date())
        return String(format: "%04d-%02d-%02d-%02d%02d%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0, c.hour ?? 0, c.minute ?? 0, c.second ?? 0)
    }
}
