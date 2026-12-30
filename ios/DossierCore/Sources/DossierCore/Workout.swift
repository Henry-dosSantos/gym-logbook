import Foundation

// The button-first app's logic: what today looks like, what comes next, what to prefill, and the edits a tap makes
// to the log. The plain-text log stays the source of truth (the same format as the web app), so everything here
// reads a Doc and writes text. No UIKit.

// MARK: - Sets

/// One set as the buttons build it. `weight` nil is a bodyweight set (written as reps only).
public struct SetInput: Equatable, Hashable, Sendable {
    public var weight: Weight?
    /// Dumbbell pair: written with an s suffix (60s).
    public var pair: Bool
    /// The count, in whole or half reps (8.5 from a hold-and-drag). 0 for a failure set, whose count is not known.
    public var count: Double {
        didSet { if count > 0 { measure = nil } }
    }
    /// The whole reps of `count` (8 for 8.5). Setting it sets a whole count, so the +/- buttons, the keypad and
    /// every other whole-rep edit clear a half rep.
    public var reps: Int {
        get { count.isFinite ? Int(min(max(count, 0), 1_000_000)) : 0 }
        set { count = Double(newValue) }
    }
    /// Taken to failure without a count: written "failure" in the reps slot ("95-failure", "failure" for
    /// bodyweight). It counts as a set and its weight counts, but `reps` is never used as a count: it is left out
    /// of rep targets, 1RM estimates and volume.
    public var failure: Bool {
        didSet { if failure { measure = nil } }
    }
    /// A time or distance in place of reps (a plank, a carry). `count` is 0 then, and like a failure set it is left
    /// out of rep targets, 1RM estimates and volume. Giving the set a count or failure drops it.
    public var measure: SetMeasure?
    /// The drops done right after a logged set, for showing it: they are left out of `logText`, plans and every count.
    public var drops: [SetInput] = []

    /// The set without its drops.
    public var plain: SetInput {
        var out = self
        out.drops = []
        return out
    }

    public init(weight: Weight?, pair: Bool = false, measure: SetMeasure) {
        self.init(weight: weight, pair: pair, count: 0)
        self.measure = measure
    }

    public init(weight: Weight?, pair: Bool = false, reps: Int, failure: Bool = false) {
        self.init(weight: weight, pair: pair, count: Double(reps), failure: failure)
    }

    public init(weight: Weight?, pair: Bool = false, count: Double, failure: Bool = false) {
        self.weight = weight
        self.pair = pair
        self.count = failure ? 0 : count
        self.failure = failure
    }

    /// The set in log syntax, without the trailing slash: "135-8", "60s-10", "max-6", "12", "95-failure", "25-60s".
    public var logText: String {
        let r = measure?.logText ?? repsText
        switch weight {
        case nil: return r
        case .max: return "max-" + r
        case let .band(band): return band.logText + "-" + r
        case let .number(w): return jsNumber(w) + (pair ? "s" : "") + "-" + r
        }
    }

    /// The reps as a short value: "8", "8.5", "failure", or "60 sec".
    public var repsText: String { measure?.phrase ?? (failure ? "failure" : countText) }

    /// The count as a number: "8", "8.5" (0 for failure).
    public var countText: String { jsNumber(count) }

    /// The reps in words: "1 rep", "8 reps", "8.5 reps", "to failure", "60 sec", "40 m".
    public var repsPhrase: String {
        measure?.phrase ?? (failure ? "to failure" : (count == 1 ? "1 rep" : "\(countText) reps"))
    }

    /// For display: "135", "60", "Max", "Red thick" for a band, nil for bodyweight.
    public var weightText: String? {
        switch weight {
        case nil: return nil
        case .max: return "Max"
        case let .band(band): return band.title
        case let .number(w): return jsNumber(w)
        }
    }
}

extension SetInput {
    /// Nil when the set has no count and was not taken to failure (a duration, or unreadable).
    init?(_ set: SetEntry) {
        if set.failure, set.reps == nil {
            self.init(weight: set.weight, pair: set.pair, reps: 0, failure: true)
            return
        }
        guard let reps = set.reps else { return nil }
        self.init(weight: set.weight, pair: set.pair, count: halfRounded(reps))
    }

    /// Any set the app can show and edit, a timed or measured one too, with its drops. For what a workout holds, never for working
    /// out the next set.
    static func logged(_ set: SetEntry) -> SetInput? {
        var out = set.measure.map { SetInput(weight: set.weight, pair: set.pair, measure: $0) } ?? SetInput(set)
        out?.drops = set.drops
        return out
    }
}

/// A logged count to the nearest half rep (8.5 stays 8.5, 8.4 becomes 8.5).
func halfRounded(_ reps: Double) -> Double { (reps * 2).rounded() / 2 }

/// Sets with a rep count: what rep targets and suggestions are worked out from.
func counted(_ sets: [SetInput]) -> [SetInput] { sets.filter { !$0.failure && $0.measure == nil } }

// MARK: - Effort

/// How hard today is meant to be. Full is the normal day; Maintain and Light are easier days that never drag the
/// next full day's targets down.
public enum Effort: String, Codable, CaseIterable, Hashable, Sendable {
    case full, maintain, light
}

/// The tags on a day: how hard it was meant to be, and where it was done.
public struct DayTags: Equatable, Sendable {
    public var effort: Effort
    public var place: Place

    public init(effort: Effort = .full, place: Place = .gym) {
        self.effort = effort
        self.place = place
    }

    public init(effort: Effort = .full, apartment: Bool) {
        self.init(effort: effort, place: apartment ? .apartment : .gym)
    }

    /// Done at the apartment gym.
    public var apartment: Bool {
        get { place == .apartment }
        set { place = newValue ? .apartment : .gym }
    }
}

/// What one word inside a parenthetical means on a day line; nil when it is not a tag word.
private func tagToken(_ word: String) -> (effort: Effort?, place: Place?)? {
    switch word {
    case "light": return (.light, nil)
    case "maintain": return (.maintain, nil)
    case "apartment", "apt": return (nil, .apartment)
    case "home": return (nil, .home)
    default: return nil
    }
}

private struct TagGroup {
    var effort: Effort?
    var place: Place?
    let range: Range<String.Index>
}

/// The parenthetical groups of `text` made entirely of tag words. A group with any other word in it, like
/// "(at 11 pm)" or "(light, felt great)", is the user's own note: it neither sets a tag nor is ever removed, so a
/// rewrite can always take back exactly what it wrote. The user's own place comes last in its group, after its mark:
/// "(light, place: Iron Temple)".
private func tagGroups(_ text: String) -> [TagGroup] {
    var groups: [TagGroup] = []
    var i = text.startIndex
    while let open = text[i...].firstIndex(of: "(") {
        guard let close = text[open...].firstIndex(of: ")") else { break }
        i = text.index(after: close)
        var inside = text[text.index(after: open)..<close]
        var group = TagGroup(range: open..<i)
        if let mark = inside.range(of: Place.mark, options: .caseInsensitive) {
            guard let place = Place(String(inside[mark.upperBound...])) else { continue }
            group.place = place
            inside = inside[..<mark.lowerBound]
        }
        let words = inside.lowercased().split(whereSeparator: { $0 == "," || $0.isWhitespace }).map(String.init)
        let known = words.compactMap(tagToken)
        guard known.count == words.count, !words.isEmpty || group.place != nil else { continue }
        for k in known {
            if let place = k.place, group.place?.isBuiltIn ?? true { group.place = place }
            // The lightest word wins when a group has both.
            if let e = k.effort, group.effort == nil || e == .light { group.effort = e }
        }
        groups.append(group)
    }
    return groups
}

/// The tags all of a day line's groups set together: the last place, the lightest effort.
private func tagsIn(_ text: String) -> DayTags {
    var tags = DayTags()
    for group in tagGroups(text) {
        if let place = group.place { tags.place = place }
        if let e = group.effort, tags.effort == .full || e == .light { tags.effort = e }
    }
    return tags
}

/// The tags as written after the day name, in one group: " (light)", " (light, apartment)", nothing when both are
/// the defaults.
func tagText(_ tags: DayTags) -> String {
    var words: [String] = []
    if tags.effort != .full { words.append(tags.effort.rawValue) }
    if tags.place != .gym { words.append(tags.place.tag) }
    return words.isEmpty ? "" : " (" + words.joined(separator: ", ") + ")"
}

/// `text` with `new` in the tag groups that name `old`; everything around them stays.
func replacingPlace(_ text: String, _ old: Place, _ new: Place) -> String {
    var out = text
    for group in tagGroups(text).reversed() where group.place == old {
        let tag = tagText(DayTags(effort: group.effort ?? .full, place: new))
        out.replaceSubrange(group.range, with: tag.dropFirst())
    }
    return out
}

/// `text` without its tag groups (and the space before each); other parentheticals stay.
private func strippingTags(_ text: String) -> String {
    var out = ""
    var cursor = text.startIndex
    for r in tagGroups(text).map(\.range) {
        var segment = Substring(text[cursor..<r.lowerBound])
        while let last = segment.last, last.isWhitespace { segment = segment.dropLast() }
        out += segment
        cursor = r.upperBound
    }
    return out + text[cursor...]
}

