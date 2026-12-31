import Foundation

// Goals and the dated progress behind the Progress screen. Pure: no UIKit, no SwiftUI.

/// What a goal asks for.
public enum GoalMode: String, Codable, Sendable, CaseIterable {
    /// The estimated one-rep max worked out from any set reaches what `weight` for `reps` is worth.
    case estimated
    /// A real set: `weight` actually lifted for at least `reps` reps.
    case actual
}

/// What a goal without a weight counts.
public enum RepsOf: String, Codable, Sendable {
    /// Reps with the machine's whole stack ("Max").
    case max
    /// Reps with no weight: pull-ups, dips.
    case bodyweight
    /// The seconds of one set, whatever its weight: a plank. They are the goal's `reps`.
    case time
}

/// A target for one exercise: `weight` for `reps` by `date`, or that many reps alone (`repsOf`).
public struct Goal: Codable, Equatable, Sendable {
    public var weight: Double
    public var reps: Int
    /// The target date: the start of its day where the iPhone is now. The day is what is kept. As a moment, Mar 1 set in
    /// New York was Feb 28 in Los Angeles, and a goal reached there on a day that had no workout was open again.
    public var date: Date {
        get { Self.start(day) }
        set { day = DayDate(newValue) }
    }
    private var day: DayDate
    public var mode: GoalMode
    /// The day the goal was reached. It stays reached through later lighter sessions; editing the workout that
    /// reached it so it no longer does opens it again (`reachedChanges`). Nil until reached.
    public var reachedOn: Date? {
        get { reachedDay.map(Self.start) }
        set { reachedDay = newValue.map { DayDate($0) } }
    }
    private var reachedDay: DayDate?
    /// A goal in reps: `weight` is 0 and `mode` a real set. Nil for a weight. Beside `mode`, so an older version of the
    /// app still reads the file.
    public var repsOf: RepsOf?

    /// `reps` in one set, with the whole stack or with no weight.
    public init(reps: Int, of repsOf: RepsOf, date: Date) {
        self.init(weight: 0, reps: reps, date: date, mode: .actual)
        self.repsOf = repsOf
    }

    public init(weight: Double, reps: Int, date: Date, mode: GoalMode = .estimated, reachedOn: Date? = nil) {
        self.weight = weight
        self.reps = reps
        day = DayDate(date)
        self.mode = mode
        reachedDay = reachedOn.map { DayDate($0) }
    }

    private static func start(_ day: DayDate) -> Date { Calendar.log.startOfDay(for: day.date()) }

    /// `date` and `reachedOn` are for versions of the app from before the days were written.
    private enum CodingKeys: String, CodingKey { case weight, reps, date, mode, reachedOn, repsOf, day, reachedDay }

    /// Goals saved before `mode` existed read as `.estimated`.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        weight = try c.decode(Double.self, forKey: .weight)
        reps = try c.decode(Int.self, forKey: .reps)
        day = try c.decodeIfPresent(DayDate.self, forKey: .day) ?? DayDate(c.decode(Date.self, forKey: .date))
        mode = try c.decodeIfPresent(GoalMode.self, forKey: .mode) ?? .estimated
        reachedDay = try c.decodeIfPresent(DayDate.self, forKey: .reachedDay)
            ?? c.decodeIfPresent(Date.self, forKey: .reachedOn).map { DayDate($0) }
        repsOf = (try? c.decodeIfPresent(RepsOf.self, forKey: .repsOf)) ?? nil
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(weight, forKey: .weight)
        try c.encode(reps, forKey: .reps)
        try c.encode(date, forKey: .date)
        try c.encode(day, forKey: .day)
        try c.encode(mode, forKey: .mode)
        try c.encodeIfPresent(reachedOn, forKey: .reachedOn)
        try c.encodeIfPresent(reachedDay, forKey: .reachedDay)
        try c.encodeIfPresent(repsOf, forKey: .repsOf)
    }

    /// Same target (weight, reps and measure): editing only the date keeps a reached goal reached.
    public func sameTarget(as other: Goal) -> Bool {
        weight == other.weight && reps == other.reps && mode == other.mode && repsOf == other.repsOf
    }

    /// The most a goal in reps can ask for.
    public static let mostReps = 100

    /// The time a goal in time asks for; nil for any other goal.
    public var time: SetMeasure? { repsOf == .time ? .seconds(Double(reps)) : nil }

    /// A time to aim for from a longest set of `seconds`: half as long again, 10 seconds to 2 minutes more.
    public static func firstTime(after seconds: Double?) -> Int {
        guard let seconds else { return 60 }
        let more = min(120, max(10, seconds / 2))
        return Int(min(SetMeasure.mostSeconds, ((seconds + more) / 5).rounded() * 5))
    }

    /// What the goal is worth as an estimated one-rep max, so it can sit on the same chart as the sessions.
    public var oneRm: Double { estimate1RM(weight, Double(reps)) ?? weight }

    /// The value to reach on the goal's own measure: the estimated 1RM, the weight itself for a real set, or the reps.
    public var target: Double { repsOf != nil ? Double(reps) : mode == .actual ? weight : oneRm }

    /// What a pound of that measure is worth at the goal's own reps: 211 lb for 5 for a goal at 5 reps, when the set
    /// was 205 for 6. 1 for a real set.
    public var share: Double { mode == .estimated && oneRm > 0 ? weight / oneRm : 1 }
}

/// One session of an exercise, on a real date: its best set by estimated 1RM, or on a chart its heaviest (`chartedPoints`).
public struct ProgressPoint: Equatable, Sendable {
    public let date: Date
    /// The session's best estimate, whichever set `best` is.
    public let oneRm: Double
    public let best: SetInput
    public let setsText: String
    /// "Nov 16".
    public let dayLabel: String
    /// Every set of the session with a number of reps, in order.
    public let sets: [SetInput]
    /// Where the session was (the day line's place tag).
    public let place: Place
    /// An assisted exercise (`isAssisted`): `best` is the set with the least help and `oneRm` is that help below
    /// zero, so higher still means better and a trend up is still progress.
    public let assisted: Bool
    /// It stands on the chart at its estimated max instead of its heaviest weight (Settings, Graph line).
    public let atEstimate: Bool

    public init(date: Date, oneRm: Double, best: SetInput, setsText: String, dayLabel: String,
                sets: [SetInput] = [], place: Place = .gym, assisted: Bool = false, atEstimate: Bool = false) {
        self.atEstimate = atEstimate
        self.assisted = assisted
        self.sets = sets
        self.place = place
        self.date = date
        self.oneRm = oneRm
        self.best = best
        self.setsText = setsText
        self.dayLabel = dayLabel
    }

