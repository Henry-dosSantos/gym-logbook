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
        #if DEBUG
        // Simulator screenshots (tools/WatchQA): WATCH_QA names a made-up state to draw, with no phone attached.
        if let name = ProcessInfo.processInfo.environment["WATCH_QA"] {
            state = .sample(name)
            reachable = !name.contains("nophone")
            return
        }
        #endif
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

#if DEBUG
private extension WatchState {
    /// Made-up states for simulator screenshots, comma separated: "both,long", "rest", "idle".
    static func sample(_ name: String) -> WatchState {
        var s = WatchState(active: true, exercise: "Bench Press", setNumber: 3, targetSets: 4, weight: "185",
                           unit: "lb", reps: 8, failure: false, restEnd: nil, restTotal: 0, needsWeight: false,
                           cardio: false)
        for part in name.split(separator: ",") {
            switch part {
            case "idle": s = .idle
            case "both": s.layout = WatchLayout.both
            case "rest":
                s.restEnd = Date().addingTimeInterval(75)
                s.restTotal = 90
            case "long":
                s.exercise = "Single Arm Cable Lateral Raises"
                s.weight = "112.5"
                s.unit = "lb each"
                s.reps = 12
                s.setNumber = 10
                s.targetSets = 12
            case "noweight":
                s.weight = "\u{2013}"
                s.unit = "lb"
                s.needsWeight = true
            case "failure": s.failure = true
            case "max":
                s.weight = "Max"
                s.unit = ""
            case "cardio":
                s.cardio = true
                s.exercise = "Treadmill walk"
            default: break
            }
        }
        return s
    }
}
#endif
