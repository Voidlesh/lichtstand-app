import Foundation

/// Liest und schreibt die eigenen Einträge, eine JSON-Datei je Sammlung. Vertrauliche liegen in einem eigenen Ordner, der als Ganzes nicht in die
/// Gerätesicherung kommt: Ein Merkmal an der Datei ginge bei jedem Schreiben verloren.
public struct FileStore: Sendable {
    /// Mindestens eine Sammlung war nicht lesbar. `collections` enthält alle übrigen, damit nichts davon verloren geht.
    public struct LoadProblem: LocalizedError {
        public let collections: UserCollections
        public let damaged: [String], locked: [String], deleted: [String]
        /// Beim Löschen wovon alte Kopien mit verschwinden.
        let clearing: [String]
        public let plans: PlanReading
        public var errorDescription: String? {
            var parts: [String] = []
            if !damaged.isEmpty { parts.append("Beschädigt: \(listed(damaged)). Die alte Datei bleibt aufgehoben.") }
            if !clearing.isEmpty { parts.append("Löschst du später \(clearing.joined(separator: " oder ")), verschwindet auch die alte Kopie davon.") }
            if !deleted.isEmpty { parts.append("Beschädigt und deshalb gelöscht: \(listed(deleted)).") }
            if !locked.isEmpty { parts.append("Gerade nicht lesbar: \(listed(locked)). Das wird nicht überschrieben. Schließe die App und öffne sie erneut.") }
            return parts.joined(separator: " ")
        }
    }

    public enum SaveProblem: LocalizedError {
        case notRead([String]), notExcluded
        public var errorDescription: String? {
            switch self {
            case .notRead(let names): "Beim Start nicht lesbar und deshalb nicht überschrieben: \(listed(names)). Schließe die App und öffne sie erneut."
            case .notExcluded: "Vertrauliche Gespräche ließen sich nicht von der Gerätesicherung ausnehmen und sind deshalb nicht gespeichert."
            }
        }
    }

    public let folder: URL, confidentialFolder: URL
    /// Zuletzt gelesener oder geschriebener Inhalt je Datei.
    private var written: [String: Data] = [:]
    /// Stempel dazu, wo eine Sammlung einen hat. Ist er gleich, spart das Sichern das Verschlüsseln.
    private var stamps: [String: UUID] = [:]
    /// Dateien, die da sind, aber nicht gelesen werden konnten. Sie werden nie überschrieben.
    private var unread: Set<String> = []
    /// Dateien, aus denen beim Lesen etwas wegfiel. Vor dem ersten Überschreiben entsteht davon eine Kopie.
    private var shortened: Set<String> = []
    /// Ob beim letzten Lesen alle Trainingspläne da waren.
    public private(set) var plans = PlanReading.none

    public init(folder: URL, confidentialFolder: URL) { self.folder = folder; self.confidentialFolder = confidentialFolder }

    /// Liegt da, solange Trainingspläne durch eine beschädigte Datei fehlen.
    private var planLoss: URL { folder.appendingPathComponent("plaene.fehlen") }
    private func url(_ slot: CollectionFile) -> URL { (slot.isConfidential ? confidentialFolder : folder).appendingPathComponent(slot.file) }

