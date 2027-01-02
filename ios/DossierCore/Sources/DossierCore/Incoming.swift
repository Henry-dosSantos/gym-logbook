import Foundation

// Workouts from somewhere else for given days: a coach's program, a workout from a website, screenshots of other apps.
// The user hands them to their own AI with `coachImportPrompt`, and the answer comes back here. It is the log's own
// format with two additions: {plan} on a line under the date of a workout still to do, and ? for a date or a weight
// nobody gave. What was done goes into the log, what is to come into the plans, and both join what a day already has.
// Nothing is saved here. No UIKit.

/// What of a plan came from a coach or another app. Such a workout stays on its date whatever the schedule does, and its
/// numbers stay as they were given.
public struct Assigned: Codable, Equatable, Hashable, Sendable {
    /// The exercises that came with it and are still as they were given.
    public var names: [String]
    /// Those of them that came without a weight: the app's own suggestion for the reps asked, kept up to date.
    public var open: [String]

    public init(names: [String], open: [String] = []) {
        self.names = names
        self.open = open
    }
}

extension PlannedWorkout {
    /// A workout from a coach or another app, for this date.
    public var isAssigned: Bool { assigned != nil && !isRest }

    /// Whether the exercise is as the coach gave it.
    func isGiven(_ name: String, _ aliases: [[String]]) -> Bool {
        guard let assigned, !assigned.names.isEmpty else { return false }
        let key = exerciseKey(name, aliases)
        return assigned.names.contains { exerciseKey($0, aliases) == key }
    }

    /// What is left of `old`'s assignment in this plan, made from it by hand: an exercise whose sets were changed is the
    /// user's own from then on. Nil once none of them is on it.
    public func stillAssigned(from old: PlannedWorkout?, _ aliases: [[String]]) -> Assigned? {
        guard let old, let was = old.assigned, !isRest,
              old.exercises.contains(where: { old.isGiven($0.name, aliases) && exercise($0.name, aliases) != nil })
                || old.dayName == dayName else { return nil }
        let same = was.names.filter { name in
            guard let mine = exercise(name, aliases) else { return false }
            return mine.sets == old.exercise(name, aliases)?.sets
        }
        let keys = Set(same.map { exerciseKey($0, aliases) })
        return Assigned(names: same, open: was.open.filter { keys.contains(exerciseKey($0, aliases)) })
    }
}

/// One workout of an AI's answer.
public struct IncomingWorkout: Equatable, Identifiable, Sendable {
    /// Its place in the answer.
    public let id: Int
    /// Nil when the answer has no date for it, or one that doesn't exist.
    public var day: DayDate?
    /// Marked as still to do.
    public let planned: Bool
    /// The workout's name, "Workout" when it has none.
    public let name: String
    public let exercises: [PlannedExercise]
    public let supersets: [[String]]
    public let note: String?
    /// The exercises that came without a weight.
    public let open: [String]
    /// What goes under the date in the log, as it was written.
    let lines: [String]
    /// Which workout of its day it says it is.
    let session: Int

    public var isRest: Bool { isRestDay(name) && exercises.isEmpty }

    /// As it goes into the log on `day`.
    func logText(on day: DayDate) -> String {
        ([day.logText + (session > 1 ? " #\(session)" : "")] + lines).joined(separator: "\n")
    }
}