/// The tags an entry was logged with, read from parentheticals in its day line such as "(light)" or
/// "(light, apartment)". The parser cuts the day name at "(", so tags never change the day type. Full effort at
/// the gym when there are none.
public func tagsOf(_ entry: Entry) -> DayTags { entry.tags }

func readTags(_ entry: Entry) -> DayTags {
    guard let line = entry.dayLine else { return DayTags() }
    return tagsIn(line === entry.dateLine ? entry.dateLine.rest ?? "" : line.text)
}

/// The effort an entry was logged at.
public func effortOf(_ entry: Entry) -> Effort { tagsOf(entry).effort }

/// The sessions of `key` that targets should be built from, so an easy day never drags the next one down and one
/// place's machines never stand in for another's.
///
/// At the gym: full-effort gym sessions, else full sessions anywhere, else every session. At the apartment or at
/// home: full-effort sessions there, else any sessions there, else full gym sessions, else every session.
///
/// A barbell or a dumbbell weighs the same everywhere, so for those (`isFreeWeight`) full sessions at the other places
/// count too, as long as their weight is close (`withOtherPlaces`).
func referenceSessions(_ doc: Doc, _ key: String, _ before: Int, _ aliases: [[String]],
                               place: Place = .gym) -> [Session] {
    doc.cache.earlier(before, .reference(key: key, place: place, aliasIndex(aliases))) {
        workedOutReference(doc, key, before, aliases, place: place)
    }
}

private func workedOutReference(_ doc: Doc, _ key: String, _ before: Int, _ aliases: [[String]], place: Place) -> [Session] {
    let all = sessionsOf(doc, key, before, aliases, true)
    let tagged = all.map { ($0, tagsOf($0.entry)) }
    func pick(_ test: (DayTags) -> Bool) -> [Session] { tagged.filter { test($0.1) }.map(\.0) }
    let own = pick { $0.place == place && $0.effort == .full }
    if !own.isEmpty { return isFreeWeight(key) ? withOtherPlaces(tagged, place) : own }
    let tiers: [[Session]] = place != .gym
        ? [pick { $0.place == place }, pick { $0.place == .gym && $0.effort == .full }]
        : [pick { $0.effort == .full }]
    return tiers.first(where: { !$0.isEmpty }) ?? all
}

/// The full-effort sessions at `place`, with those done elsewhere at about the same weight in between: the heaviest
/// set within 10% (or one 5 step) of the heaviest in the session counted before it. So 295 at home follows 290 at the
/// gym, while a home rack that stops at 315 never pulls a 405 at the gym down, nor asks for 405 at home.
private func withOtherPlaces(_ tagged: [(Session, DayTags)], _ place: Place) -> [Session] {
    var out: [Session] = []
    var top: Double?
    for (session, tags) in tagged where tags.effort == .full {
        let heaviest = session.sets.compactMap { SetInput($0)?.weight?.value }.max()
        if tags.place != place {
            guard let heaviest, let top, abs(heaviest - top) <= max(5, top * 0.1) else { continue }
        }
        out.append(session)
        top = heaviest
    }
    return out
}

// MARK: - Today

/// An exercise in today's entry, with every set logged so far (lines with the same exercise are merged).
public struct TodayExercise: Equatable, Sendable {
    public let key: String
    public let name: String
    public let sets: [SetInput]
    /// The exercise's own notes (bracketed on its lines), joined with "; ". Nil when there are none.
    public var note: String? = nil
    /// One per set, the note written on it (without its RPE); empty when no set has one.
    public var setNotes: [String?] = []
    /// One per set, the RPE written on it ("@8" in its brackets); empty when no set has one.
    public var rpes: [Double?] = []

    /// The note on set `index`, if any.
    public func setNote(_ index: Int) -> String? { setNotes.indices.contains(index) ? setNotes[index] : nil }
    /// The RPE on set `index`, if any.
    public func rpe(_ index: Int) -> Double? { rpes.indices.contains(index) ? rpes[index] : nil }
}

public struct TodayState: Equatable, Sendable {
    /// Today's entry exists in the log.
    public let started: Bool
    /// The day type as written, e.g. "Push"; nil when the entry has none.
    public let day: String?
    /// "12/2".
    public let date: String
    public let exercises: [TodayExercise]

    public var setCount: Int { exercises.reduce(0) { $0 + $1.sets.count } }
}

extension Entry {
    /// Whether the entry is dated `date`'s day: the same month and day, and the same year when the date line
    /// has one (an older "12/2" has none, so it matches that day in any year).
    func isOn(_ date: Date, _ calendar: Calendar) -> Bool {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        guard month == c.month, day == c.day else { return false }
        if let year, let current = c.year { return year == current }
        return true
    }
}

/// The entry being logged today: the last entry, when it is dated today (or yesterday, before 4 am, unless that one was
/// finished: then the new day has started).
public func todayEntry(_ doc: Doc, _ now: Date, calendar: Calendar = .log) -> Entry? {
    guard let last = doc.entries.last else { return nil }
    if last.isOn(now, calendar) { return last }
    if doc.finished != "\(last.month)/\(last.day)",
       calendar.component(.hour, from: now) < 4, let y = calendar.date(byAdding: .day, value: -1, to: now),
       last.isOn(y, calendar) {
        return last
    }
    return nil
}

public func todayState(_ doc: Doc, _ settings: Settings, _ now: Date, calendar: Calendar = .log) -> TodayState {
    let (month, day) = calendar.monthDay(now)
    guard let entry = todayEntry(doc, now, calendar: calendar) else {
        return TodayState(started: false, day: nil, date: "\(month)/\(day)", exercises: [])
    }
    return TodayState(
        started: true,
        day: entry.dayRaw,
        date: "\(entry.month)/\(entry.day)",
        exercises: exercisesOf(entry, settings)
    )
}

// MARK: - Last session of a day type

/// The last session of a day type before today, for Home: its date and each exercise with its first set.
public struct LastSessionSummary: Equatable, Sendable {
    /// "11/26".
    public let date: String
    public let items: [Item]

    public struct Item: Equatable, Sendable {
        public let name: String
        public let first: SetInput?
    }
}

/// The latest entry before today with `dayKey`: its date and, in order, one item per exercise (aliases merged)
/// with the first set it had. Nil when that day type was never done (or the entry has no exercises,
/// or only holds on a cardio day).
public func lastSessionSummary(_ doc: Doc, _ settings: Settings, dayKey: String, _ now: Date,
                               calendar: Calendar = .log) -> LastSessionSummary? {
    guard let entry = latestEntryWithDayKey(doc, beforeIndex(doc, now, calendar), dayKey), entry.trains else { return nil }
    var order: [String] = []
    var names: [String: String] = [:]
    var first: [String: SetInput] = [:]
    for line in countingLines(entry) {
        let key = exerciseKey(line.name!, settings.aliases)
        if names[key] == nil {
            order.append(key)
            names[key] = line.name!
        }
        if first[key] == nil, let set = (line.sets ?? []).compactMap(SetInput.init).first { first[key] = set }
    }
    guard !order.isEmpty else { return nil }
    return LastSessionSummary(date: "\(entry.month)/\(entry.day)",
                              items: order.map { .init(name: names[$0]!, first: first[$0]) })
}

/// The exercises a workout called `day` lists before anything is logged: what the day usually holds at `place`
/// (`routine`), else the preset's `starter` list, else the list it had before it was renamed (`kept`), so a name never
/// used before keeps it. A class or sport has no list to keep. A carry is left out (see `measuredLastTime`).
public func dayTemplate(_ doc: Doc, _ settings: Settings, day: String?, _ now: Date, place: Place = .gym,
                        unavailable: Set<String> = [], starter: [String]?, kept: [String],
                        calendar: Calendar = .log) -> [String] {
    if let day, let key = normalizeDay(day).key,
       let usual = routine(doc, settings, dayKey: key, before: beforeIndex(doc, now, calendar), place: place,
                           unavailable: unavailable) {
        return usual.list
    }
    if let starter { return starter }
    return isActivityDay(day) ? [] : kept
}

/// What could be added to today's `day` at `place` with one tap: done lately, but not part of it.
public func dayExtras(_ doc: Doc, _ settings: Settings, day: String?, _ now: Date, place: Place = .gym,
                      unavailable: Set<String> = [], calendar: Calendar = .log) -> [String] {
    guard let day, let key = normalizeDay(day).key else { return [] }
    return routine(doc, settings, dayKey: key, before: beforeIndex(doc, now, calendar), place: place,
                   unavailable: unavailable)?.extras ?? []
}

/// Whether every set of the exercise's last session was measured and not all of them by time ("40m"). A suggestion is a
/// number of reps or a time, so a carry is never suggested: it was planned as "8 reps". Done for reps again, it is.
func measuredLastTime(_ doc: Doc, _ key: String, _ before: Int, _ aliases: [[String]]) -> Bool {
    lastMeasures(doc, key, before, aliases).map(byDistance) ?? false
}

private func byDistance(_ sets: [SetMeasure?]) -> Bool {
    sets.allSatisfy { $0 != nil } && sets.contains { if case .distance? = $0 { return true } else { return false } }
}

/// The exercises of a session that count towards what its day usually holds: not the ones done for a distance.
private func suggestable(_ entry: Entry, _ settings: Settings) -> [Line] {
    ownLines(entry, settings).filter { line in
        guard let sets = line.sets, !sets.isEmpty else { return true }
        return !byDistance(sets.map(\.measure))
    }
}