    /// Its best set used the machine's whole stack ("Max"), which has no number: only its reps compare, so `oneRm` is 0
    /// and `MaxScale` gives it its place on a chart. Only `chartedPoints` makes these.
    public var isMax: Bool { best.weight == .max }

    /// Where the session stands on the chart. Help is drawn below zero, so less of it is higher up.
    public var load: Double {
        if let time = best.seconds { return time }
        // As it is written beside the chart: to the pound.
        if atEstimate { return oneRm.rounded() }
        if assisted { return 0 - (best.weight?.value ?? 0) }
        if let weight = best.weight?.value, weight > 0 { return weight }
        return best.count
    }

    public func load(_ full: MaxScale?) -> Double {
        isMax ? full?.load(best.count) ?? 0 : load
    }
}

private func dayFormatter(_ calendar: Calendar) -> DateFormatter {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.calendar = calendar
    f.timeZone = calendar.timeZone
    f.dateFormat = "MMM d"
    return f
}

/// What a chart or list shows of one exercise, kept until the exercise is done again: `last` is the last workout it is
/// in, and `make` gets the date of each workout.
private func kept<Answer>(_ kind: DocCache.Chart.Kind, _ doc: Doc, _ settings: Settings, _ key: String, last: Int, _ now: Date,
                          _ calendar: Calendar, _ make: ([Date]) -> Answer) -> Answer {
    let dates = entryDates(doc, now, calendar: calendar)
    let chart = DocCache.Chart(kind: kind, key: key, aliases: aliasIndex(settings.aliases), date: dates[last], calendar: calendar)
    return doc.cache.earlier(last + 1, .chart(chart)) { make(dates) }
}

/// What `make` gives for each session of an exercise, those with nothing to show left out. Only a new session, or one that
/// changed, is worked out: `make` gets its place in `workouts` and its date, and may use nothing else that can change.
private func rows<Row>(_ kind: DocCache.RowKind.Kind, _ doc: Doc, _ settings: Settings, _ key: String, _ workouts: [Int],
                       _ dates: [Date], _ calendar: Calendar, _ make: (Int, Date) -> Row?) -> [Row] {
    let kind = DocCache.RowKind(kind: kind, key: key, aliases: aliasIndex(settings.aliases), calendar: calendar)
    return doc.cache.rows(kind, workouts, dates) { make($0, dates[workouts[$0]]) }.compactMap { $0 }
}

/// Oldest first. The log nearly always is already.
private func byDate<Point>(_ points: [Point], _ date: (Point) -> Date) -> [Point] {
    if zip(points, points.dropFirst()).allSatisfy({ date($0) <= date($1) }) { return points }
    return points.enumerated().sorted { a, b in
        let x = date(a.element), y = date(b.element)
        return x != y ? x < y : a.offset < b.offset
    }.map(\.element)
}

/// The sets of a session as `SetInput`s: those with reps (a duration or empty set is left out).
public func setInputs(_ sets: [SetEntry]) -> [SetInput] {
    sets.compactMap { s in
        guard s.seconds == nil, let reps = s.reps, reps >= 1 else { return nil }
        let weight: Weight? = s.weight
        return SetInput(weight: weight, pair: s.pair, count: halfRounded(reps))
    }
}

/// The same with the timed and measured sets in their places, for a list of what was done.
private func shownSets(_ sets: [SetEntry]) -> [SetInput] {
    sets.flatMap { set in set.measure == nil ? setInputs([set]) : [SetInput.logged(set)].compactMap { $0 } }
}

/// The set with the highest estimated 1RM (ties: heavier), or nil when no set can be estimated.
private func bestEstimate(_ sets: [SetEntry]) -> (set: SetInput, oneRm: Double)? {
    var best: (SetEntry, Double, Double)?
    for s in sets {
        guard let w = s.weight?.value, let r = s.reps, let e = estimate1RM(w, r) else { continue }
        if let b = best, e < b.1 || (e == b.1 && w <= b.2) { continue }
        best = (s, e, w)
    }
    guard let (set, oneRm, w) = best else { return nil }
    return (SetInput(weight: .number(w), pair: set.pair, count: halfRounded(set.reps ?? 1)), oneRm)
}

/// The set with the most weight (ties: more reps), with the best estimate of the whole session. Nil when no set can be
/// estimated.
private func heaviestSet(_ sets: [SetEntry]) -> (set: SetInput, oneRm: Double)? {
    guard let oneRm = bestEstimate(sets)?.oneRm else { return nil }
    var best: (set: SetEntry, weight: Double, reps: Double)?
    for s in sets {
        guard let w = s.weight?.value, let r = s.reps, w > 0, r >= 1 else { continue }
        if let b = best, w < b.weight || (w == b.weight && r <= b.reps) { continue }
        best = (s, w, r)
    }
    return best.map { (SetInput(weight: .number($0.weight), pair: $0.set.pair, count: halfRounded($0.reps)), oneRm) }
}

/// The set with the whole stack ("Max") done for the most reps, or nil without one.
private func bestMax(_ sets: [SetEntry]) -> SetInput? {
    setInputs(sets).filter { $0.weight == .max }.max { $0.count < $1.count }
}

/// The set of an assisted exercise with the least help (ties: more reps), with that help below zero.
private func leastAssisted(_ sets: [SetEntry]) -> (set: SetInput, oneRm: Double)? {
    var best: (set: SetInput, score: Double)?
    for s in setInputs(sets) {
        guard let score = assistedScore(s.weight, s.count) else { continue }
        if let b = best, score <= b.score { continue }
        best = (s, score)
    }
    return best.map { ($0.set, 0 - (assistance($0.set.weight) ?? 0)) }
}

/// One point per session of the exercise that has an estimate, oldest first. Full-effort sessions at the gym when
/// there are any (so a light day never looks like a step back), else every session. With `place`, the same rule
/// within that place's sessions only: full-effort ones there if any, else all of them. With `everywhere`, within the
/// sessions of every place together.
public func progressPoints(_ doc: Doc, _ settings: Settings, _ key: String, _ now: Date,
                           place: Place? = nil, everywhere: Bool = false, calendar: Calendar = .log) -> [ProgressPoint] {
    points(doc, settings, key, now, place: place, everywhere: everywhere, calendar: calendar, max: false)
}

