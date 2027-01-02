import Foundation

// The calendar's planning side: a date without a time, a planned workout, the edits that log a workout on a past
// day, and the training pattern (which weekdays, which day type) that suggests future workouts. No UIKit.

// MARK: - Dates

/// A calendar day with no time, as the calendar shows it.
public struct DayDate: Hashable, Comparable, Codable, Sendable {
    public let year: Int
    public let month: Int
    public let day: Int

    public init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    public init(_ date: Date, calendar: Calendar = .log) {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        self.init(year: c.year ?? 2026, month: c.month ?? 1, day: c.day ?? 1)
    }

    /// Noon on the day, so a daylight saving change never moves it to another date.
    public func date(_ calendar: Calendar = .log) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12)) ?? Date()
    }

    public func adding(days: Int, _ calendar: Calendar = .log) -> DayDate {
        DayDate(calendar.date(byAdding: .day, value: days, to: date(calendar)) ?? date(calendar), calendar: calendar)
    }

    /// 1 Sunday ... 7 Saturday.
    public func weekday(_ calendar: Calendar = .log) -> Int { calendar.component(.weekday, from: date(calendar)) }

    /// "12/2/26", the way the log writes a date with its year.
    public var logText: String {
        let yy = year % 100
        return "\(month)/\(day)/" + (yy < 10 ? "0\(yy)" : "\(yy)")
    }

    public static func < (a: DayDate, b: DayDate) -> Bool { (a.year, a.month, a.day) < (b.year, b.month, b.day) }
}

extension WorkoutDay {
    public var date: DayDate { DayDate(year: year, month: month, day: day) }
}

// MARK: - Plans

extension SetInput: Codable {
    private enum CodingKeys: String, CodingKey { case weight, max, pair, reps, failure, seconds, distance, distanceUnit, band }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let reps = try c.decodeIfPresent(Double.self, forKey: .reps) ?? 8
        let pair = try c.decodeIfPresent(Bool.self, forKey: .pair) ?? false
        let weight: Weight?
        if try c.decodeIfPresent(Bool.self, forKey: .max) == true {
            weight = .max
        } else if let band = try c.decodeIfPresent(String.self, forKey: .band).flatMap(Band.init(logText:)) {
            weight = .band(band)
        } else {
            weight = try c.decodeIfPresent(Double.self, forKey: .weight).map(Weight.number)
        }
        let failure = try c.decodeIfPresent(Bool.self, forKey: .failure) ?? false
        self.init(weight: weight, pair: pair, count: reps, failure: failure)
        if let seconds = try c.decodeIfPresent(Double.self, forKey: .seconds) {
            self.init(weight: weight, pair: pair, measure: .seconds(seconds))
        } else if let distance = try c.decodeIfPresent(Double.self, forKey: .distance) {
            let unit = try c.decodeIfPresent(String.self, forKey: .distanceUnit) ?? "m"
            self.init(weight: weight, pair: pair, measure: .distance(distance, unit))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch weight {
        case nil: break
        case .max: try c.encode(true, forKey: .max)
        case let .number(w): try c.encode(w, forKey: .weight)
        case let .band(band): try c.encode(band.logText, forKey: .band)
        }
        if pair { try c.encode(true, forKey: .pair) }
        if count == count.rounded() { try c.encode(reps, forKey: .reps) } else { try c.encode(count, forKey: .reps) }
        if failure { try c.encode(true, forKey: .failure) }
        switch measure {
        case nil: break
        case let .seconds(n): try c.encode(n, forKey: .seconds)
        case let .distance(n, unit):
            try c.encode(n, forKey: .distance)
            try c.encode(unit, forKey: .distanceUnit)
        }
    }
}

/// One exercise of a planned (or about to be logged) workout, with its sets in order.
public struct PlannedExercise: Codable, Equatable, Hashable, Sendable {
    public var name: String
    public var sets: [SetInput]
    /// The RPE each set is meant to be, one per set. Nil when none of them has one, and in older plans. Kept with RPE
    /// turned off, and shown only with it on. Never written to the log: that says how hard a set was.
    public private(set) var rpes: [Double?]?
    /// What to keep in mind on it ("slow on the way down"), written in Edit plan or by a coach. One line, nil when there is
    /// none. It goes into the log as the exercise's note with its first set (`addPlanNotes`).
    public var note: String? { didSet { note = planNote(note) } }