/// What a workout called `day` lists at `place`, both on Today before it starts and on the workout screen through all of
/// it: today's own sets don't change it. A day whose workouts leave nothing to list there (only what the place can't do)
/// gets what would fit it (`usualExercises`).
public func workoutList(_ doc: Doc, _ settings: Settings, day: String?, _ now: Date, place: Place,
                        unavailable: Set<String>, starter: [String]?, kept: [String],
                        calendar: Calendar = .log) -> [String] {
    let list = dayTemplate(doc, settings, day: day, now, place: place, unavailable: unavailable, starter: starter,
                           kept: kept, calendar: calendar)
    if !list.isEmpty { return list }
    guard let known = day.flatMap({ normalizeDay($0).key }),
          lastSessionSummary(doc, settings, dayKey: known, now, calendar: calendar) != nil else { return [] }
    return usualExercises(doc, settings, now, dayKey: known, place: place, unavailable: unavailable, calendar: calendar)
}

// MARK: - Day types

public struct DayChoice: Equatable, Hashable, Sendable {
    public let key: String
    /// As last written, e.g. "Push".
    public let name: String
    /// "11/28", the last time this day type was done.
    public let last: String?
    /// Exercises done that day.
    public let exerciseCount: Int

    public init(key: String, name: String, last: String?, exerciseCount: Int) {
        self.key = key
        self.name = name
        self.last = last
        self.exerciseCount = exerciseCount
    }
}

/// A way of cycling through day types.
public enum SplitPreset: String, Codable, CaseIterable, Sendable {
    /// No fixed order: learn the rotation from the log.
    case auto
    case pushPullLegs, upperLowerAB, upperLower, fullBody
    /// Push, Pull and Legs with a starter set of exercises (`BeginnerProgram`) for someone brand new to lifting.
    case beginner
    /// The user's own list of days.
    case custom

    /// The days in order. Empty for auto and custom, which have no preset list.
    public var days: [String] {
        switch self {
        case .auto, .custom: return []
        case .pushPullLegs, .beginner: return ["Push", "Pull", "Legs"]
        case .upperLowerAB: return ["Lower A", "Upper A", "Lower B", "Upper B"]
        case .upperLower: return ["Upper", "Lower"]
        case .fullBody: return ["Full body"]
        }
    }

    public var title: String {
        switch self {
        case .auto: return "Learn from my log"
        case .pushPullLegs: return "Push / Pull / Legs"
        case .upperLowerAB: return "Upper / Lower A/B"
        case .upperLower: return "Upper / Lower"
        case .fullBody: return "Full body"
        case .beginner: return "Brand new lifter"
        case .custom: return "Custom"
        }
    }
}

/// Day types to offer when starting, the likeliest first. With no `split`: the push/pull/legs rotation, then what
/// usually follows the last day, then the rest by how recently they were done; Push, Pull and Legs on an empty
/// log.
///
/// With a `split` (days in order): the day after the one done most recently, wrapping round, so a skipped day
/// moves the cycle on from where the user actually is; the split's first day when none has been done. The split
/// follows, rotated to start there, then other day types from the log by recency. Day names compare as the parser
/// reads them, so "Upper A (light)" in the log counts as Upper A.
public func dayChoices(_ doc: Doc, split: [String]? = nil, limit: Int = 6) -> [DayChoice] {
    let n = doc.entries.count
    func choice(_ key: String, _ name: String?) -> DayChoice {
        guard let e = latestEntryWithDayKey(doc, n, key) else {
            return DayChoice(key: key, name: name ?? key, last: nil, exerciseCount: 0)
        }
        let shown = name ?? e.dayRaw ?? (key.jsSlice(0, 1).uppercased() + key.jsSlice(1))
        return DayChoice(key: key, name: shown, last: "\(e.month)/\(e.day)", exerciseCount: countingLines(e).count)
    }

    let lastIndex = dayStats(doc, n).last

    if let split, !split.isEmpty {
        var days: [(key: String, name: String)] = []
        for d in split {
            let name = d.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let key = normalizeDay(name).key, !days.contains(where: { $0.key == key }) else { continue }
            days.append((key, name))
        }
        if !days.isEmpty {
            let keys = Set(days.map(\.key))
            let done = doc.entries.last(where: { $0.dayKey.map(keys.contains) ?? false })
            let start = done.flatMap { e in days.firstIndex(where: { $0.key == e.dayKey }) }
                .map { ($0 + 1) % days.count } ?? 0
            var out = (days[start...] + days[..<start]).map { choice($0.key, $0.name) }
            for k in lastIndex.keys.sorted(by: { lastIndex[$0]! > lastIndex[$1]! }) where !keys.contains(k) {
                out.append(choice(k, nil))
            }
            return Array(out.prefix(limit))
        }
    }

    let prevKey = n > 0 ? doc.entries[n - 1].dayKey : nil
    var keys = rankDayTypes(doc, n, prevKey, "")
    for k in lastIndex.keys.sorted(by: { lastIndex[$0]! > lastIndex[$1]! }) where !keys.contains(k) {
        keys.append(k)
    }
    var out: [DayChoice] = keys.prefix(limit).map { choice($0, nil) }
    if out.isEmpty {
        out = ["Push", "Pull", "Legs"].map { DayChoice(key: $0.lowercased(), name: $0, last: nil, exerciseCount: 0) }
    }
    return out
}

// MARK: - What comes next

func beforeIndex(_ doc: Doc, _ now: Date, _ calendar: Calendar) -> Int {
    todayEntry(doc, now, calendar: calendar)?.index ?? doc.entries.count
}

/// Which muscles a named day is for. Push is chest, shoulders and triceps. Pull is back and arms. Legs is legs.
/// Nil when the day is not one of those, so a custom day is not filtered.
public func muscleParts(for dayKey: String?) -> Set<BodyPart>? {
    guard let raw = dayKey?.lowercased() else { return nil }
    if raw.contains("push") { return [.chest, .shoulders, .triceps] }
    if raw.contains("pull") { return [.back, .biceps, .forearms] }
    if raw.contains("leg") || raw.contains("lower") { return [.legs] }
    if raw.contains("upper") { return [.chest, .back, .shoulders, .biceps, .triceps, .forearms] }
    return nil
}

/// Whether `name` belongs on `dayKey`. A push day does not take leg extensions. An exercise whose name does not
/// say a muscle is kept only when it already belongs to this day (`allowUnsorted`).
public func fitsWorkoutDay(_ name: String, dayKey: String?, allowUnsorted: Bool = false) -> Bool {
    guard let allowed = muscleParts(for: dayKey) else { return true }
    let part = bodyPart(name)
    if allowed.contains(part) || part == .core { return true }
    return part == .other && allowUnsorted
}

/// Exercises to do next, likeliest first: the rest of the last session of today's day type in its order, then
/// whatever else is usually done on this day type, then recent exercises that work the same muscles.
/// A push day does not pick up leg extensions from other days, but what this day has regularly stays on it whatever
/// muscle it is filed under (rear delt rows on Pull). Nothing already done today, nor
/// `current`, nor anything related to them (Chin ups and Weighted chin ups), nor a carry
/// (`measuredLastTime`).
///
/// Away from the gym (apartment, home) that place's own history comes first: its last session of this day type in
/// its order, then what its sessions usually hold (this day type first, then any), then the gym logic above.
/// Exercises in `unavailable` (exercise keys) are never offered there, since the place lacks the equipment; at the
/// gym `unavailable` is ignored. `skipDone` off: what was done today is offered too.
public func upNext(_ doc: Doc, _ settings: Settings, _ now: Date, current: String? = nil, dayKey: String? = nil,
                   place: Place = .gym, unavailable: Set<String> = [], limit: Int = 8,
                   skipDone: Bool = true, calendar: Calendar = .log) -> [String] {
    let today = todayEntry(doc, now, calendar: calendar)
    let before = today?.index ?? doc.entries.count
    let aliases = settings.aliases
    let dayKey = dayKey ?? today?.dayKey
    var done: [String] = []
    for l in skipDone ? today.map(countingLines) ?? [] : [] { done += [l.name!, exerciseKey(l.name!, aliases)] }
    if let current { done += [current, exerciseKey(current, aliases)] }
    let latest = spellingIndex(doc, before, aliases).latest

    var out: [String] = []
    var seen = Set<String>()
    func offer(_ name: String, fromThisDay: Bool, regular: Bool = false) {
        guard regular || fitsWorkoutDay(name, dayKey: dayKey, allowUnsorted: fromThisDay) else { return }
        let key = exerciseKey(name, aliases)
        if measuredLastTime(doc, key, before, aliases) { return }
        let spelling = latest[key] ?? name
        if seen.contains(key) || (place != .gym && unavailable.contains(key)) || done.contains(where: { related($0, key) || related($0, spelling) }) { return }
        seen.insert(key)
        out.append(spelling)
    }

    /// Offers the exercises of `entries`' most recent one in order, then all of them by how often they appear in
    /// the last 12. One done in two of those 12 sessions, or in the only one there is, belongs to this day.
    func offerFrom(_ entries: [Entry], reference: Bool, fromThisDay: Bool) {
        var count: [String: Int] = [:]
        var sessions: [String: Int] = [:]
        var name: [String: String] = [:]
        let recent = entries.suffix(12)
        for e in recent {
            var here = Set<String>()
            for l in ownLines(e, settings) {
                let k = exerciseKey(l.name!, aliases)
                count[k, default: 0] += 1
                if here.insert(k).inserted { sessions[k, default: 0] += 1 }
                name[k] = l.name!
            }
        }
        func regular(_ k: String) -> Bool { fromThisDay && sessions[k, default: 0] >= min(2, recent.count) }
        if reference, let ref = entries.last {
            for l in ownLines(ref, settings) {
                offer(l.name!, fromThisDay: fromThisDay, regular: regular(exerciseKey(l.name!, aliases)))
            }
        }
        for k in count.keys.sorted(by: { count[$0]! != count[$1]! ? count[$0]! > count[$1]! : $0 < $1 }) {
            offer(name[k]!, fromThisDay: fromThisDay, regular: regular(k))
        }
    }
    func past(_ test: (Entry) -> Bool) -> [Entry] { latestWorkouts(doc, before, 12) { $0.trains && test($0) } }
    if place != .gym {
        if let dayKey { offerFrom(past { $0.dayKey == dayKey && $0.tags.place == place }, reference: true, fromThisDay: true) }
        offerFrom(past { $0.tags.place == place }, reference: false, fromThisDay: false)
    }
    if let dayKey { offerFrom(past { $0.dayKey == dayKey }, reference: true, fromThisDay: true) }
    if out.count < limit {
        for k in spellingIndex(doc, before, aliases).recent {
            if out.count >= limit { break }
            offer(latest[k]!, fromThisDay: false)
        }
    }
    return Array(out.prefix(limit))
}