/// The sessions of `progressPoints` for a chart, each at its heaviest set: at the weight of its best estimate, a day of
/// 405 for 2 and 365 for 6 dipped to 365. Those done with the whole stack are in it too: a session with a Max set stands
/// for its Max set with the most reps, whatever else it had, since nothing on that machine is heavier. Goals and trends
/// keep to `progressPoints`. Without `place`, a chart is of every place (Henry, 2026-12-27).
public func chartedPoints(_ doc: Doc, _ settings: Settings, _ key: String, _ now: Date,
                          place: Place? = nil, everywhere: Bool = true, calendar: Calendar = .log) -> [ProgressPoint] {
    points(doc, settings, key, now, place: place, everywhere: everywhere, calendar: calendar, max: true)
}

private func points(_ doc: Doc, _ settings: Settings, _ key: String, _ now: Date, place: Place?, everywhere: Bool,
                    calendar: Calendar, max: Bool) -> [ProgressPoint] {
    let sessions = sessionsOf(doc, key, doc.entries.count, settings.aliases, true)
    guard let last = sessions.last else { return [] }
    return kept(.points(max: max, everywhere: everywhere, place), doc, settings, key, last: last.entry.index, now, calendar) { dates in
        // A band has no weight: such an exercise is charted by its reps (`repsPoints`).
        if hasBands(place == nil ? sessions : sessions.filter { tagsOf($0.entry).place == place }) { return [] }
        return progressPoints(doc, settings, key, sessions, dates, place: place, everywhere: everywhere, calendar, max: max)
    }
}

/// The line of a chart that shows estimated maxes: `weighed` (`progressPoints`) at their estimates, and of `charted` the
/// days done with the whole stack, which has none.
public func estimatedLine(charted: [ProgressPoint], weighed: [ProgressPoint]) -> [ProgressPoint] {
    let full = charted.filter(\.isMax), days = Set(full.map(\.date))
    let estimates = weighed.filter { !days.contains($0.date) }.map {
        ProgressPoint(date: $0.date, oneRm: $0.oneRm, best: $0.best, setsText: $0.setsText, dayLabel: $0.dayLabel, sets: $0.sets,
                      place: $0.place, assisted: $0.assisted, atEstimate: true)
    }
    return byDate(full + estimates, \.date)
}

/// Where a chart draws the sessions done with the whole stack ("Max"): above every weight, higher with more reps.
public struct MaxScale: Equatable, Sendable {
    /// The Max line: over the heaviest weight, under every Max set.
    public let base: Double
    /// The step up for one more rep.
    public let perRep: Double
    /// The fewest reps done at Max: one step over the line.
    public let fewest: Double

    /// `weights`: what the other sessions stand at on the same chart. Nil without a Max set.
    public init?(weights: [Double], reps: [Double]) {
        guard let few = reps.min(), let many = reps.max() else { return nil }
        fewest = few
        guard let high = weights.max(), let low = weights.min() else {
            // Nothing but Max: the chart is its reps.
            base = 0
            perRep = 1
            return
        }
        // As much room for the reps as for the weights, and never so little that one weight fills the chart.
        let span = max(high - low, abs(high) * 0.1, 1)
        base = high + span * 0.2
        perRep = span * 0.9 / max(5, many - few + 1)
    }

    public func load(_ reps: Double) -> Double { base + perRep * (reps - fewest + 1) }

    /// The reps drawn at `load`, the other way around.
    public func reps(_ load: Double) -> Double { (load - base) / perRep + fewest - 1 }
}

/// The places an exercise has been logged at: Gym, Apartment, Home, then the user's own by name.
public func progressPlaces(_ doc: Doc, _ settings: Settings, _ key: String) -> [Place] {
    let used = Set(sessionsOf(doc, key, doc.entries.count, settings.aliases, true).map { tagsOf($0.entry).place })
    return Place.builtIn.filter(used.contains)
        + used.filter { !$0.isBuiltIn }.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
}

/// The same from sessions, dates and a formatter worked out once (`progressList` does it for every exercise).
private func progressPoints(_ doc: Doc, _ settings: Settings, _ key: String, _ sessions: [Session], _ dates: [Date],
                            place: Place? = nil, everywhere: Bool, _ calendar: Calendar, max: Bool) -> [ProgressPoint] {
    let assisted = isAssisted(key), label = dayFormatter(calendar)
    var all: [(point: ProgressPoint, full: Bool)] =
        rows(.points(max: max, assisted: assisted), doc, settings, key, sessions.map(\.entry.index), dates, calendar) { i, date in
            let s = sessions[i], tags = tagsOf(s.entry)
            let whole = max && !assisted ? bestMax(s.sets).map { (set: $0, oneRm: 0.0) } : nil
            guard let best = whole ?? (assisted ? leastAssisted(s.sets) : max ? heaviestSet(s.sets) : bestEstimate(s.sets))
            else { return nil }
            return (ProgressPoint(date: date, oneRm: best.oneRm, best: best.set, setsText: s.setsText,
                                  dayLabel: label.string(from: date), sets: setInputs(s.sets), place: tags.place,
                                  assisted: assisted),
                    tags.effort == .full)
        }
    if let place { all = all.filter { $0.point.place == place } }
    let plain = all.filter { $0.full && (place == nil && everywhere || $0.point.place == place ?? .gym) }
    return byDate((plain.isEmpty ? all : plain).map(\.point), \.date)
}

/// One session of an exercise done without added weight: the most reps in one set, on a real date.
public struct RepsPoint: Equatable, Sendable {
    public let date: Date
    /// Whole or half reps (8.5).
    public let reps: Double
    /// "Nov 16".
    public let dayLabel: String
    /// Where the session was (the day line's place tag).
    public let place: Place

    public init(date: Date, reps: Double, dayLabel: String, place: Place = .gym) {
        self.date = date
        self.reps = reps
        self.dayLabel = dayLabel
        self.place = place
    }

    /// The session as a point of the chart weighted lifts have: its best set is its most reps.
    public var charted: ProgressPoint {
        let best = SetInput(weight: nil, count: reps)
        return ProgressPoint(date: date, oneRm: 0, best: best, setsText: best.countText, dayLabel: dayLabel, sets: [best],
                             place: place)
    }
}

