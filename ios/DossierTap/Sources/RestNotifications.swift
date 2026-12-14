import Combine
import Foundation
import UserNotifications

/// One local notification for the end of a rest, so the phone buzzes with the screen off. AppModel never touches
/// this; `observe(_:)` schedules and cancels it whenever `restEnds` changes. That runs through Combine rather than a
/// view's onChange, so a rest started or stretched from the Live Activity (app in the background) is covered too.
@MainActor
enum RestNotifications {
    private static let identifier = "dossier.rest"
    private static var watching: AnyCancellable?

    /// Idempotent. Follows the rest's end, and the Settings switch for these notifications.
    static func observe(_ model: AppModel) {
        guard watching == nil else { return }
        watching = model.$restEnds
            .combineLatest(model.$prefs.map(\.restNotify).removeDuplicates())
            .sink { [weak model] end, notify in
                guard let model else { return }
                if notify, let end, end.timeIntervalSinceNow > 1 {
                    schedule(at: end, body: "Rest done \u{00B7} " + (model.restNextText ?? "next set"))
                } else {
                    cancel()
                }
            }
    }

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
