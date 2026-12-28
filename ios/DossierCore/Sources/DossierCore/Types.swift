import Foundation

// Port of src/core/types.ts. Line and Entry are classes because the parser shares them by reference, as the
// TypeScript does: an entry's dayLine is the same object as the line in Doc.lines, and suggest compares lines by
// identity.

public enum LineKind: String, Sendable {
    case header, blank, date, day, exercise, superset, note, cardio
}

public enum LintCode: String, CaseIterable, Comparable, Sendable {
    case dateBackwards = "date-backwards"
    case wrongYear = "wrong-year"
    case noName = "no-name"
    case dayAsName = "day-as-name"
    case badNumber = "bad-number"
    case missingDash = "missing-dash"
    case badSet = "bad-set"

    public static func < (a: LintCode, b: LintCode) -> Bool { a.rawValue < b.rawValue }

    public var message: String {
        switch self {
        case .dateBackwards: return "Date goes backwards"
        case .wrongYear: return "Year differs from header"
        case .noName: return "No exercise name"
        case .dayAsName: return "Day type used as exercise name"
        case .badNumber: return "Bad number"
        case .missingDash: return "Missing dash"
        case .badSet: return "Too many values in a set"
        }
    }
}

/// A set's weight: a number, "max" (the whole stack), or the resistance band in its place.
public enum Weight: Equatable, Hashable, Sendable {
    case number(Double)
    case max
    case band(Band)

    /// The number, or nil for max and a band.
    public var value: Double? {
        if case let .number(n) = self { return n }
        return nil
    }
}

/// A set counted by time or distance instead of reps: a plank held for 60 seconds, a carry walked for 40 meters.
public enum SetMeasure: Equatable, Hashable, Sendable {
    case seconds(Double)
    /// With its unit: "m", "km", "ft", "yd" or "mi".
    case distance(Double, String)

    /// The number alone: 60, 40.
    public var value: Double {
        switch self {
        case let .seconds(n), let .distance(n, _): return n
        }
    }

    /// What the number counts, for a label: "sec", "m".
    public var unit: String {
        switch self {
        case .seconds: return "sec"
        case let .distance(_, unit): return unit
        }
    }

    public func with(_ value: Double) -> SetMeasure {
        switch self {
        case .seconds: return .seconds(value)
        case let .distance(_, unit): return .distance(value, unit)
        }
    }

    /// In the reps slot of a log line: "60s", "40m". Under 10 meters the word is written out, since "2m" on a plank
    /// is more likely two minutes and is not read as a distance.
    public var logText: String {
        switch self {
        case let .seconds(n): return jsNumber(n) + "s"
        case let .distance(n, unit): return jsNumber(n) + (unit == "m" && n < 10 ? "meters" : unit)
        }
    }

    /// "60 sec", "2 min", "2 min 30 sec", "40 m".
    public var phrase: String {
        guard case let .seconds(n) = self, n >= 120, n < 1_000_000, n == n.rounded() else { return jsNumber(value) + " " + unit }
        let s = Int(n)
        return "\(s / 60) min" + (s % 60 == 0 ? "" : " \(s % 60) sec")
    }
}

public struct SetEntry: Equatable, Sendable {
    /// nil: no numeric weight (reps only, "light", malformed).
    public var weight: Weight?
    /// Weight written with an s suffix (60s = dumbbell pair).
    public var pair: Bool
    /// nil: empty or non-numeric.
    public var reps: Double?
    /// The reps slot was a duration (60s, "10 seconds").
    public var seconds: Double?
    /// The reps slot was a distance (40m, 50yd).
    public var distance: SetMeasure?
    /// The reps slot was "failure" (or "fail"): taken to failure without a count. `reps` stays nil, so the set
    /// counts as a set and its weight counts, but it never feeds a rep count, a 1RM estimate or volume.
    public var failure: Bool
    /// The drops done right after it, from its brackets (`DropSet`). Nothing that counts or compares sets looks at them.
    public var drops: [SetInput] = []

    public init(weight: Weight? = nil, pair: Bool = false, reps: Double? = nil, seconds: Double? = nil,
                failure: Bool = false) {
        self.weight = weight
        self.pair = pair
        self.reps = reps
        self.seconds = seconds
        self.failure = failure
    }

    /// The time or distance of a set that has one in place of reps.
    public var measure: SetMeasure? { distance ?? seconds.flatMap { $0 > 0 && $0 < 1_000_000 ? .seconds($0) : nil } }
}

