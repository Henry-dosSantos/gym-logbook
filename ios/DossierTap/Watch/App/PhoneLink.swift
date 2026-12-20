import Foundation
import WatchConnectivity

/// The watch side of the link to the phone. Holds the latest `WatchState` the phone sent and sends taps back.
@MainActor
final class PhoneLink: NSObject, ObservableObject {
    static let shared = PhoneLink()

    @Published private(set) var state: WatchState = .idle
    /// The phone answered the last tap or push. False shows "Open Dossier on your iPhone".
    @Published private(set) var reachable = true

    func start() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        session.delegate = self
        session.activate()
    }

    func send(_ command: WatchCommand) {
        let session = WCSession.default
        guard session.activationState == .activated else { return }
        guard session.isReachable else {
            reachable = false
            return
        }
        session.sendMessage([WatchKeys.command: command.rawValue], replyHandler: { reply in
            let state = WatchState.decoded(reply[WatchKeys.state])
            Task { @MainActor in
                self.reachable = true
                if let state { self.state = state }
            }
        }, errorHandler: { _ in
            Task { @MainActor in self.reachable = WCSession.default.isReachable }
        })
    }

    fileprivate func take(_ state: WatchState?) {
        guard let state else { return }
        self.state = state
    }
}

extension PhoneLink: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState,
                             error: Error?) {
        let saved = WatchState.decoded(session.receivedApplicationContext[WatchKeys.state])
        let reachable = session.isReachable
        Task { @MainActor in
            self.take(saved)
            self.reachable = reachable
            // The context can be old if the phone changed while the watch app was closed: ask for now.
            self.send(.refresh)
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        let state = WatchState.decoded(applicationContext[WatchKeys.state])
        Task { @MainActor in self.take(state) }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        let state = WatchState.decoded(message[WatchKeys.state])
        Task { @MainActor in
            self.reachable = true
            self.take(state)
        }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        let reachable = session.isReachable
        Task { @MainActor in
            self.reachable = reachable
            if reachable { self.send(.refresh) }
        }
    }
}
