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
    var liveNext: String? { workoutNextName }

    /// The next exercise with sets left: after the one on screen, else one that was passed over. Nil when all are done.
    private var liveUnfinished: String? {
        let steps = workoutSteps, missed = notDoneToday
        guard let index = workoutIndex else { return nil }
        return (steps[(index + 1)...] + steps[..<index]).first { step in
            if cardioSpec(step.name) != nil { return !todayCardio.contains { key($0.name) == key(step.name) } }
            return missed[key(step.name)] == nil && step.sets < targetCount(step.name)
        }?.name
    }

    /// Another exercise has sets left.
    var othersLeft: Bool { liveUnfinished != nil }

    /// Log set from outside the app (the Apple Watch, Shortcuts): what the button on the workout screen would do, or
    /// nothing. In warm-up mode the numbers are a warm-up's, so a warm-up is logged, never a working set.
    /// `advancing`: once the planned sets are done the next exercise comes up by itself, for the watch, which has no
    /// page to swipe (the phone moves with it). True when something was logged.
    func logRemotely(advancing: Bool) -> Bool {
        guard sessionActive, logProblem == nil, let current, cardioSpec(current) == nil, !needsWeight else { return false }
        return arriving { logTiles(of: current, advancing: advancing) }
    }

    private func logTiles(of current: String, advancing: Bool) -> Bool {
        if warmupMode { return logWarmupDraft() }
        // A drop goes with its set, so the count stays.
        let before = text
        logDraft()
        guard text != before else { return false }
        if advancing, target > 0, currentSets.count >= target, let name = liveUnfinished { goOn(to: name, after: current) }
        return true
    }

    /// The Log set button in Control Center, on the Lock Screen or on the Action button. A second tap right after the
    /// first is the same tap: the button there says nothing back for a moment.
    func logFromControl() -> Bool {
        if let last = lastSetAt, Date.now.timeIntervalSince(last) < 1.5 { return true }
        return logRemotely(advancing: true)
    }

    /// There was nothing to log from outside: the workout, or the one to start.
    @MainActor func showForControl() {
        guard let url = URL(string: workoutFinished ? "dossier://today" : "dossier://start") else { return }
        route.open(url)
    }

    /// The set a tap on that button logs: "Chin ups, 180 × 4". Nil when it would open the app instead.
    var controlLine: String? {
        guard sessionActive, logProblem == nil, let current, cardioSpec(current) == nil, !needsWeight else { return nil }
        return "\(properName(current)), \(warmupMode ? "warm-up " : dropMode ? "drop set " : "")\(Format.short(displaySet(draft)))"
    }

    /// A tap from the watch or a Shortcut can reach an app that last ran yesterday, with yesterday's workout still
    /// in memory: pick up the new day first, by the log's own rule (a session past midnight goes on until 4 AM).
    func wakeIfDayChanged() {
        let fresh = todayState(doc, settings, now)
        if fresh.date != today.date || fresh.started != today.started || hasUnreadFiles { wake() }
    }

    func goPrevious() {
        if let name = livePrevious { select(name) }
    }

    /// The Live Activity's content for the model as it is now; nil when there is nothing to show.
    var liveState: WorkoutActivityAttributes.ContentState? {
        guard today.started, !workoutFinished, let current else { return nil }
        let end = restEnds.flatMap { $0.timeIntervalSinceNow > 0 ? $0 : nil }
        guard prefs.lockScreen.showsDetails(timerRunning: end != nil) ||
              prefs.island.showsDetails(timerRunning: end != nil) else { return nil }
        let cardio = cardioSpec(current) != nil
        let shown = displaySet(draft)
        let weight: String
        if cardio {
            weight = todayCardio.last(where: { key($0.name) == key(current) })?.summary ?? "Cardio"
        } else {
            // The weight and the reps to aim for, nothing else: "185 lb × 8 reps", "185 lb to failure".
            let text = Format.times(shown, units: liftUnit)
            weight = warmupMode ? "Warm-up: \(text)" : dropMode ? "Drop set: \(text)" : text
        }
        // Its sets done, the rest is for the next exercise, as the app's rest card and the notification say: the banner
        // at zero named the set just finished.
        let ahead = comingUp
        let done = ahead.flatMap { next in today.exercises.first { $0.key == key(next.name) } }?.sets.count ?? 0
        return WorkoutActivityAttributes.ContentState(
            exercise: ahead?.name ?? current,
            setNumber: dropMode ? currentSets.count : (ahead == nil ? currentSets.count : done) + 1,
            targetSets: target,
            weight: ahead.map { $0.set ?? "" } ?? weight,
            reps: draft.reps,
            previous: livePrevious,
            next: liveNext,
            restEnd: end,
            restTotal: end == nil ? 0 : restTotal,
            units: liftUnit,
            setsLogged: today.setCount,
            justLogged: false, lockScreen: prefs.lockScreen, island: prefs.island, cardio: ahead.map { cardioSpec($0.name) != nil } ?? cardio)
    }
}