/// For exercises with no estimated 1RM (pull ups, dips): one point per session with a bodyweight set, the most
/// reps in a single bodyweight set, oldest first. For one done with bands every set counts. Every session counts, whatever its effort or place.
public func repsPoints(_ doc: Doc, _ settings: Settings, _ key: String, _ now: Date,
                       calendar: Calendar = .log) -> [RepsPoint] {
    let sessions = sessionsOf(doc, key, doc.entries.count, settings.aliases, true)
    guard let last = sessions.last else { return [] }
    return kept(.reps, doc, settings, key, last: last.entry.index, now, calendar) { dates in
        let label = dayFormatter(calendar)
        let bands = hasBands(sessions)
        let points = rows(.reps(bands: bands), doc, settings, key, sessions.map(\.entry.index), dates, calendar) { i, date -> RepsPoint? in
            let s = sessions[i]
            guard let reps = setInputs(s.sets).filter({ bands || $0.weight == nil }).map(\.count).max() else { return nil }
            return RepsPoint(date: date, reps: reps, dayLabel: label.string(from: date), place: tagsOf(s.entry).place)
        }
        return byDate(points, \.date)
    }
}

/// For an exercise counted by time: one point per session with a timed set, the longest of them, oldest first. Every
/// session counts, whatever its effort or place, and the weight on it does not.
public func timePoints(_ doc: Doc, _ settings: Settings, _ key: String, _ now: Date, calendar: Calendar = .log) -> [ProgressPoint] {
    usesTime(doc, settings, key) ? timedSessions(doc, settings, key, now, calendar) : []
}

/// The same whatever the exercise is counted by now: a goal reached in time stays reached.
private func timedSessions(_ doc: Doc, _ settings: Settings, _ key: String, _ now: Date, _ calendar: Calendar) -> [ProgressPoint] {
    let dates = entryDates(doc, now, calendar: calendar), label = dayFormatter(calendar)
    let points = sessionsOf(doc, key, doc.entries.count, settings.aliases, true).compactMap { s -> ProgressPoint? in
        guard let longest = s.sets.compactMap({ SetInput.logged($0)?.seconds }).max() else { return nil }
        let best = SetInput(weight: nil, measure: .seconds(longest)), date = dates[s.entry.index]
        return ProgressPoint(date: date, oneRm: 0, best: best, setsText: best.repsText, dayLabel: label.string(from: date), sets: [best],
                             place: tagsOf(s.entry).place)
    }
    return byDate(points, \.date)
}

private let week: TimeInterval = 7 * 86400

/// Least-squares slope of the estimated 1RM, per week, over the points in the 8 weeks before the latest point.
/// Needs at least 3 points spanning at least 14 days.
public func trendPerWeek(_ points: [ProgressPoint]) -> Double? {
    guard let latest = points.last else { return nil }
    let window = points.filter { $0.date >= latest.date.addingTimeInterval(-8 * week) }
    guard window.count >= 3, let first = window.first,
          latest.date.timeIntervalSince(first.date) >= 14 * 86400 else { return nil }
    let xs = window.map { $0.date.timeIntervalSince(first.date) / week }
    let ys = window.map(\.oneRm)
    let n = Double(window.count)
    let mx = xs.reduce(0, +) / n
    let my = ys.reduce(0, +) / n
    var num = 0.0
    var den = 0.0
    for (x, y) in zip(xs, ys) {
        num += (x - mx) * (y - my)
        den += (x - mx) * (x - mx)
    }
    return den > 0 ? num / den : nil
}

/// Where the trend puts the estimated 1RM on `date`, from the latest point. Nil without a trend.
public func projectedOneRm(_ points: [ProgressPoint], on date: Date) -> Double? {
    guard let latest = points.last, let trend = trendPerWeek(points) else { return nil }
    return latest.oneRm + trend * max(0, date.timeIntervalSince(latest.date)) / week
}

public enum GoalStatus: Equatable, Sendable {
    case reached
    case onPace
    /// The estimated 1RM to gain each week from now to reach the goal on time.
    case behind(perWeekNeeded: Double)
    /// Behind by no more than a normal session's swing on the goal's day (`GoalOutlook`): what is left at the goal's reps.
    case withinReach(toGo: Double)
    /// The goal's day is over and it was not reached: what is left at the goal's reps, nil with nothing to measure.
    case past(toGo: Double?)
    case noTrend
}

/// The value `goal` asks for on the points' own measure. An assisted goal asks for at most that much help, whatever
/// its mode: nothing is estimated from help.
private func target(_ goal: Goal, _ points: [ProgressPoint]) -> (value: Double, estimated: Bool) {
    if goal.repsOf != nil { return (goal.target, false) }
    if points.last?.assisted == true { return (-goal.weight, false) }
    return (goal.target, goal.mode == .estimated)
}

/// The points measured the way `goal` is: as they are for an estimated goal; for a real-set goal, each session's
/// heaviest weight lifted for at least the goal's reps (sessions without such a set are left out). For an assisted
/// exercise, each session's least help for at least the goal's reps. For a goal in reps, the most reps of a session at Max
/// or without weight: `oneRm` is those reps, and `best` has no weight. For a goal in time, the same with its longest set.
public func goalPoints(_ points: [ProgressPoint], _ goal: Goal) -> [ProgressPoint] {
    if goal.repsOf == .time {
        return points.compactMap { p in
            guard let longest = p.sets.compactMap(\.seconds).max(), longest > 0 else { return nil }
            return ProgressPoint(date: p.date, oneRm: longest, best: SetInput(weight: nil, measure: .seconds(longest)), setsText: p.setsText,
                                 dayLabel: p.dayLabel, sets: p.sets, place: p.place)
        }
    }
    if let kind = goal.repsOf {
        return points.compactMap { p in
            let counted = p.sets.filter { !$0.failure && $0.measure == nil && (kind == .max ? $0.weight == .max : $0.weight == nil) }
            guard let most = counted.map(\.count).max(), most > 0 else { return nil }
            return ProgressPoint(date: p.date, oneRm: most, best: SetInput(weight: nil, count: most), setsText: p.setsText,
                                 dayLabel: p.dayLabel, sets: p.sets, place: p.place)
        }
    }
    if points.last?.assisted == true {
        return points.compactMap { p in
            let qualifying = p.sets.filter { $0.reps >= goal.reps }
            guard let set = qualifying.max(by: {
                (assistedScore($0.weight, $0.count) ?? -.infinity) < (assistedScore($1.weight, $1.count) ?? -.infinity)
            }), let help = assistance(set.weight) else { return nil }
            return ProgressPoint(date: p.date, oneRm: 0 - help, best: set, setsText: p.setsText, dayLabel: p.dayLabel,
                                 sets: p.sets, place: p.place, assisted: true)
        }
    }
    guard goal.mode == .actual else { return points }
    return points.compactMap { p in
        let qualifying = p.sets.filter { $0.reps >= goal.reps }
        guard let top = qualifying.compactMap({ $0.weight?.value }).max(),
              let set = qualifying.first(where: { $0.weight?.value == top }) else { return nil }
        return ProgressPoint(date: p.date, oneRm: top, best: set, setsText: p.setsText, dayLabel: p.dayLabel,
                             sets: p.sets)
    }
}

