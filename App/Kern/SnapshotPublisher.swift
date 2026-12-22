import Foundation
import LichtstandKit
import OSLog
import WidgetKit

/// Gibt den aktuellen Stand an Widgets und Uhr weiter.
@MainActor
enum SnapshotPublisher {
    private static var last: Snapshot?
    private static let log = Logger(subsystem: "Lichtstand", category: "Snapshot")

    static func publish(_ snapshot: Snapshot, routines: [Routine], profile: UserProfile, exercises: [Exercise]) {
        let previous = last ?? SharedContainer.loadSnapshot()
        do {
            try SharedContainer.saveSnapshot(snapshot)
            last = snapshot
            if previous.map(withoutTime) != withoutTime(snapshot) { WidgetCenter.shared.reloadAllTimelines() }
        } catch { log.error("Stand für Widgets nicht gesichert: \(error.localizedDescription, privacy: .public)") }
        PhoneLink.shared.send(snapshot: snapshot, routines: routines, exercises: exercises, maxHeartRate: maxHeartRate(profile))
    }

    /// Nach dem Löschen aller Daten: Widgets und Uhr zeigen wieder „keine Daten“.
    static func clear() {
        publish(Snapshot(day: .today), routines: [], profile: UserProfile(), exercises: [])
    }

    /// Die Uhrzeit allein ist keine Änderung; das Kontingent für Widget-Aktualisierungen ist begrenzt.
    private static func withoutTime(_ snapshot: Snapshot) -> Snapshot {
        var copy = snapshot; copy.updated = .distantPast; return copy
    }

    /// Eigener Wert, sonst wie im Rechenkern nach Alter (Tanaka: 208 − 0,7 × Alter, ohne Angabe 30 Jahre).
    private static func maxHeartRate(_ profile: UserProfile) -> Double {
        profile.maxHeartRateOverride ?? 208 - 0.7 * min(max(profile.age() ?? 30, 10), 100)
    }
}