public struct Shorthand: Equatable, Sendable {
    public var sets: Int?
    public var repsMin: Int?
    public var repsMax: Int?

    public init(sets: Int?, repsMin: Int?, repsMax: Int?) {
        self.sets = sets
        self.repsMin = repsMin
        self.repsMax = repsMax
    }
}

public final class Line {
    /// 1-based line number.
    public let n: Int
    /// UTF-16 offset of the line start in the text.
    public let from: Int
    /// UTF-16 offset of the line end (before the "\n").
    public let to: Int
    /// The same start, in UTF-8.
    let byte: Int
    /// The raw line.
    public let text: String
    public internal(set) var kind: LineKind
    /// Date lines.
    public internal(set) var month: Int?
    public internal(set) var day: Int?
    /// Date lines: the year as written (25), nil if absent.
    public internal(set) var year: Int?
    /// Date lines: trimmed text after the date ("" if none). A session mark ("#2") is not part of this.
    public internal(set) var rest: String?
    /// Date lines: 1 when the line has no "#2" suffix. Older logs are all session 1.
    public internal(set) var session: Int = 1
    /// Exercise lines: display name ("" when nameless and nothing to inherit).
    public internal(set) var name: String?
    /// Exercise lines: the name came from the previous line (continuation).
    public internal(set) var inherited: Bool = false
    /// Exercise lines ([] when shorthand).
    public internal(set) var sets: [SetEntry]?
    public internal(set) var shorthand: Shorthand?
    /// Exercise lines: cleaned sets part for display.
    public internal(set) var setsText: String?
    /// [] when clean.
    public internal(set) var flags: [LintCode] = []
    /// Set only for a cardio line. Nil on every older line.
    public internal(set) var cardio: CardioEntry?
    /// Set only on a note line that says an exercise couldn't be done.
    public internal(set) var notDone: NotDone?
    /// Answers asked of every line of the log many times per tap, worked out once when it is read
    /// (`isWarmupLine`, `countsForHistory`, `isUsable`).
    fileprivate(set) var warmup = false
    fileprivate(set) var counts = false
    fileprivate(set) var usable = false

    init(n: Int, from: Int, to: Int, byte: Int, text: String) {
        self.n = n
        self.from = from
        self.to = to
        self.byte = byte
        self.text = text
        self.kind = .note
    }

    /// The last step of reading a line: its kind, name, sets and flags are settled.
    func settle() {
        warmup = readsAsWarmup(self)
        counts = readsForHistory(self)
        usable = counts && shorthand == nil && flags.allSatisfy { $0 == .dayAsName }
    }
}

public final class Entry {
    /// Position in Doc.entries.
    public let index: Int
    public let dateLine: Line
    public let month: Int
    public let day: Int
    /// The line holding the day type (the date line itself for "8/12 push at 11 pm").
    public internal(set) var dayLine: Line?
    /// Day type as typed with the note stripped, trimmed, e.g. "Heavy push".
    public internal(set) var dayRaw: String?
    /// Normalized day type, e.g. "heavy push".
    public internal(set) var dayKey: String?
    /// Every line of the entry, date line first, up to the line before the next date line.
    public internal(set) var lines: [Line]
    /// The lines that count as history (`countingLines`), and the tags (`tagsOf`) and the push, pull or legs (`trioOf`)
    /// of the entry: asked of every workout of the log, so worked out once when it is read.
    private(set) var counting: [Line] = []
    private(set) var tags = DayTags()
    private(set) var trio: String?
    /// It moves the schedule on, and its exercises are what its day usually holds. Not one with only cardio, nor a
    /// cardio day or class with nothing but holds in it (a plank from Log cardio).
    private(set) var trains = false

    /// Something was done in it: a class or cardio counts, where `trains` asks for sets.
    var hasActivity: Bool { !counting.isEmpty || lines.contains { $0.kind == .cardio } }

    /// The last step of reading an entry, after its lines: nothing in it changes any more.
    func settle() {
        counting = lines.filter(\.counts)
        tags = readTags(self)
        trio = readTrio(self)
        trains = !counting.isEmpty && !(isActivityDay(dayRaw) && counting.allSatisfy { line in
            line.sets.map { !$0.isEmpty && $0.allSatisfy { $0.seconds != nil } } ?? false
        })
    }

    /// The year written on the date line as four digits ("12/2/26" is 2026), nil for the older "12/2".
    public var year: Int? { dateLine.year.map { $0 < 100 ? 2000 + $0 : $0 } }
    /// Which workout this is on that date. 1 when the date line has no "#2".
    public var session: Int { dateLine.session }

