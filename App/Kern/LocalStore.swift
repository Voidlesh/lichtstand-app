import Foundation
import LichtstandKit

/// Sichert die eigenen Einträge, eine JSON-Datei je Sammlung in der App Group.
/// Als Actor laufen Speicherungen nacheinander; geschrieben wird nur, was sich geändert hat.
actor LocalStore {
    /// Mindestens eine Sammlung war nicht lesbar. `collections` enthält alle übrigen, damit nichts davon verloren geht.
    struct LoadProblem: LocalizedError {
        var collections: UserCollections
        var damaged: [String], locked: [String], deleted: [String]
        var errorDescription: String? {
            var parts: [String] = []
            if !damaged.isEmpty { parts.append("Beschädigt: \(LocalStore.listed(damaged)). Die alte Datei bleibt aufgehoben.") }
            if !deleted.isEmpty { parts.append("Beschädigt und deshalb gelöscht: \(LocalStore.listed(deleted)).") }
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

    private static var folder: URL { SharedContainer.directory.appendingPathComponent("eigene-daten", isDirectory: true) }

    private let slots = UserCollections.files
    /// Zuletzt gelesener oder geschriebener Inhalt je Datei.
    private var written: [String: Data] = [:]
    /// Stempel dazu, wo eine Sammlung einen hat. Ist er gleich, spart das Sichern das Verschlüsseln.
    private var stamps: [String: UUID] = [:]
    /// Dateien, die da sind, aber nicht gelesen werden konnten. Sie werden nie überschrieben.
    private var unread: Set<String> = []
    /// Nummer der letzten Speicherung oder Löschung. Was davor beauftragt wurde und später ankommt, ist überholt.
    private var latest = 0

    init() {}

    func load() async throws -> UserCollections {
        var collections = UserCollections(), damaged: [CollectionFile] = [], locked: [CollectionFile] = []
        written = [:]; unread = []; stamps = [:]
        for slot in slots {
            let url = Self.folder.appendingPathComponent(slot.file)
            let data: Data
            do { data = try Data(contentsOf: url) } catch {
                if Self.isMissing(error) { continue }      // noch nie gespeichert
                locked.append(slot); unread.insert(slot.file); continue
            }
            do { try slot.decode(data, &collections); written[slot.file] = data; stamps[slot.file] = slot.stamp(collections) } catch { damaged.append(slot) }
        }
        guard !damaged.isEmpty || !locked.isEmpty else { return collections }

        if !damaged.isEmpty {
            let stamp = Self.stamp()
            // Vollständige Kopie, bevor irgendetwas weiter geschrieben wird.
            try? copyIntactFiles(to: "sicherung-\(stamp)")
            for slot in damaged {
                let url = Self.folder.appendingPathComponent(slot.file)
                // Vertrauliches hebt niemand auf, auch nicht unlesbar.
                if slot.isConfidential { do { try FileManager.default.removeItem(at: url) } catch { unread.insert(slot.file) }; continue }
                do { try FileManager.default.moveItem(at: url, to: url.appendingPathExtension("defekt-\(stamp)")) }
                catch { unread.insert(slot.file) }         // Beiseitelegen misslungen: dann eben nie überschreiben.
            }
        }
        throw LoadProblem(collections: collections, damaged: damaged.filter { !$0.isConfidential }.map(\.title), locked: locked.map(\.title),
                          deleted: damaged.filter(\.isConfidential).map(\.title))
    }

    /// Sichert die eigenen Daten, nie die Beispieldaten.
    func save(_ data: UserData, number: Int) async throws {
        guard number > latest else { return }
        latest = number
        let collections = data.own
        try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true,
                                                attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
        var blocked: [String] = []
        var failure: Error?
        for slot in slots {
            let stamp = slot.stamp(collections)
            if let stamp, stamps[slot.file] == stamp { continue }
            do {
                let data = try slot.encode(collections)
                guard written[slot.file] != data else { stamps[slot.file] = stamp; continue }
                guard !unread.contains(slot.file) else { blocked.append(slot.title); continue }
                try data.write(to: Self.folder.appendingPathComponent(slot.file), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
                written[slot.file] = data; stamps[slot.file] = stamp
            } catch { failure = failure ?? error }         // Die übrigen Sammlungen trotzdem sichern.
        }
        if let failure { throw failure }
        if !blocked.isEmpty { throw SaveProblem.notRead(blocked) }
    }

    /// Löscht alle eigenen Einträge samt Sicherungen, Zustimmungen und Merker, den Stand für Widgets und Uhr und geplante Erinnerungen.
    func erase(number: Int) async throws {
        latest = max(latest, number)
        if FileManager.default.fileExists(atPath: Self.folder.path) { try FileManager.default.removeItem(at: Self.folder) }
        written = [:]; unread = []; stamps = [:]
        if let app = Bundle.main.bundleIdentifier { UserDefaults.standard.removePersistentDomain(forName: app) }
        // Der Wecker zuletzt: Er hängt als Einziges an einem Dienst von iOS, der vielleicht nicht antwortet.
        await Wecker.shared.eraseAll {
            PhoneLink.shared.forget()
            SnapshotPublisher.clear()
            PhoneLink.shared.forgetPending()
            Reminders.cancelAll()
        }
    }

    /// Eigene und zuletzt benutzte Lebensmittel für die Suche.
    static func storedFoods() -> [Food] {
        (try? Data(contentsOf: folder.appendingPathComponent(UserCollections.foodsFile + ".json"))).flatMap { try? JSONDecoder().decode([Food].self, from: $0) } ?? []
    }

    private func copyIntactFiles(to name: String) throws {
        let target = Self.folder.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        let confidential = Set(slots.filter(\.isConfidential).map(\.file))
        for file in written.keys where !confidential.contains(file) { try FileManager.default.copyItem(at: Self.folder.appendingPathComponent(file), to: target.appendingPathComponent(file)) }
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
