import Combine
import Foundation
import UIKit
import UserNotifications

/// One local notification for the end of a rest, so the phone buzzes with the screen off. AppModel never touches
/// this; `observe(_:)` schedules and cancels it whenever `restEnds` changes. That runs through Combine rather than a
/// view's onChange, so a rest started or stretched from the Live Activity (app in the background) is covered too.
@MainActor
enum RestNotifications {
    private nonisolated static let identifier = "dossier.rest"
    /// Every call to iOS's notification service goes through here, in order and off the main thread. Such a call can
    /// wait for the service to answer. Made on the main thread at launch, it held the screen black for as long as the
    /// service took: 48 seconds in a simulator that had just started.
    private static let service = DispatchQueue(label: "dossier.notifications", qos: .userInitiated)
    private static var watching: AnyCancellable?
    private static var watchingText: AnyCancellable?
    /// The end and text of the notification that is waiting, nil when none is.
    private static var pending: (end: Date, body: String)?

    /// Idempotent. Follows the rest's end, and the Settings switch for these notifications.
    static func observe(_ model: AppModel) {
        guard watching == nil, !model.isSample else { return }
        watching = model.$restEnds
            .combineLatest(model.$prefs.map(\.restNotify).removeDuplicates())
            .sink { [weak model] end, notify in
                guard let model else { return }
                if notify, let end, end.timeIntervalSinceNow > 1 {
                    let body = text(model)
                    pending = (end, body)
                    schedule(at: end, body: body)
                } else if notify, end == nil, let due = pending?.end, due.timeIntervalSinceNow <= 0,
                          UIApplication.shared.applicationState != .active {
                    // The rest ran out by itself with the phone locked: this is the moment the notification is for.
                    // Cancelling it here could beat it, or take it off the Lock Screen as it arrived.
                    pending = nil
                } else {
                    pending = nil
                    cancel()
                }
            }
        // The next set can change during the rest (another exercise, other numbers): the text follows.
        watchingText = model.objectWillChange
            .debounce(for: .milliseconds(400), scheduler: DispatchQueue.main)
            .sink { [weak model] _ in
                guard let model, let waiting = pending, waiting.end.timeIntervalSinceNow > 1.5 else { return }
                let body = text(model)
                guard body != waiting.body else { return }
                pending = (waiting.end, body)
                schedule(at: waiting.end, body: body)
            }
    }

    private static func text(_ model: AppModel) -> String {
        "Rest done \u{00B7} " + (model.restNextText ?? "next set")
    }

    /// The app is on screen: "Rest done" on the Lock Screen has done its job. A workout whose sets were all logged on
    /// the watch has not asked for notifications yet, so it asks now (iOS shows the question once, ever).
    static func appOpened(_ model: AppModel) {
        service.async {
            UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [identifier])
        }
        guard model.sessionActive, model.today.setCount > 0, model.prefs.restTimer, model.prefs.restNotify else { return }
        // After the launch intro: iOS's question makes the app inactive, and the intro waits, black, for active.
        LaunchGate.afterIntro { requestPermission() }
    }

    /// Asked when the rest timer is switched on.
    static func requestPermission() {
        service.async {
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { allowed, _ in
                guard allowed else { return }
                // iOS drops a notification handed over before its question is answered: the very first rest, whose set
                // brought the question up, ended without a sound. Hand that rest over again.
                Task { @MainActor in
                    guard let waiting = pending, waiting.end.timeIntervalSinceNow > 1 else { return }
                    schedule(at: waiting.end, body: waiting.body)
                }
            }
        }
    }

    /// Replaces any pending rest notification (same identifier) with one at `date`.
    static func schedule(at date: Date, body: String) {
        guard date.timeIntervalSinceNow >= 1 else {
            cancel()
            return
        }
        service.async {
            let content = UNMutableNotificationContent()
            content.title = "Dossier"
            content.body = body
            content.sound = .default
            // Counted from here, so a wait for the service does not move the end of the rest.
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, date.timeIntervalSinceNow), repeats: false)
            let request = UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)
            UNUserNotificationCenter.current().add(request)
        }
    }

    static func cancel() {
        service.async {
            let center = UNUserNotificationCenter.current()
            center.removePendingNotificationRequests(withIdentifiers: [identifier])
            center.removeDeliveredNotifications(withIdentifiers: [identifier])
        }
    }
}