/// The last `limit` of the first `before` workouts that pass, oldest first. Looked for from the end, so a long log takes
/// no longer than a short one.
func latestWorkouts(_ doc: Doc, _ before: Int, _ limit: Int, where test: (Entry) -> Bool) -> [Entry] {
    var out: [Entry] = []
    for entry in doc.entries.prefix(before).reversed() where test(entry) {
        out.append(entry)
        if out.count == limit { break }
    }
    return out.reversed()
}

/// How many exercises a session of this day type usually has: the middle value of its last five sessions before
/// today (never fewer than 3, never more than 8). 4 when the day was never done. Home plans this many exercises, not
/// every exercise that was ever done on the day.
public func typicalSessionSize(_ doc: Doc, _ settings: Settings, _ now: Date, dayKey: String,
                               calendar: Calendar = .log) -> Int {
    let before = beforeIndex(doc, now, calendar)
    let sizes = latestWorkouts(doc, before, 5) { $0.dayKey == dayKey && !suggestable($0, settings).isEmpty }
        .map { suggestable($0, settings).count }.sorted()
    guard !sizes.isEmpty else { return 4 }
    return min(8, max(3, sizes[sizes.count / 2]))
}

/// The exercises Home plans for a day type: as many as a session of it usually has (`typicalSessionSize`), the ones
/// done most often in its last 12 sessions (ties: the order of `upNext`, so the last session's own order wins),
/// shown in `upNext`'s order, no more for a muscle than is enough (`UsualWork`). Everything else `upNext` would offer
/// (rarely done variants, exercises borrowed from other day names) stays available as Up next during the workout and in
/// the exercise picker. Empty for a day that only ever has carries, rather than filled with other days' lifts. Today's
/// own sets don't change it.
public func usualExercises(_ doc: Doc, _ settings: Settings, _ now: Date, dayKey: String, place: Place = .gym,
                           unavailable: Set<String> = [], calendar: Calendar = .log) -> [String] {
    let before = beforeIndex(doc, now, calendar)
    let sessions = latestWorkouts(doc, before, 12) { $0.dayKey == dayKey && $0.trains }
    if !sessions.isEmpty, sessions.allSatisfy({ suggestable($0, settings).isEmpty }) { return [] }
    let size = typicalSessionSize(doc, settings, now, dayKey: dayKey, calendar: calendar)
    let ordered = upNext(doc, settings, now, dayKey: dayKey, place: place, unavailable: unavailable,
                         limit: 50, skipDone: false, calendar: calendar)
    let aliases = settings.aliases
    var count: [String: Int] = [:]
    for e in latestWorkouts(doc, before, 12, where: { $0.dayKey == dayKey }) {
        var seen = Set<String>()
        for l in ownLines(e, settings) {
            let k = exerciseKey(l.name!, aliases)
            if seen.insert(k).inserted { count[k, default: 0] += 1 }
        }
    }
    func times(_ name: String) -> Int { count[exerciseKey(name, aliases)] ?? 0 }
    let ranked = ordered.enumerated().sorted { a, b in
        let (x, y) = (times(a.element), times(b.element))
        return x != y ? x > y : a.offset < b.offset
    }
    let picked = Set(puttingTogether(ranked.map(\.element), limit: size,
                                     usualWork(doc, settings, dayKey: dayKey, before: before), aliases))
    return ordered.filter(picked.contains)
}

/// Exercises done in apartment sessions, most sessions first (ties: most recent first), as last spelled. For
/// choosing which exercises the apartment gym cannot do.
public func apartmentExercises(_ doc: Doc, _ settings: Settings) -> [String] {
    placeExercises(doc, settings, .apartment)
}

/// Exercises done at `place`, most sessions first (ties: most recent first), as last spelled.
public func placeExercises(_ doc: Doc, _ settings: Settings, _ place: Place) -> [String] {
    var count: [String: Int] = [:]
    var latest: [String: String] = [:]
    var last: [String: Int] = [:]
    for e in doc.entries where tagsOf(e).place == place {
        var inEntry = Set<String>()
        for l in countingLines(e) {
            let k = exerciseKey(l.name!, settings.aliases)
            if inEntry.insert(k).inserted { count[k, default: 0] += 1 }
            latest[k] = l.name!
            last[k] = e.index
        }
    }
    return count.keys
        .sorted { count[$0]! != count[$1]! ? count[$0]! > count[$1]! : last[$0]! != last[$1]! ? last[$0]! > last[$1]! : $0 < $1 }
        .map { latest[$0]! }
}

/// Every exercise in the log, most sessions first.
public func allExercises(_ doc: Doc, _ settings: Settings) -> [String] {
    exerciseList(doc, settings.aliases).map(\.name)
}

public struct LastTime: Equatable, Sendable {
    /// "11/28".
    public let date: String
    public let sets: [SetInput]
}

/// The last two reference sessions of `name`, oldest first, as logged sets. Light days are left out, the same
/// way `lastTime` chooses a session, so an easy day does not move the next target.
func recentReferenceSets(_ doc: Doc, _ settings: Settings, _ name: String, _ now: Date, place: Place = .gym,
                         calendar: Calendar = .log) -> [[SetInput]] {
    recentReferenceDays(doc, settings, name, now, place: place, calendar: calendar).map(\.sets)
}

/// The same, each with the day it was logged.
func recentReferenceDays(_ doc: Doc, _ settings: Settings, _ name: String, _ now: Date, place: Place = .gym,
                         calendar: Calendar = .log) -> [(sets: [SetInput], day: DayDate)] {
    let key = exerciseKey(name, settings.aliases)
    return countedDays(referenceSessions(doc, key, beforeIndex(doc, now, calendar), settings.aliases, place: place),
                       now, calendar)
}

/// The last two of `sessions`, their sets with a rep count only.
func countedDays(_ sessions: [Session], _ now: Date, _ calendar: Calendar) -> [(sets: [SetInput], day: DayDate)] {
    sessions.suffix(2).map { (sets: counted($0.sets.compactMap(SetInput.init)), day: loggedDay($0.entry, now, calendar)) }
        .filter { !$0.sets.isEmpty }
}

/// The last session of `name` before today.
public func lastTime(_ doc: Doc, _ settings: Settings, _ name: String, _ now: Date, place: Place = .gym,
                     calendar: Calendar = .log) -> LastTime? {
    let key = exerciseKey(name, settings.aliases)
    guard let s = referenceSessions(doc, key, beforeIndex(doc, now, calendar), settings.aliases,
                                    place: place).last else {
        return nil
    }
    let all = s.sets.compactMap(SetInput.logged)
    // The sets counted as it is now; all of them when it was counted another way then.
    let same = usesTime(doc, settings, name) ? all.filter { $0.seconds != nil } : all.filter { $0.measure == nil }
    let sets = same.isEmpty ? all : same
    return sets.isEmpty ? nil : LastTime(date: "\(s.entry.month)/\(s.entry.day)", sets: sets)
}

private func parseWeight(_ s: String) -> (Weight, Bool)? {
    if s == "max" { return (.max, false) }
    let pair = s.hasSuffix("s")
    guard let w = Double(pair ? String(s.dropLast()) : s) else { return nil }
    return (.number(w), pair)
}

