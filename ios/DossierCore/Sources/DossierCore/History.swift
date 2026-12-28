import Foundation

// Port of src/core/history.ts.

public struct Session {
    public let entry: Entry
    public let sets: [SetEntry]
    public let setsText: String
}

public struct SpellingIndex {
    /// Normalized spellings seen in history.
    public let known: Set<String>
    /// Key -> most recent spelling as typed.
    public let latest: [String: String]
    /// Keys in the order of `latest` in the TypeScript (by when each was last used, oldest first).
    public let order: [String]
    /// Keys, most recently used first.
    public var recent: [String] { order.reversed() }
}

/// Lines left out of history. A name that is also a workout's ("Deadlift" on a Deadlift day) is only a hint in the
/// import review: left out here, every set of it vanished once two workouts had that name.
private let localBad: Set<LintCode> = [.noName, .missingDash]

public func normName(_ s: String) -> String { s.lowercased().jsTrim().collapsingJSSpaces() }

/// Maps names to exercise keys for one set of alias groups, remembering what it has worked out.
final class AliasIndex: Hashable, @unchecked Sendable {
    static func == (a: AliasIndex, b: AliasIndex) -> Bool { a === b }
    func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(self)) }

    private let members: [String: String]
    private var names: [String: String] = [:]
    private let lock = NSLock()

    init(_ aliases: [[String]]) {
        var members: [String: String] = [:]
        for group in aliases {
            for member in group {
                let m = Self.normalized(member)
                if members[m] == nil { members[m] = Self.normalized(group[0]) }
            }
        }
        self.members = members
    }

    /// A name as its key reads it. Brackets hold notes in the log, so "Curl (cable)" is written "Curl cable" and has to
    /// be found again under it.
    private static func normalized(_ name: String) -> String {
        normName(name.utf8.contains(0x28) || name.utf8.contains(0x29) ? cleanExerciseName(name) : name)
    }

    func key(_ name: String) -> String {
        lock.lock()
        defer { lock.unlock() }
        if let key = names[name] { return key }
        let n = Self.normalized(name)
        let key = members[n] ?? n
        names[name] = key
        return key
    }
}

private final class AliasCache: @unchecked Sendable {
    private var indexes: [[[String]]: AliasIndex] = [:]
    /// The ones asked for last: the same array again is found without reading every name in it.
    private var last: (aliases: [[String]], index: AliasIndex)?
    private let lock = NSLock()

    func index(_ aliases: [[String]]) -> AliasIndex {
        lock.lock()
        defer { lock.unlock() }
        if let last, last.aliases == aliases { return last.index }
        if indexes[aliases] == nil {
            if indexes.count >= 16 { indexes.removeAll() }
            indexes[aliases] = AliasIndex(aliases)
        }
        let index = indexes[aliases]!
        last = (aliases, index)
        return index
    }
}

private let aliasCache = AliasCache()

func aliasIndex(_ aliases: [[String]]) -> AliasIndex { aliasCache.index(aliases) }

public func exerciseKey(_ name: String, _ aliases: [[String]]) -> String {
    aliasIndex(aliases).key(name)
}

public func countsForHistory(_ line: Line) -> Bool { line.counts }

func readsForHistory(_ line: Line) -> Bool {
    guard line.kind == .exercise, let name = line.name, !name.isEmpty, !line.warmup else { return false }
    return !line.flags.contains(where: { localBad.contains($0) })
}

/// A line of warm-up sets: "Bench (warm-up)-95-10/135-5/". The tag sits in the name, before the first set. Such a
/// line stays in the log but is left out of every count (sets, targets, bests, progress); `warmups` reads it.
public func isWarmupLine(_ line: Line) -> Bool { line.warmup }

func readsAsWarmup(_ line: Line) -> Bool {
    guard line.kind == .exercise, line.text.utf8.contains(UInt8(ascii: "(")) else { return false }
    let text = line.text.lowercased()
    guard let tag = ["(warm-up)", "(warmup)", "(warm up)"].compactMap({ text.range(of: $0) }).first else { return false }
    return !text[..<tag.lowerBound].contains("/")
}

