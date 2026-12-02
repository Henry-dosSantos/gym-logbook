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
    public var reps: Int

    public init(weight: Weight?, pair: Bool = false, reps: Int) {
        self.weight = weight
        self.pair = pair
        self.reps = reps
    }

    /// The set in log syntax, without the trailing slash: "135-8", "60s-10", "max-6", "12".
    public var logText: String {
        switch weight {
        case nil: return "\(reps)"
        case .max: return "max-\(reps)"
        case let .number(w): return jsNumber(w) + (pair ? "s" : "") + "-\(reps)"
        }
    }

    /// For display: "135", "60", "Max", nil for bodyweight.
    public var weightText: String? {
        switch weight {
        case nil: return nil
        case .max: return "Max"
        case let .number(w): return jsNumber(w)
        }
    }
}

extension SetInput {
    init?(_ set: SetEntry) {
        guard let reps = set.reps else { return nil }
        self.init(weight: set.weight, pair: set.pair, reps: Int(reps.rounded()))
    }
}

// MARK: - Today

/// An exercise in today's entry, with every set logged so far (lines with the same exercise are merged).
public struct TodayExercise: Equatable, Sendable {
    public let key: String
    public let name: String
    public let sets: [SetInput]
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

/// The entry being logged today: the last entry, when it is dated today (or yesterday, before 4 am).
public func todayEntry(_ doc: Doc, _ now: Date, calendar: Calendar = .current) -> Entry? {
    guard let last = doc.entries.last else { return nil }
    let (month, day) = calendar.monthDay(now)
    if last.month == month && last.day == day { return last }
    if calendar.component(.hour, from: now) < 4, let y = calendar.date(byAdding: .day, value: -1, to: now) {
        let (ym, yd) = calendar.monthDay(y)
        if last.month == ym && last.day == yd { return last }
    }
    return nil
}

public func todayState(_ doc: Doc, _ settings: Settings, _ now: Date, calendar: Calendar = .current) -> TodayState {
    let (month, day) = calendar.monthDay(now)
    guard let entry = todayEntry(doc, now, calendar: calendar) else {
        return TodayState(started: false, day: nil, date: "\(month)/\(day)", exercises: [])
    }
    var order: [String] = []
    var names: [String: String] = [:]
    var sets: [String: [SetInput]] = [:]
    for line in countingLines(entry) {
        let key = exerciseKey(line.name!, settings.aliases)
        if names[key] == nil {
            order.append(key)
            names[key] = line.name!
        }
        sets[key, default: []] += (line.sets ?? []).compactMap(SetInput.init)
    }
    return TodayState(
        started: true,
        day: entry.dayRaw,
        date: "\(entry.month)/\(entry.day)",
        exercises: order.map { TodayExercise(key: $0, name: names[$0]!, sets: sets[$0]!) }
    )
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
}

/// Day types to offer when starting, the likeliest first: the push/pull/legs rotation, then what usually follows
/// the last day, then the rest by how recently they were done. Push, Pull and Legs on an empty log.
public func dayChoices(_ doc: Doc, limit: Int = 6) -> [DayChoice] {
    let n = doc.entries.count
    let prevKey = n > 0 ? doc.entries[n - 1].dayKey : nil
    var keys = rankDayTypes(doc, n, prevKey, "")
    var lastIndex: [String: Int] = [:]
    for e in doc.entries { if let k = e.dayKey { lastIndex[k] = e.index } }
    for k in lastIndex.keys.sorted(by: { lastIndex[$0]! > lastIndex[$1]! }) where !keys.contains(k) {
        keys.append(k)
    }
    var out: [DayChoice] = keys.prefix(limit).map { k in
        let e = latestEntryWithDayKey(doc, n, k)!
        let name = e.dayRaw ?? (k.jsSlice(0, 1).uppercased() + k.jsSlice(1))
        return DayChoice(key: k, name: name, last: "\(e.month)/\(e.day)", exerciseCount: countingLines(e).count)
    }
    if out.isEmpty {
        out = ["Push", "Pull", "Legs"].map { DayChoice(key: $0.lowercased(), name: $0, last: nil, exerciseCount: 0) }
    }
    return out
}

// MARK: - What comes next

private func beforeIndex(_ doc: Doc, _ now: Date, _ calendar: Calendar) -> Int {
    todayEntry(doc, now, calendar: calendar)?.index ?? doc.entries.count
}

/// Exercises to do next, likeliest first: the rest of the last session of today's day type in its order, then
/// whatever else is usually done on this day type, then recent exercises. Nothing already done today, nor
/// `current`, nor anything related to them (Chin ups and Weighted chin ups).
public func upNext(_ doc: Doc, _ settings: Settings, _ now: Date, current: String? = nil, dayKey: String? = nil,
                   limit: Int = 8, calendar: Calendar = .current) -> [String] {
    let today = todayEntry(doc, now, calendar: calendar)
    let before = today?.index ?? doc.entries.count
    let aliases = settings.aliases
    let dayKey = dayKey ?? today?.dayKey
    var done: [String] = []
    for l in today.map(countingLines) ?? [] { done += [l.name!, exerciseKey(l.name!, aliases)] }
    if let current { done += [current, exerciseKey(current, aliases)] }
    let latest = spellingIndex(doc, before, aliases).latest

    var out: [String] = []
    var seen = Set<String>()
    func offer(_ name: String) {
        let key = exerciseKey(name, aliases)
        let spelling = latest[key] ?? name
        if seen.contains(key) || done.contains(where: { related($0, key) || related($0, spelling) }) { return }
        seen.insert(key)
        out.append(spelling)
    }

    if let dayKey {
        let same = doc.entries.prefix(before).filter { $0.dayKey == dayKey && !countingLines($0).isEmpty }
        if let ref = same.last { for l in countingLines(ref) { offer(l.name!) } }
        var count: [String: Int] = [:]
        var name: [String: String] = [:]
        for e in same.suffix(12) {
            for l in countingLines(e) {
                let k = exerciseKey(l.name!, aliases)
                count[k, default: 0] += 1
                name[k] = l.name!
            }
        }
        for k in count.keys.sorted(by: { count[$0]! != count[$1]! ? count[$0]! > count[$1]! : $0 < $1 }) {
            offer(name[k]!)
        }
    }
    if out.count < limit {
        for k in spellingIndex(doc, before, aliases).recent {
            if out.count >= limit { break }
            offer(latest[k]!)
        }
    }
    return Array(out.prefix(limit))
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

/// The last session of `name` before today.
public func lastTime(_ doc: Doc, _ settings: Settings, _ name: String, _ now: Date,
                     calendar: Calendar = .current) -> LastTime? {
    let key = exerciseKey(name, settings.aliases)
    guard let s = sessionsOf(doc, key, beforeIndex(doc, now, calendar), settings.aliases, true).last else {
        return nil
    }
    let sets = s.sets.compactMap(SetInput.init)
    return sets.isEmpty ? nil : LastTime(date: "\(s.entry.month)/\(s.entry.day)", sets: sets)
}

private func parseWeight(_ s: String) -> (Weight, Bool)? {
    if s == "max" { return (.max, false) }
    let pair = s.hasSuffix("s")
    guard let w = Double(pair ? String(s.dropLast()) : s) else { return nil }
    return (.number(w), pair)
}

/// The set to show for set `setNumber` (1-based) of `name`, given the sets already logged today.
///
/// Set 1: last session's set 1, with the weight raised when the progression rule says so (`suggestWeight`).
/// Later sets: the set just logged, moved by however much last session's weights moved between the same two sets,
/// so straight sets stay straight and a pyramid keeps its shape from wherever today started. Reps follow last
/// session's set, else the set just logged. With no history, `fallback` (bodyweight, 8 reps).
public func prefill(_ doc: Doc, _ settings: Settings, _ name: String, today: [SetInput], _ now: Date,
                    fallback: SetInput = SetInput(weight: nil, reps: 8),
                    calendar: Calendar = .current) -> SetInput {
    let key = exerciseKey(name, settings.aliases)
    let sessions = sessionsOf(doc, key, beforeIndex(doc, now, calendar), settings.aliases, true)
    let n = today.count + 1
    let hist = sessions.last.map { $0.sets.compactMap(SetInput.init) } ?? []
    let reps = n - 1 < hist.count ? hist[n - 1].reps : (today.last?.reps ?? hist.last?.reps ?? fallback.reps)

    guard let prev = today.last else {
        let rule = settings.exercises[key] ?? ExerciseSetting()
        if let s = suggestWeight(sessions, 1, rule, settings.defaults), let (w, pair) = parseWeight(s) {
            return SetInput(weight: w, pair: pair, reps: reps)
        }
        if let first = hist.first { return SetInput(weight: first.weight, pair: first.pair, reps: reps) }
        return SetInput(weight: fallback.weight, pair: fallback.pair, reps: reps)
    }
    var weight = prev.weight
    if n - 1 < hist.count, case let .number(p)? = prev.weight,
       case let .number(a)? = hist[n - 2].weight, case let .number(b)? = hist[n - 1].weight {
        weight = .number(max(0, p + (b - a)))
    }
    return SetInput(weight: weight, pair: prev.pair, reps: reps)
}

/// How many sets `name` usually gets: last session's count, else 3.
public func targetSets(_ doc: Doc, _ settings: Settings, _ name: String, _ now: Date,
                       calendar: Calendar = .current) -> Int {
    lastTime(doc, settings, name, now, calendar: calendar)?.sets.count ?? 3
}

/// The step for the weight buttons: the exercise's own increment, else the most common jump between the weights
/// used for it (cable stacks go in 7.5s, dumbbells in 5s), else the global increment.
public func weightStep(_ doc: Doc, _ settings: Settings, _ name: String) -> Double {
    let key = exerciseKey(name, settings.aliases)
    if let own = settings.exercises[key]?.increment { return own }
    let weights = Set(sessionsOf(doc, key, doc.entries.count, settings.aliases, true)
        .flatMap(\.sets).compactMap { $0.weight?.value })
    let sorted = weights.sorted()
    var jumps: [Double: Int] = [:]
    for (a, b) in zip(sorted, sorted.dropFirst()) where b - a > 0 && b - a <= 25 {
        jumps[b - a, default: 0] += 1
    }
    if let best = jumps.max(by: { $0.value != $1.value ? $0.value < $1.value : $0.key > $1.key }), best.value >= 2 {
        return best.key
    }
    return globalRule(settings).increment
}

/// The heaviest numeric weight logged for `name` (to step down from Max).
public func heaviest(_ doc: Doc, _ settings: Settings, _ name: String) -> Double? {
    let key = exerciseKey(name, settings.aliases)
    return sessionsOf(doc, key, doc.entries.count, settings.aliases, true)
        .flatMap(\.sets).compactMap { $0.weight?.value }.max()
}

// MARK: - Personal bests

public struct Best: Equatable, Sendable {
    public let name: String
    public let set: SetInput
    public let oneRm: Double
}

/// Exercises where today's best estimated 1RM beats every earlier session.
public func newBests(_ doc: Doc, _ settings: Settings, _ now: Date, calendar: Calendar = .current) -> [Best] {
    guard let today = todayEntry(doc, now, calendar: calendar) else { return [] }
    var out: [Best] = []
    for ex in todayState(doc, settings, now, calendar: calendar).exercises {
        var best: (SetInput, Double)?
        for s in ex.sets {
            guard case let .number(w)? = s.weight, let e = estimate1RM(w, Double(s.reps)) else { continue }
            if best == nil || e > best!.1 { best = (s, e) }
        }
        guard let (set, e) = best else { continue }
        let before = sessionsOf(doc, ex.key, today.index, settings.aliases, true)
        guard !before.isEmpty else { continue }
        let prior = before.flatMap(\.sets).compactMap { s -> Double? in
            guard let w = s.weight?.value, let r = s.reps else { return nil }
            return estimate1RM(w, r)
        }.max() ?? 0
        if e > prior + 0.01 { out.append(Best(name: ex.name, set: set, oneRm: e)) }
    }
    return out
}

// MARK: - Edits

/// A name safe to write as an exercise: no dashes or slashes (they split sets), no trailing digit (it reads as a
/// missing dash), single spaces. Empty when nothing usable is left.
public func cleanExerciseName(_ raw: String) -> String {
    var s = raw.replacingOccurrences(of: "-", with: " ")
        .replacingOccurrences(of: "/", with: " ")
        .replacingOccurrences(of: "\n", with: " ")
        .replacingOccurrences(of: ":", with: " ")
    s = s.trimmingCharacters(in: .whitespaces).collapsingJSSpaces()
    while let last = s.unicodeScalars.last, CharacterSet.decimalDigits.contains(last) || last == " " {
        s = String(s.unicodeScalars.dropLast())
    }
    guard let first = s.first else { return "" }
    return first.uppercased() + s.dropFirst()
}

private func replace(_ text: String, _ from: Int, _ to: Int, _ with: String) -> String {
    text.jsSlice(0, from) + with + text.jsSlice(to)
}

/// Starts today's entry with `day` as its day type. Does nothing when today's entry already exists.
public func startDay(_ text: String, _ day: String, _ now: Date, calendar: Calendar = .current) -> String {
    let doc = parseDoc(text)
    if todayEntry(doc, now, calendar: calendar) != nil { return text }
    let (month, d) = calendar.monthDay(now)
    let body = text.jsTrimEnd()
    let name = day.trimmingCharacters(in: .whitespacesAndNewlines)
    let dayLine = name.isEmpty ? "" : "\n" + name
    return (body.isEmpty ? "" : body + "\n\n") + "\(month)/\(d)" + dayLine + "\n"
}

/// Logs one set of `name` in today's entry: onto the end of its line when the line ends in a slash, else on a
/// new line at the end of the entry. Returns the text unchanged when there is no entry today.
public func logSet(_ text: String, _ name: String, _ set: SetInput, _ settings: Settings, _ now: Date,
                   calendar: Calendar = .current) -> String {
    let doc = parseDoc(text)
    guard let entry = todayEntry(doc, now, calendar: calendar) else { return text }
    let key = exerciseKey(name, settings.aliases)
    let last = countingLines(entry).last(where: { exerciseKey($0.name!, settings.aliases) == key })
    if let line = last, line.shorthand == nil, line.text.jsTrimEnd().hasSuffixUnit(0x2F) {
        let trimmed = line.text.jsTrimEnd()
        return replace(text, line.from, line.to, trimmed + set.logText + "/")
    }
    let newLine = cleanExerciseName(name) + "-" + set.logText + "/"
    let end = entry.lines.last(where: { $0.kind != .blank }) ?? entry.dateLine
    return replace(text, end.to, end.to, "\n" + newLine)
}

/// Takes back the last set of `name` logged today; removes the line when it was the only set on it.
public func undoSet(_ text: String, _ name: String, _ settings: Settings, _ now: Date,
                    calendar: Calendar = .current) -> String {
    let doc = parseDoc(text)
    guard let entry = todayEntry(doc, now, calendar: calendar) else { return text }
    let key = exerciseKey(name, settings.aliases)
    guard let line = countingLines(entry).last(where: { exerciseKey($0.name!, settings.aliases) == key }),
          line.shorthand == nil, let sets = line.sets, !sets.isEmpty else { return text }
    let trimmed = line.text.jsTrimEnd()
    let body = trimmed.hasSuffixUnit(0x2F) ? trimmed.jsSlice(0, -1) : trimmed
    let cut = body.jsLastIndexOf("/")
    if sets.count == 1 || cut < 0 {
        let from = line.from > 0 ? line.from - 1 : line.from
        let to = line.from > 0 ? line.to : min(line.to + 1, text.jsLength)
        return replace(text, from, to, "")
    }
    return replace(text, line.from, line.to, body.jsSlice(0, cut + 1))
}

/// Renames today's day type (or adds one when the entry has none).
public func setDay(_ text: String, _ day: String, _ now: Date, calendar: Calendar = .current) -> String {
    let doc = parseDoc(text)
    guard let entry = todayEntry(doc, now, calendar: calendar) else { return text }
    let name = day.trimmingCharacters(in: .whitespacesAndNewlines)
    if let line = entry.dayLine, line !== entry.dateLine { return replace(text, line.from, line.to, name) }
    if entry.dayLine === entry.dateLine {
        let date = "\(entry.month)/\(entry.day)"
        return replace(text, entry.dateLine.from, entry.dateLine.to, date + " " + name)
    }
    return replace(text, entry.dateLine.to, entry.dateLine.to, "\n" + name)
}
