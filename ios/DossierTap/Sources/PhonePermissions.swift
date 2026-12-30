import ActivityKit
import SwiftUI
import UIKit
import UserNotifications

/// What the iPhone's own Settings keep Dossier from doing. Refused when iOS asked, or turned off there later, a switch in
/// Dossier stayed on with nothing coming of it and nothing said why. Location says so on its own card (`PlaceSwitchCard`).
@MainActor @Observable final class PhonePermissions {
    static let shared = PhonePermissions()

    private(set) var notificationsOff = false
    private(set) var activitiesOff = false
    /// Off the main thread: iOS can take its time to answer either.
    @ObservationIgnored private let queue = DispatchQueue(label: "dossier.permissions", qos: .userInitiated)

    private init() {}

    func look() {
        queue.async {
            let activities = !ActivityAuthorizationInfo().areActivitiesEnabled
            UNUserNotificationCenter.current().getNotificationSettings { settings in
                let notifications = settings.authorizationStatus == .denied
                Task { @MainActor in PhonePermissions.shared.found(notifications: notifications, activities: activities) }
            }
        }
    }

    private func found(notifications: Bool, activities: Bool) {
        if notificationsOff != notifications { notificationsOff = notifications }
        if activitiesOff != activities { activitiesOff = activities }
    }
}

/// Why something that is on in Dossier doesn't come, with the way to the iPhone's Settings. Nothing while it is allowed.
/// Looked up as it appears and each time the app is opened, so it goes once the user has been there.
struct PhoneOffNote: View {
    enum About { case notifications, activities }
    let about: About
    /// A line above it, under a switch on the same card.
    var divided = false
    private var phone: PhonePermissions { .shared }

    private var isOff: Bool { about == .notifications ? phone.notificationsOff : phone.activitiesOff }
    private var text: String {
        about == .notifications
            ? "Dossier may not send notifications. Allow them in the iPhone\u{2019}s Settings."
            : "Dossier may not show Live Activities. Allow them in the iPhone\u{2019}s Settings."
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if isOff {
                VStack(alignment: .leading, spacing: 0) {
                    if divided { Divider() }
                    PermissionNote(text)
                }
                .transition(Theme.unfold)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(Theme.spring, value: isOff)
        .onAppear { phone.look() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in phone.look() }
    }
}

/// What the iPhone's Settings keep from working, and the button that goes there.
struct PermissionNote: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(text)
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
            PhoneSettingsButton()
        }
        .padding(.vertical, 12)
    }
}
