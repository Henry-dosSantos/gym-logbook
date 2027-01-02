import DossierCore
import Foundation

/// The calendar's side of the model: plans for coming days (kept in `PlanStore`, never in the log), today's plan
/// steering Home and the workout, and filling in a past day that was never logged.
extension AppModel {
    var todayDate: DayDate { DayDate(now) }

    /// A provisional workout can keep a frozen rest-day page. It is no longer an idle rest day.
    var idleRestDay: Bool { todayRest && !today.started && tripToday == nil && restOverride != false }

    /// The plan saved for `day`. One where only the workout was picked comes with the suggested exercises.
    func savedPlan(on day: DayDate) -> PlannedWorkout? {
        guard let plan = plans.plan(on: day) else { return nil }
        guard plan.exercises.isEmpty, !plan.isRest else { return atPicks(plan, place: dayPlace(on: day)) }
        var out = suggestedPlan(plan.dayName, on: day)
        out.effort = plan.effort
        out.note = plan.note
        return out
    }

    /// Today's plan for its notes (`PlanNotes`): also one of only a workout and a note, which has no exercises of its own.
    var notedPlan: PlannedWorkout? {
        guard let plan = plans.plan(on: today.started ? sessionDate : todayDate), plan.hasNotes else { return nil }
        if today.started, let day = today.day, normalizeDay(day).key != normalizeDay(plan.dayName).key { return nil }
        return plan
    }

    /// What today's plan says on `name`.
    func planNote(_ name: String) -> String? { notedPlan?.exercise(name, settings.aliases)?.note }

    /// Nothing is logged in today's workout yet, so its plan's note is not in the log either.
    private var noteWaits: Bool { today.started && note == nil && todayEntry(doc, now)?.isBare == true }

    /// The note of today's workout: the one in the log, or its plan's until the first set.
    var shownNote: String? { note ?? (noteWaits ? notedPlan?.note : nil) }

    /// Changes the plan's note before the first set. False when there is none, or it is in the log.
    func savePlansNote(_ new: String) -> Bool {
        guard noteWaits, var plan = notedPlan, plan.note != nil else { return false }
        plan.note = new
        do { try plans.set(plan) } catch { StorageProblem.saveFailed("plans", error) }
        objectWillChange.send()
        return true
    }

    /// Makes `name` (or Rest) the workout of a coming day, for Today, History, the widgets and what follows. Going
    /// through several names one after the other counts from the plans before the first of them, so only the last one
    /// is kept and going back to the first puts every plan back as it was.
    func pickWorkout(_ name: String, on day: DayDate) {
        let before: [DayDate: PlannedWorkout]
        if let run = pickRun, run.day == day, run.after == plans.plans { before = run.before } else { before = plans.plans }
        let next = pickingWorkout(name, on: day, before, schedule, doc, settings, now, split: rotationDays)
        let planned = plans.plan(on: todayDate)?.effort
        do { try plans.replace(next) } catch { StorageProblem.saveFailed("plans", error) }
        if day == todayDate { restOverride = nil }
        followPlannedEffort(before: planned)
        refreshAll()
        pickRun = (day, before, plans.plans)
    }

    /// The plans as they were before `day` was cleared.
    func putBackPlans(_ before: [DayDate: PlannedWorkout], on day: DayDate) {
        let planned = plans.plan(on: todayDate)?.effort
        do { try plans.replace(before) } catch { StorageProblem.saveFailed("plans", error) }
        if day == todayDate {
            restOverride = nil
            selectDay(nil)
        }
        followPlannedEffort(before: planned)
        refreshAll()
    }

    /// Picks today's workout by its key on Today (nil for Rest). The list keeps its order while names are swiped
    /// through.
    func pickToday(_ key: String?) {
        let lead = pickLead?.name ?? choices.first { !isRestDay($0.name) }?.name
        guard let name = key == nil ? restDayName : offeredDays.first(where: { $0.key == key })?.name else { return }
        pickLead = lead.map { (todayDate, $0) }
        pickWorkout(name, on: todayDate)
    }

    /// The plan for today, while it still fits: before starting, or once started on the planned day type.
    var todayPlan: PlannedWorkout? {
        guard let planned = plans.plan(on: today.started ? sessionDate : todayDate),
              !planned.exercises.isEmpty || isActivityDay(planned.dayName) else { return nil }
        if today.started, let day = today.day,
           normalizeDay(day).key != normalizeDay(planned.dayName).key { return nil }
        return atPicks(today.started ? atWorkoutEffort(planned) : planned, place: place)
    }

