import ActivityKit
import Combine
import Foundation
import SwiftUI
import UIKit

/// Keeps one Live Activity in step with the model: starts it in a workout, updates it on every change, ends it on
/// Finish (or when the day is no longer a workout).
@MainActor
final class LiveWorkoutController {
    static let shared = LiveWorkoutController()

    private var model: AppModel?
    private var cancellable: AnyCancellable?
    private var activity: Activity<WorkoutActivityAttributes>?
    private var lastSent: WorkoutActivityAttributes.ContentState?
    private var lastLoggedAt: Date?
    private var flash = false
    private var flashTask: Task<Void, Never>?
    /// The end of the last rest the activity showed, so it can show the bell once that moment has passed.
    private var lastRestEnd: Date?
    /// Which rest end has already opened the Island, so a redraw does not buzz twice.
    private var alertedEnd: Date?
    private var restWait: Task<Void, Never>?
    private var armedEnd: Date?
    private var background: UIBackgroundTaskIdentifier = .invalid

    /// Called by the intents: do the change on the model and refresh the activity at once, before anything else, so
    /// a tap on the lock screen shows up as fast as the system allows. The log is written after the update, and only
    /// for changes that touch it (reps and the rest timer live in memory, not in the log).
    @discardableResult
    static func run<T: Sendable>(saves: Bool = true, _ action: @MainActor (AppModel) -> T) async -> T {
        let result = change(action)
        await shared.sync()
        guard saves else { return result }
        AppModel.shared.saveNow()
        publishWidgets()
        return result
    }

    /// The first half of `run`: the change on the model, with nothing to wait for. A tap on the watch is answered from
    /// here. The Live Activity used to come first, and a tap that opened the closed app went nowhere for as long as
    /// iOS took to answer about it.
    @discardableResult
    static func change<T>(_ action: @MainActor (AppModel) -> T) -> T {
        let model = AppModel.shared
        shared.adopt(model)
        model.wakeIfDayChanged()
        // The phone may be open on the workout: what a tap on the watch changes there moves as the phone's own taps do.
        return withAnimation(Theme.spring) { action(model) }
    }

    /// In the background iOS can stop the app before the widgets' own one second wait is over.
    static func publishWidgets() {
        if UIApplication.shared.applicationState != .active { WidgetPublisher.shared.publish(AppModel.shared) }
    }

    /// Idempotent: starts watching `model` (and adopts an activity left from an earlier launch).
    func attach(_ model: AppModel) async {
        if adopt(model) { await sync() }
    }

    /// False when `model` was watched already.
    @discardableResult
    private func adopt(_ model: AppModel) -> Bool {
        guard self.model !== model, !model.isSample else { return false }
        self.model = model
        // An intent can launch the app in the background with no window, so the rest notification is hooked up
        // here as well as in the app's scene.
        RestNotifications.observe(model)
        lastLoggedAt = model.lastSetAt
        activity = Activity<WorkoutActivityAttributes>.activities.first
        cancellable = model.changes
            .debounce(for: .milliseconds(80), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in
                Task { @MainActor in await self?.sync() }
            }
        return true
    }

