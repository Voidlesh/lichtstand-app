import Observation
import UserNotifications

/// Wohin ein Tipp auf eine Mitteilung führt. Er kann ankommen, bevor es die erste Ansicht gibt.
@MainActor @Observable
final class Mitteilungsziel {
    static let shared = Mitteilungsziel()
    var opensChanges = false
}

/// Zeigt Mitteilungen auch, wenn Lichtstand offen ist. Das Ende der Satzpause meldet ein sichtbares Training selbst.
final class ForegroundNotices: NSObject, UNUserNotificationCenterDelegate, Sendable {
    static let shared = ForegroundNotices()

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        let isRest = notification.request.identifier == KraftMitteilung.identifier
        let isVisible = await MainActor.run { KraftMitteilung.isTrainingVisible }
        return isRest && isVisible ? [] : [.banner, .sound]
    }

    /// Ein Tipp auf „Eine Änderung wartet auf dich“ führt gleich dorthin.
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard response.notification.request.identifier == Reminders.ownAI else { return }
        await MainActor.run { Mitteilungsziel.shared.opensChanges = true }
    }
}