    /// The plan goes by the effort and place on Today. Changed during the workout, they are on its own line, and the plan
    /// follows only while it is read: Today is as it was when the workout is left with nothing logged.
    private func atWorkoutEffort(_ plan: PlannedWorkout) -> PlannedWorkout {
        let picked = pickedPlace
        guard todayEffort != effort || place != picked else { return plan }
        if let fitted = fittedPlan, fitted.plan == plan { return fitted.fitted }
        let out = refitted(plan, doc, settings, now, from: effort, to: todayEffort, oldPlace: picked, place: place,
                           units: prefs.logUnit)
        fittedPlan = (plan, out)
        return out
    }

    /// `plan` with each exercise at the weight picked for it last time, and counted by time where it is now: the plan
    /// holds the numbers from the day it was made.
    private func atPicks(_ plan: PlannedWorkout, place: Place) -> PlannedWorkout {
        var out = plan
        for (i, ex) in plan.exercises.enumerated() where settings.exercises[key(ex.name)]?.nextPick != nil {
            out.exercises[i].sets = atPickedWeight(ex.sets, doc, settings, ex.name, now, place: place, units: prefs.logUnit)
        }
        // Asked by name and by what was picked: reading the log for every exercise here would be felt.
        for (i, ex) in out.exercises.enumerated() where settings.exercises[key(ex.name)]?.timed != nil || namesTime(ex.name) {
            out.exercises[i].sets = ex.sets.map { timeFitted($0, doc, settings, ex.name) }
        }
        return out
    }

    /// A plan saved with another weight than the one picked last time: the plan is the newer word.
    func dropPicks(against plan: PlannedWorkout) {
        var next = settings
        for ex in plan.exercises {
            let k = key(ex.name)
            guard settings.exercises[k]?.nextPick != nil,
                  let weight = pickedWeight(doc, settings, ex.name, now, place: dayPlace(on: plan.date)),
                  let planned = leadWeight(ex.sets, assisted: isAssisted(k)), abs(planned - weight) >= 0.01 else { continue }
            next = droppingNextPick(next, ex.name)
        }
        if next != settings { updateSettings(next) }
    }

    /// The chosen preset's starting exercises for `dayName` (Push, Upper A, Full body...) while the day type has
    /// never been logged. After the first session the log carries the same exercises with real weights, so the
    /// preset steps aside. Nil for Learn from my log and Custom.
    /// `during` the workout under way, its own sets don't count as a first session.
    func starterNames(_ dayName: String?, during workout: Bool = false) -> [String]? {
        guard let dayName else { return nil }
        return starterExercises(doc, dayKey: normalizeDay(dayName).key, split: starterSplit,
                                ignoring: workout ? currentEntry : nil)
    }

    /// The preset the starting exercises come from: the chosen one, or the one a renamed day made custom.
    private var starterSplit: SplitPreset { prefs.split == .custom ? prefs.starterSplit ?? .custom : prefs.split }

    /// The sets planned today for `name`, in order; nil when it is not in today's plan.
    func plannedSets(_ name: String) -> [SetInput]? {
        todayPlan?.exercise(name, settings.aliases)?.sets.map { bandFitted($0, doc, settings, name) }
    }

    /// The RPE the plan has for the set of `name` that comes next, with RPE turned on.
    func targetRPE(_ name: String) -> Double? {
        guard prefs.rpeOn, let row = todayPlan?.exercise(name, settings.aliases), row.rpes != nil else { return nil }
        return row.rpe(today.exercises.first { $0.key == key(name) }?.sets.count ?? 0)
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
        let lead: [String]
        if let planned = todayPlan {
            lead = planned.exercises.map(\.name)
        } else if let starter = starterNames(today.started ? today.day : selectedChoice?.name, during: today.started) {
            lead = starter
        } else if !keptToday.isEmpty {
            lead = todayList
        } else if today.started, place != .gym {
            // The workout's own exercises before the others the place offers.
            let offered = Set(names.map(key))
            lead = todayList.filter { offered.contains(key($0)) }
        } else {
            return names
        }
        var skip = Set(today.exercises.map(\.key))
        if let current { skip.insert(key(current)) }
        var out: [String] = []
        var seen = Set<String>()
        for name in lead + names {
            let k = key(name)
            guard !skip.contains(k), seen.insert(k).inserted else { continue }
            out.append(properName(name))
        }
        return out
    }

    // MARK: Plans

