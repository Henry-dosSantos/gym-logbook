import DossierCore
import Foundation

/// The calendar's side of the model: plans for coming days (kept in `PlanStore`, never in the log), today's plan
/// steering Home and the workout, and filling in a past day that was never logged.
extension AppModel {
    var todayDate: DayDate { DayDate(now) }

    /// The plan for today, while it still fits: before starting, or once started on the planned day type.
    var todayPlan: PlannedWorkout? {
        guard let planned = PlanStore.shared.plan(on: todayDate), !planned.exercises.isEmpty else { return nil }
        if today.started, let day = today.day,
           normalizeDay(day).key != normalizeDay(planned.dayName).key { return nil }
        return planned
    }

    /// The sets planned today for `name`, in order; nil when it is not in today's plan.
    func plannedSets(_ name: String) -> [SetInput]? {
        todayPlan?.exercise(name, settings.aliases)?.sets
    }

    /// Today's planned day type first among Home's day choices.
    func planFirst(_ choices: [DayChoice], _ planned: PlannedWorkout) -> [DayChoice] {
        guard let key = normalizeDay(planned.dayName).key else { return choices }
        var out = choices.filter { $0.key != key }
        let existing = choices.first { $0.key == key }
        out.insert(existing ?? DayChoice(key: key, name: planned.dayName, last: nil,
                                         exerciseCount: planned.exercises.count), at: 0)
        return out
    }

    /// `names` with today's planned exercises first, in the planned order, leaving out what is done and `current`.
    func planOrdered(_ names: [String], excluding current: String?) -> [String] {
        guard let planned = todayPlan else { return names }
        var skip = Set(today.exercises.map(\.key))
        if let current { skip.insert(key(current)) }
        var out: [String] = []
        var seen = Set<String>()
        for name in planned.exercises.map(\.name) + names {
            let k = key(name)
            guard !skip.contains(k), seen.insert(k).inserted else { continue }
            out.append(properName(name))
        }
        return out
    }

    // MARK: Plans

    func savePlan(_ plan: PlannedWorkout) {
        PlanStore.shared.set(plan)
        refreshAll()
    }

    func removePlan(on day: DayDate) {
        PlanStore.shared.remove(on: day)
        refreshAll()
    }

    /// The day types the log's rhythm suggests, from today (tomorrow once today is trained) through `through`.
    func suggestedDayTypes(through: DayDate) -> [DayDate: String] {
        let split: [String]? = {
            switch prefs.split {
            case .auto: return nil
            case .custom: return prefs.customSplit.isEmpty ? nil : prefs.customSplit
            default: return prefs.split.days
            }
        }()
        guard let pattern = trainingPattern(doc, settings, now, split: split) else { return [:] }
        return suggestedDays(pattern, through: through)
    }

    /// A full workout of `dayName` for `day`: the exercises, sets and weights the workout screen would offer now.
    func suggestedPlan(_ dayName: String, on day: DayDate) -> PlannedWorkout {
        suggestedWorkout(doc, settings, dayName: dayName, on: day, now, units: prefs.units)
    }

    /// The sets an exercise added to a plan or a past day starts with: what the workout screen would offer.
    func suggestedSets(_ name: String) -> [SetInput] {
        let n = targetSets(doc, settings, name, now)
        var sets: [SetInput] = []
        for _ in 0..<max(1, n) { sets.append(prefill(doc, settings, name, today: sets, now, units: prefs.units)) }
        return sets
    }

    // MARK: Past days

    /// Writes a workout on a past day that was never logged (or adds to the one there).
    func logPastWorkout(on day: DayDate, dayName: String, _ exercises: [PlannedExercise]) {
        apply(insertWorkout(text, on: day, dayName: dayName, exercises, now))
    }

    /// Adds exercises to a workout already in the log (`entry` as `WorkoutDay.entry` gives it).
    func addToWorkout(entry: Int, _ exercises: [PlannedExercise]) {
        apply(addExercises(text, entry: entry, exercises))
    }
}