    public init(name: String, sets: [SetInput], rpes: [Double?] = [], note: String? = nil) {
        self.name = name
        self.note = planNote(note)
        // What was dropped to last time is no part of a plan.
        self.sets = sets.map(\.plain)
        aim(at: rpes)
    }

    /// The RPE set `index` is meant to be, if any.
    public func rpe(_ index: Int) -> Double? {
        guard let rpes, rpes.indices.contains(index), sets.indices.contains(index) else { return nil }
        return rpes[index]
    }

    /// The RPE of every set, empty when none has one.
    public var targets: [Double?] { rpes == nil ? [] : sets.indices.map(rpe) }

    /// Gives the sets these RPEs, in order.
    public mutating func aim(at rpes: [Double?]) {
        let own = sets.indices.map { rpes.indices.contains($0) ? rpes[$0] : nil }
        self.rpes = own.contains { $0 != nil } ? own : nil
    }

    /// Other sets, each at the RPE of the one it takes the place of. One more is meant to be as hard as the last one.
    mutating func retake(_ new: [SetInput]) {
        if var rpes {
            let last = rpe(sets.count - 1)
            while rpes.count < new.count { rpes.append(rpes.count < sets.count ? nil : last) }
            self.rpes = rpes
        }
        sets = new
    }
}

/// A workout planned for a day: its day type and its exercises in the order they will be done. Kept apart from the
/// log (in the app's plans file), so a plan never counts as a workout until it is done.
public struct PlannedWorkout: Codable, Equatable, Hashable, Sendable {
    public var date: DayDate
    public var dayName: String
    /// Empty when only the workout was picked: its exercises are then the suggested ones, worked out when shown.
    public var exercises: [PlannedExercise]
    /// The user picked this workout (or Rest) over the one the schedule had for the day. False: the workout whose
    /// turn it was, planned on a rest day. Nil: what the schedule had anyway; it follows the order when a workout is
    /// skipped or swapped (`plansFollowingSchedule`).
    public var chosen: Bool?
    /// The place in the order of a workout the user picked, so days off push it back like the others. Kept by
    /// `plansFollowingSchedule`.
    public var turn: Turn?
    /// The exercises done together (names, each group in workout order). Nil when that was never touched in the plan:
    /// the day then pairs what its last session paired. Empty when the user took every pair apart.
    public var supersets: [[String]]?
    /// The day of the past workout it repeats ("Do it again"). Optional, so older plans load.
    public var repeats: DayDate?
    /// The exercises on it that were left in another workout: here this once. Optional, so older plans load.
    public var carried: [Carried]?
    /// A day of a trip (`goingAway`): a rest day that keeps its date whatever the schedule does. Optional, so older
    /// plans load.
    public var away: Bool?
    /// What an away day held before the trip, for when the user is back early: at most one plan. A list, because a
    /// value cannot hold another of its own kind.
    public var under: [PlannedWorkout]?
    /// How hard it is meant to be, picked for this workout in Edit plan; its sets are the ones for it. It goes with the
    /// workout to another day. Nil: whatever its day starts at. Optional, so older plans load.
    public var effort: Effort?
    /// What to keep in mind on the whole workout. One line, nil when there is none; optional, so older plans load. It goes
    /// with the workout to another day, and into the log as its note with the first thing logged (`addPlanNotes`).
    public var note: String? { didSet { note = planNote(note) } }
    /// What of it came from a coach or another app, for this very date (`addingIncoming`). Optional, so older plans load.
    public var assigned: Assigned?

    /// `before` workouts come first, counted from the day `since`.
    public struct Turn: Codable, Equatable, Hashable, Sendable {
        public var since: DayDate
        public var before: Int

        public init(since: DayDate, before: Int) {
            self.since = since
            self.before = before
        }
    }

    public init(date: DayDate, dayName: String, exercises: [PlannedExercise], chosen: Bool? = nil,
                turn: Turn? = nil, supersets: [[String]]? = nil, repeats: DayDate? = nil,
                note: String? = nil) {
        self.date = date
        self.dayName = dayName
        self.exercises = exercises
        self.chosen = chosen
        self.turn = turn
        self.supersets = supersets
        self.repeats = repeats
        self.note = planNote(note)
    }

    /// The planned exercise with the same key as `name`.
    public func exercise(_ name: String, _ aliases: [[String]]) -> PlannedExercise? {
        let key = exerciseKey(name, aliases)
        return exercises.first { exerciseKey($0.name, aliases) == key }
    }
}

// MARK: - Logging a past day

