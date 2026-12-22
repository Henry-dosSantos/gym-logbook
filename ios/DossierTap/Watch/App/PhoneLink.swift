import Foundation
import UserNotifications
import WatchConnectivity
import WatchKit

/// The watch side of the link to the phone. Holds the latest `WatchState` the phone sent and sends taps back.
@MainActor
final class PhoneLink: NSObject, ObservableObject {
    static let shared = PhoneLink()

    @Published private(set) var state: WatchState = .idle
    /// The phone answered the last tap or push. False shows "Open Dossier on your iPhone".
    @Published private(set) var reachable = true
    /// A Log set tap is on its way to the phone. The button waits, so a double tap is one set.
    @Published private(set) var logging = false
    /// When the phone made `state` (seconds since 1970).
    private var stamp = 0.0
    private var logTap = 0
    private var restTapped = Date.distantPast
    /// A workout state older than this is from another day, not from the workout going on now.
    private static let tooOld: TimeInterval = 8 * 3600

    func start() {
        #if DEBUG
        // Simulator screenshots (tools/WatchQA): WATCH_QA names a made-up state to draw, with no phone attached.
        if let name = ProcessInfo.processInfo.environment["WATCH_QA"] {
            state = .sample(name)
            reachable = !name.contains("nophone")
            return
        }
        #endif
        UNUserNotificationCenter.current().delegate = self
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        session.delegate = self
        session.activate()
    }

    func send(_ command: WatchCommand) {
        let isLog = command == .log
        guard !isLog || !logging else { return }
        let session = WCSession.default
        guard session.activationState == .activated, session.isReachable else {
            if session.activationState == .activated { reachable = false }
            if isLog { WKInterfaceDevice.current().play(.failure) }
            return
        }
        var message: [String: Any] = [WatchKeys.command: command.rawValue]
        if isLog {
            message[WatchKeys.token] = state.token
            logging = true
            logTap += 1
            let tap = logTap
            // Never stuck waiting: the phone ignores a second tap for the same set, so trying again is safe.
            Task {
                try? await Task.sleep(for: .seconds(5))
                if self.logTap == tap { self.logging = false }
            }
        }
        session.sendMessage(message, replyHandler: { reply in
            let state = WatchState.decoded(reply[WatchKeys.state])
            let stamp = reply[WatchKeys.stamp] as? Double
            let logged = reply[WatchKeys.logged] as? Bool ?? false
            Task { @MainActor in
                self.reachable = true
                self.take(state, stamp: stamp)
                if isLog { self.logAnswered(logged) }
            }
        }, errorHandler: { _ in
            Task { @MainActor in
                self.reachable = WCSession.default.isReachable
                if isLog {
                    self.logAnswered(false)
                    // The set may have been logged and only the answer lost: show what the phone has.
                    self.send(.refresh)
                }
            }
        })
    }

    /// The wrist says what happened: the success tap only once the phone has the set, never for a tap that got lost.
    private func logAnswered(_ logged: Bool) {
        logging = false
        WKInterfaceDevice.current().play(logged ? .success : .failure)
    }

    /// The rest is over: one tap on the wrist, whichever of the app's own timer and the iPhone's notification is first.
    func tapRestOver() {
        guard Date().timeIntervalSince(restTapped) > 5 else { return }
        restTapped = Date()
        WKInterfaceDevice.current().play(.notification)
    }

    /// The app came on screen: drop a workout left from another day, and ask the phone for now.
    func woke() {
        if state.active, stamp > 0, Date().timeIntervalSince1970 - stamp > Self.tooOld { state = .idle }
        // Not in reach yet (the link takes a moment to come up): sessionReachabilityDidChange asks instead.
        let session = WCSession.default
        if session.activationState == .activated, session.isReachable { send(.refresh) }
    }

    fileprivate func take(_ state: WatchState?, stamp: Double?) {
        guard let state else { return }
        let made = stamp ?? Date().timeIntervalSince1970
        // The saved context can arrive after a message sent later. More than a minute older means the phone's clock
        // was set back, so that one counts.
        if made < self.stamp, self.stamp - made < 60 { return }
        self.stamp = made
        self.state = state.active && Date().timeIntervalSince1970 - made > Self.tooOld ? .idle : state
    }
}

/// With the wrist down, this app stays the frontmost one for two minutes, longer than most rests, and watchOS hands it
/// the iPhone's "Rest done" instead of showing it. With nobody listening the end of a rest was silent.
extension PhoneLink: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        Task { @MainActor in self.tapRestOver() }
        completionHandler([])
    }
}

extension PhoneLink: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState,
                             error: Error?) {
        let context = session.receivedApplicationContext
        let saved = WatchState.decoded(context[WatchKeys.state])
        let stamp = context[WatchKeys.stamp] as? Double
        let reachable = session.isReachable
        Task { @MainActor in
            self.take(saved, stamp: stamp)
            self.reachable = reachable
            // The context can be old if the phone changed while the watch app was closed: ask for now.
            self.send(.refresh)
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        let state = WatchState.decoded(applicationContext[WatchKeys.state])
        let stamp = applicationContext[WatchKeys.stamp] as? Double
        Task { @MainActor in self.take(state, stamp: stamp) }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        let state = WatchState.decoded(message[WatchKeys.state])
        let stamp = message[WatchKeys.stamp] as? Double
        Task { @MainActor in
            self.reachable = true
            self.take(state, stamp: stamp)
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
                           unit: "lb", reps: "8", failure: false, restEnd: nil, restTotal: 0, needsWeight: false,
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
                s.reps = "12"
                s.setNumber = 10
                s.targetSets = 12
            case "noweight":
                s.weight = "\u{2013}"
                s.unit = "lb"
                s.needsWeight = true
            case "failure": s.failure = true
            case "half": s.reps = "8.5"
            case "warmup":
                s.warmup = 2
                s.weight = "135"
                s.reps = "5"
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
