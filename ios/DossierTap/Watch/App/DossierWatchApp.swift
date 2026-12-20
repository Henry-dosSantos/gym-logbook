import SwiftUI

/// The Apple Watch app: the rest timer, then the set with big − and + buttons. The phone keeps the log.
@main
struct DossierWatchApp: App {
    init() { PhoneLink.shared.start() }

    var body: some Scene {
        WindowGroup {
            WatchRoot()
        }
    }
}