    init(index: Int, dateLine: Line, month: Int, day: Int) {
        self.index = index
        self.dateLine = dateLine
        self.month = month
        self.day = day
        self.lines = [dateLine]
    }
}

public struct LintFlag: Equatable, Sendable {
    public let line: Int
    public let code: LintCode
    public let message: String

    public init(line: Int, code: LintCode, message: String) {
        self.line = line
        self.code = code
        self.message = message
    }
}

public struct Doc {
    public let text: String
    public let lines: [Line]
    public let entries: [Entry]
    public let year: Int?
    public let flags: [LintFlag]
    /// The date ("12/2") of the last workout finished (Finish tapped), nil while one is underway. A finished workout
    /// ends with its day; an unfinished one goes on past midnight, until 4 am (`todayEntry`).
    public var finished: String? = nil
    /// What has been worked out from this text already (sessions per exercise, spellings), so the many questions one
    /// tap asks of the same Doc share one pass over the log.
    let cache: DocCache
    /// What the next version of this text goes on from (`readDoc`).
    let reading: Reading
    /// Read from the text once: a copy with another `finished` is still the same log.
    public func sameLog(as other: Doc) -> Bool { cache === other.cache }
    /// UTF-16 length of the text.
    public var length: Int { lines[lines.count - 1].to }
}

public struct ExerciseSetting: Codable, Equatable, Hashable, Sendable {
    public var target: Double?
    public var increment: Double?
    /// The rep range worked in (double progression); both nil means the one for all (`defaultRepRange`). Optional, so settings
    /// written before it existed still load.
    public var repLow: Int?
    public var repHigh: Int?
    /// The last each/total choice for this exercise; nil when never chosen. Optional, so older settings load.
    public var each: Bool?
    /// Logged with a resistance band in place of a weight, or not; nil goes by the name. Optional, so older settings load.
    public var band: Bool?
    /// Counted by time in place of reps, or not; nil goes by the name and the log (`usesTime`). Optional, so older settings
    /// load.
    public var timed: Bool?
    /// The last change of the rep range, for as long as nothing was lifted since. Optional, so older settings load.
    public var rangeChange: RangeChange?
    /// The weight picked for the next time it is done. Optional, so older settings load.
    public var nextPick: NextPick?
    /// The bar it is done with, when that is not an Olympic one. Optional, so older settings load.
    public var bar: BarWeight?

    public init(target: Double? = nil, increment: Double? = nil, repLow: Int? = nil, repHigh: Int? = nil, each: Bool? = nil) {
        self.target = target
        self.increment = increment
        self.repLow = repLow
        self.repHigh = repHigh
        self.each = each
    }

    var isEmpty: Bool { target == nil && increment == nil && repLow == nil && repHigh == nil && each == nil && band == nil && timed == nil && rangeChange == nil && nextPick == nil && bar == nil }

    subscript(field: RuleField) -> Double? {
        get { field == .target ? target : increment }
        set {
            if field == .target { target = newValue } else { increment = newValue }
        }
    }
}

/// Same JSON shape as the web app's settings, so an export from one can be read by the other.
public struct Settings: Codable, Equatable, Sendable {
    public var aliases: [[String]]
    /// Keyed by exercise key.
    public var exercises: [String: ExerciseSetting]
    public var defaults: ExerciseSetting?
    /// The exercises done in a workout they don't belong to (`Guest`). Optional, so older settings load.
    public var guests: [Guest]?

    public init(aliases: [[String]], exercises: [String: ExerciseSetting] = [:], defaults: ExerciseSetting? = nil) {
        self.aliases = aliases
        self.exercises = exercises
        self.defaults = defaults
    }
}

public enum GhostKind: String, Sendable {
    case date, day, name, weight, dash, slash
}

public struct Ghost: Equatable, Sendable {
    public let text: String
    public let kind: GhostKind
    /// The Space key accepts it.
    public let space: Bool

    public init(text: String, kind: GhostKind, space: Bool) {
        self.text = text
        self.kind = kind
        self.space = space
    }
}

public struct StripItem: Codable, Equatable, Sendable {
    public let date: String
    public let sets: String

    public init(date: String, sets: String) {
        self.date = date
        self.sets = sets
    }
}

public struct Suggestion: Equatable, Sendable {
    public let ghost: Ghost?
    public let strip: [StripItem]

    public init(ghost: Ghost?, strip: [StripItem]) {
        self.ghost = ghost
        self.strip = strip
    }
}