public func isUsable(_ line: Line) -> Bool { line.usable }

public func countingLines(_ entry: Entry) -> [Line] { entry.counting }

/// Per-Doc memory of answers that only depend on the text and the alias groups. A Doc never changes, so nothing
/// here ever goes stale. The next version of the log is a new Doc, whose memory starts with what holds for the workouts
/// the two share (the very same `Entry` objects): a set logged today adds to today's part instead of working out years
/// of workouts again.
final class DocCache: @unchecked Sendable {
    struct Group { let entry: Entry; let lines: [Line] }
    struct SessionKey: Hashable { let key: String; let usable: Bool }
    struct CycleKey: Hashable { let split: [String]?; let rotated: Bool }

    /// Questions whose answer only the workouts before a given one go into. Each says everything else its answer depends
    /// on: whoever asks about the same workouts in the same words gets the answer worked out before.
    enum Question: Hashable {
        case reference(key: String, place: Place, AliasIndex)
        case routine(day: String, place: Place, unavailable: Set<String>, AliasIndex, guests: [Guest])
        case work(day: String?, AliasIndex, guests: [Guest])
        case weights(key: String, AliasIndex)
        case dayStats
        case ownPlaces
        case chart(Chart)
    }

    /// `date` is when the last of the workouts was: a date without a year is read from the one after it, so the dates
    /// of all of them follow from that one.
    struct Chart: Hashable {
        enum Kind: Hashable { case points(max: Bool, everywhere: Bool, Place?), reps, history, progress(name: String, estimated: Bool) }
        let kind: Kind
        let key: String
        let aliases: AliasIndex
        let date: Date
        let calendar: Calendar
    }

    /// What a chart or list shows of each session of an exercise, one row per session.
    struct RowKind: Hashable {
        enum Kind: Hashable { case points(max: Bool, assisted: Bool), reps(bands: Bool), history }
        let kind: Kind
        let key: String
        let aliases: AliasIndex
        let calendar: Calendar
    }

    private struct Rows<Row> {
        /// The workout of each row, and when that was.
        var entries: [Int] = []
        var dates: [Date] = []
        var rows: [Row?] = []
    }

    private struct Asked: Hashable { let before: Int; let question: Question }
    private struct Answered<Answer> { let answer: Answer }

    /// What is known per exercise, for one set of alias groups.
    private struct ByExercise {
        let aliases: AliasIndex
        var groups: [String: [Group]] = [:]
        /// The same for the warm-up lines.
        var warmups: [String: [Group]] = [:]
        /// The first workout each exercise was logged as a pair in ("60s").
        var paired: [String: Int] = [:]
        /// The three are right for the first `grouped` workouts; what they have after those belongs to an earlier version.
        var grouped = 0
        var sessions: [SessionKey: (list: [Session], upTo: Int)] = [:]
        var spellings: [Int: SpellingIndex] = [:]
        /// `exercisesOf` for each workout, warm-ups included.
        var shown: [[TodayExercise]] = []
        var days: [WorkoutDay] = []
        var records: [Int: RecordRun] = [:]
    }

    /// The date of every workout and what was done on each date.
    private struct Calendared {
        /// Whose dates these are, and how many of them are workouts of this log.
        var entries: [Entry] = []
        var shared = 0
        var dates: [DayDate] = []
        /// The workouts with something logged in them, and the dates of each day type.
        var byDate: [DayDate: [Int]] = [:]
        var byKey: [String: [DayDate]] = [:]
    }

    private let lock = NSRecursiveLock()
    private var exercises: [ByExercise] = []
    private var calendared = Calendared()
    /// The start of every workout's day (`entryDates`) as asked on `today`, the first `shared` of them for this log.
    private var realDates: (today: DayDate, calendar: Calendar, dates: [Date], shared: Int)?
    private var cycles: [CycleKey: [String]] = [:]
    private var earlier: [Asked: Any] = [:]
    /// The rows of workouts from `upTo` on belong to an earlier version of the log.
    private var rows: [RowKind: (rows: Any, upTo: Int)] = [:]

