import Foundation

// Rest days, the schedule (rotation or weekly) that suggests them, and the double-progression nudge. No UIKit.

/// The day type of a rest day. A rest day is planned like any other day, with no exercises.
public let restDayName = "Rest"

/// Whether a day type name is Rest ("rest", " Rest day " and "REST" all are).
public func isRestDay(_ name: String?) -> Bool {
    guard let name, let key = normalizeDay(name).key else { return false }
    return key == "rest" || key == "rest day"
}

public func isCardioDay(_ name: String?) -> Bool {
    guard let name, let key = normalizeDay(name).key else { return false }
    return key == "cardio" || key == "cardio day" || RenamedActivities.shared[key] == RenamedActivities.cardio
}

extension PlannedWorkout {
    /// A planned rest day.
    public var isRest: Bool { isRestDay(dayName) }
}

// MARK: - Schedule

/// How coming days are suggested. Rotation: the day types come round as they do today, with a rest day after every
/// `restEvery` workout days. Weekly: each weekday has its own day type or Rest.
public struct Schedule: Codable, Equatable, Sendable {
    public enum Mode: String, Codable, Sendable { case rotation, weekly }

    public var mode: Mode
    /// 1...7: a rest day after this many workout days in a row (rotation).
    public var restEvery: Int
    /// A day type name or "Rest" for each weekday, Sunday first (weekly). Always seven entries.
    public var weekly: [String]
    /// Worked out from the log and not yet touched by the user.
    public var guessed: Bool

    public init(mode: Mode = .rotation, restEvery: Int = 3, weekly: [String] = [], guessed: Bool = true) {
        self.mode = mode
        self.restEvery = min(7, max(1, restEvery))
        self.weekly = Schedule.sevenDays(weekly)
        self.guessed = guessed
    }

    private enum CodingKeys: String, CodingKey { case mode, restEvery, weekly, guessed }

    /// Tolerant: any missing key takes its default.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(mode: try c.decodeIfPresent(Mode.self, forKey: .mode) ?? .rotation,
                  restEvery: try c.decodeIfPresent(Int.self, forKey: .restEvery) ?? 3,
                  weekly: try c.decodeIfPresent([String].self, forKey: .weekly) ?? [],
                  guessed: try c.decodeIfPresent(Bool.self, forKey: .guessed) ?? false)
    }

    private static func sevenDays(_ days: [String]) -> [String] {
        (0..<7).map { i in i < days.count && !days[i].trimmingCharacters(in: .whitespaces).isEmpty ? days[i] : restDayName }
    }

    /// The day type on a weekday (1 Sunday ... 7 Saturday), weekly mode.
    public func day(onWeekday weekday: Int) -> String { weekly[(weekday - 1 + 7) % 7] }
}

/// The user's other day types, in the order the rotation uses them: the user's split when they chose one, else the
/// day types done at least twice in the last twelve workouts, least recently done first (every one if none twice).
/// The next one first when `rotated` (the day type after the last one done).
func rotationCycle(_ doc: Doc, split: [String]?, rotated: Bool = true) -> [String] {
    doc.cache.cycle(DocCache.CycleKey(split: split, rotated: rotated)) { workedOutCycle(doc, split: split, rotated: rotated) }
}

private func workedOutCycle(_ doc: Doc, split: [String]?, rotated: Bool) -> [String] {
    var cycle: [String] = []
    if let split, !split.isEmpty {
        var keys: [(key: String, name: String)] = []
        for d in split {
            let name = d.trimmingCharacters(in: .whitespacesAndNewlines)
            if let k = normalizeDay(name).key, !isRestDay(name), !keys.contains(where: { $0.key == k }) { keys.append((k, name)) }
        }
        // The last workout of the split, whatever was done after it (a core class is a step only in a split it is in).
        let classes = activityKeys(split)
        let start = doc.entries.reversed().lazy
            .compactMap { e in
                e.trains || (!classes.isEmpty && e.hasActivity && e.dayKey.map(classes.contains) ?? false)
                    ? keys.firstIndex { $0.key == e.dayKey } : nil
            }.first
            .map { ($0 + 1) % keys.count } ?? 0
        if !keys.isEmpty { cycle = (rotated ? Array(keys[start...] + keys[..<start]) : keys).map(\.name) }
        return cycle
    }
    var keyed: [String] = []
    for e in doc.entries.reversed() where keyed.count < 12 && e.trains {
        if let key = e.dayKey, !isRestDay(key) { keyed.append(key) }
    }
    keyed.reverse()
    var count: [String: Int] = [:]
    var lastAt: [String: Int] = [:]
    for (i, k) in keyed.enumerated() {
        count[k, default: 0] += 1
        lastAt[k] = i
    }
    var keys = count.keys.filter { count[$0]! >= 2 }
    if keys.isEmpty { keys = Array(count.keys) }
    return keys.sorted { lastAt[$0]! < lastAt[$1]! }.map { latestName(doc, $0) ?? $0 }
}

/// A day type as it was last written on a workout with something logged in it.
private func latestName(_ doc: Doc, _ key: String) -> String? {
    doc.entries.last { $0.dayKey == key && $0.trains }?.dayRaw
}

