import Foundation

// Supersets in the log are a "Superset:" line followed by the exercises done together, one line each:
//
//     Superset:
//     Tricep Pushdowns-175-6/175-6/
//     DB Lat Raises-40-8/40-8/
//
// The block is the run of exercise lines right after the "Superset:" line. A blank line, a note, a cardio line or
// another "Superset:" line ends it. Warm-up lines inside the run belong to no block and do not end it. Henry's log
// writes the exercises without indentation, so a line logged after a block must go above the block, or it would
// join it: `newLineSpot` takes care of that for every line the app writes.

/// One "Superset:" block of a workout: its header line and its run of exercise lines (warm-ups included).
struct SupersetBlock {
    let header: Line
    let run: [Line]

    /// The exercise lines that make the superset (warm-ups left out).
    var members: [Line] { run.filter { !isWarmupLine($0) && countsForHistory($0) } }
}

func supersetBlocks(_ entry: Entry) -> [SupersetBlock] {
    var out: [SupersetBlock] = []
    let lines = entry.lines
    for (i, line) in lines.enumerated() where line.kind == .superset {
        var run: [Line] = []
        var j = i + 1
        while j < lines.count, lines[j].kind == .exercise {
            run.append(lines[j])
            j += 1
        }
        out.append(SupersetBlock(header: line, run: run))
    }
    return out
}

/// The supersets of one workout: per block, the names done together (one per exercise, aliases merged), in log
/// order. Blocks with fewer than two exercises are left out (a lone exercise under "Superset:" is a plain set).
public func supersets(_ entry: Entry, _ aliases: [[String]]) -> [[String]] {
    supersetBlocks(entry).compactMap { block in
        var seen = Set<String>()
        let names = block.members.compactMap { line -> String? in
            guard let name = line.name, !name.isEmpty, seen.insert(exerciseKey(name, aliases)).inserted else { return nil }
            return name
        }
        return names.count >= 2 ? names : nil
    }
}

/// The supersets of the latest workout before today with `dayKey`, so today's can start paired the same way.
public func lastSessionSupersets(_ doc: Doc, _ settings: Settings, dayKey: String, _ now: Date,
                                 calendar: Calendar = .log) -> [[String]] {
    guard let entry = latestEntryWithDayKey(doc, beforeIndex(doc, now, calendar), dayKey) else { return [] }
    return supersets(entry, settings.aliases)
}

/// Where a new line for an exercise goes in `entry` (a UTF-16 offset; the line is written as "\n" + line there),
/// and whether a "Superset:" header has to come first.
/// - `group`: the other exercises in its superset today (keys), or empty when it is in none.
/// A member goes at the end of the block that already holds one of its partners; the first member to be logged
/// opens a new block at the end. Any other line goes above a block that ends the workout, so it never joins it.
func newLineSpot(_ entry: Entry, key: String, group: Set<String>, _ aliases: [[String]]) -> (at: Int, header: Bool) {
    let blocks = supersetBlocks(entry)
    let end = (entry.lines.last(where: { $0.kind != .blank }) ?? entry.dateLine).to
    if !group.isEmpty {
        let partners = group.subtracting([key])
        if let block = blocks.last(where: { b in
            b.members.contains { $0.name.map { partners.contains(exerciseKey($0, aliases)) } == true }
        }) {
            return ((block.run.last ?? block.header).to, false)
        }
        return (end, true)
    }
    // The workout ends in a block (only blank lines after its run): go above its header.
    if let last = blocks.last {
        let tail = last.run.last ?? last.header
        let after = entry.lines.filter { $0.n > tail.n }
        if after.allSatisfy({ $0.kind == .blank }) {
            let header = last.header
            // Directly above the header: at the end of the line before it.
            return (max(header.from - 1, 0), false)
        }
    }
    return (end, false)
}

/// Inserts `line` as a new line for `name` in `entry` (see `newLineSpot`).
func insertLine(_ text: String, _ entry: Entry, _ name: String, _ line: String, group: [String],
                _ aliases: [[String]]) -> String {
    let key = exerciseKey(name, aliases)
    let keys = Set(group.map { exerciseKey($0, aliases) })
    let member = keys.contains(key) && keys.count >= 2
    let spot = newLineSpot(entry, key: key, group: member ? keys : [], aliases)
    return splice(text, spot.at, spot.at, "\n" + (spot.header ? "Superset:\n" : "") + line)
}

/// Makes `names` one superset in workout `entry`: every line they already have (sets and warm-ups) moves into one
/// "Superset:" block, in the order given, where a new line would go. Names with nothing logged yet join the block
/// when their first set is logged (pass the group to `logSet`). Blocks left with no exercise lose their header.
public func joinSuperset(_ text: String, entry entryIndex: Int, _ names: [String], _ settings: Settings) -> String {
    regroup(text, entry: entryIndex, moving: names, intoBlock: true, settings)
}

