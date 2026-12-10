import Foundation
import UserNotifications

/// One local notification for the end of a rest, so the phone buzzes with the screen off. AppModel never touches
/// this; the view layer schedules and cancels it when `restEnds` changes.
enum RestNotifications {
    private static let identifier = "dossier.rest"

    /// Asked when the rest timer is switched on.
    static func requestPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    /// Replaces any pending rest notification (same identifier) with one at `date`.
    static func schedule(at date: Date, body: String) {
        let seconds = date.timeIntervalSinceNow
        guard seconds >= 1 else {
            cancel()
            return
        }
        let content = UNMutableNotificationContent()
        content.title = "Dossier"
        content.body = body
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: seconds, repeats: false)
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)
        UNUserNotificationCenter.current().add(request)
    }

    static func cancel() {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [identifier])
        center.removeDeliveredNotifications(withIdentifiers: [identifier])
    }
}