    public mutating func load(now: Date = Date()) throws -> UserCollections {
        var collections = UserCollections(), damaged: [CollectionFile] = [], locked: [CollectionFile] = []
        written = [:]; unread = []; stamps = [:]; shortened = []
        for slot in UserCollections.files {
            let data: Data
            do { data = try Data(contentsOf: url(slot)) } catch {
                if Self.isMissing(error) { continue }      // noch nie gespeichert
                locked.append(slot); unread.insert(slot.file); continue
            }
            do {
                // Vertrauliches hebt niemand auf, auch nicht als Kopie.
                if try !slot.decode(data, &collections), !slot.isConfidential { shortened.insert(slot.file) }
                written[slot.file] = data; stamps[slot.file] = slot.stamp(collections)
            } catch { damaged.append(slot) }
        }
        collections.settle()
        // Vor dem Beiseitelegen vermerkt: Endet die App danach, läse der nächste Start sonst nur „keine Pläne“.
        let isDamaged = damaged.contains { $0.key == PlanReading.key }, losesPlans = isDamaged || shortened.contains(PlanReading.file)
        if losesPlans { do { try Data().write(to: planLoss, options: Self.options) } catch { if isDamaged { unread.insert(PlanReading.file) } } }
        plans = PlanReading(isRead: !locked.contains { $0.key == PlanReading.key }, isPartial: losesPlans || FileManager.default.fileExists(atPath: planLoss.path))
        guard !damaged.isEmpty || !locked.isEmpty else { return collections }

        if !damaged.isEmpty {
            let stamp = Self.stamp(now)
            // Vollständige Kopie, bevor irgendetwas weiter geschrieben wird.
            if (try? copy(UserCollections.files.filter { !$0.isConfidential && written[$0.file] != nil }, to: "sicherung-\(stamp)")) != nil { shortened = [] }
            for slot in damaged {
                // Vertrauliches hebt niemand auf, auch nicht unlesbar.
                if slot.isConfidential { do { try FileManager.default.removeItem(at: url(slot)) } catch { unread.insert(slot.file) }; continue }
                guard !unread.contains(slot.file) else { continue }
                do { try FileManager.default.moveItem(at: url(slot), to: url(slot).appendingPathExtension("defekt-\(stamp)")) }
                catch { unread.insert(slot.file) }         // Beiseitelegen misslungen: dann eben nie überschreiben.
            }
        }
        throw LoadProblem(collections: collections, damaged: damaged.filter { !$0.isConfidential }.map(\.title), locked: locked.map(\.title),
                          deleted: damaged.filter(\.isConfidential).map(\.title), clearing: Set(damaged.compactMap { Self.clearable[$0.key] }).sorted(), plans: plans)
    }