/// Takes `name` out of its superset in workout `entry`: its lines move above the block (the others stay paired).
/// When one exercise is left, it comes out too, and the header goes.
public func leaveSuperset(_ text: String, entry entryIndex: Int, _ name: String, _ settings: Settings) -> String {
    let doc = parseDoc(text)
    guard doc.entries.indices.contains(entryIndex) else { return text }
    let aliases = settings.aliases
    let key = exerciseKey(name, aliases)
    guard let block = supersetBlocks(doc.entries[entryIndex]).first(where: { b in
        b.members.contains { $0.name.map { exerciseKey($0, aliases) == key } == true }
    }) else { return text }
    var leaving = [name]
    let rest = Set(block.members.compactMap { $0.name.map { exerciseKey($0, aliases) } }).subtracting([key])
    if rest.count < 2, let other = block.members.first(where: { $0.name.map { exerciseKey($0, aliases) } != key })?.name {
        leaving.append(other)
    }
    return regroup(text, entry: entryIndex, moving: leaving, intoBlock: false, settings)
}

private func regroup(_ text: String, entry entryIndex: Int, moving names: [String], intoBlock: Bool,
                     _ settings: Settings) -> String {
    let doc = parseDoc(text)
    guard doc.entries.indices.contains(entryIndex) else { return text }
    let aliases = settings.aliases
    let keys = names.map { exerciseKey($0, aliases) }
    let entry = doc.entries[entryIndex]
    // Every line of the moving exercises, grouped by exercise in the order given, each keeping its log order.
    let movable = entry.lines.filter { ($0.kind == .exercise) && !$0.inherited }
    var picked: [Line] = []
    for k in keys {
        picked += movable.filter { $0.name.map { exerciseKey($0, aliases) == k } == true }
    }
    // Continuation lines ("/185-5/") follow the line above them.
    var withContinuations: [Line] = []
    for line in picked {
        withContinuations.append(line)
        var n = line.n
        while let next = entry.lines.first(where: { $0.n == n + 1 }), next.kind == .exercise, next.inherited {
            withContinuations.append(next)
            n += 1
        }
    }
    guard !withContinuations.isEmpty else { return text }
    let moved = withContinuations.map(\.text)
    // Take the lines out, bottom up.
    var out = text
    for line in withContinuations.sorted(by: { $0.n > $1.n }) {
        let from = line.from > 0 ? line.from - 1 : line.from
        let to = line.from > 0 ? line.to : min(line.to + 1, out.jsLength)
        out = splice(out, from, to, "")
    }
    out = dropEmptyHeaders(out, entry: entryIndex)
    // Put them back where a new line would go.
    let again = parseDoc(out)
    guard again.entries.indices.contains(entryIndex) else { return text }
    let spot = newLineSpot(again.entries[entryIndex], key: "", group: [], aliases)
    let block = (intoBlock ? ["Superset:"] : []) + moved
    out = splice(out, spot.at, spot.at, "\n" + block.joined(separator: "\n"))
    return out
}

/// Removes "Superset:" lines of `entry` with no exercise under them.
func dropEmptyHeaders(_ text: String, entry entryIndex: Int) -> String {
    let doc = parseDoc(text)
    guard doc.entries.indices.contains(entryIndex) else { return text }
    var out = text
    for block in supersetBlocks(doc.entries[entryIndex]).reversed() where block.members.isEmpty && block.run.isEmpty {
        let line = block.header
        out = splice(out, line.from > 0 ? line.from - 1 : line.from, line.to, "")
    }
    return out
}

/// What comes after a set of a superset member.
public enum SupersetStep: Equatable, Sendable {
    /// The next exercise of the round, straight away: no rest.
    case partner(String)
    /// The round is over: rest, then the first exercise that still has sets to do.
    case round(String)
    /// The others are done: rest as usual and stay.
    case alone
}

/// After a set of `current`, where a superset goes. `members`: the superset in order, each with whether it has all
/// its sets now (the set just logged counted).
public func supersetStep(_ members: [(name: String, done: Bool)], after current: String,
                         _ aliases: [[String]]) -> SupersetStep {
    let key = exerciseKey(current, aliases)
    guard let at = members.firstIndex(where: { exerciseKey($0.name, aliases) == key }) else { return .alone }
    let open = members.indices.filter { !members[$0].done }
    guard open.contains(where: { $0 != at }) else { return .alone }
    if let later = open.first(where: { $0 > at }) { return .partner(members[later].name) }
    return .round(members[open[0]].name)
}

/// The exercises of the superset round a set of `current` belongs to, `current` first. `members`: the superset in order,
/// each with whether it has all its sets and how many it has, the set just logged counted. One that had all its sets
/// before this round, so not as many as `current`, is not in it. `current` alone when it is in no superset.
public func supersetRound(_ members: [(name: String, done: Bool, sets: Int)], after current: String,
                          _ aliases: [[String]]) -> [String] {
    let key = exerciseKey(current, aliases)
    guard let own = members.first(where: { exerciseKey($0.name, aliases) == key }) else { return [current] }
    return [current] + members.filter {
        exerciseKey($0.name, aliases) != key && (!$0.done || $0.sets == own.sets)
    }.map(\.name)
}