/// The days with a workout. A class or cardio day counts only when it is in `split`: then it is a step like any other.
private func workedDays(_ doc: Doc, _ now: Date, split: [String]? = nil, calendar: Calendar) -> WorkedDays {
    let today = DayDate(now, calendar: calendar)
    let worked = doc.cache.worked(doc, on: today), classes = activityKeys(split)
    return classes.isEmpty ? worked : worked.counting(classes, doc.cache.dates(doc, on: today))
}

/// The classes and cardio days of a split, by key.
private func activityKeys(_ split: [String]?) -> Set<String> {
    Set((split ?? []).lazy.filter { isActivityDay($0) }.compactMap { normalizeDay($0).key })
}

/// What each weekday (Sunday first) usually was over the last four weeks: the most common day type, or Rest when
/// most of them had no workout. `reliable` when every weekday had the same outcome in at least three of its four.
private func weeklyGuess(_ doc: Doc, _ worked: WorkedDays, _ today: DayDate, _ calendar: Calendar) -> (weekly: [String], reliable: Bool) {
    var weekly: [String] = []
    var reliable = true
    for weekday in 1...7 {
        var count: [String: Int] = [:]
        for back in 1...28 {
            let d = today.adding(days: -back, calendar)
            if d.weekday(calendar) == weekday { count[worked[d]?.first.map { $0.isEmpty ? "?" : $0 } ?? "rest", default: 0] += 1 }
        }
        guard let top = count.max(by: { $0.value != $1.value ? $0.value < $1.value : $0.key > $1.key }) else {
            weekly.append(restDayName)
            reliable = false
            continue
        }
        if top.value < 3 || top.key == "?" { reliable = false }
        weekly.append(top.key == "rest" || top.key == "?" ? restDayName : (latestName(doc, top.key) ?? top.key))
    }
    return (weekly, reliable)
}

/// A starting point for a weekly schedule: what each weekday usually was lately (see `inferSchedule`), reliable
/// or not.
public func weeklyGuess(_ doc: Doc, _ now: Date, calendar: Calendar = .log) -> [String] {
    let today = DayDate(now, calendar: calendar)
    return weeklyGuess(doc, workedDays(doc, now, calendar: calendar), today, calendar).weekly
}

/// The schedule the log suggests. Weekly when, over the last four weeks, every weekday had the same outcome (the
/// same day type, or no workout) in at least three of its four occurrences, with the day types as the majority had
/// them. Otherwise rotation, resting after the typical streak of workout days in a row: the middle length of the
/// finished streaks in the last eight weeks (3 when there are fewer than two). Marked `guessed`.
public func inferSchedule(_ doc: Doc, _ settings: Settings, _ now: Date, calendar: Calendar = .log) -> Schedule {
    let today = DayDate(now, calendar: calendar)
    let worked = workedDays(doc, now, calendar: calendar)

    // Weekly: four weeks, 28 days before today.
    let threeWeeksAgo = today.adding(days: -21, calendar)
    if worked.any(where: { $0 <= threeWeeksAgo }) {
        let guess = weeklyGuess(doc, worked, today, calendar)
        if guess.reliable, guess.weekly.filter({ !isRestDay($0) }).count >= 2 {
            return Schedule(mode: .weekly, restEvery: 3, weekly: guess.weekly, guessed: true)
        }
    }

    // Rotation: finished streaks of workout days in a row, in the last eight weeks.
    var streaks: [Int] = []
    var run = 0
    var started = false
    for back in stride(from: 56, through: 1, by: -1) {
        let d = today.adding(days: -back, calendar)
        if worked.has(d) {
            started = true
            run += 1
        } else if started {
            if run > 0 { streaks.append(run) }
            run = 0
        }
    }
    // The run still going yesterday is not finished, and the first one may have begun before the window.
    let usable = streaks.count > 1 ? Array(streaks.dropFirst()) : []
    var every = 3
    if usable.count >= 2 {
        let sorted = usable.sorted()
        every = sorted[sorted.count / 2]
    }
    return Schedule(mode: .rotation, restEvery: every, guessed: true)
}

/// The day type suggested for each day from today (tomorrow once today has a workout) through `through`, with
/// "Rest" on rest days, following `schedule`. Days in `planned` (day type by date) are never suggested over; they
/// move the rotation on (a planned workout counts as a workout day and as that day type done; a planned rest day
/// starts the count again). In a rotation the next day type is the one done longest ago, logged or planned. Nothing when there is no day type to rotate through yet.
public func scheduleSuggestions(_ schedule: Schedule, _ doc: Doc, _ settings: Settings, _ now: Date,
                                split: [String]? = nil, planned: [DayDate: String] = [:], through: DayDate,
                                calendar: Calendar = .log) -> [DayDate: String] {
    let today = DayDate(now, calendar: calendar)
    let worked = workedDays(doc, now, split: split, calendar: calendar)
    let from = worked.has(today) ? today.adding(days: 1, calendar) : today
    var out: [DayDate: String] = [:]
    var day = from
    var guardCount = 0

    if schedule.mode == .weekly {
        while day <= through && guardCount < 1500 {
            if planned[day] == nil {
                let name = schedule.day(onWeekday: day.weekday(calendar))
                out[day] = isRestDay(name) ? restDayName : name
            }
            day = day.adding(days: 1, calendar)
            guardCount += 1
        }
        return out
    }

    guard var walk = RotationWalk(schedule, doc, worked, from: from, split: split, calendar) else { return [:] }
    while day <= through && guardCount < 1500 {
        if let name = planned[day] {
            walk.take(name, on: day)
        } else {
            let name = walk.next
            out[day] = name
            walk.take(name, on: day)
        }
        day = day.adding(days: 1, calendar)
        guardCount += 1
    }
    return out
}