    init() {}

    /// For a log whose first `shared` workouts are the same objects as those of the log `other` belongs to, with at least
    /// one more after them.
    init(from other: DocCache, sharing shared: Int) {
        other.lock.lock()
        defer { other.lock.unlock() }
        exercises = other.exercises.map { old in
            var new = old
            new.grouped = min(old.grouped, shared)
            new.sessions = old.sessions.mapValues { ($0.list, min($0.upTo, shared)) }
            new.spellings = old.spellings.filter { $0.key <= shared }
            if old.shown.count > shared { new.shown.removeSubrange(shared...) }
            while let last = new.days.last, last.entry >= shared { new.days.removeLast() }
            new.records = old.records.filter { $0.key <= shared }
            return new
        }
        calendared = other.calendared
        calendared.shared = min(other.calendared.shared, shared)
        realDates = other.realDates.map { ($0.today, $0.calendar, $0.dates, min($0.shared, shared)) }
        earlier = other.earlier.filter { $0.key.before <= shared }
        rows = other.rows.mapValues { ($0.rows, min($0.upTo, shared)) }
    }

    private func position(_ aliases: [[String]]) -> Int {
        let index = aliasIndex(aliases)
        if let i = exercises.firstIndex(where: { $0.aliases === index }) { return i }
        if exercises.count >= 4 { exercises.removeFirst() }
        exercises.append(ByExercise(aliases: index))
        return exercises.count - 1
    }

    /// Brings `groups` of `exercises[i]` up to this log.
    private func group(_ doc: Doc, _ i: Int) {
        let from = exercises[i].grouped
        guard from < doc.entries.count else { return }
        func dropLater(_ groups: inout [String: [Group]]) {
            for (key, list) in groups where list.last!.entry.index >= from {
                let kept = list.prefix { $0.entry.index < from }
                groups[key] = kept.isEmpty ? nil : Array(kept)
            }
        }
        dropLater(&exercises[i].groups)
        dropLater(&exercises[i].warmups)
        for (key, first) in exercises[i].paired where first >= from { exercises[i].paired[key] = nil }
        let index = exercises[i].aliases
        for entry in doc.entries[from...] {
            var counting: [String: [Line]] = [:], warm: [String: [Line]] = [:]
            for line in entry.lines where line.kind == .exercise {
                guard let name = line.name else { continue }
                let key = index.key(name)
                if line.counts { counting[key, default: []].append(line) }
                if line.warmup { warm[key, default: []].append(line) }
                if exercises[i].paired[key] == nil, line.sets?.contains(where: \.pair) == true {
                    exercises[i].paired[key] = entry.index
                }
            }
            for (key, lines) in counting { exercises[i].groups[key, default: []].append(Group(entry: entry, lines: lines)) }
            for (key, lines) in warm { exercises[i].warmups[key, default: []].append(Group(entry: entry, lines: lines)) }
        }
        exercises[i].grouped = doc.entries.count
    }

    /// Counting lines grouped by exercise key, then by entry, in log order.
    func groups(_ doc: Doc, _ aliases: [[String]]) -> [String: [Group]] {
        lock.lock()
        defer { lock.unlock() }
        let i = position(aliases)
        group(doc, i)
        return exercises[i].groups
    }

    /// The same for warm-up lines.
    func warmups(_ doc: Doc, _ aliases: [[String]]) -> [String: [Group]] {
        lock.lock()
        defer { lock.unlock() }
        let i = position(aliases)
        group(doc, i)
        return exercises[i].warmups
    }