/// The date of every entry (written or worked out, as `workoutDays` does), in log order, empty entries included.
func entryDays(_ doc: Doc, _ now: Date, calendar: Calendar = .log) -> [DayDate] {
    doc.cache.dates(doc, on: DayDate(now, calendar: calendar))
}

private func lines(_ exercises: [PlannedExercise]) -> [String] {
    exercises.compactMap { ex in
        let name = writtenName(ex.name)
        guard !name.isEmpty, !ex.sets.isEmpty else { return nil }
        return name + "-" + ex.sets.map(\.logText).joined(separator: "/") + "/"
    }
}

/// Writes a workout done on `date` into the log, where it belongs by date, so a day the user did not get to log
/// can be filled in later. When the log already has an entry on that date, the exercises go on the end of it (the
/// day type stays as written). Exercises without sets or a usable name are left out; with none left, the text is
/// unchanged. The date is written with its year ("12/2/26").
public func insertWorkout(_ text: String, on date: DayDate, dayName: String, _ exercises: [PlannedExercise],
                          _ now: Date, calendar: Calendar = .log, cardio: [CardioEntry] = []) -> String {
    let body = lines(exercises) + cardio.map(\.logText)
    guard !body.isEmpty else { return text }
    let doc = parseDoc(text)
    let dates = entryDays(doc, now, calendar: calendar)
    if let i = dates.lastIndex(of: date) {
        return addExercises(text, entry: i, exercises, cardio: cardio)
    }
    let name = writtenDay(dayName)
    let block = ([date.logText] + (name.isEmpty ? [] : [name]) + body).joined(separator: "\n")
    if let next = dates.firstIndex(where: { $0 > date }) {
        let at = doc.entries[next].dateLine.from
        return splice(text, at, at, block + "\n\n")
    }
    let trimmed = text.jsTrimEnd()
    return (trimmed.isEmpty ? "" : trimmed + "\n\n") + block + "\n"
}

/// Adds exercises to the end of entry `entry` (its position in `Doc.entries`), one line each.
public func addExercises(_ text: String, entry index: Int, _ exercises: [PlannedExercise],
                         cardio: [CardioEntry] = []) -> String {
    let body = lines(exercises) + cardio.map(\.logText)
    let doc = parseDoc(text)
    guard !body.isEmpty, doc.entries.indices.contains(index) else { return text }
    let entry = doc.entries[index]
    let end = entry.lines.last(where: { $0.kind != .blank }) ?? entry.dateLine
    return splice(text, end.to, end.to, "\n" + body.joined(separator: "\n"))
}

// MARK: - Pattern

/// How the user trains, learned from the last eight weeks: the weekdays they lift, and which day type comes on
/// each. Either each training weekday has its own day type (Push on Mondays), or the day types follow a rotation
/// in `cycle`, continuing from the last workout.
public struct TrainingPattern: Equatable, Sendable {
    /// 1 Sunday ... 7 Saturday.
    public let weekdays: Set<Int>
    /// The day type on each training weekday, when every one of them has its own.
    public let byWeekday: [Int: String]
    /// The day types in the order they come round, the next one first.
    public let cycle: [String]
    /// Where the pattern starts counting from: the day after the last workout, or today when today has none.
    public let from: DayDate
}