/// The sessions a goal goes by, not yet on its measure: those with a weight, or for a goal in reps the ones with the whole
/// stack or without weight.
public func goalSessions(_ doc: Doc, _ settings: Settings, _ key: String, _ goal: Goal, _ now: Date,
                         calendar: Calendar = .log) -> [ProgressPoint] {
    switch goal.repsOf {
    case nil: return progressPoints(doc, settings, key, now, calendar: calendar)
    case .max: return chartedPoints(doc, settings, key, now, everywhere: false, calendar: calendar)
    case .bodyweight: return repsPoints(doc, settings, key, now, calendar: calendar).map(\.charted)
    case .time: return timedSessions(doc, settings, key, now, calendar)
    }
}

/// Where the lift stands on its way to `goal`: `goalPoints`, but for a real-set goal every session counts for the most
/// its sets are worth at the goal's reps (`worth`), so 290 for 4 is not 30 lb short of 320 for 1. For the bar, the pace
/// and the dates only: whether such a goal is reached is up to `goalPoints`, a set that was lifted.
public func pacePoints(_ points: [ProgressPoint], _ goal: Goal) -> [ProgressPoint] {
    guard goal.mode == .actual, goal.repsOf == nil, points.last?.assisted != true else { return goalPoints(points, goal) }
    return points.compactMap { p in
        var top: (set: SetInput, worth: Double)?
        for set in p.sets {
            guard let weight = set.weight?.value, let value = worth(weight, set.count, at: Double(goal.reps)) else { continue }
            if let top, value <= top.worth { continue }
            top = (set, value)
        }
        guard let top else { return nil }
        return ProgressPoint(date: p.date, oneRm: top.worth, best: top.set, setsText: p.setsText, dayLabel: p.dayLabel,
                             sets: p.sets, place: p.place)
    }
}

/// `points` are on the goal's measure (`goalPoints`); `pace`, what is left is counted from (`pacePoints`), when that is
/// not the same. An estimated goal is reached when the latest estimate is at
/// or past it; a real-set goal as soon as any session has the set.
public func goalStatus(_ goal: Goal, _ points: [ProgressPoint], pace: [ProgressPoint]? = nil, _ now: Date,
                       calendar: Calendar = .log) -> GoalStatus {
    if goal.reachedOn != nil { return .reached }
    // The goal's own day still counts.
    let past = calendar.startOfDay(for: now) > calendar.startOfDay(for: goal.date)
    let pace = pace ?? points
    guard let latest = pace.last else { return past ? .past(toGo: nil) : .noTrend }
    let (target, estimated) = target(goal, pace)
    if estimated ? latest.oneRm >= target : points.contains(where: { $0.oneRm >= target }) { return .reached }
    let gap = target - latest.oneRm
    // An estimate says what is missing at one rep; the goal's own reps ask for less.
    let left = estimated && target > 0 ? gap * goal.weight / target : gap
    if past { return .past(toGo: gap <= 0 ? nil : left) }
    // Strong enough on paper: only the lift itself is missing.
    if gap <= 0 { return .onPace }
    guard trendPerWeek(pace) != nil else { return .noTrend }
    let weeksLeft = goal.date.timeIntervalSince(now) / week
    if let projected = projectedOneRm(pace, on: goal.date), projected >= target { return .onPace }
    // A weaker day inside the normal swing is no setback (Henry, 2026-12-30).
    if let outlook = GoalOutlook(goal, pace, now: now, calendar: calendar), outlook.trend(on: goal.date) + outlook.swing >= target {
        return .withinReach(toGo: left)
    }
    return .behind(perWeekNeeded: gap / max(1, weeksLeft))
}

/// The goal to offer once `goal` is reached: the next step up that `points` (every session, as charted) has not
/// reached yet, for the same reps on the same measure, 12 weeks from now. An assisted goal takes a step less help,
/// and one more rep once it asks for none. A goal in reps takes two more, one in time 15 seconds, 30 from two
/// minutes on and a minute from ten. Steps are whole in the unit shown: 5 lb or 2.5 kg.
public func nextGoal(after goal: Goal, _ points: [ProgressPoint], scale: WeightScale, units: String, _ now: Date,
                     calendar: Calendar = .log) -> Goal? {
    let step = units == "kg" ? 2.5 : 5.0
    let assisted = points.last?.assisted == true
    guard let date = calendar.date(byAdding: .day, value: 84, to: calendar.startOfDay(for: now)) else { return nil }
    if let kind = goal.repsOf {
        // Two reps on, or past the most done so far.
        let most = goalPoints(points, goal).map(\.oneRm).max() ?? 0
        if kind == .time {
            let from = max(Double(goal.reps), most), step: Double = from < 120 ? 15 : from < 600 ? 30 : 60
            let seconds = ((from / step + 0.001).rounded(.down) + 1) * step
            return seconds <= SetMeasure.mostSeconds ? Goal(reps: Int(seconds), of: .time, date: date) : nil
        }
        let reps = max(goal.reps, Int(most.rounded(.down))) + 2
        return reps <= Goal.mostReps ? Goal(reps: reps, of: kind, date: date) : nil
    }
    var next = Goal(weight: goal.weight, reps: goal.reps, date: date, mode: goal.mode)
    var shown = scale.shown(goal.weight)
    for _ in 0..<400 {
        if !assisted {
            shown = ((shown / step + 0.001).rounded(.down) + 1) * step
        } else if shown > 0 {
            shown = max(0, ((shown / step - 0.001).rounded(.up) - 1) * step)
        } else {
            next.reps += 1
        }
        guard next.reps <= 30 else { return nil }
        next.weight = scale.stored(shown)
        if goalStatus(next, goalPoints(points, next), now, calendar: calendar) != .reached { return next }
    }
    return nil
}

