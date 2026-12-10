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

    /// Called by the intents: do the change on the model, save it, and refresh the activity at once.
    static func run(_ action: @MainActor (AppModel) -> Void) async {
        let model = AppModel.shared
        await shared.attach(model)
        action(model)
        model.saveNow()
        await shared.sync()
    }

    /// Idempotent: starts watching `model` (and adopts an activity left from an earlier launch).
    func attach(_ model: AppModel) async {
        guard self.model !== model else { return }
        self.model = model
        lastLoggedAt = model.lastSetAt
        activity = Activity<WorkoutActivityAttributes>.activities.first
        cancellable = model.objectWillChange
            .debounce(for: .milliseconds(200), scheduler: DispatchQueue.main)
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
        guard state != lastSent else { return }
        lastSent = state
        let content = ActivityContent(state: state, staleDate: nil)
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
        for running in Activity<WorkoutActivityAttributes>.activities {
            await running.end(nil, dismissalPolicy: .immediate)
        }
        activity = nil
    }
}