private enum I {
    static let date = Re(#"^\s*([0-9]{1,2})/([0-9]{1,2})(?:/([0-9]{4}|[0-9]{2}))?(?:\s+(.*))?$"#)
    static let noDate = Re(#"^\s*(?:\?+|no date|undated)\s*(?:#([0-9]+)\s*)?$"#, "i")
    static let mark = Re(#"\{\s*plan(?:ned)?\s*\}"#, "i")
    static let session = Re(#"\s*#([0-9]+)\s*$"#)
    static let openWeight = Re(#"([-/])(\s*)\?\s*(?:lbs?|kgs?)?\s*-"#, "i")
    static let fence = Re(#"^\s*```"#)
}

/// Stands for ? in a weight's place while the line is read. Under the biggest number the parser takes, and no weight.
private let openMark = 999_999.0

/// Whether an AI's answer has workouts still to do in it, so it is no plain log.
public func holdsPlans(_ text: String) -> Bool { I.mark.test(text) }

/// `line` with `text` where a weight was left open.
private func weighing(_ line: String, _ text: String) -> String {
    I.openWeight.replace(line, all: true) { ($0[1] ?? "") + ($0[2] ?? "") + text }
}

/// The workouts of an AI's answer to `coachImportPrompt`, in the order written. A plain log reads too. Workouts with
/// nothing in them are left out.
public func readIncoming(_ answer: String, _ now: Date, calendar: Calendar = .log) -> [IncomingWorkout] {
    struct Block {
        var day: DayDate?
        var session = 1
        var planned = false
        var lines: [String] = []
    }
    let today = DayDate(now, calendar: calendar)
    var blocks: [Block] = []
    for raw in normalizeImportedText(answer).components(separatedBy: "\n") where !I.fence.test(raw) {
        var line = raw
        let marked = I.mark.test(line)
        if marked { line = I.mark.replace(line, all: true, with: "") }
        var opened = false
        if let m = I.date.exec(line), let month = m[1].flatMap({ Int($0) }), let day = m[2].flatMap({ Int($0) }),
           (1...12).contains(month), (1...31).contains(day) {
            var rest = m[4] ?? "", block = Block()
            if let s = I.session.exec(rest), let n = s[1].flatMap({ Int($0) }), n > 0 {
                block.session = n
                rest = I.session.replace(rest, with: "")
            }
            block.day = incomingDay(m[3].flatMap { Int($0) }, month, day, today, calendar)
            rest = rest.jsTrim()
            if !rest.isEmpty { block.lines.append(rest) }
            blocks.append(block)
            opened = true
        } else if let m = I.noDate.exec(line) {
            blocks.append(Block(session: m[1].flatMap { Int($0) } ?? 1))
            opened = true
        }
        // Words before the first date are the AI talking.
        guard !blocks.isEmpty else { continue }
        if marked { blocks[blocks.count - 1].planned = true }
        if !opened, !line.jsTrim().isEmpty { blocks[blocks.count - 1].lines.append(line.jsTrimEnd()) }
    }

    // Read in one go, each under a date of its own that says nothing.
    let text = blocks.map { block in
        (["1/1/26"] + block.lines.map { line in
            weighing(line, block.planned ? "\(Int(openMark))-" : "")
        }).joined(separator: "\n")
    }.joined(separator: "\n\n")
    let entries = parseDoc(text).entries
    guard entries.count == blocks.count else { return [] }
    return zip(blocks, entries).enumerated().compactMap { i, pair in
        let (block, entry) = pair
        let read = readPlanned(entry)
        let lines = block.planned ? block.lines : block.lines.map { weighing($0, "") }
        let workout = IncomingWorkout(id: i, day: block.day, planned: block.planned, name: read.name ?? "Workout",
                                      exercises: read.exercises, supersets: supersets(entry, defaultSettings.aliases),
                                      note: read.note, open: read.open, lines: lines, session: block.session)
        return workout.exercises.isEmpty && !workout.isRest ? nil : workout
    }
}

/// The date as written; one with no year is the nearest to today. Nil for a day no month has.
private func incomingDay(_ year: Int?, _ month: Int, _ day: Int, _ today: DayDate, _ calendar: Calendar) -> DayDate? {
    func real(_ year: Int) -> DayDate? {
        let out = DayDate(year: year, month: month, day: day)
        return DayDate(out.date(calendar), calendar: calendar) == out ? out : nil
    }
    if let year { return real(year < 100 ? 2000 + year : year) }
    let now = today.date(calendar)
    return [today.year - 1, today.year, today.year + 1].compactMap(real).min {
        abs($0.date(calendar).timeIntervalSince(now)) < abs($1.date(calendar).timeIntervalSince(now))
    }
}

/// Two notes as one.
private func together(_ a: String?, _ b: String?) -> String? {
    guard let a, !a.isEmpty else { return b }
    guard let b, !b.isEmpty, !a.contains(b) else { return a }
    return a + (".!?".contains(a.last!) ? " " : ". ") + b
}

/// A workout as a plan holds it. What a plan has no place for (warm-ups, a note on one set, a line that can't be read, how
/// long a walk takes) goes to the notes, so nothing of it is lost.
private func readPlanned(_ entry: Entry) -> (name: String?, exercises: [PlannedExercise], note: String?, open: [String]) {
    var exercises: [PlannedExercise] = []
    var open: [String] = []
    var notes: [String] = []
    let aliases = defaultSettings.aliases
    let read = exercisesOf(entry, defaultSettings)
    var done = Set<String>()
    for line in entry.lines {
        if let bout = line.cardio {
            var exercise = PlannedExercise(name: bout.name, sets: [])
            exercise.note = bout.summary
            if exercises.contains(where: { $0.name == bout.name }) { notes.append("\(bout.name) \(bout.summary)") } else { exercises.append(exercise) }
            continue
        }
        switch line.kind {
        case .exercise:
            guard let written = line.name, !written.isEmpty else { notes.append(line.text.jsTrim()); continue }
            let key = exerciseKey(written, aliases)
            guard !isWarmupLine(line) else {
                let sets = (line.sets ?? []).compactMap(SetInput.logged).map(\.logText).joined(separator: ", ")
                notes.append("\(written) warm-up \(sets)")
                continue
            }
            guard let found = read.first(where: { $0.key == key }) else { notes.append(line.text.jsTrim()); continue }
            guard done.insert(key).inserted else { continue }
            let mine = entry.lines.filter { $0.kind == .exercise && !isWarmupLine($0) && $0.name.map { exerciseKey($0, aliases) } == key }
            var words = found.note.map { [$0] } ?? []
            let own = found.setNotes.enumerated().compactMap { i, note in note.map { (i, $0) } }
            if let first = own.first, own.count == found.sets.count, own.allSatisfy({ $0.1 == first.1 }) {
                words.append(first.1)
            } else {
                words += own.map { "set \($0.0 + 1): \($0.1)" }
            }
            var sets = found.sets
            var isOpen = false
            for i in sets.indices where sets[i].weight == .number(openMark) {
                sets[i].weight = nil
                sets[i].pair = false
                isOpen = true
            }
            // "3x8", or a set with no reps: kept in words, and the app suggests the sets.
            if mine.contains(where: { $0.shorthand != nil || ($0.sets ?? []).count != ($0.sets ?? []).compactMap(SetInput.logged).count
                || $0.flags.contains(.badSet) || $0.flags.contains(.badNumber) }) {
                words.append(mine.map { ($0.setsText ?? $0.text).replacingOccurrences(of: "\(Int(openMark))-", with: "") }.joined(separator: " "))
            }
            var exercise = PlannedExercise(name: found.name, sets: sets, rpes: found.rpes)
            exercise.note = words.isEmpty ? nil : words.joined(separator: "; ")
            exercises.append(exercise)
            if isOpen { open.append(found.name) }
        case .note where line !== entry.dayLine:
            let text = line.text.jsTrim()
            let said = text.lowercased().hasPrefix("note:") ? String(text.dropFirst(5)).jsTrim() : text
            if !said.isEmpty { notes.append(said) }
        default: break
        }
    }
    return (entry.dayRaw.flatMap { $0.isEmpty ? nil : $0 }, exercises, notes.reduce(nil, together), open)
}

// MARK: - Where each one goes

/// What the user has for one workout on the preview.
public struct IncomingChoice: Equatable, Sendable {
    public enum Use: Equatable, Sendable { case log, plan, out }
    public var day: DayDate?
    public var use: Use
    /// Takes the place of the plan on its day, which waits for its next turn, instead of joining it.
    public var replaces = false

    public init(day: DayDate?, use: Use) {
        self.day = day
        self.use = use
    }
}

/// What adding a workout does to its day.
public enum IncomingEffect: Equatable, Sendable {
    /// Nothing until it has a date.
    case needsDate
    case leftOut
    /// It is still to do, and its day has gone by.
    case gone
    /// Its day is today, and today's workout is under way or done.
    case todayTaken
    /// The plan for its day.
    case planned
    /// Goes on the end of the plan of that name.
    case joinsPlan(String, added: Int)
    /// That plan has all of it.
    case planHasIt(String)
    case logged
    /// Another workout on a day that has one.
    case loggedToo
    /// The day's own workout, which lacked some of its exercises.
    case joinsLogged(String, added: Int)
    case alreadyLogged

    /// Whether anything is added.
    public var adds: Bool {
        switch self {
        case .needsDate, .leftOut, .gone, .todayTaken, .planHasIt, .alreadyLogged: return false
        case .planned, .joinsPlan, .logged, .loggedToo, .joinsLogged: return true
        }
    }
}

/// What the preview starts with: what was done goes into the log and what is to come into the plans. One still to do whose
/// day has gone by is not logged by itself, since nobody said it was done.
public func usualChoice(_ workout: IncomingWorkout, _ today: DayDate) -> IncomingChoice {
    guard let day = workout.day else { return IncomingChoice(day: nil, use: .out) }
    if workout.planned { return IncomingChoice(day: day, use: day >= today ? .plan : .out) }
    return IncomingChoice(day: day, use: day > today ? .plan : .log)
}

public struct IncomingResult: Equatable, Sendable {
    public var log: String
    public var plans: [DayDate: PlannedWorkout]
    /// Plans that lost their day to a workout that replaced them. They wait for their next turn.
    public var displaced: [PlannedWorkout]
    /// By the workout's id.
    public var effects: [Int: IncomingEffect]
}

/// `log` and `plans` with `workouts` added the way `choices` says (the usual one where it says nothing). What is in the log
/// stays as it is, and so does what is on a plan, but for a coach's own exercises that came again with other sets.
/// `started`: today's workout is under way or done. `underWay`: it is under way.
public func addingIncoming(_ workouts: [IncomingWorkout], _ choices: [Int: IncomingChoice], log: String,
                           plans: [DayDate: PlannedWorkout], _ settings: Settings, _ now: Date,
                           started: Bool, underWay: Bool, units: String = "lb",
                           effort: (DayDate) -> Effort = { _ in .full }, place: (DayDate) -> Place = { _ in .gym },
                           calendar: Calendar = .log) -> IncomingResult {
    let today = DayDate(now, calendar: calendar)
    let aliases = settings.aliases
    var out = IncomingResult(log: log, plans: plans, displaced: [], effects: [:])
    var done: [(workout: IncomingWorkout, day: DayDate)] = []
    // One of these may be today's workout, already done.
    let todayTaken = started || workouts.contains { workout in
        let choice = choices[workout.id] ?? usualChoice(workout, today)
        return choice.use == .log && choice.day == today
    }
    for workout in workouts {
        let choice = choices[workout.id] ?? usualChoice(workout, today)
        guard let day = choice.day else { out.effects[workout.id] = .needsDate; continue }
        switch choice.use {
        case .out:
            out.effects[workout.id] = workout.planned && day < today ? .gone : .leftOut
        case .log:
            if day == today && underWay { out.effects[workout.id] = .todayTaken }
            else if day > today || workout.isRest { out.effects[workout.id] = .leftOut }
            else { done.append((workout, day)) }
        case .plan:
            guard day >= today else { out.effects[workout.id] = .gone; continue }
            guard day > today || !todayTaken else { out.effects[workout.id] = .todayTaken; continue }
            var given = workout.plan(on: day)
            // A trip's day holds what was planned there before it.
            var old = out.plans[day].flatMap { $0.isAway ? $0.under?.first : $0 }
            if let plan = old, choice.replaces, !plan.isAssigned || plans[day] == plan {
                if !plan.isRest, !plan.exercises.isEmpty || plan.note != nil { out.displaced.append(plan) }
                old = nil
            }
            // A workout that was only picked has nothing of its own to keep.
            guard let plan = old, !plan.isRest, !plan.exercises.isEmpty else {
                // Rest asked for on a day that is one.
                if workout.isRest, out.plans[day]?.isRest == true { out.effects[workout.id] = .planHasIt(restDayName); continue }
                if !given.isRest { given.note = together(old?.note, given.note) }
                out.plans[day] = given
                out.effects[workout.id] = .planned
                continue
            }
            if workout.isRest { out.effects[workout.id] = .leftOut; continue }
            let (joined, added) = joining(plan, given, aliases)
            out.plans[day] = joined
            out.effects[workout.id] = joined == plan ? .planHasIt(plan.dayName) : .joinsPlan(plan.dayName, added: added)
        }
    }
    for day in Set(workouts.compactMap { choices[$0.id, default: usualChoice($0, today)].day }) {
        guard let plan = out.plans[day], plan != plans[day], plan.isAssigned else { continue }
        out.plans[day] = settlingOpen(plan, parseDoc(log), settings, now, effort: effort(day), place: place(day), units: units,
                                      calendar: calendar)
    }
    addDone(done, to: &out, settings, now, calendar)
    return out
}

extension IncomingWorkout {
    fileprivate func plan(on day: DayDate) -> PlannedWorkout {
        var plan = PlannedWorkout(date: day, dayName: isRest ? restDayName : name, exercises: exercises, chosen: true)
        guard !isRest else { return plan }
        if !supersets.isEmpty { plan.supersets = supersets }
        plan.note = note
        plan.assigned = Assigned(names: exercises.map(\.name), open: open)
        return plan
    }
}

/// `plan` with what `given` has more, and how many exercises that is. An exercise on both stays as it is on the plan, unless
/// it came the same way before and nobody changed it since: then the new numbers are the coach's newer word.
private func joining(_ plan: PlannedWorkout, _ given: PlannedWorkout, _ aliases: [[String]]) -> (PlannedWorkout, Int) {
    var out = plan
    var assigned = plan.assigned ?? Assigned(names: [])
    let open = Set((given.assigned?.open ?? []).map { exerciseKey($0, aliases) })
    var added = 0
    for exercise in given.exercises {
        let key = exerciseKey(exercise.name, aliases)
        if let i = out.exercises.firstIndex(where: { exerciseKey($0.name, aliases) == key }) {
            guard plan.isGiven(exercise.name, aliases), !open.contains(key), out.exercises[i].sets != exercise.sets, !exercise.sets.isEmpty else { continue }
            var new = exercise
            new.name = out.exercises[i].name
            new.note = exercise.note ?? out.exercises[i].note
            out.exercises[i] = new
            assigned.open.removeAll { exerciseKey($0, aliases) == key }
        } else {
            out.exercises.append(exercise)
            assigned.names.append(exercise.name)
            if open.contains(key) { assigned.open.append(exercise.name) }
            added += 1
        }
    }
    if let more = given.supersets, added > 0 {
        // Only pairs that are new as a whole; the plan's own stay.
        let had = Set(plan.exercises.map { exerciseKey($0.name, aliases) })
        let new = more.filter { $0.allSatisfy { !had.contains(exerciseKey($0, aliases)) } }
        if !new.isEmpty { out.supersets = (plan.supersets ?? []) + new }
    }
    if let note = given.note, plan.note?.contains(note) != true {
        out.note = together(plan.note, note)
    }
    if out != plan { out.assigned = assigned }
    return (out, added)
}

/// The weights a coach left open, as the app would suggest them for the reps asked: what was lifted last time, moved on
/// and worked out for these reps. Also the sets of an exercise that came without any.
public func settlingOpen(_ plan: PlannedWorkout, _ doc: Doc, _ settings: Settings, _ now: Date, effort: Effort = .full,
                         place: Place = .gym, units: String = "lb", calendar: Calendar = .log) -> PlannedWorkout {
    guard let assigned = plan.assigned else { return plan }
    var out = plan
    let open = Set(assigned.open.map { exerciseKey($0, settings.aliases) })
    for i in out.exercises.indices {
        let exercise = out.exercises[i], key = exerciseKey(exercise.name, settings.aliases)
        let missing = exercise.sets.isEmpty && cardioSpec(exercise.name) == nil
        guard missing || open.contains(key) else { continue }
        let usual = plannedSuggestion(doc, settings, exercise.name, now, effort: effort, place: place, units: units,
                                      calendar: calendar)
        if missing {
            out.exercises[i].sets = usual.map(\.plain)
            continue
        }
        guard let last = usual.last else { continue }
        for j in exercise.sets.indices {
            let from = j < usual.count ? usual[j] : last
            let set = exercise.sets[j]
            var weighted = from
            if set.measure == nil, !set.failure, from.measure == nil, !from.failure, from.reps > 0, set.reps > 0 {
                weighted = fittingRange(from, to: set.reps...set.reps, from: from.reps...from.reps, units: units,
                                        assisted: isAssisted(key))
            }
            out.exercises[i].sets[j].weight = weighted.weight
            out.exercises[i].sets[j].pair = weighted.pair
        }
    }
    return out
}

// MARK: - Into the log

private func addDone(_ done: [(workout: IncomingWorkout, day: DayDate)], to out: inout IncomingResult, _ settings: Settings,
                     _ now: Date, _ calendar: Calendar) {
    guard !done.isEmpty else { return }
    // By date, as the log is; the sort keeps two of a day in the order they came.
    let sorted = done.enumerated().sorted { ($0.element.day, $0.offset) < ($1.element.day, $1.offset) }.map(\.element)
    let text = sorted.map { $0.workout.logText(on: $0.day) }.joined(separator: "\n\n") + "\n"
    let extra = parseDoc(text)
    guard extra.entries.count == sorted.count else {
        for item in done { out.effects[item.workout.id] = .leftOut }
        return
    }
    var log = normalizeImportedText(out.log)
    let doc = parseDoc(log)
    let matches = matchedSessions(doc, extra, now, calendar: calendar)
    let days = Set(entryDays(doc, now, calendar: calendar))
    var inserts: [(at: Int, text: String)] = []
    for (i, item) in sorted.enumerated() {
        guard let mine = matches[i] else {
            out.effects[item.workout.id] = days.contains(item.day) ? .loggedToo : .logged
            continue
        }
        let entry = doc.entries[mine]
        let more = missingLines(of: extra.entries[i], in: entry, settings.aliases)
        guard !more.exercises.isEmpty else { out.effects[item.workout.id] = .alreadyLogged; continue }
        // Above a superset that ends the workout, or it would join it.
        inserts.append((newLineSpot(entry, key: "", group: [], settings.aliases).at, more.exercises.map { "\n" + $0 }.joined()))
        out.effects[item.workout.id] = .joinsLogged(entry.dayRaw ?? "Workout", added: more.count)
    }
    for insert in inserts.sorted(by: { $0.at > $1.at }) { log = splice(log, insert.at, insert.at, insert.text) }
    out.log = mergeLogs(log, text, now, calendar: calendar)
}

/// The lines of `theirs` whose exercise `mine` has not.
private func missingLines(of theirs: Entry, in mine: Entry, _ aliases: [[String]]) -> (exercises: [String], count: Int) {
    let had = Set(countingLines(mine).compactMap { $0.name.map { exerciseKey($0, aliases) } })
    let bouts = Set(mine.lines.compactMap { $0.cardio.map { normName($0.name) } })
    var out: [String] = []
    var new = Set<String>()
    for line in theirs.lines {
        if let bout = line.cardio {
            let key = normName(bout.name)
            if !bouts.contains(key) { out.append(line.text); new.insert(key) }
        } else if line.kind == .exercise, !line.inherited, let name = line.name, !name.isEmpty {
            let key = exerciseKey(name, aliases)
            if !had.contains(key) { out.append(line.text); new.insert(key) }
        }
    }
    return (out, new.count)
}

// MARK: - The prompt

/// A program the way a coach sends it, for the prompt's example.
public let coachImportExampleInput = """
Coach Sam, week of Jan 4
Mon: Upper. Bench 4x6 @ RPE 8, pause the last rep. Cable row 3x10-12. Rest 2 min
Wed: Lower. Back squat 225 3x5, leg curl 3x12. 20 min easy bike after
Then upper again some day before Sunday: pull ups 3 sets to failure
Saturday Jan 2, done: Deadlift 315x5, 315x5
"""

/// `coachImportExampleInput` converted, for someone who logs in pounds on January 3, 2027. Tests read it.
public let coachImportExampleOutput = """
1/2/27
Pull
Deadlift-315-5/315-5/

1/4/27
{plan}
Upper
Bench (pause the last rep)-?-6 (@8)/?-6 (@8)/?-6 (@8)/?-6 (@8)/
Cable row (10 to 12 reps)-?-10/?-10/?-10/
Note: Coach Sam. Rest 2 min.

1/6/27
{plan}
Lower
Back squat-225-5/225-5/225-5/
Leg curl-?-12/?-12/?-12/
{cardio}{"activity":"cycling","place":"indoor","minutes":20}
Note: Coach Sam. Easy bike after lifting.

?
{plan}
Upper
Pull ups-failure/failure/failure/
Note: Coach Sam. Some day before Sunday.
"""

/// Instructions for any chatbot, for workouts from a coach, a website or other apps. The user pastes or attaches them
/// after it. `units`: the unit the log is kept in. `workouts` and `exercises`: the user's own names, most used first, so
/// that what the coach calls "Barbell bench press" lands on the Bench they have.
public func coachImportPrompt(_ now: Date, units: String, workouts: [String], exercises: [String],
                              calendar: Calendar = .log) -> String {
    let today = DayDate(now, calendar: calendar)
    let style = Date.FormatStyle(locale: Locale(identifier: "en_US"), calendar: calendar, timeZone: calendar.timeZone)
        .weekday(.wide)
    let weekday = today.date(calendar).formatted(style)
    let unit = units == "kg" ? "kilograms" : "pounds"
    func list(_ names: [String], _ limit: Int) -> String {
        names.prefix(limit).map { $0.split(whereSeparator: \.isNewline).joined(separator: " ") }.joined(separator: ", ")
    }
    let days = workouts.isEmpty ? "" : "\n- My own workout names: \(list(workouts, 20)). When one fits, use it, spelled the same."
    let lifts = exercises.isEmpty ? "" : """

        - My own exercise names, most used first: \(list(exercises, 80)). When the source means the same movement, use my name, spelled the same. Incline, close-grip, dumbbell or single-arm is a different movement.
        """
    return """
    I will paste or attach workouts after this: a coach's program, a workout from a website, or screenshots from other apps. Turn all of them into Dossier's plain-text format so I can import them on the right days. Read every picture completely.

    Today is \(weekday), \(today.logText) (month/day/year). Weights are in \(unit).

    First, ask me if you need to. Ask everything in one short numbered list and wait for my answer when:
    - Workouts have no date and you can't work it out. A weekday means the next one from today, unless the source says which week it is. For "Week 1, Day 1" ask what day I start and which weekdays I train.
    - A workout is dated before today and nothing shows whether I did it. Ask if I did it as written. Leave it out if I didn't.
    - A number can't be read.
    If nothing is unclear, don't ask. Then reply with the workouts only: no commentary, no code fence. If they are too long for one reply, stop at the end of a workout and I will ask you to continue.

    Workouts
    - Each starts with its date alone on a line, month/day/year: \(today.logText). A second workout on the same date gets #2 after the date. If I can't tell you a date either, write ? in its place.
    - A workout I still have to do has {plan} alone on the next line. One I already did (it is checked off, it shows my results, or I say so) has no {plan}. Never mark one as done because its date is past.
    - The next line is the workout's name, one to three words: Push, Upper, Heavy pull, Legs, Cardio, Rest.\(days)
    - Write every workout out for every date it is meant for. A program of four weeks is four weeks of workouts, each with that week's own sets, reps and weights.
    - Oldest date first, ? last, one blank line between workouts, none inside one.

    Exercises
    - One per line: Name-weight-reps/weight-reps/ with every set written out. 3x8 at 135 is Bench-135-8/135-8/135-8/\(lifts)
    - Weights are numbers in \(unit). Convert the others. A dumbbell in each hand is the weight of one with an s: 60s-8/
    - No weight given for a planned set: write ? for it: Bench-?-8/?-8/ Dossier fills in a weight from my log. The same for a percentage or "moderate", with those words kept as a remark. Never make up a weight.
    - Bodyweight leaves the weight out: Pull ups-8/8/
    - A range of reps (8-10) is its lower number, with the range as a remark: Cable row (8 to 10 reps)-?-8/?-8/
    - To failure or AMRAP is failure in place of the reps: Pull ups-failure/ Time has an s: Plank-60s/ Distance has its unit: Farmers walk-70-40m/
    - An RPE goes in parentheses after its set: ?-6 (@8)/ RIR 2 is @8.
    - Everything the coach says about an exercise (tempo, form, rest, what to use instead) goes in parentheses right after its name, in the coach's words: Bench (3 seconds down, pause on the chest)-?-6/ Square brackets replace parentheses inside it.
    - Warm-up sets are a line of their own: Bench (warm-up)-95-5/135-3/
    - Exercises done together (a superset, A1 and A2) go on lines right under a line that says Superset: and come last in the workout.
    - A walk, run, ride, row or other cardio is {cardio} and JSON: {cardio}{"activity":"walk","place":"indoor","minutes":30} with activity one of walk, jog, row, cycling, stairClimber, elliptical, other, and place indoor or outdoor. minutes is required; speed with speedUnit (mph, km/h), incline and distance with distanceUnit (mi, km) only if given.
    - Everything else about the workout is the last line, starting with Note: and with commas in place of - / and : inside it. Say who it is from when the source does.

    Check before you reply: every exercise, set and remark of the source is there once, nothing is made up, every exercise line has a dash after the name and a slash after every set, and every workout I haven't done has {plan}.

    Example, for someone who logs in pounds, on Sunday, 1/3/27. This:
    \(coachImportExampleInput)

    becomes this (after I said I don't know the day of the third one):
    \(coachImportExampleOutput)

    My workouts:
    """
}