/// A rotation walked day by day from `from`: what comes next, given what was done or planned before it.
private struct RotationWalk {
    private let restEvery: Int
    private let cycle: [String]
    private let keys: [String]
    private var streak = 0
    private var lastSeen: [String: DayDate] = [:]

    /// Nil when there is no day type to rotate through yet.
    init?(_ schedule: Schedule, _ doc: Doc, _ worked: WorkedDays, from: DayDate, split: [String]?,
          _ calendar: Calendar) {
        restEvery = schedule.restEvery
        cycle = rotationCycle(doc, split: split)
        guard !cycle.isEmpty else { return nil }
        keys = cycle.map { normalizeDay($0).key ?? $0.lowercased() }
        var back = from.adding(days: -1, calendar)
        while worked.has(back) && streak < 60 {
            streak += 1
            back = back.adding(days: -1, calendar)
        }
        for k in keys { lastSeen[k] = worked.byKey[k]?.filter { $0 < from }.max() }
    }

    func contains(_ name: String) -> Bool { normalizeDay(name).key.map(keys.contains) ?? false }

    /// The order follows what was done most recently: the next day type is the one done (or planned, or already
    /// suggested) longest ago, so Legs, Pull, Push last week means Legs, Pull, Push again, and a plan that changes
    /// the order changes it for every suggestion after it. The cycle's own order only breaks ties (never done).
    var next: String { restDue ? restDayName : nextWorkout }

    var restDue: Bool { streak >= restEvery }

    /// The day type whose turn it is, a rest day due or not.
    var nextWorkout: String {
        var best = 0
        for j in keys.indices.dropFirst() {
            switch (lastSeen[keys[j]], lastSeen[keys[best]]) {
            case (nil, .some): best = j
            case let (a?, b?) where a < b: best = j
            default: break
            }
        }
        return cycle[best]
    }

    mutating func take(_ name: String, on day: DayDate) {
        if isRestDay(name) {
            streak = 0
        } else {
            streak += 1
            if let k = normalizeDay(name).key, keys.contains(k) { lastSeen[k] = day }
        }
    }
}