    /// Schreibt nur, was sich geändert hat. Eine leere Liste vertraulicher Gespräche heißt: Datei weg.
    public mutating func save(_ data: UserData, now: Date = Date()) throws {
        let collections = data.own
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: Self.attributes)
        var blocked: [String] = []
        var failure: Error?
        for slot in UserCollections.files {
            let stamp = slot.stamp(collections)
            if let stamp, stamps[slot.file] == stamp { continue }
            do {
                if slot.isConfidential, slot.isEmpty(collections) {
                    guard !unread.contains(slot.file) else { continue }
                    if FileManager.default.fileExists(atPath: url(slot).path) { try FileManager.default.removeItem(at: url(slot)) }
                    written[slot.file] = nil; stamps[slot.file] = stamp
                    continue
                }
                let data = try slot.encode(collections)
                guard written[slot.file] != data else { stamps[slot.file] = stamp; continue }
                guard !unread.contains(slot.file) else { blocked.append(slot.title); continue }
                if slot.isConfidential { try prepareConfidentialFolder() }
                // Misslingt die Kopie, bleibt die alte Datei stehen.
                if shortened.contains(slot.file) { try copy([slot], to: "sicherung-\(Self.stamp(now))"); shortened.remove(slot.file) }
                try data.write(to: url(slot), options: Self.options)
                written[slot.file] = data; stamps[slot.file] = stamp
            } catch { failure = failure ?? error }         // Die übrigen Sammlungen trotzdem sichern.
        }
        // Liegt wieder ein laufender Plan auf der Platte, zählt der alte Verlust nicht mehr.
        if failure == nil, collections.plans.contains(where: { $0.status == .active }), !unread.contains(PlanReading.file) { try? FileManager.default.removeItem(at: planLoss) }
        if let failure { throw failure }
        if !blocked.isEmpty { throw SaveProblem.notRead(blocked) }
    }

    /// Sammlungen, für die `removeCopies` aufgerufen wird, und was die Person dafür löscht.
    private static let clearable = ["conversations": "ein Gespräch", "memories": "Gemerktes", "changes": "Gemerktes"]

    /// Die Person hat etwas selbst gelöscht. Dann verschwinden auch die Kopien, die beim Lesen beschädigter oder nur zum Teil lesbarer
    /// Dateien entstanden sind, und es entsteht keine mehr. `keys`: Namen der Sammlungen in `UserCollections`.
    public mutating func removeCopies(of keys: Set<String>) throws {
        let names = Set(UserCollections.files.filter { keys.contains($0.key) }.map(\.file))
        shortened.subtract(names)
        guard FileManager.default.fileExists(atPath: folder.path) else { return }
        for entry in try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) {
            let name = entry.lastPathComponent
            if name.hasPrefix("sicherung-") {
                for file in names.map(entry.appendingPathComponent) where FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }
            } else if names.contains(where: { name.hasPrefix($0 + ".defekt-") }) { try FileManager.default.removeItem(at: entry) }
        }
    }

    public mutating func erase() throws {
        for folder in [folder, confidentialFolder] where FileManager.default.fileExists(atPath: folder.path) { try FileManager.default.removeItem(at: folder) }
        written = [:]; unread = []; stamps = [:]; shortened = []
    }

    private func copy(_ slots: [CollectionFile], to name: String) throws {
        let target = folder.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        for slot in slots {
            let copy = target.appendingPathComponent(slot.file)
            if !FileManager.default.fileExists(atPath: copy.path) { try FileManager.default.copyItem(at: url(slot), to: copy) }
        }
    }

    /// Bei jedem Schreiben: Fehlte das Merkmal, käme der Ordner still in die Sicherung.
    private func prepareConfidentialFolder() throws {
        try FileManager.default.createDirectory(at: confidentialFolder, withIntermediateDirectories: true, attributes: Self.attributes)
        #if canImport(Darwin)
        var folder = confidentialFolder, values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
        folder.removeAllCachedResourceValues()
        guard try folder.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true else { throw SaveProblem.notExcluded }
        #endif
    }

    #if os(iOS)
    private static let attributes: [FileAttributeKey: Any] = [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication]
    private static let options: Data.WritingOptions = [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
    #else
    private static let attributes: [FileAttributeKey: Any] = [:]
    private static let options: Data.WritingOptions = [.atomic]
    #endif

    /// Nur „gibt es nicht“ heißt leer. Alles andere, zum Beispiel ein gesperrtes iPhone, darf nie überschrieben werden.
    private static func isMissing(_ error: Error) -> Bool {
        let code = (error as? CocoaError)?.code
        return code == .fileReadNoSuchFile || code == .fileNoSuchFile
    }

    private static func stamp(_ now: Date) -> String {
        let c = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day, .hour, .minute, .second], from: now)
        return String(format: "%04d-%02d-%02d-%02d%02d%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0, c.hour ?? 0, c.minute ?? 0, c.second ?? 0)
    }
}

/// Wie weit sich die Trainingspläne beim Start lesen ließen. Entsteht nur in `FileStore`, damit niemand Vollständigkeit bloß behauptet.
public struct PlanReading: Sendable, Equatable {
    static let key = "plans", file = "plaene.json"
    let isRead: Bool, isPartial: Bool
    init(isRead: Bool, isPartial: Bool) { self.isRead = isRead; self.isPartial = isPartial }
    /// Noch nichts gelesen.
    public static let none = PlanReading(isRead: false, isPartial: false)
}

/// Die eigenen Trainingspläne samt der Auskunft, ob beim Start welche fehlten. Nur danach darf der Kalender Einträge entfernen: Eine leere Liste
/// aus einer beschädigten Datei heißt nicht, dass es keinen Plan gibt.
public struct OwnPlans: Sendable, Equatable {
    public let all: [TrainingPlan], isPartial: Bool
    init(_ all: [TrainingPlan], isPartial: Bool = false) { self.all = all; self.isPartial = isPartial }
}
public extension UserData {
    /// `nil`, solange die eigenen Pläne nicht zu sehen sind: mit Beispieldaten und vor dem Lesen.
    func ownPlans(_ reading: PlanReading) -> OwnPlans? { isDemo || !reading.isRead ? nil : OwnPlans(own.plans, isPartial: reading.isPartial) }
}

private func listed(_ names: [String]) -> String { names.formatted(.list(type: .and).locale(Locale(identifier: "de_DE"))) }