    /// Whether any set of the exercise was logged as a pair.
    func isPaired(_ doc: Doc, _ key: String, _ aliases: [[String]]) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        let i = position(aliases)
        group(doc, i)
        return exercises[i].paired[key] != nil
    }

    /// Every session of the exercise, oldest first.
    func sessions(_ doc: Doc, _ key: String, _ aliases: [[String]], usable: Bool) -> [Session] {
        lock.lock()
        defer { lock.unlock() }
        let i = position(aliases)
        let slot = SessionKey(key: key, usable: usable)
        var known = exercises[i].sessions[slot] ?? ([], 0)
        guard known.upTo < doc.entries.count else { return known.list }
        group(doc, i)
        exercises[i].sessions[slot] = nil
        while let last = known.list.last, last.entry.index >= known.upTo { known.list.removeLast() }
        let groups = exercises[i].groups[key] ?? []
        let new = groups.reversed().prefix { $0.entry.index >= known.upTo }.count
        for group in groups.suffix(new) {
            let lines = usable ? group.lines.filter(\.usable) : group.lines
            if lines.isEmpty { continue }
            let sets = lines.flatMap { $0.sets ?? [] }
            if usable && sets.isEmpty { continue }
            known.list.append(Session(entry: group.entry, sets: sets,
                                      setsText: lines.map { $0.setsText ?? "" }.joined(separator: "/")))
        }
        known.upTo = doc.entries.count
        exercises[i].sessions[slot] = known
        return known.list
    }

    /// The names used in the first `before` workouts.
    func spelling(_ doc: Doc, _ before: Int, _ aliases: [[String]]) -> SpellingIndex {
        lock.lock()
        defer { lock.unlock() }
        let i = position(aliases)
        let before = min(max(before, 0), doc.entries.count)
        if let hit = exercises[i].spellings[before] { return hit }
        let index = exercises[i].aliases
        // Kept up to the last workout too: the next version of the log most likely differs in that one only.
        let base = exercises[i].spellings.keys.filter { $0 < before }.max()
        var from = base ?? 0
        var out = base.map { exercises[i].spellings[$0]! } ?? SpellingIndex(known: [], latest: [:], order: [])
        // And one every 128 workouts, for a change in an old one.
        while from < before - 1 {
            let to = min((from / 128 + 1) * 128, before - 1)
            out = spelled(doc.entries[from..<to], after: out, index)
            from = to
            exercises[i].spellings[from] = out
        }
        out = spelled(doc.entries[from..<before], after: out, index)
        if exercises[i].spellings.keys.lazy.filter({ $0 % 128 != 0 }).count > 8 {
            exercises[i].spellings = exercises[i].spellings.filter { $0.key % 128 == 0 }
        }
        exercises[i].spellings[before] = out
        return out
    }

    /// What each workout shows of its exercises, warm-ups included (`exercisesOf`).
    private func show(_ doc: Doc, _ i: Int) {
        guard exercises[i].shown.count < doc.entries.count else { return }
        let aliases = exercises[i].aliases
        exercises[i].shown += doc.entries[exercises[i].shown.count...].map { readExercises($0, aliases, includeWarmups: true) }
    }

    /// Every workout for the calendar (`workoutDays`).
    func days(_ doc: Doc, _ aliases: [[String]], on today: DayDate) -> [WorkoutDay] {
        lock.lock()
        defer { lock.unlock() }
        let i = position(aliases)
        calendar(doc, today)
        show(doc, i)
        // On the same date as before, so are all those before it.
        if let last = exercises[i].days.last, calendared.dates[last.entry] != last.date { exercises[i].days = [] }
        for entry in doc.entries[(exercises[i].days.last.map { $0.entry + 1 } ?? 0)...] {
            let done = exercises[i].shown[entry.index], date = calendared.dates[entry.index]
            if done.isEmpty && cardioEntries(entry).isEmpty { continue }
            exercises[i].days.append(WorkoutDay(entry: entry.index, year: date.year, month: date.month, day: date.day,
                                                dayName: entry.dayRaw, exercises: done))
        }
        return exercises[i].days
    }

    /// The records as of the first `before` workouts, gone on with from the nearest point kept: one every 128 workouts
    /// for a change in an old one, and the last one asked for.
    func records(_ doc: Doc, _ before: Int, _ aliases: [[String]]) -> RecordRun {
        lock.lock()
        defer { lock.unlock() }
        let i = position(aliases)
        if let hit = exercises[i].records[before] { return hit }
        show(doc, i)
        let from = exercises[i].records.keys.filter { $0 < before }.max() ?? 0
        var run = exercises[i].records[from] ?? RecordRun()
        for entry in from..<before {
            if entry > from, entry % 128 == 0 { exercises[i].records[entry] = run }
            run.add(exercises[i].shown[entry], entry: entry)
        }
        for old in exercises[i].records.keys where old % 128 != 0 { exercises[i].records[old] = nil }
        exercises[i].records[before] = run
        return run
    }

    private func calendar(_ doc: Doc, _ today: DayDate) {
        let entries = doc.entries, old = calendared
        // Newest first: a date without a year is read from the one after it. Down to a workout that comes out on the
        // date it had before, since then all of those before it do too.
        var later = (year: today.year, month: today.month, day: today.day)
        var fresh: [DayDate] = []
        var keep = 0
        for entry in entries.reversed() {
            let year = entry.year ?? ((entry.month, entry.day) > (later.month, later.day) ? later.year - 1 : later.year)
            later = (year, entry.month, entry.day)
            let date = DayDate(year: year, month: entry.month, day: entry.day)
            if entry.index < old.shared, old.dates[entry.index] == date {
                keep = entry.index + 1
                break
            }
            fresh.append(date)
        }
        if keep == entries.count, old.dates.count == keep, old.shared == keep { return }
        var new = keep > 0 ? old : Calendared()
        for i in stride(from: new.entries.count - 1, through: keep, by: -1) where new.entries[i].trains {
            func drop<Key, Item>(_ key: Key, _ from: inout [Key: [Item]]) {
                from[key]!.removeLast()
                if from[key]!.isEmpty { from[key] = nil }
            }
            drop(new.dates[i], &new.byDate)
            if let key = new.entries[i].dayKey { drop(key, &new.byKey) }
        }
        new.dates.removeSubrange(keep...)
        new.dates += fresh.reversed()
        for i in keep..<entries.count where entries[i].trains {
            new.byDate[new.dates[i], default: []].append(i)
            if let key = entries[i].dayKey { new.byKey[key, default: []].append(new.dates[i]) }
        }
        new.entries = entries
        new.shared = entries.count
        calendared = new
    }

    /// The date of every workout, by the day it is asked on (dates without a year are read from that).
    func dates(_ doc: Doc, on today: DayDate) -> [DayDate] {
        lock.lock()
        defer { lock.unlock() }
        calendar(doc, today)
        return calendared.dates
    }

    /// The workouts by date, by the day it is asked on.
    func worked(_ doc: Doc, on today: DayDate) -> WorkedDays {
        lock.lock()
        defer { lock.unlock() }
        calendar(doc, today)
        return WorkedDays(entries: doc.entries, byDate: calendared.byDate, byKey: calendared.byKey)
    }

    /// The start of each workout's day in `calendar`, given their years.
    func realDates(_ doc: Doc, _ calendar: Calendar, today: Date, years: () -> [Int]) -> [Date] {
        lock.lock()
        defer { lock.unlock() }
        let count = doc.entries.count, day = DayDate(today, calendar: calendar)
        let known = realDates.flatMap { $0.calendar == calendar ? $0 : nil }
        if let known, known.today == day, known.shared == count, known.dates.count == count { return known.dates }
        let years = years()
        var out: [Date] = []
        // The years of the workouts before one follow from its own.
        if let known, known.shared > 0, calendar.component(.year, from: known.dates[known.shared - 1]) == years[known.shared - 1] {
            out = Array(known.dates[..<known.shared])
        }
        for i in out.count..<count {
            let date = DateComponents(year: years[i], month: doc.entries[i].month, day: doc.entries[i].day)
            out.append(calendar.date(from: date) ?? today)
        }
        realDates = (day, calendar, out, count)
        return out
    }

    /// Several plans and suggestions ask for the same cycle each time a workout is picked.
    func cycle(_ key: CycleKey, _ make: () -> [String]) -> [String] {
        lock.lock()
        defer { lock.unlock() }
        if let hit = cycles[key] { return hit }
        let made = make()
        cycles[key] = made
        return made
    }

    /// A row for each session of an exercise, `workouts` being where those are and `dates` the date of every workout.
    /// Those of the sessions before a change are kept, so `make` may only look at its own session, its date and what
    /// `kind` says.
    func rows<Row>(_ kind: RowKind, _ workouts: [Int], _ dates: [Date], _ make: (Int) -> Row?) -> [Row?] {
        lock.lock()
        defer { lock.unlock() }
        var known = Rows<Row>()
        if let hit = rows[kind], let list = hit.rows as? Rows<Row> {
            known = list
            while let last = known.entries.last, last >= hit.upTo || known.entries.count > workouts.count {
                known.entries.removeLast()
                known.dates.removeLast()
                known.rows.removeLast()
            }
            // On the same date as before, so are all those before it.
            if let last = known.entries.last,
               workouts[known.entries.count - 1] != last || dates[last] != known.dates.last { known = Rows() }
        }
        for i in known.entries.count..<workouts.count {
            known.entries.append(workouts[i])
            known.dates.append(dates[workouts[i]])
            known.rows.append(make(i))
        }
        if rows.count >= 2000 { rows = [:] }
        rows[kind] = (known, dates.count)
        return known.rows
    }

    /// The answer to `question` about the workouts before `before`. It is kept for as long as those stay as they are, so
    /// `make` must not look at any other, nor at anything that `question` does not say.
    func earlier<Answer>(_ before: Int, _ question: Question, _ make: () -> Answer) -> Answer {
        lock.lock()
        defer { lock.unlock() }
        let key = Asked(before: before, question: question)
        if let hit = earlier[key] as? Answered<Answer> { return hit.answer }
        let made = make()
        if earlier.count >= 2000 { earlier = [:] }
        earlier[key] = Answered(answer: made)
        return made
    }
}