/// The training pattern, or nil while there is not enough to go on: at least four workouts, three weeks of log,
/// and a weekday trained in at least half the weeks (twice at least). `split` is the user's fixed order of day
/// types, if they chose one; otherwise the rotation is learned: the day types done at least twice in the last
/// twelve workouts, least recently done first.
public func trainingPattern(_ doc: Doc, _ settings: Settings, _ now: Date, split: [String]? = nil,
                            calendar: Calendar = .log) -> TrainingPattern? {
    let dates = entryDays(doc, now, calendar: calendar)
    let today = DayDate(now, calendar: calendar)
    var done: [(date: DayDate, entry: Entry)] = []
    for (i, e) in doc.entries.enumerated() where !countingLines(e).isEmpty && dates[i] <= today {
        done.append((dates[i], e))
    }
    guard done.count >= 4, let first = done.first?.date, let last = done.last?.date else { return nil }
    let span = calendar.dateComponents([.day], from: first.date(calendar), to: today.date(calendar)).day ?? 0
    guard span >= 21 else { return nil }
    let weeks = min(8, span / 7)
    let windowStart = today.adding(days: -weeks * 7, calendar)
    let recent = done.filter { $0.date >= windowStart && $0.date < today }

    // One count per date, so two entries on a day count once.
    var perWeekday: [Int: Set<DayDate>] = [:]
    for r in recent { perWeekday[r.date.weekday(calendar), default: []].insert(r.date) }
    let needed = max(2, Int((Double(weeks) * 0.5).rounded(.up)))
    let weekdays = Set(perWeekday.filter { $0.value.count >= needed }.keys)
    guard !weekdays.isEmpty else { return nil }

    var latestName: [String: String] = [:]
    for d in done { if let k = d.entry.dayKey, let raw = d.entry.dayRaw { latestName[k] = raw } }

    // A day type of its own on each training weekday: 60% of that weekday's workouts, twice at least.
    var byWeekday: [Int: String] = [:]
    for w in weekdays {
        var count: [String: Int] = [:]
        let onDay = recent.filter { $0.date.weekday(calendar) == w }
        for r in onDay { if let k = r.entry.dayKey { count[k, default: 0] += 1 } }
        if let top = count.max(by: { $0.value != $1.value ? $0.value < $1.value : $0.key > $1.key }),
           top.value >= 2, Double(top.value) >= 0.6 * Double(onDay.count) {
            byWeekday[w] = latestName[top.key] ?? top.key
        }
    }
    if byWeekday.count != weekdays.count { byWeekday = [:] }

    var cycle: [String] = []
    let lastKey = done.last(where: { $0.entry.dayKey != nil })?.entry.dayKey
    if let split, !split.isEmpty {
        var keys: [(key: String, name: String)] = []
        for d in split {
            let name = d.trimmingCharacters(in: .whitespacesAndNewlines)
            if let k = normalizeDay(name).key, !keys.contains(where: { $0.key == k }) { keys.append((k, name)) }
        }
        let start = lastKey.flatMap { k in keys.firstIndex(where: { $0.key == k }) }.map { ($0 + 1) % keys.count } ?? 0
        if !keys.isEmpty { cycle = (keys[start...] + keys[..<start]).map(\.name) }
    } else {
        let keyed = done.compactMap { $0.entry.dayKey }.suffix(12)
        var count: [String: Int] = [:]
        var lastAt: [String: Int] = [:]
        for (i, k) in keyed.enumerated() {
            count[k, default: 0] += 1
            lastAt[k] = i
        }
        var keys = count.keys.filter { count[$0]! >= 2 }
        if keys.isEmpty { keys = Array(count.keys) }
        cycle = keys.sorted { lastAt[$0]! < lastAt[$1]! }.map { latestName[$0] ?? $0 }
    }
    guard !cycle.isEmpty || !byWeekday.isEmpty else { return nil }

    let trainedToday = last == today
    return TrainingPattern(weekdays: weekdays, byWeekday: byWeekday, cycle: cycle,
                           from: trainedToday ? today.adding(days: 1, calendar) : today)
}

/// The day type the pattern suggests for each training day from `pattern.from` through `through`. The rotation
/// moves on one step per suggested day, so a planned or logged day in between does not shift it (the plan is a
/// suggestion of the usual rhythm, worked out again after every workout).
public func suggestedDays(_ pattern: TrainingPattern, through: DayDate,
                          calendar: Calendar = .log) -> [DayDate: String] {
    var out: [DayDate: String] = [:]
    var day = pattern.from
    var i = 0
    var guardCount = 0
    while day <= through && guardCount < 1500 {
        let w = day.weekday(calendar)
        if pattern.weekdays.contains(w) {
            if let name = pattern.byWeekday[w] {
                out[day] = name
            } else if !pattern.cycle.isEmpty {
                out[day] = pattern.cycle[i % pattern.cycle.count]
                i += 1
            }
        }
        day = day.adding(days: 1, calendar)
        guardCount += 1
    }
    return out
}

/// What a day of type `dayName` would hold if it were done now: the exercises it usually has (`routine`; six
/// when it has never been done), each with as many sets as last time, every set as the workout screen would
/// prefill it at full effort. A carry is left out (see `measuredLastTime`).
public func suggestedWorkout(_ doc: Doc, _ settings: Settings, dayName: String, on date: DayDate, _ now: Date,
                             effort: Effort = .full, place: Place = .gym, units: String = "lb",
                             calendar: Calendar = .log) -> PlannedWorkout {
    let key = normalizeDay(dayName).key
    // A day type never done has no list: six that fit it.
    let names = key.flatMap { routine(doc, settings, dayKey: $0, before: doc.entries.count, place: place)?.list }
        ?? puttingTogether(upNext(doc, settings, now, dayKey: key, limit: 24, calendar: calendar), limit: 6,
                           usualWork(doc, settings, dayKey: key, before: beforeIndex(doc, now, calendar)), settings.aliases)
    let exercises = names.map { name -> PlannedExercise in
        PlannedExercise(name: properName(name), sets: plannedSuggestion(doc, settings, name, now, effort: effort,
                                                                       place: place, units: units, calendar: calendar))
    }
    return PlannedWorkout(date: date, dayName: dayName, exercises: Array(exercises))
}

