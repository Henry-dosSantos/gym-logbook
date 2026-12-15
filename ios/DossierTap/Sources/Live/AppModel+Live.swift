import DossierCore
import Foundation

extension AppModel {
    /// One model for the app and for the Live Activity's intents (they run in the app's process).
    @MainActor static let shared = AppModel()

    /// Today's exercises in order, then the rest of up next: the order "previous" and "next" walk.
    var liveOrder: [String] {
        let steps = workoutSteps.map(\.name)
        if !steps.isEmpty { return steps }
        var order = today.exercises.map(\.name)
        if let current, !order.contains(current) { order.append(current) }
        for name in next where !order.contains(name) { order.append(name) }
        return order
    }

    /// The exercise before the current one in `liveOrder`, if any.
    var livePrevious: String? {
        guard let current, let i = liveOrder.firstIndex(of: current), i > 0 else { return nil }
        return liveOrder[i - 1]
    }

    /// The exercise `goNext()` would pick.
    var liveNext: String? { next.first }

    func goPrevious() {
        if let name = livePrevious { select(name) }
    }

    /// The Live Activity's content for the model as it is now; nil when there is nothing to show.
    var liveState: WorkoutActivityAttributes.ContentState? {
        guard inWorkout, let current else { return nil }
        let end = restEnds.flatMap { $0.timeIntervalSinceNow > 0 ? $0 : nil }
        return WorkoutActivityAttributes.ContentState(
            exercise: current,
            setNumber: currentSets.count + 1,
            targetSets: target,
            weight: Format.weight(draft, units: prefs.units) ?? "Bodyweight",
            reps: draft.reps,
            previous: livePrevious,
            next: liveNext,
            restEnd: end,
            restTotal: end == nil ? 0 : restTotal,
            units: prefs.units,
            setsLogged: today.setCount,
            justLogged: false)
    }
}