    func savePlan(_ plan: PlannedWorkout) throws {
        var plan = plan
        plan.chosen = true  // cleared by `followSchedule` when it is what the schedule has that day anyway
        let planned = plans.plan(on: todayDate)?.effort
        try plans.set(plan)
        followPlannedEffort(before: planned)
        dropPicks(against: plan)
        if plan.date == todayDate { selectDay(nil) }
        refreshAll()
    }

    // MARK: What a workout left

    /// The lifts today's finished workout left out, and the next workout they can be done in, for once.
    struct LeftOver {
        let exercises: [PlannedExercise]
        let day: DayDate
        let dayName: String
        let from: String
        let session: Int
        var added: Bool

        /// "Horizontal Rows", "Horizontal Rows, Hammer Curls", "Horizontal Rows and 2 more".
        var names: String {
            exercises.count <= 2 ? exercises.map(\.name).joined(separator: ", ")
                : "\(exercises[0].name) and \(exercises.count - 1) more"
        }
    }

    /// Nil with nothing left, with no workout coming in the next two weeks, and when the next one is the same workout:
    /// they are on that one anyway.
    func leftOver() -> LeftOver? {
        guard !isSample, !sessionActive, !today.exercises.isEmpty, let entry = todayEntry(doc, now),
              let from = today.day, !isActivityDay(from) else { return nil }
        let skipped = skippedLifts
        guard !skipped.isEmpty else { return nil }
        let suggested = suggestedDayTypes(through: todayDate.adding(days: 14))
        for offset in 1...14 {
            let day = todayDate.adding(days: offset)
            guard let name = plans.plan(on: day)?.dayName ?? suggested[day], !isRestDay(name), !isActivityDay(name) else { continue }
            guard normalizeDay(name).key != entry.dayKey else { return nil }
            let plan = savedPlan(on: day) ?? suggestedPlan(name, on: day)
            let open = skipped.filter { plan.exercise($0, settings.aliases) == nil }
            let here = skipped.filter {
                plan.carried($0, settings.aliases).map { $0.from == sessionDate && $0.session == entry.session } ?? false
            }
            let names = open.isEmpty ? here : open
            guard !names.isEmpty else { return nil }
            return LeftOver(exercises: names.map { leftExercise($0, on: day) }, day: day, dayName: name, from: from,
                            session: entry.session, added: open.isEmpty)
        }
        return nil
    }

    private func leftExercise(_ name: String, on day: DayDate) -> PlannedExercise {
        // As hard as it was meant to be here.
        let planned = plans.plan(on: sessionDate)?.exercise(name, settings.aliases)
        let rpes = planned?.targets ?? [], note = planned?.note
        // Held for a time or carried a distance: as it was done last.
        if let last = lastTime(doc, settings, name, now, place: dayPlace(on: day))?.sets, !last.isEmpty,
           last.allSatisfy({ $0.measure != nil }) { return PlannedExercise(name: properName(name), sets: last, rpes: rpes, note: note) }
        return PlannedExercise(name: properName(name),
                               sets: plannedSuggestion(doc, settings, name, now, effort: dayEffort(on: day),
                                                       place: dayPlace(on: day), units: prefs.logUnit), rpes: rpes, note: note)
    }

    /// Puts what today's workout left on the next one, for that once, or takes it off again.
    func carry(_ left: LeftOver, _ on: Bool) {
        let from = sessionDate, aliases = settings.aliases
        do {
            if on {
                let plan = savedPlan(on: left.day) ?? suggestedPlan(left.dayName, on: left.day)
                guard normalizeDay(plan.dayName).key == normalizeDay(left.dayName).key else { return }
                let next = plan.carrying(left.exercises, from: left.from, on: from, session: left.session, aliases)
                if next != plan { try savePlan(next) }
            } else if let plan = plans.plan(on: left.day) {
                let next = plan.dropping(aliases) { $0.from == from && $0.session == left.session }
                guard next != plan else { return }
                // Nothing else of its own: the day follows the schedule again.
                if let usual = scheduledPlan(on: left.day), usual.dayName == next.dayName, usual.exercises == next.exercises,
                   next.supersets == nil, next.effort == nil, next.note == nil { try removePlan(on: left.day) } else { try savePlan(next) }
            }
        } catch { StorageProblem.saveFailed("plans", error) }
    }

    // MARK: Do it again

    /// A past workout can be set up again today while today has none yet, neither under way nor finished.
    var canRepeat: Bool { !today.started && logProblem == nil }

