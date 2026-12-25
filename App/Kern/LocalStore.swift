import Foundation
import LichtstandKit

/// Sichert die eigenen Einträge in der App Group. Als Actor laufen Speicherungen nacheinander, Lesen und Schreiben selbst macht `FileStore`.
actor LocalStore {
    private static var folder: URL { SharedContainer.directory.appendingPathComponent("eigene-daten", isDirectory: true) }

    private var files = FileStore(folder: LocalStore.folder, confidentialFolder: SharedContainer.directory.appendingPathComponent("vertraulich", isDirectory: true))
    /// Nummer der letzten Speicherung oder Löschung. Was davor beauftragt wurde und später ankommt, ist überholt.
    private var latest = 0

    init() {}

    func load() async throws -> (UserCollections, PlanReading) { (try files.load(), files.plans) }

    #if DEBUG
    /// Für den Bedientest: beschädigt die Plandatei, bevor sie gelesen wird.
    func breakPlans() { try? Data("kaputt".utf8).write(to: Self.folder.appendingPathComponent("plaene.json")) }
    #endif

    /// Sichert die eigenen Daten, nie die Beispieldaten.
    func save(_ data: UserData, number: Int) async throws {
        guard number > latest else { return }
        latest = number
        try files.save(data)
    }

    /// Nach dem Löschen eines Gesprächs oder einer gemerkten Zeile: auch die alten Kopien davon.
    func removeCopies(of keys: Set<String>) throws { try files.removeCopies(of: keys) }

    /// Löscht alle eigenen Einträge samt Sicherungen, Zustimmungen und Merker, den Stand für Widgets und Uhr und geplante Erinnerungen.
    func erase(number: Int) async throws {
        latest = max(latest, number)
        try files.erase()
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
}