/// `plans` with the coming ones brought back in the order of the rotation. A saved plan is for the next Push, not
/// for a date: every day off pushes the workouts back, in their order, until one is logged. A plan whose day went by
/// untrained comes along, and its exercises and sets move with it, to the nearest day the rotation has that workout
/// on. A workout the user picked over the schedule's (`chosen`, cleared here when it is what the schedule has anyway)
/// keeps its date unless a day off leaves workouts that come before it (`turn`). Rest days follow the order too,
/// except one the user picked. What stays on its date: that one, workouts outside the rotation (a class, cardio) and
/// days already trained, the days of a trip (`goingAway`) and a workout from a coach (`Assigned`). A weekly schedule goes by dates, so nothing moves.
/// `displaced` are plans that just lost their day, to another workout or to a trip; they wait for their next turn too.
public func plansFollowingSchedule(_ plans: [DayDate: PlannedWorkout], _ schedule: Schedule, _ doc: Doc, _ now: Date,
                                   split: [String]? = nil, displaced: [PlannedWorkout] = [],
                                   calendar: Calendar = .log) -> [DayDate: PlannedWorkout] {
    let today = DayDate(now, calendar: calendar)
    let worked = workedDays(doc, now, split: split, calendar: calendar)
    let from = worked.has(today) ? today.adding(days: 1, calendar) : today
    guard schedule.mode == .rotation,
          var walk = RotationWalk(schedule, doc, worked, from: from, split: split, calendar) else { return plans }
    let lifting = worked.byKey.filter { walk.contains($0.key) }.values
    let lastLift = lifting.compactMap { $0.max() }.max()
    // The days that went by without their workout, since the last one done.
    let missed = plans.values.filter { plan in
        plan.date < today && lastLift.map { plan.date > $0 } ?? true && walk.contains(plan.dayName) && !plan.isAssigned
    }.sorted { $0.date < $1.date }
    guard let last = (Array(plans.keys) + displaced.map(\.date)).max(),
          last >= from || !missed.isEmpty || !displaced.isEmpty else { return plans }

    func key(_ name: String) -> String? { normalizeDay(name).key }
    var out = plans
    /// Plans that go with the next day of their workout, and those days.
    var waiting: [PlannedWorkout] = []
    var slots: [String: [DayDate]] = [:]
    func wait(_ plan: PlannedWorkout) {
        // Only a workout picked, with nothing of its own to bring along.
        guard !plan.exercises.isEmpty || plan.effort != nil || plan.note != nil else { return }
        var plan = plan
        plan.chosen = nil
        plan.turn = nil
        // Off its date, it is a plan like any other.
        plan.assigned = nil
        waiting.append(plan)
    }
    /// Workouts picked over the schedule's, on or past their date.
    var picks: [PlannedWorkout] = []
    for plan in missed {
        out[plan.date] = nil
        if plan.chosen == true { picks.append(plan) } else { wait(plan) }
    }
    for plan in displaced where walk.contains(plan.dayName) { wait(plan) }

    var workouts = 0
    func isReady(_ plan: PlannedWorkout) -> Bool {
        guard let turn = plan.turn else { return true }
        let since = lifting.reduce(into: Set<DayDate>()) { $0.formUnion($1.lazy.filter { $0 >= turn.since && $0 < from }) }
        return workouts + since.count >= turn.before
    }
    // Past the last plan far enough for every day type to come round again.
    let end = max(last, from).adding(days: 60, calendar)
    var day = from
    var guardCount = 0
    while day <= end && guardCount < 1500 {
        let scheduled = walk.next
        let inTurn = walk.nextWorkout
        var taken = scheduled
        var here = plans[day]
        if let plan = here, !plan.isRest, !plan.isAssigned, plan.chosen == true, walk.contains(plan.dayName) {
            var pick = plan
            if pick.turn == nil { pick.turn = .init(since: from, before: workouts) }
            picks.append(pick)
            out[day] = nil
            here = nil
        }
        if let plan = here, plan.isAway || plan.isAssigned {
            taken = plan.dayName
        } else if let plan = here, plan.isRest, isRestDay(scheduled) {
            out[day]?.chosen = nil
        } else if let plan = here, plan.isRest ? plan.chosen == true : !walk.contains(plan.dayName) {
            taken = plan.dayName
        } else {
            if here != nil { out[day] = nil }
            if let i = picks.firstIndex(where: { isReady($0) && ($0.date == day || !walk.restDue) }) {
                var pick = picks.remove(at: i)
                pick.date = day
                taken = pick.dayName
                if key(pick.dayName) != key(inTurn) {
                    out[day] = pick
                } else if walk.restDue {
                    // Planned instead of the rest day that was due, in the usual order.
                    pick.chosen = false
                    pick.turn = nil
                    out[day] = pick
                } else {
                    // The suggested one again.
                    if let k = key(scheduled) { slots[k, default: []].append(day) }
                    wait(pick)
                }
                if let here, !here.isRest { wait(here) }
            } else if let here, here.chosen == false, walk.restDue, key(here.dayName) == key(inTurn) {
                taken = here.dayName
                out[day] = here
            } else {
                if !walk.restDue, let k = key(scheduled) { slots[k, default: []].append(day) }
                if let here, !here.isRest { wait(here) }
            }
        }
        if walk.contains(taken) { workouts += 1 }
        walk.take(taken, on: day)
        day = day.adding(days: 1, calendar)
        guardCount += 1
    }
    // The nearest day of the workout, the later of two as near, and two plans of one workout stay in their order.
    for var plan in waiting.sorted(by: { $0.date < $1.date }) {
        guard let k = key(plan.dayName), let days = slots[k] else { continue }
        let at = plan.date.date(calendar)
        func distance(_ d: DayDate) -> TimeInterval { abs(d.date(calendar).timeIntervalSince(at)) }
        guard let i = days.indices.reversed().min(by: { distance(days[$0]) < distance(days[$1]) }) else { continue }
        plan.date = days[i]
        out[days[i]] = plan
        slots[k] = Array(days[(i + 1)...])
    }
    return out
}

/// `plans` without the exercises of those that hold just what is suggested for their day anyway: they then follow
/// each new workout like any suggestion, instead of staying as they were when they were saved. Only the workout is
/// kept of one picked over the schedule's, and with it the effort picked for one and its note. A plan changed by hand is left alone.
public func plansWithoutCopies(_ plans: [DayDate: PlannedWorkout], from today: DayDate,
                               suggested: (PlannedWorkout) -> [PlannedExercise]) -> [DayDate: PlannedWorkout] {
    var out = plans
    for (day, plan) in plans where day >= today && !plan.exercises.isEmpty && plan.supersets == nil && !plan.isAssigned {
        guard plan.exercises == suggested(plan) else { continue }
        out[day]?.exercises = []
        if plan.chosen == nil, plan.effort == nil, plan.note == nil { out[day] = nil }
    }
    return out
}

/// `plans` with `name` as the workout (or Rest) of `day`, picked over what was there. Picking what the schedule has
/// that day anyway takes the pick back. A plan it replaces keeps its exercises for the next day of its own workout,
/// and the days after follow the order: a class, cardio or rest does not use up the lifting day it replaced.
public func pickingWorkout(_ name: String, on day: DayDate, _ plans: [DayDate: PlannedWorkout], _ schedule: Schedule,
                           _ doc: Doc, _ settings: Settings, _ now: Date, split: [String]? = nil,
                           calendar: Calendar = .log) -> [DayDate: PlannedWorkout] {
    let key = normalizeDay(name).key
    func same(_ other: String?) -> Bool { other.map { normalizeDay($0).key == key } ?? false }
    let displaced = plans[day]
    if same(displaced?.dayName) { return plans }
    var open = plans
    open[day] = nil
    func followed() -> [DayDate: PlannedWorkout] {
        plansFollowingSchedule(open, schedule, doc, now, split: split, displaced: [displaced].compactMap { $0 },
                               calendar: calendar)
    }
    let back = followed()
    let suggested = scheduleSuggestions(schedule, doc, settings, now, split: split, planned: back.mapValues(\.dayName),
                                        through: day, calendar: calendar)
    if same(back[day]?.dayName ?? suggested[day]) { return back }
    open[day] = PlannedWorkout(date: day, dayName: name, exercises: [], chosen: true)
    return followed()
}