    /// Today's plan was changed by hand and is of the same workout, so repeating one would write over it.
    func repeatReplacesPlan(entry: Int) -> Bool {
        guard let plan = plans.plan(on: todayDate), !plan.exercises.isEmpty, plan.repeats == nil else { return false }
        return normalizeDay(plan.dayName).key == normalizeDay(workout(entry: entry)?.dayName ?? "Workout").key
    }

    /// Sets today up as a past workout: its exercises in its order, with the sets each would get today. Nothing is
    /// logged. True once it is today's plan.
    func repeatWorkout(entry: Int) -> Bool {
        guard canRepeat, let workout = workout(entry: entry), doc.entries.indices.contains(entry) else { return false }
        let name = workout.dayName ?? "Workout"
        var exercises = workout.exercises.map { ex in
            // Held for a time or carried a distance: there is no next step to work out, so as it was done.
            PlannedExercise(name: properName(ex.name),
                            sets: ex.sets.allSatisfy { $0.measure != nil } ? ex.sets : suggestedSets(ex.name, on: todayDate))
        }
        // The class itself is the whole workout; a walk after lifting is one more thing to do.
        if !isActivityDay(name) {
            var listed = Set(exercises.map { key($0.name) })
            for bout in cardio(on: entry) where listed.insert(key(bout.name)).inserted {
                exercises.append(PlannedExercise(name: bout.name, sets: []))
            }
        }
        // Picked first, so a workout planned for today moves on to its next day.
        pickWorkout(name, on: todayDate)
        var plan = PlannedWorkout(date: todayDate, dayName: name, exercises: exercises,
                                  supersets: DossierCore.supersets(doc.entries[entry], settings.aliases),
                                  repeats: workout.date)
        // What was there for once is again.
        let guests = DossierCore.guests(settings, in: doc.entries[entry])
        if !guests.isEmpty { plan.carried = guests }
        plan.effort = plans.plan(on: todayDate)?.effort
        plan.note = plans.plan(on: todayDate)?.note
        do {
            try savePlan(plan)
        } catch {
            StorageProblem.saveFailed("plans", error)
            return false
        }
        return true
    }

    /// The day of the workout today's plan repeats, while Today shows that plan (`key`: the day type on screen).
    func repeatedDay(_ key: String) -> DayDate? {
        guard !today.started, let plan = plans.plan(on: todayDate), normalizeDay(plan.dayName).key == key else { return nil }
        return plan.repeats
    }

    /// The day as it was before the plan editor saved over it (every change there was undone).
    func putBackPlan(_ plan: PlannedWorkout?, on day: DayDate) throws {
        guard let plan else { return try removePlan(on: day) }
        let planned = plans.plan(on: todayDate)?.effort
        try plans.set(plan)
        followPlannedEffort(before: planned)
        if day == todayDate { selectDay(nil) }
        refreshAll()
    }

    /// The supersets of a plan, each as the places of its exercises: the ones made in it, or else the ones its workout
    /// had last time.
    func supersets(in plan: PlannedWorkout) -> [[Int]] {
        let groups = plan.supersets ?? normalizeDay(plan.dayName).key
            .map { lastSessionSupersets(doc, settings, dayKey: $0, now) } ?? []
        let keys = plan.exercises.map { key($0.name) }
        var taken = Set<Int>()
        return groups.compactMap { group in
            let members = Set(group.map(key))
            let places = keys.indices.filter { members.contains(keys[$0]) && !taken.contains($0) }
            guard places.count >= 2 else { return nil }
            taken.formUnion(places)
            return places
        }
    }

    /// What `day` holds without a plan of its own.
    func scheduledPlan(on day: DayDate) -> PlannedWorkout? {
        var planned = plans.plans.mapValues(\.dayName)
        planned[day] = nil
        guard let name = scheduleSuggestions(schedule, doc, settings, now, split: rotationDays, planned: planned, through: day)[day]
        else { return nil }
        return isRestDay(name) ? PlannedWorkout(date: day, dayName: restDayName, exercises: [])
            : suggestedPlan(name, on: day, effort: usualEffort(on: day))
    }