/// The set to show for set `setNumber` (1-based) of `name`, given the sets already logged today. Built from the
/// last full-effort session, the reference.
///
/// Set 1: the reference's set 1, with the weight raised when the progression rule says so (`suggestWeight`).
/// Later sets: the set just logged, moved by however much the reference's weights moved between the same two sets,
/// so straight sets stay straight and a pyramid keeps its shape from wherever today started. Reps follow the
/// reference's set, else the set just logged. With no history, `fallback` (bodyweight, 8 reps).
///
/// `place` builds from that place's own sessions first (see `referenceSessions`). `units` only picks
/// the default step when no setting gives one: 2.5 for "kg", else 5.
///
/// Maintain: set 1 repeats the reference's weight, no progression. Light: every set is the reference's weight at
/// 85%, rounded to the weight step. Whatever the effort, falling two or more reps short of the reference's
/// previous set drops the next weight by one step. For an assisted exercise (`isAssisted`) the weight is help, so each
/// of these moves goes the other way, and no help left is bodyweight.
///
/// After a change of the rep range that nothing was lifted since, the set is moved into the new one (`fittingRange`).
/// An exercise never done starts inside its range.
public func prefill(_ doc: Doc, _ settings: Settings, _ name: String, today: [SetInput], _ now: Date,
                    fallback: SetInput = SetInput(weight: nil, reps: 8), effort: Effort = .full,
                    place: Place = .gym, units: String = "lb", calendar: Calendar = .log) -> SetInput {
    let today = today.map(\.plain)
    let key = exerciseKey(name, settings.aliases)
    let sessions = referenceSessions(doc, key, beforeIndex(doc, now, calendar), settings.aliases,
                                     place: place)
    if usesTime(doc, settings, name) {
        if let last = timedSets(doc, settings, name, sessions, effort: effort, units: units),
           let next = nextTimedSet(last, today: today) { return bandFitted(next, doc, settings, name) }
        // Never timed: the weight as it would be for reps, and a time.
        if let done = today.last, done.seconds != nil { return done }
        let set = prefilled(doc, settings, name, sessions, today: today, fallback: fallback, effort: effort, units: units)
        return timeFitted(bandFitted(set, doc, settings, name), doc, settings, name)
    }
    var set = prefilled(doc, settings, name, sessions, today: today, fallback: fallback, effort: effort, units: units)
    let range = repRange(settings, name)
    if sessions.isEmpty, today.isEmpty, set.count > 0 {
        set.count = min(max(set.count, Double(range.lowerBound)), Double(range.upperBound))
    } else if let change = settings.exercises[key]?.rangeChange,
              sessions.last.map({ loggedDay($0.entry, now, calendar) <= change.day }) ?? (change.day == DayDate(now, calendar: calendar)) {
        set = fittingRange(set, to: range, from: change.range, units: units, assisted: isAssisted(key))
    }
    return bandFitted(set, doc, settings, name)
}

private func prefilled(_ doc: Doc, _ settings: Settings, _ name: String, _ sessions: [Session], today: [SetInput],
                       fallback: SetInput, effort: Effort, units: String) -> SetInput {
    let key = exerciseKey(name, settings.aliases)
    // The history below leaves timed sets out, so today's are left out too and set 2 still means the same set.
    let today = today.filter { $0.measure == nil }
    let n = today.count + 1
    let hist = sessions.last.map { $0.sets.compactMap(SetInput.init) } ?? []
    // A failure set has no count: its weight still guides, its reps never do.
    let reps = n - 1 < hist.count && !hist[n - 1].failure
        ? hist[n - 1].count
        : (counted(today).last?.count ?? counted(hist).last?.count ?? fallback.count)
    let step = weightStep(doc, settings, name, units: units)
    let assisted = isAssisted(key)

    var out: SetInput
    if let prev = today.last {
        var weight = prev.weight
        var pair = prev.pair
        if effort == .light, n - 1 < hist.count {
            let ref = hist[n - 1]
            weight = lighter(ref.weight, step, assisted)
            pair = ref.pair
        } else if n - 1 < hist.count, case let .number(p)? = prev.weight,
                  case let .number(a)? = hist[n - 2].weight, case let .number(b)? = hist[n - 1].weight {
            weight = assisted && p + (b - a) <= 0 ? nil : .number(max(0, p + (b - a)))
        }
        out = SetInput(weight: weight, pair: pair, count: reps)
        // Fell well short of the reference's last set: ease the weight rather than grind.
        if n - 2 < hist.count, !prev.failure, !hist[n - 2].failure, prev.count <= hist[n - 2].count - 2,
           case let .number(w)? = out.weight {
            out.weight = .number(snapWeight(assisted ? w + step : max(step, w - step)))
        }
        return out
    }

    let rule = settings.exercises[key] ?? ExerciseSetting()
    switch effort {
    case .full:
        // A band is not raised: it comes back as it was.
        if let first = hist.first, case .band? = first.weight { return SetInput(weight: first.weight, count: reps) }
        if let s = suggestWeight(sessions, 1, rule, settings.defaults, units: units, assisted: assisted), let (w, pair) = parseWeight(s) {
            return SetInput(weight: assisted && w == .number(0) ? nil : w, pair: pair, count: reps)
        }
        if let first = hist.first { return SetInput(weight: first.weight, pair: first.pair, count: reps) }
    case .maintain:
        if let first = hist.first { return SetInput(weight: first.weight, pair: first.pair, count: reps) }
    case .light:
        if let first = hist.first { return SetInput(weight: lighter(first.weight, step, assisted), pair: first.pair, count: reps) }
    }
    return SetInput(weight: fallback.weight, pair: fallback.pair, count: reps)
}

func snapWeight(_ w: Double) -> Double { (w * 100).rounded() / 100 }

/// One set with its weight eased to about 85% (the light-day rule). Bodyweight and Max stay as they are.
public func lightened(_ set: SetInput, step: Double, assisted: Bool = false) -> SetInput {
    var out = set
    out.weight = lighter(set.weight, step, assisted)
    return out
}

/// 85% of a numeric weight, to the nearest step and never below one step. Bodyweight and Max stay as they are.
/// Help (`assisted`) grows by the same share instead, at least one step.
private func lighter(_ weight: Weight?, _ step: Double, _ assisted: Bool) -> Weight? {
    guard case let .number(w)? = weight, step > 0 else { return weight }
    if assisted { return .number(snapWeight(max(w + step, (w / 0.85 / step).rounded() * step))) }
    return .number(snapWeight(max(step, (w * 0.85 / step).rounded() * step)))
}

/// How many sets `name` usually gets: the reference session's count, else 3. One fewer on Maintain and Light days.
public func targetSets(_ doc: Doc, _ settings: Settings, _ name: String, _ now: Date, effort: Effort = .full,
                       place: Place = .gym, calendar: Calendar = .log) -> Int {
    let usual = lastTime(doc, settings, name, now, place: place, calendar: calendar)?.sets.count ?? 3
    return effort == .full ? usual : max(1, usual - 1)
}

// MARK: - Breaks

/// Whole days from the last entry before today to today. An entry without a written year is placed in the current
/// year, or the one before when that would be in the future. Nil with no earlier entry.
public func daysOff(_ doc: Doc, _ now: Date, calendar: Calendar = .log) -> Int? {
    let before = beforeIndex(doc, now, calendar)
    guard before > 0, before <= doc.entries.count else { return nil }
    let last = doc.entries[before - 1]
    let today = calendar.startOfDay(for: now)
    let year = calendar.component(.year, from: today)
    func date(_ y: Int) -> Date? { calendar.date(from: DateComponents(year: y, month: last.month, day: last.day)) }
    if let written = last.year {
        guard let then = date(written) else { return nil }
        return calendar.dateComponents([.day], from: calendar.startOfDay(for: then), to: today).day
    }
    guard var then = date(year) else { return nil }
    if then > today, let earlier = date(year - 1) { then = earlier }
    return calendar.dateComponents([.day], from: calendar.startOfDay(for: then), to: today).day
}

/// The effort to start on: Light after two weeks away; on a day of another sport (`bjjDays`, whatever the sport)
/// the lighter of `bjjEffort` and what was chosen last, since the lift should not take anything from the training;
/// else whatever was chosen last. `bjjDays` are `Calendar` weekday numbers (1 Sunday ... 7 Saturday).
/// `sportName` is the user's own word for it ("BJJ", "Soccer"); "Training" when empty.
public func startingEffort(_ doc: Doc, remembered: Effort, _ now: Date, bjjDays: Set<Int> = [],
                           bjjEffort: Effort = .maintain, sportName: String = "",
                           calendar: Calendar = .log) -> (effort: Effort, reason: String?) {
    if let n = daysOff(doc, now, calendar: calendar), n >= 14 {
        return (.light, "\(n) days off. Easing back in.")
    }
    if bjjDays.contains(calendar.component(.weekday, from: now)) {
        func rank(_ e: Effort) -> Int { e == .light ? 0 : e == .maintain ? 1 : 2 }
        let effort = rank(bjjEffort) <= rank(remembered) ? bjjEffort : remembered
        let name = sportName.trimmingCharacters(in: .whitespaces)
        let label = name.isEmpty ? "Training" : name
        switch effort {
        case .light: return (.light, "\(label) today. Keeping it light.")
        case .maintain: return (.maintain, "\(label) today. Maintaining.")
        case .full: return (.full, nil)
        }
    }
    return (remembered, nil)
}