/// The date of the session a suggested `dayName` day is based on: the last one of that day type. Nil when there is
/// none (and for Rest).
public func suggestionBasis(_ doc: Doc, dayName: String, _ now: Date, calendar: Calendar = .log) -> DayDate? {
    guard !isRestDay(dayName), let key = normalizeDay(dayName).key,
          let index = doc.entries.lastIndex(where: { $0.dayKey == key && !countingLines($0).isEmpty }) else { return nil }
    let dates = entryDays(doc, now, calendar: calendar)
    return dates.indices.contains(index) ? dates[index] : nil
}

// MARK: - Week strip

/// One day of the week strip on Home.
public struct WeekDay: Equatable, Sendable {
    public enum State: Equatable, Sendable {
        /// A workout was logged that day (its day type, as written in the log).
        case done(String)
        /// A workout is planned or suggested by the schedule (its day type).
        case planned(String)
        /// A rest day: planned, suggested, or gone by with nothing logged.
        case rest
        /// Nothing logged or planned: a day before the first workout of the log, or no day type to suggest.
        case none
    }

    public let date: DayDate
    public let isToday: Bool
    public let state: State
    /// A rest day of a trip (`goingAway`).
    public let away: Bool
}

/// The seven days of the calendar week that holds today (it starts on the calendar's first weekday), or of the one
/// `weeks` after it (before it, below 0), each as done, planned, rest or none. A logged workout wins; then a plan in
/// `planned` (day type by date); then the schedule's suggestion. A past day with nothing logged was a rest day, whatever it
/// was planned as (`wasRestDay`). `away`: the days of trips.
public func weekStrip(_ doc: Doc, _ settings: Settings, _ schedule: Schedule, _ now: Date, split: [String]? = nil,
                      planned: [DayDate: String] = [:], away: Set<DayDate> = [], weeks: Int = 0,
                      calendar: Calendar = .log) -> [WeekDay] {
    let today = DayDate(now, calendar: calendar)
    let first = firstDayOfWeek(today, calendar).adding(days: weeks * 7, calendar)
    let week = (0..<7).map { first.adding(days: $0, calendar) }

    var done: [DayDate: String] = [:]
    let worked = workedDays(doc, now, split: split, calendar: calendar)
    for day in week where worked.has(day) {
        // A day with two workouts shows the one done most often: Push, with a core class after it.
        let main = worked[day]!.first!
        let raw = worked.entries(on: day).last { $0.dayKey ?? "" == main }!.dayRaw ?? ""
        done[day] = raw.trimmingCharacters(in: .whitespaces).isEmpty ? "Workout" : raw
    }
    // A class or cardio on its own doesn't move the schedule on, but its day was no rest day.
    for (entry, day) in zip(doc.entries, doc.cache.dates(doc, on: today))
    where day < today && day >= week[0] && day <= week[6] && !worked.has(day) && entry.hasActivity {
        let raw = (entry.dayRaw ?? "").trimmingCharacters(in: .whitespaces)
        done[day] = raw.isEmpty ? "Workout" : raw
    }
    let suggested = scheduleSuggestions(schedule, doc, settings, now, split: split, planned: planned, through: week[6],
                                        calendar: calendar)
    return week.map { d in
        let state: WeekDay.State
        if let name = done[d] {
            state = .done(name)
        } else if d < today {
            state = isRestDay(planned[d]) || wasRestDay(doc, d, now, calendar: calendar) ? .rest : .none
        } else if let name = planned[d] ?? suggested[d] {
            state = isRestDay(name) ? .rest : .planned(name)
        } else {
            state = .none
        }
        return WeekDay(date: d, isToday: d == today, state: state, away: state == .rest && away.contains(d))
    }
}

/// Whether a day with nothing logged on it was a rest day: it has gone by, and the log had begun. The app needn't have
/// been opened that day. Days before the first workout are simply before the log.
public func wasRestDay(_ doc: Doc, _ day: DayDate, _ now: Date, calendar: Calendar = .log) -> Bool {
    let today = DayDate(now, calendar: calendar)
    guard day < today else { return false }
    return zip(doc.entries, doc.cache.dates(doc, on: today)).contains { $1 < day && $0.hasActivity }
}

/// The first day of the week `day` is in, as the calendar starts its weeks.
public func firstDayOfWeek(_ day: DayDate, _ calendar: Calendar = .log) -> DayDate {
    day.adding(days: -((day.weekday(calendar) - calendar.firstWeekday + 7) % 7), calendar)
}

/// A one-line summary of exercise names for Home: as many as fit in `maxChars` joined with commas, then " +N" for the
/// rest. The first name is always shown, however long.
public func exerciseSummaryLine(_ names: [String], maxChars: Int = 34) -> String {
    var shown: [String] = []
    var length = 0
    for name in names {
        let next = shown.isEmpty ? name.count : length + 3 + name.count
        if !shown.isEmpty && next > maxChars { break }
        shown.append(name)
        length = next
    }
    let rest = names.count - shown.count
    return shown.joined(separator: ", ") + (rest > 0 ? " +\(rest)" : "")
}