/// The sets a plan suggests for `name`: each set of the last session one rep further on (the logging screen's Try
/// rule, set by set), or, with nothing to go on, `count` (else the usual number of) prefilled sets.
public func plannedSuggestion(_ doc: Doc, _ settings: Settings, _ name: String, _ now: Date, count: Int? = nil,
                              effort: Effort = .full, place: Place = .gym, units: String = "lb",
                              calendar: Calendar = .log) -> [SetInput] {
    if let predicted = predictedSets(doc, settings, name, now, effort: effort, place: place,
                                     units: units, calendar: calendar) {
        return predicted
    }
    let n = count ?? targetSets(doc, settings, name, now, effort: effort, place: place, calendar: calendar)
    var sets: [SetInput] = []
    for _ in 0..<max(0, n) {
        sets.append(prefill(doc, settings, name, today: sets, now, effort: effort, place: place,
                             units: units, calendar: calendar))
    }
    return sets
}

/// A saved plan brought up to date after the log changed from `before` to `after` (a past workout edited, a set
/// logged). A plan stores its sets, so without this a plan made before the edit kept suggesting the old numbers.
/// Only what the user left as suggested moves: a set still equal to what `before` suggested becomes what `after`
/// suggests; a set the user typed in stays. An exercise left entirely as suggested takes the new suggestion whole,
/// set count included. Returns nil when nothing changes.
///
/// `beforeEffort` is the day's effort the plan was suggested at, when that changed too (another sport moved onto
/// that weekday in Settings); `before` and `after` can then be the same log. `beforeSettings` likewise, when a setting
/// changed (a rep range).
public func refreshedPlan(_ plan: PlannedWorkout, before: Doc, after: Doc, _ settings: Settings, _ now: Date,
                          effort: Effort = .full, beforeEffort: Effort? = nil,
                          beforeSettings: Settings? = nil, place: Place = .gym,
                          units: String = "lb", calendar: Calendar = .log) -> PlannedWorkout? {
    var out = plan
    for i in out.exercises.indices {
        let ex = out.exercises[i]
        guard !ex.sets.isEmpty, !out.isGiven(ex.name, settings.aliases) else { continue }
        let old = plannedSuggestion(before, beforeSettings ?? settings, ex.name, now, count: ex.sets.count, effort: beforeEffort ?? effort,
                                    place: place, units: units, calendar: calendar)
        let new = plannedSuggestion(after, settings, ex.name, now, count: ex.sets.count, effort: effort,
                                    place: place, units: units, calendar: calendar)
        guard old != new else { continue }
        if ex.sets == old, !new.isEmpty {
            out.exercises[i].retake(new)
            continue
        }
        for j in ex.sets.indices where j < old.count && j < new.count && ex.sets[j] == old[j] {
            out.exercises[i].sets[j] = new[j]
        }
    }
    return out == plan ? nil : out
}

/// `plan` at another effort or place, picked on Today. An exercise still as it was suggested takes the suggestion for
/// the new one, set count included; so does one made at full effort before that was changed. Of any other, the sets
/// still as suggested follow, and what was typed or taken off by hand stays.
public func refitted(_ plan: PlannedWorkout, _ doc: Doc, _ settings: Settings, _ now: Date,
                     from old: Effort, to effort: Effort, oldPlace: Place = .gym, place: Place = .gym,
                     units: String = "lb", calendar: Calendar = .log) -> PlannedWorkout {
    guard old != effort || oldPlace != place else { return plan }
    var out = plan
    for i in out.exercises.indices {
        let ex = out.exercises[i]
        guard !ex.sets.isEmpty, !out.isGiven(ex.name, settings.aliases) else { continue }
        func suggested(_ effort: Effort, _ place: Place, count: Int? = nil) -> [SetInput] {
            plannedSuggestion(doc, settings, ex.name, now, count: count, effort: effort, place: place, units: units,
                              calendar: calendar).map(\.plain)
        }
        if suggested(old, oldPlace) == ex.sets || suggested(.full, oldPlace) == ex.sets {
            out.exercises[i].retake(suggested(effort, place))
        } else {
            let before = suggested(old, oldPlace, count: ex.sets.count), after = suggested(effort, place, count: ex.sets.count)
            for j in ex.sets.indices where j < before.count && j < after.count && ex.sets[j] == before[j] {
                out.exercises[i].sets[j] = after[j]
            }
        }
    }
    return out
}