/// The workouts with something logged in them, by date.
struct WorkedDays {
    fileprivate let entries: [Entry]
    fileprivate let byDate: [DayDate: [Int]]
    /// The dates of each day type, in the order of the log.
    let byKey: [String: [DayDate]]

    func has(_ day: DayDate) -> Bool { byDate[day] != nil }

    func any(where test: (DayDate) -> Bool) -> Bool { byDate.keys.contains(where: test) }

    func entries(on day: DayDate) -> [Entry] { (byDate[day] ?? []).map { entries[$0] } }

    /// These and the classes and cardio days called `keys`, which have no sets and are left out otherwise.
    /// `dates` is the date of every workout.
    func counting(_ keys: Set<String>, _ dates: [DayDate]) -> WorkedDays {
        var byDate = self.byDate, byKey = self.byKey
        var changed = Set<String>()
        for (i, entry) in entries.enumerated() {
            guard let key = entry.dayKey, keys.contains(key), !entry.trains, entry.hasActivity else { continue }
            byDate[dates[i], default: []].append(i)
            byDate[dates[i]]!.sort()
            byKey[key, default: []].append(dates[i])
            changed.insert(key)
        }
        for key in changed { byKey[key]!.sort() }
        return WorkedDays(entries: entries, byDate: byDate, byKey: byKey)
    }