/// The day `points` (on the goal's measure, `goalPoints`) first reached `goal`, for goals not yet marked reached.
/// An estimated goal counts from the latest point only, as `goalStatus` does, so it is stamped on the day it is
/// first seen reached; a real-set goal on the first session with the set.
public func firstReached(_ goal: Goal, _ points: [ProgressPoint]) -> Date? {
    guard goal.reachedOn == nil else { return goal.reachedOn }
    let (target, estimated) = target(goal, points)
    guard estimated else { return points.first { $0.oneRm >= target }?.date }
    guard let latest = points.last, latest.oneRm >= target else { return nil }
    return latest.date
}

/// Whether the session that reached a stamped goal still reaches it: a session on `goal.reachedOn`'s day at or
/// past the target. False once that workout is edited below the goal (or removed).
public func stillReached(_ goal: Goal, _ points: [ProgressPoint], calendar: Calendar = .log) -> Bool {
    guard let day = goal.reachedOn else { return false }
    let target = target(goal, points).value
    return points.contains { calendar.isDate($0.date, inSameDayAs: day) && $0.oneRm >= target }
}

/// What changes in the goals' reached days after a change to the log: a goal the log now reaches gets the day it
/// was reached; a reached goal whose workout was edited so it no longer reaches it opens again (nil), unless the
/// log reaches it some other way. A later lighter session never opens a goal: the workout that reached it still does.
public func reachedChanges(_ doc: Doc, _ settings: Settings, _ goals: [String: Goal], _ now: Date,
                           calendar: Calendar = .log) -> [String: Date?] {
    var out: [String: Date?] = [:]
    for (key, goal) in goals {
        let points = goalPoints(goalSessions(doc, settings, key, goal, now, calendar: calendar), goal)
        if goal.reachedOn != nil {
            guard !stillReached(goal, points, calendar: calendar) else { continue }
            var open = goal
            open.reachedOn = nil
            out[key] = .some(firstReached(open, points))
        } else if let day = firstReached(goal, points) {
            out[key] = .some(day)
        }
    }
    return out
}

/// The latest estimate minus the first one on or after `since`. Nil with fewer than 2 points in range.
public func change(_ points: [ProgressPoint], since: Date) -> Double? {
    let inRange = points.filter { $0.date >= since }
    guard inRange.count >= 2, let first = inRange.first, let last = inRange.last else { return nil }
    return last.oneRm - first.oneRm
}

/// How much further a lift has gone since one of its sessions.
public enum GainSince: Equatable, Sendable {
    case weight(Double)
    /// Less help on an assisted exercise.
    case help(Double)
    case reps(Double)
    /// Held longer, by so many seconds.
    case time(Double)
    /// From a weight to the whole stack ("Max"), which has no number to subtract.
    case max
}

/// The best session after `point` against it, on the measure the chart draws. Against the best one, not the last, so a
/// lighter day since changes nothing. Nil when none went further.
public func gainSince(_ point: ProgressPoint, in points: [ProgressPoint]) -> GainSince? {
    let later = points.filter { $0.date > point.date }
    if point.isMax {
        guard let most = later.filter(\.isMax).map(\.best.count).max(), most > point.best.count else { return nil }
        return .reps(most - point.best.count)
    }
    if later.contains(where: \.isMax) { return .max }
    guard let top = later.map(\.load).max(), top > point.load else { return nil }
    let gain = top - point.load
    return point.best.seconds != nil ? .time(gain) : point.assisted ? .help(gain) : point.best.weight == nil ? .reps(gain) : .weight(gain)
}

/// For each of `points` (as charted, oldest first), whether it went further than every one before it: the heaviest weight
/// yet, the least help, the most reps. The same again is not, and neither is the first, with nothing before it.
public func recordMarks(_ points: [ProgressPoint]) -> [Bool] {
    var best: (Int, Double)?
    return points.map { point in
        // The whole stack stands over every weight, whatever the reps.
        let value = (point.isMax ? 1 : 0, point.load)
        guard let top = best else { best = value; return false }
        guard value > top else { return false }
        best = value
        return true
    }
}

/// For each of `points` (as charted, oldest first), whether it was an easier day, which the chart's line passes by (Henry's
/// pick "Steady", 2026-12-27): more than 10% lighter, or with that much more help, than a day in the 4 weeks before it and
/// one in the 4 weeks after it. Weeks of lighter days are no easier days: the line goes down with them. The newest day has
/// nothing after it yet, so the first lighter one waits as easier until the next shows which it was. A line of estimates
/// goes through every day.
public func easierDays(_ points: [ProgressPoint]) -> [Bool] {
    if points.contains(where: \.atEstimate) { return points.map { _ in false } }
    // A little over 4 weeks: the clocks may change in between.
    let near: TimeInterval = 28 * 86400 + 7200
    // The whole stack stands over every weight.
    func load(_ i: Int) -> Double { points[i].isMax ? .infinity : points[i].load }
    // A hair over 10%, or a weight shown in kg, rounded, could fall on the other side.
    func lighter(_ i: Int, _ than: Double) -> Bool {
        than == .infinity ? load(i) < than : load(i) < than - abs(than) * 0.102
    }
    return points.indices.map { i in
        var before: Double?, after: Double?
        for j in points.indices[..<i].reversed() {
            guard points[i].date.timeIntervalSince(points[j].date) <= near else { break }
            before = max(before ?? load(j), load(j))
        }
        guard let before, lighter(i, before) else { return false }
        guard i < points.count - 1 else { return lighter(i, load(i - 1)) }
        for j in points.indices[(i + 1)...] {
            guard points[j].date.timeIntervalSince(points[i].date) <= near else { break }
            after = max(after ?? load(j), load(j))
        }
        return after.map { lighter(i, $0) } ?? false
    }
}

/// How big a chart's dots are at most, in points, with `days` across it: 4 up to six months, under 3 for a year, 2.25 at
/// the least.
public func dotRadius(days: Double) -> Double {
    max(2.25, 4 * chartScale(days))
}

/// How wide the line through them is: thinner the more time is shown, or it would hide them.
public func chartLineWidth(days: Double) -> Double {
    max(1.25, 2.5 * chartScale(days))
}

private func chartScale(_ days: Double) -> Double { min(1, (182.5 / max(1, days)).squareRoot()) }