// MARK: - Double progression

/// The top of the rep range when no setting says otherwise.
public let builtinTopReps = 10

/// The rep range of every exercise without its own: up to "Reps to move up" in Settings and from four under it, so 6 to
/// 10 until that is changed.
public func defaultRepRange(_ settings: Settings) -> ClosedRange<Int> {
    let set = settings.defaults?.target.flatMap { $0.isFinite ? $0 : nil } ?? Double(builtinTopReps)
    let top = Int(min(40, max(1, set.rounded())))
    return max(1, top - 4)...top
}

/// `settings` with "Reps to move up" at `reps`.
public func settingTopReps(_ settings: Settings, _ reps: Int) -> Settings {
    var out = settings
    var defaults = settings.defaults ?? ExerciseSetting()
    defaults.target = reps == builtinTopReps ? nil : Double(reps)
    out.defaults = defaults.isEmpty ? nil : defaults
    return out
}

/// The rep range an exercise is worked in: its own, or the one for all (`defaultRepRange`).
public func repRange(_ settings: Settings, _ name: String) -> ClosedRange<Int> {
    let key = exerciseKey(name, settings.aliases)
    let rule = settings.exercises[key], usual = defaultRepRange(settings)
    if rule?.repLow != nil || rule?.repHigh != nil {
        let low = rule?.repLow ?? usual.lowerBound
        let high = rule?.repHigh ?? usual.upperBound
        return min(low, high)...max(low, high)
    }
    return usual
}

/// Plain bench used to have a range of 1 to 4 when nothing was saved. For a log that already has bench in it, that
/// range is written down, so its suggestions stay as they were; every new log starts at 6 to 10.
public func keepingOldBenchRange(_ settings: Settings, _ doc: Doc) -> Settings {
    var out = settings
    let logged = Set(doc.entries.flatMap(countingLines).compactMap { $0.name.map { exerciseKey($0, settings.aliases) } })
    for key in ["bench", "bench press"] where logged.contains(key) {
        let rule = settings.exercises[key]
        if rule?.repLow == nil, rule?.repHigh == nil { out = settingRepRange(out, key, 1...4) }
    }
    return out
}

/// `settings` with the rep range of `name` set (the default range clears it). `day` is when it was changed, so what
/// was lifted for the old range is moved into the new one (`RangeChange`); back at the range that day began with,
/// nothing was changed.
public func settingRepRange(_ settings: Settings, _ name: String, _ range: ClosedRange<Int>, on day: DayDate? = nil) -> Settings {
    var out = settings
    let key = exerciseKey(name, settings.aliases)
    var rule = out.exercises[key] ?? ExerciseSetting()
    if range == defaultRepRange(settings) {
        rule.repLow = nil
        rule.repHigh = nil
    } else {
        rule.repLow = range.lowerBound
        rule.repHigh = range.upperBound
    }
    if let day {
        let old = rule.rangeChange.flatMap { $0.day == day ? $0.range : nil } ?? repRange(settings, name)
        rule.rangeChange = old == range ? nil : RangeChange(day: day, from: old)
    }
    out.exercises[key] = rule.isEmpty ? nil : rule
    return out
}

/// What the last session of an exercise reached, and a gentle next step: one more rep until the top of the range,
/// then a little more weight back at the bottom of it.
public struct ProgressionHint: Equatable, Sendable {
    /// The last session's top set: the heaviest, the most reps among equals.
    public let last: SetInput
    public let next: SetInput
    public let range: ClosedRange<Int>

    public func displayed(_ scale: WeightScale) -> ProgressionHint {
        ProgressionHint(last: scale.set(last), next: scale.set(next), range: range)
    }

    private func weightText(_ s: SetInput) -> String? {
        if case let .number(w)? = s.weight, w > 0 { return jsNumber(w) }
        return nil
    }

    /// "Last: 135 × 8", or "Last: 12 reps" for bodyweight.
    public var lastText: String {
        if let w = weightText(last) { return "Last: \(w) × \(last.countText)" }
        return "Last: \(last.countText) \(last.count == 1 ? "rep" : "reps")"
    }

    /// "Try 135 × 9", or "Try 13 reps".
    public var tryText: String {
        if let w = weightText(next) { return "Try \(w) × \(next.countText)" }
        return "Try \(next.countText) \(next.count == 1 ? "rep" : "reps")"
    }
}

