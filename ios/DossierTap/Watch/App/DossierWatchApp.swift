import SwiftUI

/// The Apple Watch app: the rest timer, then the set with big − and + buttons. The phone keeps the log.
@main
struct DossierWatchApp: App {
    init() { PhoneLink.shared.start() }

    var body: some Scene {
        WindowGroup {
            #if DEBUG
            if ProcessInfo.processInfo.environment["WATCH_QA"]?.contains("face") == true { FaceSamples() } else { WatchRoot() }
            #else
            WatchRoot()
            #endif
        }
        // The phone sent something for the watch face while the app was closed.
        .backgroundTask(.watchConnectivity) { await PhoneLink.shared.takeInBackground() }
    }
}
