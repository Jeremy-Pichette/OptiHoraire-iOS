import UserNotifications

/// Shows a lesson reminder as a banner even while OptiHoraire is open;
/// without a delegate the system drops notifications for the app in front.
nonisolated final class ReminderPresenter: NSObject, UNUserNotificationCenterDelegate, Sendable {
    static let shared = ReminderPresenter()

    /// The notification center keeps its delegate weakly: `shared` holds it.
    static func install() {
        UNUserNotificationCenter.current().delegate = shared
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }
}