    func sync() async {
        guard let model else { return }
        guard var state = model.liveState else {
            if activity != nil || lastSent != nil || armedEnd != nil { await end() }
            return
        }
        // A set was just logged (here or from the lock screen): show the check for a moment.
        if let at = model.lastSetAt, at != lastLoggedAt {
            lastLoggedAt = at
            flash = true
            flashTask?.cancel()
            flashTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(2.5))
                guard !Task.isCancelled, let self else { return }
                self.flash = false
                await self.sync()
            }
        }
        state.justLogged = flash
        if let end = state.restEnd {
            lastRestEnd = end
        } else if let end = lastRestEnd {
            let since = Date.now.timeIntervalSince(end)
            // As long as the app's own bar says "Rest over": not after Skip, Undo or ten minutes. The first moment
            // is before the app has counted the rest out itself.
            if since >= -1 && (since < 3 || model.restOverSince != nil) {
                state.restDone = true
                state.restOver = end
            } else {
                lastRestEnd = nil
            }
        }
        if let running = activity, running.activityState == .ended || running.activityState == .dismissed {
            activity = nil
            lastSent = nil
        }
        guard state != lastSent || activity == nil else {
            if let end = state.restEnd { arm(end) }
            return
        }
        let alerting = makeAlert(state)
        if alerting != nil, let end = lastRestEnd { alertedEnd = end }
        // Stale at the rest's end, so the bell can replace the countdown even if this process is asleep.
        let content = ActivityContent(
            state: state,
            staleDate: state.restEnd,
            relevanceScore: alerting == nil ? (state.restEnd == nil ? 40 : 80) : 100
        )
        if let activity {
            // Noted before the wait: a change that came back to the state before this one (log, then Undo) while iOS was
            // still answering was taken for already sent, and the activity kept the state in between.
            lastSent = state
            await activity.update(content, alertConfiguration: alerting)
            // A later change went out, or the workout ended, during the wait: the rest timer below is theirs.
            guard lastSent == state else {
                if alerting != nil { RestNotifications.cancel() }
                return
            }
        } else if ActivityAuthorizationInfo().areActivitiesEnabled {
            activity = try? Activity.request(
                attributes: WorkoutActivityAttributes(day: model.today.day ?? "Workout"),
                content: content,
                pushType: nil)
        }
        if activity != nil {
            lastSent = state
            if alerting != nil { RestNotifications.cancel() }
        }
        if let end = state.restEnd { arm(end) } else { disarm() }
    }

    /// The Island opens, with the system sound and haptic, only in the first 20 seconds after zero.
    /// Later than that the person is already on the next set.
    private func makeAlert(_ state: WorkoutActivityAttributes.ContentState) -> AlertConfiguration? {
        guard model?.prefs.restNotify == true, state.lockScreen == .workout, state.island == .workout,
              state.restDone, let end = lastRestEnd, alertedEnd != end else { return nil }
        let since = Date.now.timeIntervalSince(end)
        guard since >= -1, since <= 20 else { return nil }
        if state.weight.isEmpty {
            return AlertConfiguration(title: "Time to lift", body: "\(state.exercise)", sound: .default)
        }
        return AlertConfiguration(title: "Time to lift", body: "\(state.exercise), \(state.weight)", sound: .default)
    }

    /// Sleeps until the rest ends and asks iOS to keep the process alive so the alert can be delivered
    /// after the phone locks. iOS may suspend it anyway; the countdown does not depend on that.
    private func arm(_ end: Date) {
        guard armedEnd != end else { return }
        armedEnd = end
        restWait?.cancel()
        if background == .invalid {
            background = UIApplication.shared.beginBackgroundTask(withName: "Dossier rest") { [weak self] in
                // Ended before this returns. Ended a moment later, iOS could already have stopped the app for it: the
                // rest is longer than the time iOS gives an app that a Watch tap opened in the background.
                MainActor.assumeIsolated { self?.endBackground() }
            }
        }
        restWait = Task { [weak self] in
            let delay = end.timeIntervalSinceNow
            if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
            guard !Task.isCancelled else { return }
            await self?.sync()
            self?.endBackground()
        }
    }

    private func disarm() {
        restWait?.cancel()
        restWait = nil
        armedEnd = nil
        endBackground()
    }

    private func endBackground() {
        guard background != .invalid else { return }
        UIApplication.shared.endBackgroundTask(background)
        background = .invalid
    }

    private func end() async {
        flashTask?.cancel()
        flash = false
        lastSent = nil
        lastRestEnd = nil
        alertedEnd = nil
        disarm()
        // Let go of before the wait: a workout begun meanwhile puts its own activity here, and losing that one started a
        // second beside it.
        activity = nil
        for running in Activity<WorkoutActivityAttributes>.activities {
            await running.end(nil, dismissalPolicy: .immediate)
        }
    }
}
