import ActivityKit
import Combine
import Foundation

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
    /// The end of the last rest the activity showed, so it can say "Rest done" once it has passed.
    private var lastRestEnd: Date?

    /// Called by the intents: do the change on the model and refresh the activity at once, before anything else, so
    /// a tap on the lock screen shows up as fast as the system allows. The log is written after the update, and only
    /// for changes that touch it (reps and the rest timer live in memory, not in the log).
    static func run(saves: Bool = true, _ action: @MainActor (AppModel) -> Void) async {
        let model = AppModel.shared
        await shared.attach(model)
        action(model)
        await shared.sync()
        if saves { model.saveNow() }
    }

    /// Idempotent: starts watching `model` (and adopts an activity left from an earlier launch).
    func attach(_ model: AppModel) async {
        guard self.model !== model else { return }
        self.model = model
        // An intent can launch the app in the background with no window, so the rest notification is hooked up
        // here as well as in the app's scene.
        RestNotifications.observe(model)
        lastLoggedAt = model.lastSetAt
        activity = Activity<WorkoutActivityAttributes>.activities.first
        cancellable = model.objectWillChange
            .debounce(for: .milliseconds(80), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in
                Task { @MainActor in await self?.sync() }
            }
        await sync()
    }

    func sync() async {
        guard let model else { return }
        guard var state = model.liveState else {
            await end()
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
            if since >= -1 && since < 120 {
                state.restDone = true
            } else {
                lastRestEnd = nil
            }
        }
        guard state != lastSent else { return }
        lastSent = state
        // The activity turns stale when the rest ends, which redraws it with the green check even though the app is
        // asleep by then.
        let content = ActivityContent(state: state, staleDate: state.restEnd)
        if let activity {
            await activity.update(content)
        } else if ActivityAuthorizationInfo().areActivitiesEnabled {
            activity = try? Activity.request(
                attributes: WorkoutActivityAttributes(day: model.today.day ?? "Workout"),
                content: content,
                pushType: nil)
        }
    }

    private func end() async {
        flashTask?.cancel()
        flash = false
        lastSent = nil
        lastRestEnd = nil
        for running in Activity<WorkoutActivityAttributes>.activities {
            await running.end(nil, dismissalPolicy: .immediate)
        }
        activity = nil
    }
}
