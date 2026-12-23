import Combine
import DossierCore
import Foundation
import WatchConnectivity

/// The iPhone side of the Apple Watch app. The phone keeps the log; the watch shows the set being built and the
/// rest, and its taps come here as `WatchCommand`s. Each one runs through `LiveWorkoutController.run`, the path the
/// lock screen buttons use, so the phone, the Live Activity and the watch stay in step.
@MainActor
final class WatchLink: NSObject {
    static let shared = WatchLink()

    private var model: AppModel?
    private var cancellable: AnyCancellable?
    private var lastSent: WatchState?

    /// Idempotent. Called at launch next to the Live Activity.
    func attach(_ model: AppModel) {
        guard WCSession.isSupported(), self.model !== model, !model.isSample else { return }
        self.model = model
        let session = WCSession.default
        session.delegate = self
        session.activate()
        cancellable = model.objectWillChange
            .debounce(for: .milliseconds(80), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in
                Task { @MainActor in self?.push() }
            }
    }

    private var state: WatchState { model?.watchState ?? .idle }

    /// Sends the state when it changed. The application context keeps the latest for a watch that is asleep; a
    /// message reaches a watch app that is open right now, faster.
    func push(force: Bool = false) {
        guard model != nil else { return }
        let session = WCSession.default
        guard session.activationState == .activated, session.isPaired, session.isWatchAppInstalled else { return }
        let state = state
        guard force || state != lastSent else { return }
        lastSent = state
        let payload = state.payload()
        try? session.updateApplicationContext(payload)
        if session.isReachable {
            session.sendMessage(payload, replyHandler: nil, errorHandler: nil)
        }
    }

    /// Runs a tap. For Log set, true when a set was logged. `token` is the set the watch was showing.
    @discardableResult
    private func perform(_ command: WatchCommand, token: String?) async -> Bool {
        switch command {
        case .weightUp: await LiveWorkoutController.run(saves: false) { $0.weightUp() }
        case .weightDown: await LiveWorkoutController.run(saves: false) { $0.weightDown() }
        case .repsUp: await LiveWorkoutController.run(saves: false) { $0.repsUp() }
        case .repsDown: await LiveWorkoutController.run(saves: false) { $0.repsDown() }
        case .log:
            return await LiveWorkoutController.run { model -> Bool in
                // A tap for a set that is no longer the one being built (sent twice, or the phone moved on) logs
                // nothing; the reply shows the watch where things are.
                guard token == nil || token == model.watchState.token else { return false }
                return model.logRemotely(advancing: true)
            }
        case .addRest: await LiveWorkoutController.run(saves: false) { $0.addRest(30) }
        case .skipRest: await LiveWorkoutController.run(saves: false) { $0.skipRest() }
        // Nothing to change, but a new day may have started since the app last ran.
        case .refresh: await LiveWorkoutController.run(saves: false) { _ in }
        }
        return false
    }
}

extension WatchLink: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState,
                             error: Error?) {
        Task { @MainActor in self.push(force: true) }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    /// The watch was switched for another one: start again so the new one gets the state.
    nonisolated func sessionDidDeactivate(_ session: WCSession) { session.activate() }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        Task { @MainActor in self.push(force: true) }
    }

    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in self.push(force: true) }
    }

    /// A tap on the watch. The reply carries the state after it, so the watch redraws without waiting for a push.
    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any],
                             replyHandler: @escaping ([String: Any]) -> Void) {
        let command = (message[WatchKeys.command] as? String).flatMap(WatchCommand.init(rawValue:))
        let token = message[WatchKeys.token] as? String
        Task { @MainActor in
            var logged = false
            if let command { logged = await self.perform(command, token: token) }
            let state = self.state
            var payload = state.payload()
            // The saved context follows too: it is what the watch app draws first the next time it opens.
            if state != self.lastSent { try? WCSession.default.updateApplicationContext(payload) }
            self.lastSent = state
            payload[WatchKeys.logged] = logged
            replyHandler(payload)
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        let command = (message[WatchKeys.command] as? String).flatMap(WatchCommand.init(rawValue:))
        let token = message[WatchKeys.token] as? String
        Task { @MainActor in
            if let command { await self.perform(command, token: token) }
            self.push(force: true)
        }
    }
}

extension AppModel {
    /// What the watch shows for the model as it is now.
    var watchState: WatchState {
        guard today.started, !workoutFinished, let current else { return .idle }
        let shown = displaySet(draft)
        let end = restEnds.flatMap { $0.timeIntervalSinceNow > 0 ? $0 : nil }
        let unit: String
        switch shown.weight {
        case .number: unit = shown.pair ? "\(liftUnit) each" : liftUnit
        // No weight yet on a lift that needs one: the unit still shows under the dash, so the tile reads as a
        // weight to fill in, not as an empty box.
        case nil: unit = needsWeight ? liftUnit : ""
        case .max: unit = ""
        }
        return WatchState(
            active: true,
            exercise: current,
            setNumber: currentSets.count + 1,
            targetSets: target,
            // No weight yet on a lift that needs one: a dash, like the phone's tile (never "BW").
            weight: needsWeight ? "\u{2013}" : Format.weight(shown.weight),
            unit: unit,
            reps: draft.countText,
            failure: draft.failure,
            restEnd: prefs.restTimer ? end : nil,
            restTotal: end == nil ? 0 : restTotal,
            needsWeight: needsWeight,
            cardio: cardioSpec(current) != nil,
            warmup: warmupMode ? (warmupEditing ?? currentWarmups.count) + 1 : nil,
            layout: prefs.watchLayout)
    }
}
