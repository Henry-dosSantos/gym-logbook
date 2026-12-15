import ActivityKit
import DossierCore
import UIKit

/// The Lock Screen workout. Starts when a set is logged, counts a rest down from that moment, and — when this
/// process is still allowed to run — marks the rest over with a local Live Activity alert (the Island opens,
/// the system plays the sound and haptic). There is no push. The countdown itself does not need this process:
/// it is drawn from the dates stored on the activity.
@MainActor
final class WorkoutSession {
    static let shared = WorkoutSession()

    private struct Pending {
        var doc: Doc
        var cursor: Int
        var settings: Settings
    }

    private var pending: Pending?
    private var wantsStart = false
    private var debounce: Task<Void, Never>?
    private var restTask: Task<Void, Never>?
    private var armedEnd: Date?
    private var alertedEnd: Date?
    private var clock: RestClock?
    private var activity: Activity<WorkoutAttributes>?
    private var background: UIBackgroundTaskIdentifier = .invalid

    private init() {}

    /// `allowStart` is true for an edit. Merely opening the app, or moving the cursor, updates an activity
    /// that is already up and does not begin a new one.
    func schedule(doc: Doc, cursor: Int, settings: Settings, allowStart: Bool) {
        if allowStart { wantsStart = true }
        pending = Pending(doc: doc, cursor: cursor, settings: settings)
        debounce?.cancel()
        debounce = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            await self?.apply()
        }
    }

    /// Writes the current state before the app is suspended, without waiting out the debounce.
    func flush() {
        debounce?.cancel()
        Task { await apply() }
    }

    // MARK: - Apply

    private func apply() async {
        guard let pending else { return }
        let start = wantsStart
        wantsStart = false
        adoptExisting()

        guard WorkoutPrefs.enabled else {
            await end(immediate: true)
            return
        }
        guard let glance = workoutGlance(pending.doc, pending.cursor, Date(), pending.settings, .current) else {
            await end(immediate: false)
            return
        }
        clock = restClock(previous: clock, glance: glance, now: Date(), duration: WorkoutPrefs.rest)
        let state = content(glance)
        let over = state.ready
        let endDate = clock?.end
        let shouldAlert = over && endDate != alertedEnd && endDate.map { Date().timeIntervalSince($0) <= 20 } == true
        if over, let endDate { alertedEnd = endDate }

        if let activity, activity.content.state == state, !shouldAlert {
            armRestEnd()
            return
        }
        if activity == nil {
            guard start, clock != nil else { return }
            guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
            do {
                activity = try Activity.request(
                    attributes: WorkoutAttributes(),
                    content: ActivityContent(state: state, staleDate: staleDate, relevanceScore: score(alerting: shouldAlert)),
                    pushType: nil
                )
            } catch {
                return
            }
        } else {
            await activity?.update(
                ActivityContent(state: state, staleDate: staleDate, relevanceScore: score(alerting: shouldAlert)),
                alertConfiguration: shouldAlert ? alert(state) : nil
            )
        }
        armRestEnd()
    }

    private func content(_ glance: WorkoutGlance) -> WorkoutAttributes.ContentState {
        let over = clock.map { Date() >= $0.end } ?? false
        return WorkoutAttributes.ContentState(
            exercise: glance.exercise,
            setCount: glance.setCount,
            nextTarget: glance.nextTarget,
            restStart: clock?.start,
            restEnd: clock?.end,
            ready: over
        )
    }

    private var staleDate: Date {
        (clock?.end ?? Date()).addingTimeInterval(30 * 60)
    }

    private func score(alerting: Bool) -> Double {
        if alerting { return 100 }
        return clock == nil ? 40 : 80
    }

    private func alert(_ state: WorkoutAttributes.ContentState) -> AlertConfiguration {
        if state.nextTarget.isEmpty {
            return AlertConfiguration(title: "Time to lift", body: "\(state.exercise)", sound: .default)
        }
        return AlertConfiguration(
            title: "Time to lift",
            body: "\(state.exercise), \(state.nextTarget)",
            sound: .default
        )
    }

    // MARK: - Rest end

    /// Sleeps until the rest ends, then applies. A background task asks iOS to keep the process alive so the
    /// alert can be delivered after the phone is locked. iOS may suspend it anyway. The on-screen countdown
    /// does not depend on this waking up.
    private func armRestEnd() {
        guard let end = clock?.end, Date() < end else {
            restTask?.cancel()
            restTask = nil
            armedEnd = nil
            endBackgroundHold()
            return
        }
        guard armedEnd != end else { return }
        armedEnd = end
        restTask?.cancel()
        beginBackgroundHold()
        restTask = Task { [weak self] in
            let delay = end.timeIntervalSinceNow
            if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
            guard !Task.isCancelled else { return }
            await self?.apply()
            self?.endBackgroundHold()
        }
    }

    private func beginBackgroundHold() {
        guard background == .invalid else { return }
        background = UIApplication.shared.beginBackgroundTask(withName: "Dossier rest") { [weak self] in
            Task { @MainActor in self?.endBackgroundHold() }
        }
    }

    private func endBackgroundHold() {
        guard background != .invalid else { return }
        UIApplication.shared.endBackgroundTask(background)
        background = .invalid
    }

    // MARK: - Lifetime

    private func adoptExisting() {
        let running = Activity<WorkoutAttributes>.activities
        if activity == nil { activity = running.first }
        for extra in running where extra.id != activity?.id {
            Task { await extra.end(nil, dismissalPolicy: .immediate) }
        }
        guard clock == nil, let state = activity?.content.state else { return }
        if let start = state.restStart, let end = state.restEnd {
            clock = RestClock(exercise: state.exercise, setCount: state.setCount, start: start, end: end)
        }
        if state.ready { alertedEnd = state.restEnd }
    }

    private func end(immediate: Bool) async {
        restTask?.cancel()
        restTask = nil
        armedEnd = nil
        endBackgroundHold()
        guard let activity else {
            clock = nil
            return
        }
        let policy: ActivityUIDismissalPolicy = immediate ? .immediate : .after(Date().addingTimeInterval(15 * 60))
        await activity.end(ActivityContent(state: activity.content.state, staleDate: nil), dismissalPolicy: policy)
        self.activity = nil
        clock = nil
        alertedEnd = nil
    }
}

enum WorkoutPrefs {
    static let enabledKey = "dossier.lockScreenWorkout"
    static let restKey = "dossier.restSeconds"

    static var enabled: Bool {
        if UserDefaults.standard.object(forKey: enabledKey) == nil { return true }
        return UserDefaults.standard.bool(forKey: enabledKey)
    }

    /// Seconds of rest after a completed set. 1:30 unless Settings says otherwise, clamped to 30 s…5 min.
    static var rest: TimeInterval {
        let raw = UserDefaults.standard.object(forKey: restKey) as? Double ?? 90
        return min(300, max(30, raw))
    }
}