    /// The day types done that day, the one done most often in the log first: a second workout on a day (a core class
    /// after Push) must not hide the first one from the schedule. "" is a workout without one. Nil without a workout.
    subscript(_ day: DayDate) -> [String]? {
        guard let workouts = byDate[day] else { return nil }
        let keys = workouts.map { entries[$0].dayKey ?? "" }
        guard keys.count > 1 else { return keys }
        return keys.enumerated().sorted {
            let a = byKey[$0.element]?.count ?? 0, b = byKey[$1.element]?.count ?? 0
            return a != b ? a > b : $0.offset < $1.offset
        }.map(\.element)
    }
}

public func sessionsOf(
    _ doc: Doc,
    _ key: String,
    _ beforeEntry: Int,
    _ aliases: [[String]],
    _ usableOnly: Bool
) -> [Session] {
    let all = doc.cache.sessions(doc, key, aliases, usable: usableOnly)
    guard let last = all.last, last.entry.index >= beforeEntry else { return all }
    return Array(all.prefix { $0.entry.index < beforeEntry })
}

public func spellingIndex(_ doc: Doc, _ beforeEntry: Int, _ aliases: [[String]]) -> SpellingIndex {
    doc.cache.spelling(doc, beforeEntry, aliases)
}

/// The names as of `entries`, which come right after those of `index`.
private func spelled(_ entries: ArraySlice<Entry>, after index: SpellingIndex, _ aliases: AliasIndex) -> SpellingIndex {
    var known = index.known
    var latest = index.latest
    var stamp: [String: Int] = [:]
    var clock = 0
    for entry in entries {
        for l in entry.counting {
            let name = l.name!
            let key = aliases.key(name)
            known.insert(normName(name))
            latest[key] = name
            stamp[key] = clock
            clock += 1
        }
    }
    let order = index.order.filter { stamp[$0] == nil } + stamp.keys.sorted { stamp[$0]! < stamp[$1]! }
    return SpellingIndex(known: known, latest: latest, order: order)
}