/// The step for the weight buttons: the exercise's own increment, else the most common jump between the weights
/// used for it (cable stacks go in 7.5s, dumbbells in 5s), else the global increment (2.5 in kg, 5 in lb, unless
/// the settings say otherwise).
public func weightStep(_ doc: Doc, _ settings: Settings, _ name: String, units: String = "lb") -> Double {
    let key = exerciseKey(name, settings.aliases)
    if let own = settings.exercises[key]?.increment { return own }
    let sorted = weightsUsed(doc, settings, key).sorted()
    var jumps: [Double: Int] = [:]
    for (a, b) in zip(sorted, sorted.dropFirst()) where b - a > 0 && b - a <= 25 {
        jumps[b - a, default: 0] += 1
    }
    if let best = jumps.max(by: { $0.value != $1.value ? $0.value < $1.value : $0.key > $1.key }), best.value >= 2 {
        return best.key
    }
    return globalRule(settings, units: units).increment
}

/// The heaviest numeric weight logged for `name` (to step down from Max).
public func heaviest(_ doc: Doc, _ settings: Settings, _ name: String) -> Double? {
    weightsUsed(doc, settings, exerciseKey(name, settings.aliases)).max()
}

/// Every numeric weight logged for an exercise.
private func weightsUsed(_ doc: Doc, _ settings: Settings, _ key: String) -> Set<Double> {
    let sessions = sessionsOf(doc, key, doc.entries.count, settings.aliases, true)
    guard let last = sessions.last else { return [] }
    // The ones before the last session stay the same at every set of it.
    let before = doc.cache.earlier(last.entry.index, .weights(key: key, aliasIndex(settings.aliases))) {
        Set(sessions.dropLast().lazy.flatMap(\.sets).compactMap { $0.weight?.value })
    }
    return before.union(last.sets.compactMap { $0.weight?.value })
}

// MARK: - Personal bests

public struct Best: Equatable, Sendable {
    public let name: String
    public let set: SetInput
    public let oneRm: Double
}

/// Exercises where today's best estimated 1RM beats every earlier session. Uses the same record rule as the
/// stars on sets (recordStars).
public func newBests(_ doc: Doc, _ settings: Settings, _ now: Date, calendar: Calendar = .log) -> [Best] {
    guard let today = todayEntry(doc, now, calendar: calendar) else { return [] }
    let stars = recordStars(doc, settings)
    var out: [Best] = []
    for ex in todayState(doc, settings, now, calendar: calendar).exercises {
        guard let i = stars[RecordSlot(entry: today.index, key: ex.key)], ex.sets.indices.contains(i),
              let e = score(ex.sets[i], assisted: isAssisted(ex.key)) else { continue }
        out.append(Best(name: ex.name, set: ex.sets[i], oneRm: e))
    }
    return out
}

// MARK: - Edits

/// A name safe to write as an exercise: no dashes or slashes (they split sets), no brackets (they hold notes, so
/// "Curl (cable)" was read back as Curl), no trailing digit (it reads as a missing dash), single spaces. A name that
/// reads as a set by itself ("21s") gets a word after it. Empty when nothing usable is left.
public func cleanExerciseName(_ raw: String) -> String {
    var s = String(String.UnicodeScalarView(normalizeDashes(raw).unicodeScalars.map { u in
        "-/\n:()".unicodeScalars.contains(u) || u.value < 0x20 ? " " : u
    }))
    s = s.trimmingCharacters(in: .whitespaces).collapsingJSSpaces()
    while let last = s.unicodeScalars.last, CharacterSet.decimalDigits.contains(last) || last == " " {
        s = String(s.unicodeScalars.dropLast())
    }
    guard let first = s.first else { return "" }
    let name = first.uppercased() + s.dropFirst()
    return readsAsExercise(name) ? name : name + " exercise"
}

/// Whether a line written for `name` is read back as that exercise.
private func readsAsExercise(_ name: String) -> Bool {
    findExercise(name + "-1-1/")?.name == name && findExercise(name + "-1/")?.name == name
}

/// `name` as a new line writes it: as it is when it reads back the same ("Pull-ups" from an older log stays one
/// exercise), else cleaned.
func writtenName(_ name: String) -> String {
    let plain = normalizeDashes(name).jsTrim().collapsingJSSpaces()
    guard let first = plain.first, let last = plain.unicodeScalars.last, !CharacterSet.decimalDigits.contains(last),
          !plain.contains(where: { "/:()".contains($0) || $0.isNewline }), readsAsExercise(plain) else {
        return cleanExerciseName(name)
    }
    return first.uppercased() + plain.dropFirst()
}

/// A workout name safe to write under a date. Most are kept as typed; one the log would read as something else (a date
/// "12/22", sets "Push - 2" or "A-5x5", a "Superset:" line) loses the marks that make it so. Empty when nothing
/// usable is left.
public func cleanDayName(_ raw: String) -> String {
    let typed = raw.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ").trimmingCharacters(in: .whitespaces)
    if typed.isEmpty || readsAsDay(typed) { return typed }
    let plain = normalizeDashes(typed).map { "-/:().,".contains($0) ? " " : String($0) }.joined()
        .split(separator: " ").joined(separator: " ").trimmingCharacters(in: .whitespaces)
    return plain.isEmpty || readsAsDay(plain) ? plain : ""
}

/// Whether `name` on the line under a date is read back as the workout's name.
private func readsAsDay(_ name: String) -> Bool {
    let doc = readDoc("1/1/26\n" + name + "\nBench-1-1/")
    return doc.entries.count == 1 && doc.lines[1].kind == .day && doc.entries[0].dayKey != nil
}

/// `day` as it is written in the log: as typed when that reads back, else the part that names it ("Push" of a split's
/// "Push - 2", so it stays that day), else cleaned.
func writtenDay(_ day: String) -> String {
    let typed = day.split(whereSeparator: { $0.isNewline }).joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
    if typed.isEmpty || readsAsDay(typed) { return typed }
    if let raw = normalizeDay(typed).raw, readsAsDay(raw) { return raw }
    return cleanDayName(typed)
}

/// Starts today's entry, dated with its year ("12/2/26"), with `day` as its day type, tagged "(light)", "(maintain)" and/or the place ("(apartment)", "(home)") in one
/// group. Does nothing when today's entry already exists. `finished`: see `Doc.finished`.
public func startDay(_ text: String, _ day: String, _ now: Date, effort: Effort = .full, place: Place = .gym,
                     finished: String? = nil, calendar: Calendar = .log) -> String {
    let doc = parseDoc(text, finished: finished)
    if todayEntry(doc, now, calendar: calendar) != nil { return text }
    return appendSession(text, day, now, 1, effort, place, calendar)
}

private func parseDoc(_ text: String, finished: String?) -> Doc {
    var doc = parseDoc(text)
    doc.finished = finished
    return doc
}

/// A new workout always starts on the calendar date, even while the previous workout can still be resumed.
public func startSession(_ text: String, _ day: String, _ now: Date, effort: Effort = .full, place: Place = .gym,
                         calendar: Calendar = .log) -> String {
    let same = parseDoc(text).entries.filter { $0.isOn(now, calendar) }
    let next = (same.map(\.session).max() ?? 0) + 1
    return appendSession(text, day, now, next, effort, place, calendar)
}

private func appendSession(_ text: String, _ day: String, _ now: Date, _ session: Int, _ effort: Effort,
                           _ place: Place, _ calendar: Calendar) -> String {
    let c = calendar.dateComponents([.year, .month, .day], from: now)
    let yy = (c.year ?? 0) % 100
    let date = "\(c.month ?? 0)/\(c.day ?? 0)/" + (yy < 10 ? "0\(yy)" : "\(yy)")
        + (session > 1 ? " #\(session)" : "")
    let body = text.jsTrimEnd()
    let name = writtenDay(day)
    let dayLine = name.isEmpty ? "" : "\n" + name + tagText(DayTags(effort: effort, place: place))
    return (body.isEmpty ? "" : body + "\n\n") + date + dayLine + "\n"
}

/// Logs one set of `name` in today's entry: onto the end of its line when the line ends in a slash, else on a
/// new line at the end of the entry. Returns the text unchanged when there is no entry today.
/// `rpe` is written in brackets after the set ("290-3 (@8)/"), which the parser ignores.
/// `superset`: the exercises it is done with today (itself included), so its first line goes into their block.
public func logSet(_ text: String, _ name: String, _ set: SetInput, _ settings: Settings, _ now: Date,
                   rpe: Double? = nil, superset: [String] = [], calendar: Calendar = .log) -> String {
    guard let entry = todayEntry(parseDoc(text), now, calendar: calendar) else { return text }
    return logSet(text, entry, name, set, settings, rpe: rpe, superset: superset)
}

/// `logSet` for any workout: `entry` is its position in `Doc.entries`.
public func logSet(_ text: String, entry entryIndex: Int, _ name: String, _ set: SetInput, _ settings: Settings,
                   rpe: Double? = nil, superset: [String] = []) -> String {
    let doc = parseDoc(text)
    guard doc.entries.indices.contains(entryIndex) else { return text }
    return logSet(text, doc.entries[entryIndex], name, set, settings, rpe: rpe, superset: superset)
}