    /// After the log changed (a past day edited, a set logged): coming plans' suggested sets follow it. Sets the
    /// user typed in a plan stay as typed (`refreshedPlan`). Today's plan is left alone once today's workout has
    /// started, so the plan being worked through doesn't shift under the finger.
    ///
    /// `efforts` is each coming plan's effort from before a Settings change that moves it (another sport put on
    /// that weekday), so the plan's untouched sets follow the new effort too. `settings`: the ones from before a change
    /// of "Reps to move up" or "Weight to add", likewise.
    func refreshPlans(from before: Doc, efforts: [DayDate: Effort] = [:], settings old: Settings? = nil) {
        let today = todayDate
        let started = todayState(doc, settings, now).started
        let changed = plans.plans.values.compactMap { plan -> PlannedWorkout? in
            guard !plan.isRest, plan.date > today || (plan.date == today && !started) else { return nil }
            let fresh = refreshedPlan(plan, before: before, after: doc, settings, now, effort: dayEffort(on: plan.date),
                                      beforeEffort: efforts[plan.date], beforeSettings: old, place: dayPlace(on: plan.date),
                                      units: prefs.logUnit)
            let settled = settled(fresh ?? plan)
            return settled == plan ? nil : settled
        }
        do { try plans.set(changed) } catch { StorageProblem.saveFailed("plans", error) }
    }

    /// The weights a coach left open, from the log as it is now. Only for the next two weeks: a program of months would be
    /// worked out anew with every set logged, and its later weeks come within reach in time.
    private func settled(_ plan: PlannedWorkout) -> PlannedWorkout {
        guard plan.assigned?.open.isEmpty == false, plan.date <= todayDate.adding(days: 14) else { return plan }
        return settlingOpen(plan, doc, settings, now, effort: dayEffort(on: plan.date), place: dayPlace(on: plan.date),
                            units: prefs.logUnit)
    }

    /// The coming plans after another effort or place was picked on Today. `efforts` and `old` are the ones from before.
    /// Going back and forth counts from the plans before the first pick, so the first one brings them back as they were.
    func refitPlans(from efforts: [DayDate: Effort], place old: Place) {
        var run = PickedEase(plans: plans.plans, efforts: efforts, place: old, after: [:])
        if let last = pickedEase, last.after == plans.plans { run = last }
        var next = run.plans
        for (day, plan) in run.plans where !plan.isRest && day >= todayDate {
            next[day] = refitted(plan, doc, settings, now, from: run.efforts[day] ?? .full, to: dayEffort(on: day),
                                 oldPlace: day == todayDate ? run.place : usualPlace, place: dayPlace(on: day), units: prefs.logUnit)
            next[day] = next[day].map(settled)
        }
        // Another effort picked on Today is the newer word than the one in its plan.
        if next[todayDate]?.effort != effort { next[todayDate]?.effort = nil }
        do { try plans.replace(next) } catch { StorageProblem.saveFailed("plans", error) }
        run.after = plans.plans
        pickedEase = run
        planCache.removeAll()
        cachedPreview = nil
    }

    /// Brings the coming plans back in the rotation's order after a workout was skipped, moved or logged out of turn
    /// (`plansFollowingSchedule`). Not during a workout, so the plan being worked through never changes, and not
    /// before the log has loaded, which would read as nothing ever done.
    func followSchedule() {
        guard !sessionActive, logProblem == nil, !doc.entries.isEmpty else { return }
        let old = plans.plans
        let open = plansWithoutDoneCarries(old, doc, settings, now)
        // In a weekly schedule the plan is what holds the workout on its date.
        let own = schedule.mode == .weekly ? open : plansWithoutCopies(open, from: todayDate) {
            isActivityDay($0.dayName) ? [] : suggestedPlan($0.dayName, on: $0.date).exercises
        }
        var next = plansFollowingSchedule(own, schedule, doc, now, split: rotationDays)
        guard next != old else { return }
        // A plan's untouched sets follow the effort and the place of the day it moved to.
        for (day, plan) in next where old[day]?.exercises != plan.exercises {
            guard let from = old.values.first(where: { $0.dayName == plan.dayName && $0.exercises == plan.exercises
                && next[$0.date]?.exercises != $0.exercises })?.date else { continue }
            next[day] = refreshedPlan(plan, before: doc, after: doc, settings, now, effort: plan.effort ?? usualEffort(on: day),
                                      beforeEffort: plan.effort ?? usualEffort(on: from), place: dayPlace(on: day),
                                      units: prefs.logUnit) ?? plan
        }
        do { try plans.replace(next) } catch { StorageProblem.saveFailed("plans", error) }
    }

    /// What a day and the one after it hold if nothing more is logged before it: for the widgets, which cross
    /// midnight while the app is closed.
    func daysIfNothingLogged(by day: DayDate) -> [String?] {
        let then = day.date()
        let coming = plansFollowingSchedule(plans.plans, schedule, doc, then, split: rotationDays).mapValues(\.dayName)
        let next = day.adding(days: 1)
        let suggested = scheduleSuggestions(schedule, doc, settings, then, split: rotationDays, planned: coming, through: next)
        return [day, next].map { coming[$0] ?? suggested[$0] }
    }