/// The radius of each dot, the latest first: as big as `most`, less where another is so near that they would touch. Two
/// near each other shrink alike and by degrees, so none is left out and none pops in or out while the chart zooms.
public func dotRadii(_ spots: [(x: Double, y: Double)], most: Double) -> [Double] {
    var out = Array(repeating: most, count: spots.count)
    for i in spots.indices {
        for j in spots.indices.dropFirst(i + 1) {
            let across = spots[i].x - spots[j].x, up = spots[i].y - spots[j].y
            // Nothing further along the line can reach this one.
            if across * 0.48 > most { break }
            let apart = (across * across + up * up).squareRoot()
            // The very same spot is one dot.
            guard apart > 0 else { continue }
            out[i] = min(out[i], apart * 0.48)
            out[j] = min(out[j], apart * 0.48)
        }
    }
    return out
}

public struct ExerciseProgress: Equatable, Sendable {
    public let key: String
    public let name: String
    /// The last session on the chart's line (`easierDays` are not), at its heaviest set.
    public let latest: ProgressPoint?
    /// The heaviest weight of each of the last sessions, as on the chart, oldest first, those with the whole stack above
    /// the rest (`MaxScale`). Empty without either.
    public let spark: [Double]
    /// Where those sessions stand between the first and the last by their days, 0 to 1, as on the chart (`datePlaces`).
    public let sparkPlaces: [Double]
    /// The last session's sets, for exercises without estimates.
    public let latestSets: [SetInput]
    /// The day of the last session, whatever its effort.
    public let lastDate: Date?
    /// Number of sessions in the whole log.
    public let sessions: Int

    public init(key: String, name: String, latest: ProgressPoint?, spark: [Double], sparkPlaces: [Double] = [], latestSets: [SetInput] = [],
                lastDate: Date? = nil, sessions: Int = 0) {
        self.latestSets = latestSets
        self.lastDate = lastDate
        self.sessions = sessions
        self.key = key
        self.name = name
        self.latest = latest
        self.spark = spark
        self.sparkPlaces = sparkPlaces
    }
}

/// Every exercise with at least one session, most sessions first. `estimated`: the charts show estimated maxes.
public func progressList(_ doc: Doc, _ settings: Settings, _ now: Date, estimated: Bool = false,
                         calendar: Calendar = .log) -> [ExerciseProgress] {
    exerciseList(doc, settings.aliases).map { ex in
        let sessions = sessionsOf(doc, ex.key, doc.entries.count, settings.aliases, true)
        let last = sessions.last!
        return kept(.progress(name: ex.name, estimated: estimated), doc, settings, ex.key, last: last.entry.index, now, calendar) { dates in
            let points = hasBands(sessions) ? [] : progressPoints(doc, settings, ex.key, sessions, dates, everywhere: true, calendar, max: true)
            // As the chart's line: easier days are left out, or every day is at its estimate.
            let estimates = estimated && !points.isEmpty && !isAssisted(ex.key)
            let line = !estimates ? zip(points, easierDays(points)).filter { !$0.1 }.map(\.0)
                : estimatedLine(charted: points, weighed: progressPoints(doc, settings, ex.key, sessions, dates, everywhere: true,
                                                                         calendar, max: false))
            return ExerciseProgress(key: ex.key, name: ex.name, latest: estimates ? points.last : line.last,
                                    spark: sparkLoads(Array(line.suffix(12))), sparkPlaces: datePlaces(line.suffix(12).map(\.date)),
                                    latestSets: setInputs(last.sets),
                                    lastDate: dates[last.entry.index], sessions: sessions.count)
        }
    }
}

/// The exercises that have warm-ups in the log and are not in `known`, as last written, the latest done first.
public func warmupOnlyExercises(_ doc: Doc, _ settings: Settings, except known: Set<String>) -> [(key: String, name: String)] {
    doc.cache.warmups(doc, settings.aliases).filter { !known.contains($0.key) }
        .map { (key: $0.key, entry: $0.value.last!.entry.index, line: $0.value.last!.lines[0]) }
        .sorted { a, b in a.entry != b.entry ? a.entry > b.entry : a.line.n < b.line.n }
        .map { ($0.key, $0.line.name!) }
}

/// What a search outside the app says about an exercise.
public struct ExerciseFact: Equatable, Sendable {
    public let key: String
    public let name: String
    /// The set with the highest estimated 1RM of all time (assisted: the least help), else the one with the most reps.
    public let best: SetInput?
    /// The last session's best set, else its last one.
    public let last: SetInput?
    public let lastDate: Date?
}

public func exerciseFacts(_ doc: Doc, _ settings: Settings, _ now: Date, calendar: Calendar = .log) -> [ExerciseFact] {
    let dates = entryDates(doc, now, calendar: calendar)
    return exerciseList(doc, settings.aliases).map { ex in
        let sessions = sessionsOf(doc, ex.key, doc.entries.count, settings.aliases, true)
        let assisted = isAssisted(ex.key), bands = hasBands(sessions)
        // The whole stack ("Max") stands over every weight, as on the chart.
        func top(_ sets: [SetEntry]) -> SetInput? {
            bands ? nil : assisted ? leastAssisted(sets)?.set : bestMax(sets) ?? bestEstimate(sets)?.set
        }
        let last = sessions.last
        return ExerciseFact(key: ex.key, name: ex.name,
                            best: top(sessions.flatMap(\.sets))
                                ?? setInputs(sessions.flatMap(\.sets)).filter { bands || $0.weight == nil }.max { $0.count < $1.count },
                            last: last.flatMap { top($0.sets) ?? setInputs($0.sets).last },
                            lastDate: last.flatMap { dates.indices.contains($0.entry.index) ? dates[$0.entry.index] : nil })
    }
}

private func sparkLoads(_ points: [ProgressPoint]) -> [Double] {
    let scale = MaxScale(weights: points.filter { !$0.isMax }.map(\.load), reps: points.filter(\.isMax).map(\.best.count))
    return points.map { $0.load(scale) }
}

/// The exercises done in the `months` up to the last one done, and the ones not done since, both in the order given.
/// Counted from the last workout: after a long break the exercises done before it are still the current ones.
public func currentAndOlder(_ items: [ExerciseProgress], in all: [ExerciseProgress], months: Int = 3,
                            calendar: Calendar = .log) -> (current: [ExerciseProgress], older: [ExerciseProgress]) {
    guard let last = all.compactMap(\.lastDate).max(),
          let cutoff = calendar.date(byAdding: .month, value: -months, to: calendar.startOfDay(for: last)) else { return (items, []) }
    let current = items.filter { ($0.lastDate ?? .distantPast) >= cutoff }
    return (current, items.filter { ($0.lastDate ?? .distantPast) < cutoff })
}

