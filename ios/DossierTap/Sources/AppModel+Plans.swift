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

    /// The day types the schedule suggests, with "Rest" on rest days, from today (tomorrow once today is trained)
    /// through `through`. Days with a plan are left out: the plan wins, and moves the rotation on.
    func suggestedDayTypes(through: DayDate) -> [DayDate: String] {
        let split: [String]? = {
            switch prefs.split {
            case .auto: return nil
            case .custom: return prefs.customSplit.isEmpty ? nil : prefs.customSplit
            default: return prefs.split.days
            }
        }()
        let planned = PlanStore.shared.plans.mapValues(\.dayName)
        return scheduleSuggestions(schedule, doc, settings, now, split: split, planned: planned, through: through)
    }

    /// This week as done, planned, rest or none for Home's strip (see `weekStrip`). Plans and the schedule fill the coming days.
    func weekStrip() -> [WeekDay] {
        let split: [String]? = {
            switch prefs.split {
            case .auto: return nil
            case .custom: return prefs.customSplit.isEmpty ? nil : prefs.customSplit
            default: return prefs.split.days
            }
        }()
        let planned = PlanStore.shared.plans.mapValues(\.dayName)
        return DossierCore.weekStrip(doc, settings, schedule, now, split: split, planned: planned)
    }

    /// What a day holds, for Home's day block and the overview sheet: a logged workout, a past day with none, Rest
    /// or a workout (an explicit plan, else the schedule's suggestion), or nothing to suggest.
    enum DayContents {
        case logged([WorkoutDay])
        case missed
        case rest(planned: Bool)
        case workout(PlannedWorkout, planned: Bool)
        case nothing
    }

    func dayContents(_ date: DayDate) -> DayContents {
        let logged = history.filter { $0.date == date }
        if !logged.isEmpty { return .logged(logged) }
        if date < todayDate { return .missed }
        if let plan = PlanStore.shared.plan(on: date) {
            return plan.isRest ? .rest(planned: true) : .workout(plan, planned: true)
        }
        if let suggestion = suggestedDayTypes(through: date)[date] {
            return isRestDay(suggestion) ? .rest(planned: false) : .workout(suggestedPlan(suggestion, on: date), planned: false)
        }
        return .nothing
    }

    /// The nudge for an exercise: what the last session reached and the next small step (see `progressionHint`).
    func progressionHint(_ name: String) -> ProgressionHint? {
        DossierCore.progressionHint(doc, settings, name, now, units: prefs.units)
    }

    func repRange(_ name: String) -> ClosedRange<Int> { DossierCore.repRange(settings, name) }

    func setRepRange(_ name: String, _ range: ClosedRange<Int>) {
        updateSettings(settingRepRange(settings, name, range))
    }

    /// "Push day, based on Dec 14": a suggested day and the session it comes from; just "Push day" when the day type
    /// was never done.
    func suggestionLabel(_ dayName: String) -> String {
        let name = dayName.trimmingCharacters(in: .whitespacesAndNewlines)
        let label = name.lowercased().hasSuffix("day") ? name : "\(name) day"
        guard let basis = suggestionBasis(name) else { return label }
        return "\(label), based on \(basis.date().formatted(.dateTime.month(.abbreviated).day()))"
    }

    /// The date of the session a suggested `dayName` day is based on.
    func suggestionBasis(_ dayName: String) -> DayDate? {
        DossierCore.suggestionBasis(doc, dayName: dayName, now)
    }

    /// A full workout of `dayName` for `day`: the exercises, sets and weights the workout screen would offer now.
    func suggestedPlan(_ dayName: String, on day: DayDate) -> PlannedWorkout {
        suggestedWorkout(doc, settings, dayName: dayName, on: day, now, units: prefs.units)
    }

    /// The sets an exercise added to a plan or a past day starts with: what the workout screen would offer.
    func suggestedSets(_ name: String) -> [SetInput] {
        if let predicted = predictedSets(doc, settings, name, now, units: prefs.units) { return predicted }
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