/// The double-progression nudge for `name`, from its last session before today; nil without history, or when the
/// last top set was Max. Same rule as `nextSetTarget`.
public func progressionHint(_ doc: Doc, _ settings: Settings, _ name: String, _ now: Date, units: String = "lb",
                            place: Place = .gym, calendar: Calendar = .log) -> ProgressionHint? {
    if usesTime(doc, settings, name) { return nil }
    let history = recentReferenceDays(doc, settings, name, now, place: place, calendar: calendar)
    guard let (sets, day) = history.last else { return nil }
    let key = exerciseKey(name, settings.aliases)
    let assisted = isAssisted(key)
    func load(_ s: SetInput) -> Double {
        if assisted { return -(assistance(s.weight) ?? .infinity) }
        if case let .number(w)? = s.weight { return w }
        return -.infinity
    }
    var topIndex = 0
    for (i, s) in sets.enumerated().dropFirst() {
        if case .max? = s.weight { return nil }
        if load(s) > load(sets[topIndex]) || (load(s) == load(sets[topIndex]) && s.reps > sets[topIndex].reps) {
            topIndex = i
        }
    }
    let top = sets[topIndex]
    if case .max? = top.weight { return nil }
    let prior = history.count >= 2 ? history[history.count - 2] : nil
    let previous = prior.flatMap { topIndex < $0.sets.count ? (set: $0.sets[topIndex], day: $0.day) : nil }
    let range = repRange(settings, name)
    var next = movedOn(top, on: day, previous: previous, settings, key, units: units, assisted: assisted)
    if pickedWeight(doc, settings, name, now, place: place, calendar: calendar) != nil,
       let picked = predictedSets(doc, settings, name, now, place: place, units: units, calendar: calendar),
       topIndex < picked.count { next = picked[topIndex] }
    return ProgressionHint(last: top, next: next, range: range)
}

/// The next step for one set. The weight stays and the aim is one more rep, never past the top of the range.
/// The weight goes up one `step` (5 lb or 2.5 kg unless given) only when this set and the same set last time both reached that top;
/// the new aim is one rep under the top. Bodyweight has no weight to add, so it is one more rep. Max stays Max.
/// `assisted`: the weight is help, so it goes down one step instead, and from the last step to none (bodyweight).
public func nextSetTarget(_ set: SetInput, previous: SetInput? = nil, range: ClosedRange<Int>, units: String = "lb",
                          step: Double? = nil, assisted: Bool = false) -> SetInput {
    if case .max? = set.weight { return set }
    var next = set
    let top = range.upperBound
    if case let .number(w)? = set.weight, w > 0 {
        let atTop = set.reps >= top
        let previousAtTop: Bool = {
            guard let previous, case let .number(pw)? = previous.weight, pw > 0 else { return false }
            return previous.reps >= top
        }()
        if atTop && previousAtTop {
            let step = step.flatMap { $0 > 0 ? $0 : nil } ?? loadableStep(units)
            next.weight = !assisted ? .number(w + step) : w > step ? .number(w - step) : nil
            next.reps = max(1, top - 1)
        } else {
            next.reps = min(top, set.reps + 1)
        }
    } else {
        next.reps = set.reps + 1
    }
    return next
}

/// Each set of the last session of an exercise, moved on by nextSetTarget, using the same set from the session
/// before that. Nil without history. `place` uses that place's own sessions. A light day eases every
/// weight to about 85% (more help for an assisted exercise). As many sets as `targetSets`: one fewer on Maintain and
/// Light, and a set to failure last time, which gives no reps to go on, counts as one more like the set before it.
/// A weight picked for today wins (`pickedSets`).
public func predictedSets(_ doc: Doc, _ settings: Settings, _ name: String, _ now: Date,
                          effort: Effort = .full, place: Place = .gym, units: String = "lb",
                          calendar: Calendar = .log) -> [SetInput]? {
    if usesTime(doc, settings, name) {
        let sessions = referenceSessions(doc, exerciseKey(name, settings.aliases), beforeIndex(doc, now, calendar),
                                         settings.aliases, place: place)
        return timedSets(doc, settings, name, sessions, effort: effort, units: units)?.map { bandFitted($0, doc, settings, name) }
    }
    let usual = usualSets(doc, settings, name, now, effort: effort, place: place, units: units, calendar: calendar)
    return pickedSets(doc, settings, name, now, usual: usual, effort: effort, place: place, units: units,
                      calendar: calendar) ?? usual
}

private func usualSets(_ doc: Doc, _ settings: Settings, _ name: String, _ now: Date, effort: Effort,
                       place: Place, units: String, calendar: Calendar) -> [SetInput]? {
    let key = exerciseKey(name, settings.aliases)
    let sessions = referenceSessions(doc, key, beforeIndex(doc, now, calendar), settings.aliases, place: place)
    let history = countedDays(sessions, now, calendar)
    guard let (sets, day) = history.last else { return nil }
    let prior = history.count >= 2 ? history[history.count - 2] : nil
    let assisted = isAssisted(key)
    var out = sets.enumerated().map { i, set in
        movedOn(set, on: day, previous: prior.flatMap { i < $0.sets.count ? (set: $0.sets[i], day: $0.day) : nil },
                settings, key, units: units, assisted: assisted)
    }
    if effort == .light {
        let step = weightStep(doc, settings, name, units: units)
        out = out.map { lightened($0, step: step, assisted: assisted) }
    }
    let usual = sessions.last.map { $0.sets.compactMap(SetInput.init).count } ?? out.count
    let count = effort == .full ? usual : max(1, usual - 1)
    if out.count > count { out.removeLast(out.count - count) }
    while out.count < count, let last = out.last { out.append(last) }
    return out.map { bandFitted($0, doc, settings, name) }
}