    /// Each coming plan's day effort now, to hand to `refreshPlans` after a Settings change.
    func planEfforts() -> [DayDate: Effort] {
        plans.plans.keys.reduce(into: [:]) { out, day in out[day] = dayEffort(on: day) }
    }

    /// The effort a day's workout is suggested at: today's own effort (Home's choice), the one picked for it in Edit plan,
    /// else the usual one.
    func dayEffort(on day: DayDate) -> Effort {
        // Changed during the workout, it is on the day's own line.
        if day == todayDate { return today.started ? todayEffort : effort }
        return plans.plan(on: day)?.effort ?? usualEffort(on: day)
    }

    /// The effort of a day with none picked for its plan: the usual effort, eased on a weekday with other training
    /// (Settings > Other training), as `startingEffort` does for today.
    func usualEffort(on day: DayDate) -> Effort {
        if day == todayDate {
            if today.started { return todayEffort }
            return plans.plan(on: day)?.effort == nil ? effort : prefs.initialEffort(doc, on: now).effort
        }
        let sessions = prefs.training(on: day.date())
        guard !sessions.isEmpty else { return prefs.effort }
        let sport: Effort = sessions.contains { $0.effort == .light } ? .light : .maintain
        func rank(_ e: Effort) -> Int { e == .light ? 0 : e == .maintain ? 1 : 2 }
        return rank(sport) <= rank(prefs.effort) ? sport : prefs.effort
    }

    /// Where a day's workout is suggested for: today's place (the apartment is only ever picked for today), else
    /// the gym.
    func dayPlace(on day: DayDate) -> Place { day == todayDate ? place : usualPlace }

    func removePlan(on day: DayDate) throws {
        let planned = plans.plan(on: todayDate)?.effort
        try plans.remove(on: day)
        followPlannedEffort(before: planned)
        if day == todayDate { selectDay(nil) }
        refreshAll()
    }

    /// The day types the schedule suggests, with "Rest" on rest days, from today (tomorrow once today is trained)
    /// through `through`. Days with a plan are left out: the plan wins, and moves the rotation on.
    func suggestedDayTypes(through: DayDate) -> [DayDate: String] {
        let planned = plans.plans.mapValues(\.dayName)
        return scheduleSuggestions(schedule, doc, settings, now, split: rotationDays, planned: planned, through: through)
    }

    /// This week as done, planned, rest or none for Home's strip (see `weekStrip`). Plans and the schedule fill the coming days.
    func weekStrip() -> [WeekDay] {
        if let week = cachedWeek, week.date == todayDate { return week.days }
        let days = workedOutWeek(0)
        cachedWeek = (todayDate, days)
        return days
    }

    /// The week `weeks` after this one (before it, below 0).
    func weekStrip(_ weeks: Int) -> [WeekDay] {
        let current = weekStrip()
        guard weeks != 0 else { return current }
        if let week = cachedWeeks[weeks] { return week }
        let days = workedOutWeek(weeks)
        cachedWeeks[weeks] = days
        return days
    }

    private func workedOutWeek(_ weeks: Int) -> [WeekDay] {
        DossierCore.weekStrip(doc, settings, schedule, now, split: rotationDays, planned: plans.plans.mapValues(\.dayName),
                              away: Set(plans.plans.values.lazy.filter(\.isAway).map(\.date)), weeks: weeks)
    }

    /// A past day with nothing logged on it: a rest day, unless it is before the first workout.
    func wasRestDay(_ date: DayDate) -> Bool {
        date < todayDate && (plans.plan(on: date)?.isRest == true || DossierCore.wasRestDay(doc, date, now))
    }

    // MARK: Time away

    /// The trip today belongs to, while nothing is logged today.
    var tripToday: ClosedRange<DayDate>? { today.started ? nil : trip(on: todayDate) }

    func trip(on day: DayDate) -> ClosedRange<DayDate>? { DossierCore.trip(plans.plans, on: day) }

    /// The first day a trip can take: today, or tomorrow once today has a workout.
    var firstFreeDay: DayDate {
        today.started ? todayDate.adding(days: 1) : DossierCore.firstFreeDay(doc, now)
    }

    /// Away from `start` through `end`: rest days, with the workouts waiting behind them. In place of `trip` when that is
    /// the one being changed.
    func goAway(from start: DayDate, until end: DayDate, moving trip: ClosedRange<DayDate>? = nil) {
        replacePlans(plansAway(from: start, until: end, moving: trip))
    }

