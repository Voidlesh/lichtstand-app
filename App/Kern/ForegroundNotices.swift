import UserNotifications

/// Zeigt Mitteilungen auch, wenn Lichtstand offen ist. Das Ende der Satzpause meldet ein sichtbares Training selbst.
final class ForegroundNotices: NSObject, UNUserNotificationCenterDelegate, Sendable {
    static let shared = ForegroundNotices()

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        let isRest = notification.request.identifier == KraftMitteilung.identifier
        let isVisible = await MainActor.run { KraftMitteilung.isTrainingVisible }
        return isRest && isVisible ? [] : [.banner, .sound]
    }
}