private func logSet(_ text: String, _ entry: Entry, _ name: String, _ set: SetInput, _ settings: Settings,
                    rpe: Double?, superset: [String]) -> String {
    let key = exerciseKey(name, settings.aliases)
    let last = countingLines(entry).last(where: { exerciseKey($0.name!, settings.aliases) == key })
    let written = set.logText + (SetWords(rpe: rpe, drops: set.drops).written.map { " (\($0))" } ?? "") + "/"
    if let line = last, line.shorthand == nil, line.text.jsTrimEnd().hasSuffixUnit(0x2F) {
        let trimmed = line.text.jsTrimEnd()
        return splice(text, line.from, line.to, trimmed + written)
    }
    let newLine = writtenName(name) + "-" + written
    return clearingNotDone(insertLine(text, entry, name, newLine, group: superset, settings.aliases), entry, name, settings)
}

/// Writes one cardio bout onto today. Starts a Cardio day when today has no entry yet. The line is not an
/// exercise, so it does not count as a set.
public func logCardio(_ text: String, _ entry: CardioEntry, _ now: Date, finished: String? = nil,
                      calendar: Calendar = .log) -> String {
    var text = text
    if todayEntry(parseDoc(text, finished: finished), now, calendar: calendar) == nil {
        // A class or a sport names its own workout; any other bout makes it a Cardio day.
        let day = entry.activity.isClass ? entry.activity.title : entry.sport.flatMap(sportDay) ?? "Cardio"
        text = startDay(text, day, now, finished: finished, calendar: calendar)
    }
    guard let day = todayEntry(parseDoc(text, finished: finished), now, calendar: calendar) else { return text }
    let end = day.lines.last(where: { $0.kind != .blank }) ?? day.dateLine
    return splice(text, end.to, end.to, "\n" + entry.logText)
}

/// Logs a finished class as a workout of its own, named `day` (the user's name for it, "Solid Core"). Today with no
/// entry yet gets a new day; a class day started but still empty takes the line; after any other workout today it
/// becomes the next session ("12/21/26 #2"), so a class never lands inside a lifting day.
public func logClass(_ text: String, _ entry: CardioEntry, day: String, _ now: Date,
                     finished: String? = nil, calendar: Calendar = .log) -> String {
    var text = text
    let name = day.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? entry.activity.title : day
    if let today = todayEntry(parseDoc(text, finished: finished), now, calendar: calendar) {
        let emptyClass = classActivity(today.dayRaw) != nil
            && !today.lines.contains { $0.kind == .exercise || $0.kind == .superset || $0.kind == .cardio }
        if !emptyClass { text = startSession(text, name, now, calendar: calendar) }
    } else {
        text = startDay(text, name, now, finished: finished, calendar: calendar)
    }
    guard let today = todayEntry(parseDoc(text, finished: finished), now, calendar: calendar) else { return text }
    let end = today.lines.last(where: { $0.kind != .blank }) ?? today.dayLine ?? today.dateLine
    return splice(text, end.to, end.to, "\n" + entry.logText)
}

// MARK: - Warm-ups

/// The warm-up sets of `name` in one workout, in order. Empty when there are none.
public func warmups(_ entry: Entry, _ name: String, _ settings: Settings) -> [SetInput] {
    let key = exerciseKey(name, settings.aliases)
    return warmupLines(entry, key, settings).flatMap { ($0.sets ?? []).compactMap(SetInput.logged) }
}

/// Today's warm-up sets of `name`.
public func todayWarmups(_ doc: Doc, _ settings: Settings, _ name: String, _ now: Date,
                         calendar: Calendar = .log) -> [SetInput] {
    guard let entry = todayEntry(doc, now, calendar: calendar) else { return [] }
    return warmups(entry, name, settings)
}

func warmupLines(_ entry: Entry, _ key: String, _ settings: Settings) -> [Line] {
    entry.lines.filter { line in
        isWarmupLine(line) && line.shorthand == nil
            && line.name.map { exerciseKey($0, settings.aliases) == key } == true
    }
}

/// Logs a warm-up set of `name` today: onto its warm-up line when that ends in a slash, else on a new
/// "Name (warm-up)-95-10/" line at the end of the entry. Warm-ups never count as sets.
public func logWarmup(_ text: String, _ name: String, _ set: SetInput, _ settings: Settings, _ now: Date,
                      calendar: Calendar = .log) -> String {
    guard let entry = todayEntry(parseDoc(text), now, calendar: calendar) else { return text }
    return logWarmup(text, entry, name, set, settings)
}

/// `logWarmup` for any workout: `entry` is its position in `Doc.entries`.
public func logWarmup(_ text: String, entry entryIndex: Int, _ name: String, _ set: SetInput,
                      _ settings: Settings) -> String {
    let doc = parseDoc(text)
    guard doc.entries.indices.contains(entryIndex) else { return text }
    return logWarmup(text, doc.entries[entryIndex], name, set, settings)
}

private func logWarmup(_ text: String, _ entry: Entry, _ name: String, _ set: SetInput, _ settings: Settings) -> String {
    let key = exerciseKey(name, settings.aliases)
    if let line = warmupLines(entry, key, settings).last, line.text.jsTrimEnd().hasSuffixUnit(0x2F) {
        let trimmed = line.text.jsTrimEnd()
        return clearingNotDone(splice(text, line.from, line.to, trimmed + set.logText + "/"), entry, name, settings)
    }
    let newLine = writtenName(name) + " (warm-up)-" + set.logText + "/"
    return clearingNotDone(insertLine(text, entry, name, newLine, group: [], settings.aliases), entry, name, settings)
}

/// Removes warm-up set `index` of `name` from workout `entry`; a warm-up line left empty is removed.
public func deleteWarmup(_ text: String, entry entryIndex: Int, _ name: String, _ index: Int,
                         _ settings: Settings) -> String {
    guard index >= 0 else { return text }
    let doc = parseDoc(text)
    guard doc.entries.indices.contains(entryIndex) else { return text }
    let key = exerciseKey(name, settings.aliases)
    var start = 0
    for line in warmupLines(doc.entries[entryIndex], key, settings) {
        let sets = (line.sets ?? []).compactMap(SetInput.logged)
        guard index < start + sets.count else {
            start += sets.count
            continue
        }
        guard sets.count == line.sets?.count else { return text }
        var kept = sets
        kept.remove(at: index - start)
        if kept.isEmpty {
            let from = line.from > 0 ? line.from - 1 : line.from
            let to = line.from > 0 ? line.to : min(line.to + 1, text.jsLength)
            return dropEmptyHeaders(splice(text, from, to, ""), entry: entryIndex)
        }
        guard let new = rewrittenWarmups(line, name, at: index - start, { $0.remove(at: index - start) }) else { return text }
        return splice(text, line.from, line.to, new)
    }
    return text
}

/// Replaces warm-up set `index` of `name` in workout `entry` with `set`, in place. Its position, the other
/// warm-ups and every working set stay as they are. Out of range (or an unreadable line) leaves the text alone.
public func editWarmup(_ text: String, entry entryIndex: Int, _ name: String, _ index: Int, _ set: SetInput,
                       _ settings: Settings) -> String {
    guard index >= 0 else { return text }
    let doc = parseDoc(text)
    guard doc.entries.indices.contains(entryIndex) else { return text }
    let key = exerciseKey(name, settings.aliases)
    var start = 0
    for line in warmupLines(doc.entries[entryIndex], key, settings) {
        let sets = (line.sets ?? []).compactMap(SetInput.logged)
        guard index < start + sets.count else {
            start += sets.count
            continue
        }
        guard let new = rewrittenWarmups(line, name, at: index - start, { $0[index - start] = set }) else { return text }
        return splice(text, line.from, line.to, new)
    }
    return text
}

/// Puts a warm-up set back at position `index` of `name` in workout `entry` (the undo of `deleteWarmup`).
/// With no warm-up line left it writes a new one at the end of the entry; past the end it appends.
public func insertWarmup(_ text: String, entry entryIndex: Int, _ name: String, at index: Int, _ set: SetInput,
                         _ settings: Settings) -> String {
    let doc = parseDoc(text)
    guard doc.entries.indices.contains(entryIndex), index >= 0 else { return text }
    let entry = doc.entries[entryIndex]
    let key = exerciseKey(name, settings.aliases)
    let lines = warmupLines(entry, key, settings)
    var start = 0
    for (n, line) in lines.enumerated() {
        let sets = (line.sets ?? []).compactMap(SetInput.logged)
        guard sets.count == line.sets?.count else { return text }
        if index <= start + sets.count && (index < start + sets.count || n == lines.count - 1) {
            guard let new = rewrittenWarmups(line, name, at: index - start, { $0.insert(set, at: index - start) }) else {
                return text
            }
            return splice(text, line.from, line.to, new)
        }
        start += sets.count
    }
    guard lines.isEmpty else { return text }
    let newLine = writtenName(name) + " (warm-up)-" + set.logText + "/"
    return insertLine(text, entry, name, newLine, group: [], settings.aliases)
}