extension PlannedExercise {
    private enum LegacyKeys: String, CodingKey { case name, sets, rpes, note, set, count, weight, reps, pair, max }

    /// Reads the per-set list. A plan saved in an older single-target shape (one "set", or "weight"/"reps", plus a
    /// "count") becomes that many identical sets, so old plans keep working.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: LegacyKeys.self)
        name = try c.decode(String.self, forKey: .name)
        note = planNote((try? c.decodeIfPresent(String.self, forKey: .note)) ?? nil)
        if let list = try c.decodeIfPresent([SetInput].self, forKey: .sets) {
            sets = list
            // Never worth losing a plan over.
            aim(at: (try? c.decodeIfPresent([Double?].self, forKey: .rpes)) ?? [])
            return
        }
        let count = max(1, try c.decodeIfPresent(Int.self, forKey: .count) ?? 1)
        if let one = try c.decodeIfPresent(SetInput.self, forKey: .set) {
            sets = Array(repeating: one, count: count)
            return
        }
        if c.contains(.weight) || c.contains(.reps) || c.contains(.max) {
            let reps = try c.decodeIfPresent(Int.self, forKey: .reps) ?? 8
            let pair = try c.decodeIfPresent(Bool.self, forKey: .pair) ?? false
            let weight: Weight?
            if try c.decodeIfPresent(Bool.self, forKey: .max) == true {
                weight = .max
            } else {
                weight = try c.decodeIfPresent(Double.self, forKey: .weight).map(Weight.number)
            }
            sets = Array(repeating: SetInput(weight: weight, pair: pair, reps: reps), count: count)
        } else {
            sets = []
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: LegacyKeys.self)
        try c.encode(name, forKey: .name)
        try c.encode(sets, forKey: .sets)
        try c.encodeIfPresent(rpes, forKey: .rpes)
        try c.encodeIfPresent(note, forKey: .note)
    }
}

/// The collapsed summary of an exercise's planned sets.
/// All sets the same: "210 lb x 2 . 2 sets" (one set: "210 lb x 2").
/// Weights differ: "185-210 lb . 3 sets". Same weight, reps differ: "210 lb x 5-8 . 3 sets".
public func plannedSetsSummary(_ sets: [SetInput], units: String = "lb") -> String {
    guard let first = sets.first else { return "" }
    let dot = " \u{00B7} "
    let dash = "\u{2013}"
    let times = " \u{00D7} "
    let count = sets.count > 1 ? "\(dot)\(sets.count) sets" : ""
    func weightText(_ s: SetInput) -> String? {
        switch s.weight {
        case nil: return nil
        case .max: return "Max"
        case let .band(band): return band.phrase
        case let .number(n): return "\(jsNumber(n)) \(units)\(s.pair ? " each" : "")"
        }
    }
    let sameWeight = sets.allSatisfy { $0.weight == first.weight && $0.pair == first.pair }
    let sameReps = sets.allSatisfy { $0.count == first.count && $0.measure == first.measure }
    let numbers = sets.compactMap { s -> Double? in if case let .number(n)? = s.weight { return n } else { return nil } }
    let repsLo = sets.map(\.reps).min() ?? first.reps
    let repsHi = sets.map(\.reps).max() ?? first.reps
    if sameWeight && sameReps {
        if let w = weightText(first) { return "\(w)\(times)\(first.measure?.phrase ?? first.countText)" + count }
        return first.repsPhrase + count
    }
    if !sameWeight, numbers.count == sets.count, let lo = numbers.min(), let hi = numbers.max(), lo != hi {
        var text = "\(jsNumber(lo))\(dash)\(jsNumber(hi)) \(units)" + (first.pair ? " each" : "")
        return text + count
    }
    if sameWeight, sets.allSatisfy({ $0.measure == nil }) {
        if let w = weightText(first) { return "\(w)\(times)\(repsLo)\(dash)\(repsHi)" + count }
        return "\(repsLo)\(dash)\(repsHi) reps" + count
    }
    var seen: [String] = []
    for s in sets {
        let w = weightText(s) ?? "BW"
        if !seen.contains(w) { seen.append(w) }
    }
    return seen.joined(separator: " / ") + count
}