/// How the day types follow each other in some first workouts of the log.
struct DayStats {
    var counts: [String: Int] = [:]
    /// The last workout of each.
    var last: [String: Int] = [:]
    /// How often each came right after another.
    var following: [String: [String: Int]] = [:]
    /// The last workout of push, pull and legs (`trioOf`).
    var trio: [String: Int] = [:]
    private var previous: String?

    mutating func add(_ entry: Entry) {
        if let key = entry.dayKey {
            counts[key, default: 0] += 1
            last[key] = entry.index
            if let previous { following[previous, default: [:]][key, default: 0] += 1 }
        }
        previous = entry.dayKey
        if let part = entry.trio { trio[part] = entry.index }
    }
}

/// Up to the workout before the last of them is kept: the last one is most likely today's, which changes at every set.
func dayStats(_ doc: Doc, _ before: Int) -> DayStats {
    let before = min(before, doc.entries.count)
    guard before > 0 else { return DayStats() }
    var stats = doc.cache.earlier(before - 1, .dayStats) {
        doc.entries[..<(before - 1)].reduce(into: DayStats()) { $0.add($1) }
    }
    stats.add(doc.entries[before - 1])
    return stats
}

public func dayKeyCounts(_ doc: Doc, _ beforeEntry: Int) -> [String: Int] { dayStats(doc, beforeEntry).counts }

public func latestEntryWithDayKey(_ doc: Doc, _ beforeEntry: Int, _ dayKey: String) -> Entry? {
    var i = min(beforeEntry, doc.entries.count) - 1
    while i >= 0 {
        if doc.entries[i].dayKey == dayKey { return doc.entries[i] }
        i -= 1
    }
    return nil
}

public func rankDayTypes(_ doc: Doc, _ beforeEntry: Int, _ prevKey: String?, _ prefix: String) -> [String] {
    let stats = dayStats(doc, beforeEntry)
    let counts = stats.counts, lastIndex = stats.last
    let following = prevKey.flatMap { stats.following[$0] } ?? [:]
    // lastIndex differs for every key, so this order is total and the dictionary's order does not matter.
    let ranked = counts.keys
        .filter { counts[$0]! >= 2 && $0.jsStartsWith(prefix) }
        .sorted { a, b in
            let fa = following[a, default: 0]
            let fb = following[b, default: 0]
            return fa != fb ? fa > fb : lastIndex[a]! > lastIndex[b]!
        }
    guard let next = nextInRotation(stats, prefix) else { return ranked }
    return [next] + ranked.filter { $0 != next }
}