private let bracketed = Re(#"\([^)]*\)"#)

/// Takes back the last set of `name` logged today; removes the line when it was the only set on it.
public func undoSet(_ text: String, _ name: String, _ settings: Settings, _ now: Date,
                    calendar: Calendar = .log) -> String {
    let doc = parseDoc(text)
    guard let entry = todayEntry(doc, now, calendar: calendar) else { return text }
    let key = exerciseKey(name, settings.aliases)
    guard let line = countingLines(entry).last(where: { exerciseKey($0.name!, settings.aliases) == key }),
          line.shorthand == nil, let sets = line.sets, !sets.isEmpty else { return text }
    let trimmed = line.text.jsTrimEnd()
    let body = trimmed.hasSuffixUnit(0x2F) ? trimmed.jsSlice(0, -1) : trimmed
    // The slash before the last set, never one inside a note ("(felt 3/10)").
    let cut = bracketed.replace(body, all: true) { String(repeating: "_", count: ($0[0] ?? "").jsLength) }.jsLastIndexOf("/")
    if sets.count == 1 || cut < 0 {
        let from = line.from > 0 ? line.from - 1 : line.from
        let to = line.from > 0 ? line.to : min(line.to + 1, text.jsLength)
        return dropEmptyHeaders(splice(text, from, to, ""), entry: entry.index)
    }
    return splice(text, line.from, line.to, body.jsSlice(0, cut + 1))
}

/// Renames today's day type (or adds one when the entry has none). An effort tag stays.
public func setDay(_ text: String, _ day: String, _ now: Date, calendar: Calendar = .log) -> String {
    let doc = parseDoc(text)
    guard let entry = todayEntry(doc, now, calendar: calendar) else { return text }
    let day = writtenDay(day)
    guard !day.isEmpty else { return text }
    let name = day + tagText(tagsOf(entry))
    if let line = entry.dayLine, line !== entry.dateLine { return splice(text, line.from, line.to, name) }
    if entry.dayLine === entry.dateLine {
        // The date as written, with its year when it has one.
        let date = entry.dateLine.text.split(whereSeparator: { $0.isWhitespace }).first.map(String.init)
            ?? "\(entry.month)/\(entry.day)"
        return splice(text, entry.dateLine.from, entry.dateLine.to, date + " " + name)
    }
    return splice(text, entry.dateLine.to, entry.dateLine.to, "\n" + name)
}

/// Sets today's tags: adds, replaces or removes the tag group ("(light, apartment)") on the day line, leaving the
/// day name and any other parenthetical as they are. Does nothing without an entry today or a day to tag.
public func setTags(_ text: String, _ tags: DayTags, _ now: Date, calendar: Calendar = .log) -> String {
    let doc = parseDoc(text)
    guard let entry = todayEntry(doc, now, calendar: calendar) else { return text }
    return settingTags(text, entry, tags)
}

/// `setTags` for any workout of `text`.
func settingTags(_ text: String, _ entry: Entry, _ tags: DayTags) -> String {
    guard let line = entry.dayLine else { return text }
    let new = strippingTags(line.text.jsTrimEnd()) + tagText(tags)
    return new == line.text ? text : splice(text, line.from, line.to, new)
}

/// Sets today's effort and keeps the place as it is.
public func setEffort(_ text: String, _ effort: Effort, _ now: Date, calendar: Calendar = .log) -> String {
    let doc = parseDoc(text)
    guard let entry = todayEntry(doc, now, calendar: calendar) else { return text }
    return setTags(text, DayTags(effort: effort, place: tagsOf(entry).place), now, calendar: calendar)
}

// MARK: - Workout note

private let notePrefix = "Note:"

private func isNoteLine(_ line: Line) -> Bool {
    line.kind == .note && line.text.trimmingCharacters(in: .whitespaces).lowercased().hasPrefix("note:")
}

/// Today's note: the text after "Note: " on a note line of today's entry (the last one if there are several).
public func workoutNote(_ doc: Doc, _ now: Date, calendar: Calendar = .log) -> String? {
    guard let entry = todayEntry(doc, now, calendar: calendar),
          let line = entry.lines.last(where: isNoteLine) else { return nil }
    let trimmed = line.text.trimmingCharacters(in: .whitespaces)
    let body = String(trimmed.dropFirst(notePrefix.count)).trimmingCharacters(in: .whitespaces)
    return body.isEmpty ? nil : body
}

/// Writes today's note as a single line `Note: ...` at the end of today's entry, replacing an existing note line;
/// an empty note removes it. Newlines become spaces. The line must still parse as a note (not a date, exercise,
/// superset or day line), so if the text trips the parser the separators `- – — / :` are softened to commas.
public func setWorkoutNote(_ text: String, _ note: String, _ now: Date, calendar: Calendar = .log) -> String {
    let doc = parseDoc(text)
    guard let entry = todayEntry(doc, now, calendar: calendar) else { return text }
    var base = text
    for line in entry.lines.reversed() where isNoteLine(line) {
        base = splice(base, line.from > 0 ? line.from - 1 : line.from, line.to, "")
    }
    let clean = note.split(whereSeparator: { $0.isNewline || $0.isWhitespace })
        .joined(separator: " ")
    if clean.isEmpty { return base }

    var soft = ""
    for ch in clean {
        if "-–—/:".contains(ch) { soft += "," } else { soft.append(ch) }
    }
    let softened = soft.split(separator: " ").joined(separator: " ")
        .replacingOccurrences(of: " ,", with: ",")
    let baseDoc = parseDoc(base)
    guard let baseEntry = todayEntry(baseDoc, now, calendar: calendar) else { return text }
    let end = baseEntry.lines.last(where: { $0.kind != .blank }) ?? baseEntry.dateLine
    for body in [clean, softened] {
        let line = notePrefix + " " + body
        let candidate = splice(base, end.to, end.to, "\n" + line)
        guard let parsed = todayEntry(parseDoc(candidate), now, calendar: calendar),
              parsed.lines.contains(where: { $0.kind == .note && $0.text == line }),
              parsed.dayRaw == baseEntry.dayRaw else { continue }
        return candidate
    }
    return text
}

/// One logged appearance of an exercise in one entry.
public struct RecordSlot: Hashable, Sendable {
    public let entry: Int
    public let key: String
    public init(entry: Int, key: String) {
        self.entry = entry
        self.key = key
    }
}

/// What records compare: the estimated 1RM, or for an assisted exercise the least help, then the most reps.
private func score(_ s: SetInput, assisted: Bool) -> Double? {
    if assisted { return assistedScore(s.weight, s.count) }
    guard case let .number(w)? = s.weight else { return nil }
    return estimate1RM(w, s.count)
}

/// The set with the highest score in the list (the first on a tie), with its value.
private func bestSet(_ sets: [SetInput], assisted: Bool) -> (index: Int, set: SetInput, oneRm: Double)? {
    var best: (index: Int, set: SetInput, oneRm: Double)?
    for (i, s) in sets.enumerated() {
        guard let e = score(s, assisted: assisted) else { continue }
        if best == nil || e > best!.oneRm { best = (i, s, e) }
    }
    return best
}

/// A record: the session's best beats the best estimated 1RM of every earlier session. No earlier session, no
/// record; a tie is not a record.
func beatsRecord(_ best: Double, prior: Double?) -> Bool {
    guard let prior else { return false }
    return best > prior + 0.01
}

/// For every logged exercise in every entry, the index (in that exercise's displayed sets) of the set that beat
/// every earlier session's best estimated 1RM (for an assisted exercise, its least help), when there is one. Within a session only the highest such set is
/// marked. Walks the log once, keeping a running best per exercise.
public func recordStars(_ doc: Doc, _ settings: Settings) -> [RecordSlot: Int] {
    guard let last = doc.entries.last else { return [:] }
    var run = recordsBefore(doc, settings, last.index)
    run.add(last, settings)
    return run.stars
}

/// The records as of the first `count` workouts.
public func recordsBefore(_ doc: Doc, _ settings: Settings, _ count: Int) -> RecordRun {
    doc.cache.records(doc, count, settings.aliases)
}

/// The records as of some workout, to go on from: a set logged today changes none of the ones before it.
public struct RecordRun {
    private var running: [String: Double] = [:]
    private var seen: Set<String> = []
    public private(set) var stars: [RecordSlot: Int] = [:]

    public init() {}

    /// The next workout of the log, in its order.
    public mutating func add(_ entry: Entry, _ settings: Settings) {
        add(exercisesOf(entry, settings), entry: entry.index)
    }

    mutating func add(_ done: [TodayExercise], entry: Int) {
        for ex in done where !ex.sets.isEmpty {
            let assisted = isAssisted(ex.key)
            guard let best = bestSet(ex.sets, assisted: assisted) else { continue }
            // An earlier session with no estimated 1RM still counts as an earlier session (its best is 0).
            let prior: Double? = seen.contains(ex.key) ? (running[ex.key] ?? (assisted ? -.infinity : 0)) : nil
            if beatsRecord(best.oneRm, prior: prior) {
                stars[RecordSlot(entry: entry, key: ex.key)] = best.index
            }
            running[ex.key] = max(running[ex.key] ?? best.oneRm, best.oneRm)
            seen.insert(ex.key)
        }
    }
}

/// Whether two versions of the log are the same up to their last workout, which is on the same date line in both: what was
/// worked out from the workouts before it still holds.
public func sameBeforeLastWorkout(_ a: Doc, _ b: Doc) -> Bool {
    guard a.entries.count == b.entries.count, let x = a.entries.last?.dateLine, let y = b.entries.last?.dateLine,
          x.from == y.from, x.text == y.text else { return false }
    // Read on from the same workouts: nothing before the last one was changed.
    if a.entries.count > 1, a.entries[a.entries.count - 2] === b.entries[b.entries.count - 2] { return true }
    return x.byte == y.byte && sharedBytes(a.text, b.text) >= x.byte
}