/// The prediction for the set after `today`'s, or nil when last time had no set with that number. When the set just
/// logged was not last time's weight, the next one moves by the same amount: 205 and 180 last time, 210 today, so 185.
/// Its reps are last time's then, not one more. `effort` light compares with last time's weight eased the same way.
/// Max, a weight on one side only and "each" against a total say nothing about the next set, so it stays as predicted.
public func predictedNextSet(_ doc: Doc, _ settings: Settings, _ name: String, today: [SetInput], _ now: Date,
                             effort: Effort = .full, place: Place = .gym, units: String = "lb",
                             calendar: Calendar = .log) -> SetInput? {
    let today = today.map(\.plain)
    guard let predicted = predictedSets(doc, settings, name, now, effort: effort, place: place, units: units,
                                        calendar: calendar), today.count < predicted.count else { return nil }
    if usesTime(doc, settings, name) { return nextTimedSet(predicted, today: today) }
    let next = predicted[today.count]
    guard let previous = today.last,
          let (last, day) = recentReferenceDays(doc, settings, name, now, place: place, calendar: calendar).last, !last.isEmpty else { return next }
    let key = exerciseKey(name, settings.aliases)
    let assisted = isAssisted(key)
    let step = weightStep(doc, settings, name, units: units)
    // On from a weight picked for today: the sets still to come move with what was lifted instead of it.
    if pickedWeight(doc, settings, name, now, place: place, calendar: calendar) != nil {
        let planned = predicted[today.count - 1]
        guard previous.pair == planned.pair, let lifted = previous.weight?.value, let weight = planned.weight?.value,
              case let .number(coming)? = next.weight, lifted != weight else { return next }
        var out = next
        let moved = snapWeight(coming + lifted - weight)
        out.weight = assisted && moved <= 0 ? nil : .number(max(assisted ? 0 : min(step, coming), moved))
        return out
    }
    /// Last time's set as today would repeat it: in a rep range changed since, and eased on a light day.
    /// A set to failure last time is not in `last`: like in the prediction, it repeats the set before it.
    func repeated(_ i: Int) -> SetInput {
        var set = last[min(i, last.count - 1)]
        if let change = settings.exercises[key]?.rangeChange, day <= change.day {
            set = fittingRange(set, to: repRange(settings, key), from: change.range, units: units, assisted: assisted)
        }
        return effort == .light ? lightened(set, step: step, assisted: assisted) : set
    }
    let before = repeated(today.count - 1)
    // Another band than last time: on with that one.
    if case .band? = previous.weight {
        var out = next
        if previous.weight != before.weight { out.weight = previous.weight }
        return out
    }
    var out = repeated(today.count)
    // No weight on an assisted exercise is no help: 0. On any other it is bodyweight, which has no number to compare.
    func number(_ set: SetInput) -> Double? { assisted ? assistance(set.weight) : set.weight?.value }
    guard previous.measure == nil, before.measure == nil, out.measure == nil,
          previous.pair == before.pair || previous.weight == nil || before.weight == nil,
          let lifted = number(previous), let then = number(before), let weight = number(out), lifted != then else { return next }
    let moved = snapWeight(weight + lifted - then)
    out.weight = assisted && moved <= 0 ? nil : .number(max(assisted ? 0 : min(step, weight), moved))
    // Where the prediction already had this weight, its reps count.
    return out.weight == next.weight ? next : out
}

// MARK: - "Each" (a dumbbell or weight in each hand)

/// Whether an exercise can be done with a weight in each hand, judged by its name (case-insensitive).
public func supportsEach(_ name: String) -> Bool {
    let n = " " + name.lowercased().replacingOccurrences(of: "-", with: " ") + " "
    // "curl" on its own is a barbell or machine move. Only a dumbbell, one-arm, hammer or concentration curl
    // is a weight in each hand. "Leg curl" is not.
    let phrases = ["dumbbell", "dumb bell", "single arm", "one arm", "single leg", "one leg", "unilateral",
                   "kettlebell", "kettle bell", "hammer curl", "concentration", "lateral raise", "side raise",
                   "front raise", "lunge", "split squat", "bulgarian", "step up", "stepup", "farmer", "suitcase",
                   "kickback", "kick back"]
    if phrases.contains(where: { n.contains($0) }) { return true }
    let words = n.split(separator: " ").map(String.init)
    return words.contains("db") || words.contains("dbs") || words.contains("kb") || words.contains("kbs")
}

/// Whether the exercise can be "each": by name, or because some logged set of it was recorded as each.
public func supportsEach(_ name: String, doc: Doc, _ settings: Settings) -> Bool {
    if supportsEach(name) { return true }
    return doc.cache.isPaired(doc, exerciseKey(name, settings.aliases), settings.aliases)
}

/// The each/total choice to start an exercise with: what the user last set for it, else the last session's
/// first set, else total. Always total when the exercise can't be "each".
public func defaultEach(_ name: String, doc: Doc, _ settings: Settings, lastPair: Bool?) -> Bool {
    guard supportsEach(name, doc: doc, settings) else { return false }
    if let saved = settings.exercises[exerciseKey(name, settings.aliases)]?.each { return saved }
    return lastPair ?? false
}

/// Settings with the each/total choice for an exercise remembered.
public func settingEach(_ settings: Settings, _ name: String, _ each: Bool) -> Settings {
    var out = settings
    let key = exerciseKey(name, settings.aliases)
    var rule = out.exercises[key] ?? ExerciseSetting()
    rule.each = each
    out.exercises[key] = rule
    return out
}