private let trio = ["push", "pull", "legs"]
private let leadingTrio = Re(#"^\s*(push|pull|legs)\b"#, "i")

/// Whether the first letter is a p or an l: nearly every line is ruled out without the pattern.
private func mightLeadWithTrio(_ text: String) -> Bool {
    guard let first = text.unicodeScalars.first(where: { !isJSSpace($0.value) }) else { return false }
    return "pPlL".unicodeScalars.contains(first)
}

/// Which of push, pull and legs an entry was: from its day type, else from a line that starts with one.
public func trioOf(_ entry: Entry) -> String? { entry.trio }

func readTrio(_ entry: Entry) -> String? {
    if let dayKey = entry.dayKey,
       let fromDay = dayKey.asciiWords({ (0x61...0x7A).contains($0) }).first(where: { trio.contains($0) }) {
        return fromDay
    }
    for line in entry.lines.dropFirst() where mightLeadWithTrio(line.text) {
        if let m = leadingTrio.exec(line.text), let word = m[1] { return word.lowercased() }
    }
    return nil
}

/// Of push, pull and legs, the one done longest ago, assumed to be today's.
/// Only types that appear in the log count; prefix narrows the choice.
public func nextInRotation(_ doc: Doc, _ beforeEntry: Int, _ prefix: String) -> String? {
    nextInRotation(dayStats(doc, beforeEntry), prefix)
}

private func nextInRotation(_ stats: DayStats, _ prefix: String) -> String? {
    let last = stats.trio
    var pick: String?
    for t in trio {
        guard let lt = last[t], t.jsStartsWith(prefix) else { continue }
        if let p = pick, let lp = last[p], lp <= lt { continue }
        pick = t
    }
    return pick
}

/// The text of the entry dated today, else of the last entry, without trailing blank lines.
public func todayText(_ doc: Doc, _ today: Date, calendar: Calendar = .log) -> String? {
    guard var entry = doc.entries.last else { return nil }
    for e in doc.entries.reversed() where e.isOn(today, calendar) {
        entry = e
        break
    }
    guard let last = entry.lines.last(where: { $0.kind != .blank }) else { return nil }
    return doc.text.jsSlice(entry.dateLine.from, last.to)
}

private let tokenMemo = LineMemo<[String]>()

/// The words of a name without their plurals: asked of the same few names for every exercise a list offers.
private func words(_ s: String) -> [String] { tokenMemo.value(s) { tokens(s).map(singular) } }

private func tokens(_ s: String) -> [String] {
    normName(s).asciiWords { u in (0x61...0x7A).contains(u) || (0x30...0x39).contains(u) || u == 0x2E }
}

private func containsRun(_ outer: [String], _ inner: [String]) -> Bool {
    if inner.isEmpty || inner.count > outer.count { return false }
    for i in 0...(outer.count - inner.count) where Array(outer[i..<(i + inner.count)]) == inner {
        return true
    }
    return false
}

/// A word without its plural: "raises" is "raise", "flies" is "fly". "Press" and short words ("abs") stay.
private func singular(_ w: String) -> String {
    guard w.count > 3, w.hasSuffix("s"), !w.hasSuffix("ss"), !w.hasSuffix("us") else { return w }
    if w.hasSuffix("ies") { return String(w.dropLast(3)) + "y" }
    return String(w.dropLast())
}

/// Words that name the equipment or a small change of position, not the movement: "Calf raise machine" and
/// "Seated calf raises" are both calf raises.
private let variantWords: Set<String> = [
    "machine", "seated", "standing", "weighted", "assisted", "cable", "smith", "db", "dumbbell", "barbell",
    "bb", "wide", "close", "grip", "neutral", "single", "one", "arm", "plate", "loaded",
]

/// One name's words appear, in order and together, in the other's ("Chin ups" and "Weighted chin ups"), plurals
/// aside ("Calf raises" and "Calf raise machine"). Also related: two names that are the same movement of at least
/// two words once the equipment and position words are set aside ("Seated calf raises" and "Calf raise machine").
public func related(_ a: String, _ b: String) -> Bool {
    let x = words(a)
    let y = words(b)
    if containsRun(x, y) || containsRun(y, x) { return true }
    let cx = x.filter { !variantWords.contains($0) }
    let cy = y.filter { !variantWords.contains($0) }
    guard min(cx.count, cy.count) >= 2 else { return false }
    return containsRun(cx, cy) || containsRun(cy, cx)
}
