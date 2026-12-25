import LichtstandKit
import Observation
import UserNotifications

/// Wohin ein Tipp auf eine Mitteilung führt. Er kann ankommen, bevor es die erste Ansicht gibt.
@MainActor @Observable
final class Mitteilungsziel {
    static let shared = Mitteilungsziel()
    var opensChanges = false
    var checkIn: CheckInNotice.Target?
}

/// Zeigt Mitteilungen auch, wenn Lichtstand offen ist. Das Ende der Satzpause meldet ein sichtbares Training selbst.
final class ForegroundNotices: NSObject, UNUserNotificationCenterDelegate, Sendable {
    static let shared = ForegroundNotices()

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        let isRest = notification.request.identifier == KraftMitteilung.identifier
        let isVisible = await MainActor.run { KraftMitteilung.isTrainingVisible }
        return isRest && isVisible ? [] : [.banner, .sound]
    }

    /// Ein Tipp auf „Eine Änderung wartet auf dich“ führt gleich dorthin. Nicht als `async`: Dann käme die Rückmeldung an iOS neben dem Hauptthread an, und die App stürzt ab.
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler done: @escaping () -> Void) {
        if response.notification.request.identifier == Reminders.ownAI { Task { @MainActor in Mitteilungsziel.shared.opensChanges = true } }
        if let target = CheckInNotice.Target(id: response.notification.request.identifier) { Task { @MainActor in Mitteilungsziel.shared.checkIn = target } }
        done()
    }
}