    private func plansAway(from start: DayDate, until end: DayDate, moving trip: ClosedRange<DayDate>?) -> [DayDate: PlannedWorkout] {
        guard let trip else {
            return goingAway(plans.plans, from: start, until: end, schedule, doc, now, split: rotationDays)
        }
        return movingTrip(plans.plans, trip, from: start, until: end, schedule, doc, now, split: rotationDays)
    }

    /// Back on `day`: the rest of its trip is ordinary days again.
    func backEarly(on day: DayDate) {
        replacePlans(DossierCore.backEarly(plans.plans, on: day, schedule, doc, now, split: rotationDays))
    }

    private func replacePlans(_ next: [DayDate: PlannedWorkout]) {
        do { try plans.replace(next) } catch { StorageProblem.saveFailed("plans", error) }
        restOverride = nil
        selectDay(nil)
        refreshAll()
    }

    /// The first workout once a trip from `start` through `end` is over, before it is saved.
    func workoutAfterTrip(from start: DayDate, until end: DayDate,
                          moving trip: ClosedRange<DayDate>? = nil) -> (day: DayDate, name: String)? {
        firstWorkout(after: end, plansAway(from: start, until: end, moving: trip), schedule, doc, settings, now, split: rotationDays)
    }

    /// The first workout after `day`, as planned or suggested now.
    func nextWorkout(after day: DayDate) -> (day: DayDate, name: String)? {
        firstWorkout(after: day, plans.plans, schedule, doc, settings, now, split: rotationDays)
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
        if let plan = savedPlan(on: date) {
            return plan.isRest ? .rest(planned: true) : .workout(plan, planned: true)
        }
        if let suggestion = suggestedDayTypes(through: date)[date] {
            return isRestDay(suggestion) ? .rest(planned: false) : .workout(suggestedPlan(suggestion, on: date), planned: false)
        }
        return .nothing
    }

    /// The nudge for an exercise: what the last session reached and the next small step (see `progressionHint`).
    func progressionHint(_ name: String) -> ProgressionHint? {
        DossierCore.progressionHint(doc, settings, name, now, units: prefs.logUnit)?.displayed(scale(for: name))
    }

    func repRange(_ name: String) -> ClosedRange<Int> {
        // What shows a range is drawn again at each step of its − and +.
        _ = rangeSteps.count
        return DossierCore.repRange(settings, name)
    }

    /// "Last done Dec 14". Not "same exercises as": the list comes from more than the last one (`routine`). Empty when
    /// it was never done.
    func suggestionLabel(_ dayName: String) -> String {
        guard let basis = suggestionBasis(dayName) else { return "" }
        return "Last done \(basis.date().formatted(.dateTime.month(.abbreviated).day()))"
    }

    /// The date of the session a suggested `dayName` day is based on.
    func suggestionBasis(_ dayName: String) -> DayDate? {
        DossierCore.suggestionBasis(doc, dayName: dayName, now)
    }

    /// A full workout of `dayName` for `day`: the exercises, sets and weights the workout screen would offer now, at the
    /// day's own effort or at another (`effort`).
    func suggestedPlan(_ dayName: String, on day: DayDate, effort picked: Effort? = nil) -> PlannedWorkout {
        if isActivityDay(dayName) { return PlannedWorkout(date: day, dayName: dayName, exercises: []) }
        let own = dayEffort(on: day), effort = picked ?? own
        // Only the day's own is kept.
        let before = cachedPreview
        defer { if effort != own { cachedPreview = before } }
        if effort == own, let cachedPreview, cachedPreview.date == day, cachedPreview.dayName == dayName { return cachedPreview }
        if let starter = starterNames(dayName) {
            let result = PlannedWorkout(date: day, dayName: dayName, exercises: starter.map {
                PlannedExercise(name: $0, sets: starterSets($0, on: day, effort: effort))
            })
            cachedPreview = result
            return result
        }
        // Today's is the very list Today shows.
        if day == todayDate {
            let result = PlannedWorkout(date: day, dayName: dayName, exercises: predictedItems(dayName, effort: today.started ? picked : effort).map {
                PlannedExercise(name: $0.name, sets: $0.sets)
            })
            cachedPreview = result
            return result
        }
        // The day's own effort: a weekday with other training (Settings) starts easier, like Home does for today.
        let result = suggestedWorkout(doc, settings, dayName: dayName, on: day, now, effort: effort,
                                      place: dayPlace(on: day), units: prefs.logUnit)
        cachedPreview = result
        return result
    }