/// The exercises used recently, for the top of the Progress list: those done in the last `days` days or in the last
/// `sessions` workouts (whichever reaches further back, so a break never empties the list), most recently done
/// first. Spelling variants are one exercise, as in `progressList` (same keys, same aliases).
public func recentProgress(_ list: [ExerciseProgress], _ doc: Doc, _ settings: Settings, _ now: Date,
                           days: Int = 30, sessions: Int = 12, calendar: Calendar = .log) -> [ExerciseProgress] {
    var keys = Set<String>()
    for e in doc.entries.filter({ !countingLines($0).isEmpty }).suffix(sessions) {
        for l in countingLines(e) { keys.insert(exerciseKey(l.name!, settings.aliases)) }
    }
    let cutoff = calendar.date(byAdding: .day, value: -days, to: calendar.startOfDay(for: now)) ?? .distantPast
    return list
        .filter { keys.contains($0.key) || ($0.lastDate ?? .distantPast) >= cutoff }
        .stableSorted { ($0.lastDate ?? .distantPast) > ($1.lastDate ?? .distantPast) }
}

public struct RecentSession: Equatable, Sendable {
    public var entryIndex = -1
    public var warmups: [SetInput] = []
    /// "Nov 17".
    public let dayLabel: String
    public let sets: [SetInput]
    /// The day type as written, e.g. "Push"; nil when the entry had none.
    public let day: String?
    /// Light, Maintain and apartment, as tagged on the day line.
    public let tags: DayTags
    /// The exercise's own notes that day, as `TodayExercise.note`. Only from `exerciseHistory`.
    public var note: String? = nil
    /// The sets with a note of their own, in the order they were done.
    public var setNotes: [SetNote] = []

    public struct SetNote: Equatable, Sendable {
        public let set: SetInput
        public let note: String

        public init(set: SetInput, note: String) {
            self.set = set
            self.note = note
        }
    }

    public init(dayLabel: String, sets: [SetInput], day: String? = nil, tags: DayTags = DayTags()) {
        self.dayLabel = dayLabel
        self.sets = sets
        self.day = day
        self.tags = tags
    }
}

/// The last `limit` sessions of an exercise (every one, whatever its effort), newest first.
public func recentSessions(_ doc: Doc, _ settings: Settings, _ key: String, _ now: Date, limit: Int = 3,
                           calendar: Calendar = .log) -> [RecentSession] {
    let dates = entryDates(doc, now, calendar: calendar)
    let label = dayFormatter(calendar)
    return sessionsOf(doc, key, doc.entries.count, settings.aliases, true).suffix(limit).reversed().map {
        RecentSession(dayLabel: dates.indices.contains($0.entry.index) ? label.string(from: dates[$0.entry.index]) : "",
                      sets: shownSets($0.sets), day: $0.entry.dayRaw, tags: tagsOf($0.entry))
    }
}

/// Keep repeated dates separate. Warm-ups are independent of the statistics series.
public func exerciseHistory(_ doc: Doc, _ settings: Settings, _ key: String, _ now: Date,
                            calendar: Calendar = .log) -> [RecentSession] {
    let sessions = sessionsOf(doc, key, doc.entries.count, settings.aliases, true)
    let warm = doc.cache.warmups(doc, settings.aliases)[exerciseKey(key, settings.aliases)] ?? []
    guard let last = [sessions.last?.entry.index, warm.last?.entry.index].compactMap({ $0 }).max() else { return [] }
    return kept(.history, doc, settings, key, last: last, now, calendar) { dates in
        let label = dayFormatter(calendar)
        label.setLocalizedDateFormatFromTemplate("MMMdyyyy")
        var working: [Int: [Session]] = [:]
        for session in sessions { working[session.entry.index, default: []].append(session) }
        let warmed = Set(warm.map(\.entry.index)), workouts = warmed.union(working.keys).sorted()
        return rows(.history, doc, settings, key, workouts, dates, calendar) { i, date -> RecentSession? in
            let index = workouts[i], entry = doc.entries[index]
            let warm = warmed.contains(index) ? warmups(entry, key, settings) : []
            let sets = (working[index] ?? []).flatMap { shownSets($0.sets) }
            guard !sets.isEmpty || !warm.isEmpty else { return nil }
            var row = RecentSession(dayLabel: label.string(from: date), sets: sets,
                                    day: entry.dayRaw, tags: tagsOf(entry))
            row.entryIndex = index
            row.warmups = warm
            // Few workouts have a note, and it is the brackets that hold it.
            if countingLines(entry).contains(where: { $0.text.utf16.contains(0x28) }),
               let done = exercisesOf(entry, settings).first(where: { $0.key == key }) {
                row.note = done.note
                row.setNotes = done.sets.indices.compactMap { i in
                    done.setNote(i).map { RecentSession.SetNote(set: done.sets[i], note: $0) }
                }
            }
            return row
        }.reversed()
    }
}

// MARK: - Reached today

/// An exercise whose goal today's workout has reached.
public struct ReachedGoal: Equatable, Sendable {
    public let key: String
    /// The exercise as written in today's entry.
    public let name: String
    public let goal: Goal

    public init(key: String, name: String, goal: Goal) {
        self.key = key
        self.name = name
        self.goal = goal
    }
}

/// The exercises done today whose goal is reached by today's session: the latest point of the exercise is today's
/// and `goalStatus` is `.reached`. In the order they were done today. `skipping` holds the keys already celebrated.
public func goalsReachedToday(_ doc: Doc, _ settings: Settings, _ goals: [String: Goal], _ now: Date,
                              skipping: Set<String> = [], calendar: Calendar = .log) -> [ReachedGoal] {
    guard !goals.isEmpty, let today = todayEntry(doc, now, calendar: calendar) else { return [] }
    let dates = entryDates(doc, now, calendar: calendar)
    guard dates.indices.contains(today.index) else { return [] }
    let todayDate = dates[today.index]
    var out: [ReachedGoal] = []
    for ex in todayState(doc, settings, now, calendar: calendar).exercises {
        guard let goal = goals[ex.key], !skipping.contains(ex.key) else { continue }
        // Reached on an earlier day: that day was the celebration, not this one.
        if let day = goal.reachedOn, !calendar.isDate(day, inSameDayAs: todayDate) { continue }
        let points = goalPoints(goalSessions(doc, settings, ex.key, goal, now, calendar: calendar), goal)
        guard let latest = points.last, latest.date == todayDate, goalStatus(goal, points, now) == .reached else {
            continue
        }
        out.append(ReachedGoal(key: ex.key, name: ex.name, goal: goal))
    }
    return out
}
