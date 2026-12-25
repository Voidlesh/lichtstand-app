import Foundation
import LichtstandKit
import OSLog
import WidgetKit

/// Gibt den aktuellen Stand an Widgets und Uhr weiter.
@MainActor
enum SnapshotPublisher {
    private static var last: Snapshot?
    private static let log = Logger(subsystem: "Lichtstand", category: "Snapshot")

    /// Braucht den Beleg aus `RecordCache`: Ohne geladene Messwerte gibt es nichts zu veröffentlichen.
    static func publish(_ snapshot: Snapshot, from _: RecordCache.Loaded, routines: [Routine], exercises: [Exercise], maxHeartRate: Double) {
        handOver(snapshot, routines: routines, exercises: exercises, maxHeartRate: maxHeartRate)
    }

    private static func handOver(_ snapshot: Snapshot, routines: [Routine], exercises: [Exercise], maxHeartRate: Double) {
        let previous = last ?? SharedContainer.loadSnapshot()
        do {
            try SharedContainer.saveSnapshot(snapshot)
            last = snapshot
            if previous.map(withoutTime) != withoutTime(snapshot) { WidgetCenter.shared.reloadAllTimelines() }
        } catch { log.error("Stand für Widgets nicht gesichert: \(error.localizedDescription, privacy: .public)") }
        PhoneLink.shared.send(snapshot: snapshot, routines: routines, exercises: exercises, maxHeartRate: maxHeartRate)
    }

    /// Nach dem Löschen aller Daten: Widgets und Uhr zeigen wieder „keine Daten“.
    static func clear() {
        handOver(Snapshot(day: .today), routines: [], exercises: [], maxHeartRate: HeartZones.estimatedMaximum(age: nil))
    }

    /// Beispielwerte dürfen nicht stehen bleiben, wenn nach dem Ausschalten das Laden scheitert. Eigene Werte bleiben.
    static func clearSample() { if (last ?? SharedContainer.loadSnapshot())?.isDemo == true { clear() } }

    /// Die Uhrzeit allein ist keine Änderung; das Kontingent für Widget-Aktualisierungen ist begrenzt.
    private static func withoutTime(_ snapshot: Snapshot) -> Snapshot {
        var copy = snapshot; copy.updated = .distantPast; return copy
    }
}