    /// The preset's sets for `name`: three, each as the workout screen would fill it in (blank weight on a new
    /// exercise), at the effort and place of `day`.
    func starterSets(_ name: String, on day: DayDate, effort: Effort? = nil) -> [SetInput] {
        let effort = effort ?? dayEffort(on: day), place = dayPlace(on: day)
        var sets: [SetInput] = []
        // An easier day has a set less, as every other list.
        let count = PresetProgram.sets(starterSplit)
        for _ in 0..<(effort == .full ? count : max(1, count - 1)) {
            sets.append(prefill(doc, settings, name, today: sets, now, effort: effort, place: place,
                                units: prefs.logUnit))
        }
        return sets
    }

    /// The sets an exercise added to the plan of `day` or to a past day starts with: what the workout screen would offer
    /// there. At the day's own effort and place, as the rest of its list (`suggestedPlan`): today's light day says nothing
    /// about Friday, and its numbers would pass for typed ones there.
    func suggestedSets(_ name: String, on day: DayDate, effort: Effort? = nil) -> [SetInput] {
        let effort = effort ?? dayEffort(on: day), place = dayPlace(on: day)
        if let predicted = predictedSets(doc, settings, name, now, effort: effort, place: place,
                                         units: prefs.logUnit) { return predicted }
        let n = targetSets(doc, settings, name, now, effort: effort, place: place)
        var sets: [SetInput] = []
        for _ in 0..<max(1, n) { sets.append(prefill(doc, settings, name, today: sets, now, effort: effort, place: place, units: prefs.logUnit)) }
        return sets
    }

    /// The sets of each of a plan's `exercises` on `day` at another effort: what was suggested follows, what was typed stays
    /// (`refitted`).
    func sets(of exercises: [PlannedExercise], on day: DayDate, dayName: String, from old: Effort, to new: Effort) -> [[SetInput]] {
        let place = dayPlace(on: day)
        let fitted = refitted(PlannedWorkout(date: day, dayName: dayName, exercises: exercises), doc, settings, now,
                              from: old, to: new, oldPlace: place, place: place, units: prefs.logUnit).exercises
        guard let starter = starterNames(dayName) else { return fitted.map(\.sets) }
        // A preset never trained yet has its own number of sets.
        let names = Set(starter.map(key))
        return zip(exercises, fitted).map { before, after in
            guard names.contains(key(before.name)), before.sets == starterSets(before.name, on: day, effort: old).map(\.plain)
            else { return after.sets }
            return starterSets(before.name, on: day, effort: new).map(\.plain)
        }
    }

    // MARK: Past days

    /// Writes a workout on a past day that was never logged (or adds to the one there).
    func logPastWorkout(on day: DayDate, dayName: String, _ exercises: [PlannedExercise], cardio: [CardioEntry] = []) {
        apply(insertWorkout(text, on: day, dayName: dayName, exercises, now, cardio: cardio))
    }

    /// Adds exercises to a workout already in the log (`entry` as `WorkoutDay.entry` gives it).
    func addToWorkout(entry: Int, _ exercises: [PlannedExercise], cardio: [CardioEntry] = []) {
        apply(addExercises(text, entry: entry, exercises, cardio: cardio))
    }

    /// Removes an exercise (sets, warm-ups, notes) from any logged workout. Today's goes through the workout's own
    /// delete, which also resets the timer and selection.
    func removeExercise(entry: Int, _ name: String) {
        if entry == currentEntry {
            deleteExercise(name)
        } else {
            apply(DossierCore.deleteExercise(text, entry: entry, name, settings))
        }
    }

    /// Removes one cardio bout (its position among the workout's cardio lines).
    func removeCardio(entry: Int, bout: Int) {
        apply(DossierCore.deleteCardio(text, entry: entry, bout: bout))
    }
}

/// A rep range being changed, one tap after the other: everything as it was before the first tap, and what the last
/// one made of it, to tell whether anything else changed since.
struct RangeRun {
    let key: String
    let day: DayDate
    /// Sets logged so far.
    let done: Int
    var rule: ExerciseSetting?
    var range: ClosedRange<Int>
    var plans: [DayDate: PlannedWorkout]
    var plansAfter: [DayDate: PlannedWorkout]
    /// The numbers on the tiles, and whether they were changed by hand.
    var byHand: Bool
    var draft: SetInput?
    var draftAfter: SetInput?
    var draftRange: ClosedRange<Int>
}
