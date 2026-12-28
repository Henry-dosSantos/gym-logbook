import Foundation

// Drop sets: right after a set, the same exercise again with less weight. A drop belongs to its set and is written in
// that set's bracketed note, "230-9 (drop 185-7)/", which the parser ignores: the set stays one set for every count,
// target, record and chart, and a build from before drop sets reads the same log as before. More than one drop, an RPE
// and a note share the brackets: "230-9 (@8; drop 185-7, 145-6; paused)/".

public enum DropSet {
    /// The drops in one piece of a note: "drop 185-7", "drop set 185-7, 145-6", "drop bw-12". Nil for anything else, also
    /// when only a part of it can be read: it then stays the words it is.
    static func read(_ piece: String) -> [SetInput]? {
        let words = piece.trimmingCharacters(in: .whitespaces)
        let lower = words.lowercased()
        guard let head = ["drop set ", "dropset ", "drop "].first(where: lower.hasPrefix) else { return nil }
        var out: [SetInput] = []
        for part in words.dropFirst(head.count).components(separatedBy: ",") {
            guard let set = set(part.trimmingCharacters(in: .whitespaces)) else { return nil }
            out.append(set)
        }
        return out.isEmpty ? nil : out
    }

    private static func set(_ part: String) -> SetInput? {
        let bodyweight = part.lowercased().hasPrefix("bw-")
        let parsed = parseSets(bodyweight ? String(part.dropFirst(3)) : part)
        guard parsed.flags.isEmpty, parsed.shorthand == nil, parsed.sets.count == 1,
              let set = SetInput.logged(parsed.sets[0]), set.failure || set.measure != nil || set.count > 0,
              // "drop 12" doesn't say whether that is a weight.
              (set.weight == nil) == bodyweight else { return nil }
        return set
    }

    static func write(_ drops: [SetInput]) -> String? {
        drops.isEmpty ? nil : "drop " + drops.map { ($0.weight == nil ? "bw-" : "") + $0.logText }.joined(separator: ", ")
    }

    /// The drop to offer after `set`: the one done after last time's same set at this weight, else about a fifth less
    /// weight and reps, or time. A distance walked with a weight stays. `last` is last time's same set; weights are in the unit shown, and `step` is its step. `top` is the
    /// heaviest weight known, for what a fifth less than "Max" is.
    public static func suggested(after set: SetInput, last: SetInput?, step: Double, assisted: Bool, top: Double?) -> SetInput {
        if let last, last.weight == set.weight, last.pair == set.pair, last.measure?.unit == set.measure?.unit, last.drops.indices.contains(set.drops.count) {
            return last.drops[set.drops.count]
        }
        var out = set.drops.last ?? set.plain
        switch out.weight {
        case let .number(w)?: out.weight = .number(less(w, step, assisted))
        // With a band that helps, the thicker one makes it lighter.
        case let .band(band)?: out.weight = .band(band.stepped(assisted ? 1 : -1))
        case .max?: if let top, top > 0 { out.weight = .number(less(top, step, assisted)) }
        case nil: break
        }
        // A set to failure has no count, and neither does the drop after it.
        switch out.measure {
        case nil: if !out.failure { out.count = max(1, (out.count * 0.8).rounded()) }
        case let .seconds(n)?: out.measure = .seconds(min(n, max(5, (n * 0.8 / 5).rounded() * 5)))
        case .distance?: if out.weight == nil { out.measure = out.measure?.stepped(up: false) }
        }
        return out
    }

    private static func less(_ w: Double, _ step: Double, _ assisted: Bool) -> Double {
        guard step > 0 else { return w }
        if assisted { return snapWeight(max(w + step, (w / 0.8 / step).rounded() * step)) }
        let eased = (w * 0.8 / step).rounded() * step
        if eased > 0, eased < w { return snapWeight(eased) }
        // Too light for a fifth to be a step.
        return w > step ? snapWeight(w - step) : w
    }
}

/// Everything in a set's brackets, taken apart.
struct SetWords {
    var rpe: Double?
    var drops: [SetInput] = []
    var note: String?

    init(rpe: Double? = nil, drops: [SetInput] = [], note: String? = nil) {
        self.rpe = rpe
        self.drops = drops
        self.note = note
    }

    init(_ written: String?) {
        let split = RPE.split(written)
        rpe = split.rpe
        var rest: [String] = []
        for piece in split.note?.components(separatedBy: ";") ?? [] {
            if let more = DropSet.read(piece) { drops += more } else { rest.append(piece.trimmingCharacters(in: .whitespaces)) }
        }
        note = rest.isEmpty ? nil : rest.joined(separator: "; ")
    }

    var written: String? {
        let words = note?.trimmingCharacters(in: .whitespaces) ?? ""
        return RPE.join(rpe, [DropSet.write(drops), words.isEmpty ? nil : words].compactMap { $0 }.joined(separator: "; "))
    }
}

private let dropsMemo = LineMemo<[[SetInput]]>()

/// The drops of each set on a line, for `count` sets. Nil when it has none, which costs next to nothing to see.
func lineDrops(_ text: String, count: Int) -> [[SetInput]]? {
    guard text.utf16.contains(0x28), text.range(of: "drop", options: .caseInsensitive) != nil else { return nil }
    let drops = dropsMemo.value(text) { (lineNotes(text)?.sets ?? []).map { SetWords($0).drops } }
    return drops.count == count && drops.contains { !$0.isEmpty } ? drops : nil
}

// MARK: - Edits

/// Adds a drop to set `index` (0-based, in that workout's order for `name`). Its RPE, note and other drops stay. Returns the
/// text unchanged when the set cannot be rewritten (see `editSet`).
public func addDrop(_ text: String, entry entryIndex: Int, _ name: String, _ index: Int, _ drop: SetInput,
                    _ settings: Settings) -> String {
    rewriteSetNote(text, entry: entryIndex, name, index, settings) { old in
        var words = SetWords(old)
        words.drops.append(drop.plain)
        return words.written
    }
}

/// Replaces drop `position` of set `index`, or removes it when `drop` is nil. The set itself stays as it is.
public func editDrop(_ text: String, entry entryIndex: Int, _ name: String, _ index: Int, at position: Int, _ drop: SetInput?,
                     _ settings: Settings) -> String {
    rewriteSetNote(text, entry: entryIndex, name, index, settings) { old in
        var words = SetWords(old)
        guard words.drops.indices.contains(position) else { return old }
        if let drop { words.drops[position] = drop.plain } else { words.drops.remove(at: position) }
        return words.written
    }
}
