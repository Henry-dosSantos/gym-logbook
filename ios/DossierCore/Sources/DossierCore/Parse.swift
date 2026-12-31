import Foundation

// Port of src/core/parse.ts. The parser reads the text and never changes it: Doc.text is the input, and the
// lines joined with "\n" give it back exactly.

private enum P {
    static let date = Re(#"^\s*([0-9]{1,2})/([0-9]{1,2})(?:/([0-9]{2,4}))?(?:\s+(.*))?$"#)
    static let superset = Re(#"^\s*superset\b.*:\s*$"#, "i")
    static let nameless = Re(#"^-?\s*(?:[0-9]+(?:\.[0-9]+)?[a-z]*|max)\s*-"#, "i")
    static let setStart = Re(#"^\s*(?:[0-9]+(?:\.[0-9]+)?[a-z]*|max|light|failure|fail)\s*(?:-|x|/|$)"#, "i")
    static let paren = Re(#"\([^)]*\)"#)
    static let trailingBang = Re(#"[.!]+$"#)
    static let shorthandA = Re(#"^([0-9]+)\s*x\s*([0-9]+)?(?:\s*-\s*([0-9]+))?"#, "i")
    static let shorthandB = Re(#"^([0-9]+)(?:-([0-9]+))?\s*x\s*([0-9]+)\s*$"#, "i")
    static let number = Re(#"^[0-9]+(\.[0-9]+)?$"#)
    static let pairNumber = Re(#"^[0-9]+(\.[0-9]+)?s$"#)
    static let max = Re(#"^max$"#, "i")
    static let digitFirst = Re(#"^[0-9]"#)
    static let duration = Re(#"^([0-9]+(?:\.[0-9]+)?)\s*(?:s|sec|secs|second|seconds)$"#, "i")
    static let distance = Re(#"^([0-9]+(?:\.[0-9]+)?)\s*(m|meters?|metres?|km|ft|feet|yds?|yards?|mi|miles?)$"#, "i")
    static let trailingDashSpace = Re(#"[-\s]+$"#)
    static let headerYear = Re(#"\b(20[0-9][0-9])\b"#)
}

private let mark = "\u{0001}"
private let dash: UInt16 = 0x2D
private let markUnit: UInt16 = 0x01

/// En and em dashes become "-".
public func normalizeDashes(_ s: String) -> String {
    // Nearly every line has neither dash; skip the two scans then.
    guard s.utf16.contains(where: { $0 == 0x2013 || $0 == 0x2014 }) else { return s }
    return s.replacingOccurrences(of: "\u{2013}", with: "-", options: .literal)
        .replacingOccurrences(of: "\u{2014}", with: "-", options: .literal)
}

private struct ParsedDate {
    let month: Int
    let day: Int
    let year: Int?
    let rest: String
}

/// "Push #2" is day "Push", session 2. "#2" is session 2 and no day. Anything else is session 1, unchanged.
private func splitSessionMarker(_ rest: String) -> (rest: String, session: Int) {
    let trimmed = rest.jsTrim()
    guard let hash = trimmed.range(of: "#", options: .backwards) else { return (trimmed, 1) }
    let digits = trimmed[hash.upperBound...]
    guard !digits.isEmpty, digits.allSatisfy(\.isNumber), let n = Int(digits), n >= 1 else { return (trimmed, 1) }
    let before = trimmed[..<hash.lowerBound]
    if before.isEmpty { return ("", n) }
    guard before.last?.isWhitespace == true else { return (trimmed, 1) }
    return (String(before).jsTrim(), n)
}

private func parseDate(_ norm: String) -> ParsedDate? {
    // A date line starts (after any whitespace) with a digit; most lines do not, so skip the regex for them.
    guard let firstSignificant = norm.unicodeScalars.first(where: { !isJSSpace($0.value) }),
          (0x30...0x39).contains(firstSignificant.value) else { return nil }
    guard let m = P.date.exec(norm.jsTrimEnd()),
          let month = Int(m[1] ?? ""), let day = Int(m[2] ?? "")
    else { return nil }
    if month < 1 || month > 12 || day < 1 || day > 31 { return nil }
    return ParsedDate(month: month, day: day, year: m[3].flatMap { Int($0) }, rest: (m[4] ?? "").jsTrim())
}

public struct DayName: Equatable, Sendable {
    public let raw: String?
    public let key: String?

    public init(raw: String?, key: String?) {
        self.raw = raw
        self.key = key
    }
}

/// The day type in a line: "Heavy push - exam day" is raw "Heavy push", key "heavy push".
public func normalizeDay(_ text: String) -> DayName { dayMemo.value(text) { readDay(text) } }

private func readDay(_ text: String) -> DayName {
    let norm = normalizeDashes(text)
    var cut = norm.jsLength
    for sep in ["-", ". ", "(", ","] {
        let i = norm.jsIndexOf(sep)
        if i >= 0 && i < cut { cut = i }
    }
    let raw = P.trailingBang.replace(norm.jsSlice(0, cut).jsTrim(), with: "").jsTrim()
    if raw.isEmpty { return DayName(raw: nil, key: nil) }
    return DayName(raw: raw, key: raw.lowercased().collapsingJSSpaces())
}

public struct ExerciseShape: Equatable, Sendable {
    /// nil: the line has sets but no name of its own.
    public let name: String?
    public let sets: String
}

/// Where the name ends and the sets begin, if the line looks like an exercise.
public func findExercise(_ norm: String) -> ExerciseShape? {
    let trimmed = norm.jsTrimEnd()
    var p = trimmed.utf16.contains(0x28) ? P.paren.replace(trimmed, all: true, with: mark) : trimmed
    if p.hasSuffixUnit(0x3A) { p = p.jsSlice(0, -1) + "/" }
    let stripped = removingMarks(p).jsTrim()
    if mightBeNameless(stripped), P.nameless.test(stripped) { return ExerciseShape(name: nil, sets: stripped.droppingLeadingDash()) }
    let units = Array(p.utf16)
    for i in stride(from: 1, to: units.count, by: 1) {
        if units[i] != dash && units[i] != markUnit { continue }
        let name = removingMarks(String(decoding: units[0..<i], as: UTF16.self)).jsTrim()
        if name.isEmpty { continue }
        let after = String(decoding: units[(i + 1)...], as: UTF16.self)
        if beginsSets(after) { return ExerciseShape(name: name, sets: removingMarks(after)) }
    }
    return nil
}

private func removingMarks(_ s: String) -> String { s.utf16.contains(markUnit) ? s.removingAll(mark) : s }

/// Whether the sets start here. A first set without a weight can have its note right after it ("Pull ups-8 (paused)/"),
/// so a line with set slashes is read without its notes too: such a line was not an exercise at all before, and its
/// sets were gone from the app.
private func beginsSets(_ after: String) -> Bool {
    if startsLikeSet(after) || startsLikeBand(after) { return true }
    let u = after.utf16
    return u.contains(markUnit) && u.contains(0x2F) && (startsLikeSet(removingMarks(after)) || startsLikeBand(removingMarks(after)))
}

/// "red thick band-12/": a band in the weight's place, then its reps.
private func startsLikeBand(_ s: String) -> Bool {
    guard let cut = s.firstIndex(of: "-"), s[..<cut].contains(where: { $0 == "b" || $0 == "B" }),
          Band(logText: String(s[..<cut])) != nil else { return false }
    return startsLikeSet(String(s[s.index(after: cut)...]))
}

/// `P.setStart` for ASCII text, without a regular expression: whitespace, then a number (with an optional decimal
/// part) followed by letters, or "max", "light", "failure" or "fail", then whitespace and one of "-", "x", "/" or the end. A letter
/// run after a number may give back an "x" for the terminator, as the regex's backtracking would. Anything not
/// ASCII goes to the regex, whose case-insensitive matching has a few non-ASCII equivalents of a-z.
private func startsLikeSet(_ s: String) -> Bool {
    let u = Array(s.utf8)
    if u.contains(where: { $0 >= 0x80 }) { return P.setStart.test(s) }
    let n = u.count
    func space(_ c: UInt8) -> Bool { c == 0x20 || (0x09...0x0D).contains(c) }
    func digit(_ c: UInt8) -> Bool { (0x30...0x39).contains(c) }
    func letter(_ c: UInt8) -> Bool { (0x61...0x7A).contains(c | 0x20) }
    func terminated(_ j: Int) -> Bool {
        var k = j
        while k < n, space(u[k]) { k += 1 }
        if k == n { return true }
        return u[k] == 0x2D || u[k] == 0x2F || (u[k] | 0x20) == 0x78
    }
    var i = 0
    while i < n, space(u[i]) { i += 1 }
    var j = i
    while j < n, digit(u[j]) { j += 1 }
    if j > i {
        if j + 1 < n, u[j] == 0x2E, digit(u[j + 1]) {
            j += 2
            while j < n, digit(u[j]) { j += 1 }
        }
        var k = j
        while k < n, letter(u[k]) {
            if (u[k] | 0x20) == 0x78 { return true }
            k += 1
        }
        return terminated(k)
    }
    for word in ["max", "light", "failure", "fail"] {
        let w = Array(word.utf8)
        if i + w.count <= n, u[i..<(i + w.count)].map({ $0 | 0x20 }) == w, terminated(i + w.count) { return true }
    }
    return false
}

/// `P.superset` needs "s" or "S" first (after whitespace).
private func mightStartWithSuperset(_ s: String) -> Bool {
    guard let u = s.unicodeScalars.first(where: { !isJSSpace($0.value) }) else { return false }
    return u == "s" || u == "S" || !u.isASCII
}

private func mightBeNameless(_ s: String) -> Bool {
    var sawDash = false
    for u in s.unicodeScalars {
        if !sawDash && u == "-" { sawDash = true; continue }
        if isJSSpace(u.value) { continue }
        return (0x30...0x39).contains(u.value) || u == "m" || u == "M"
    }
    return false
}

/// /^[0-9]+(\.[0-9]+)?$/ without a regular expression. With `suffix`, the number must end in that unit.
private func isPlainNumber(_ s: String, suffix: UInt16? = nil) -> Bool {
    var units = Array(s.utf16)
    if let suffix {
        guard units.last == suffix else { return false }
        units.removeLast()
    }
    var i = 0
    var digits = 0
    while i < units.count, (0x30...0x39).contains(units[i]) { i += 1; digits += 1 }
    if digits == 0 { return false }
    if i == units.count { return true }
    guard units[i] == 0x2E else { return false }
    i += 1
    digits = 0
    while i < units.count, (0x30...0x39).contains(units[i]) { i += 1; digits += 1 }
    return digits > 0 && i == units.count
}

/// A weight or a count someone could mean. A number with a stuck key ("13555555555555") is flagged as a bad number:
/// read as a value, it was too big for the app to count with.
private func isSensible(_ s: String) -> Bool { Double(s).map { $0 < 1_000_000 } ?? false }

private func isMax(_ s: String) -> Bool {
    let u = Array(s.utf16)
    guard u.count == 3 else { return P.max.test(s) }
    return (u[0] | 0x20) == 0x6D && (u[1] | 0x20) == 0x61 && (u[2] | 0x20) == 0x78
}

/// "failure", "fail" or "to failure", any case: a set taken to failure without a rep count.
func isFailureWord(_ s: String) -> Bool {
    switch s.lowercased().collapsingJSSpaces() {
    case "failure", "fail", "to failure": return true
    default: return false
    }
}

/// "40m", "50 yards", "0.5mi": how far a carry or a sled went. "2m" is not read as one (see `SetMeasure.logText`).
private func distanceMeasure(_ s: String) -> SetMeasure? {
    guard let m = P.distance.exec(s), let n = m[1].flatMap({ Double($0) }), n > 0, n < 1_000_000,
          let word = m[2]?.lowercased() else { return nil }
    if word == "m", n < 10 { return nil }
    let unit: String
    switch word.prefix(2) {
    case "km": unit = "km"
    case "ft", "fe": unit = "ft"
    case "yd", "ya": unit = "yd"
    case "mi": unit = "mi"
    default: unit = "m"
    }
    return .distance(n, unit)
}

private func startsWithDigit(_ s: String) -> Bool {
    guard let u = s.utf16.first else { return false }
    return (0x30...0x39).contains(u)
}

struct ParsedSets {
    let sets: [SetEntry]
    let shorthand: Shorthand?
    let setsText: String
    let flags: [LintCode]
}

func parseSets(_ input: String) -> ParsedSets {
    var flags: [LintCode] = []
    var s = input.jsTrim()
    if s.hasPrefixUnit(dash) { s = s.jsSlice(1).jsTrim() }
    let segments = s.jsSplit("/").map { $0.jsTrim() }.filter { !$0.isEmpty }
    let setsText = segments.joined(separator: "/")

    let body = s.hasSuffixUnit(0x2F) ? s.jsSlice(0, -1) : s
    var shorthand: Shorthand?
    // Both shorthand forms need an "x"; a plain set list has none.
    let hasX = body.utf16.contains(where: { $0 == 0x78 || $0 == 0x58 })
    if !hasX {
        // no shorthand
    } else if let m1 = P.shorthandA.exec(body) {
        let min = m1[2].flatMap { Int($0) }
        shorthand = Shorthand(
            sets: m1[1].flatMap { Int($0) },
            repsMin: min,
            repsMax: m1[3] != nil ? m1[3].flatMap { Int($0) } : min
        )
    } else if let m2 = P.shorthandB.exec(body) {
        let low = m2[1].flatMap { Int($0) }
        shorthand = Shorthand(
            sets: m2[3].flatMap { Int($0) },
            repsMin: low,
            repsMax: m2[2] == nil ? low : m2[2].flatMap { Int($0) }
        )
    }
    if let shorthand { return ParsedSets(sets: [], shorthand: shorthand, setsText: setsText, flags: flags) }

    var out: [SetEntry] = []
    for seg in segments {
        var parts = seg.jsSplit("-").map { $0.jsTrim() }
        if parts.count > 2 && parts[parts.count - 1].isEmpty { parts.removeLast() }
        if parts.count > 2 { flags.append(.badSet) }
        var set = SetEntry()
        let repsToken = parts.count == 1 ? parts[0] : parts[1]
        if parts.count >= 2 {
            let w = parts[0]
            if isPlainNumber(w), isSensible(w) {
                set.weight = Double(w).map { Weight.number($0) }
            } else if isPlainNumber(w, suffix: 0x73), isSensible(w.jsSlice(0, -1)) {
                set.weight = Double(w.jsSlice(0, -1)).map { Weight.number($0) }
                set.pair = true
            } else if isMax(w) {
                set.weight = .max
            } else if let band = Band(logText: w) {
                set.weight = .band(band)
            } else if startsWithDigit(w) {
                flags.append(.badNumber)
            }
        }
        if isPlainNumber(repsToken), isSensible(repsToken) {
            set.reps = Double(repsToken)
        } else if isFailureWord(repsToken) {
            set.failure = true
        } else if !startsWithDigit(repsToken) {
            // not a number and not a duration (those start with a digit)
        } else if let sec = P.duration.exec(repsToken) {
            set.seconds = sec[1].flatMap { Double($0) }
        } else if let distance = distanceMeasure(repsToken) {
            set.distance = distance
        } else {
            flags.append(.badNumber)
        }
        out.append(set)
    }
    return ParsedSets(sets: out, shorthand: nil, setsText: setsText, flags: flags)
}

private func nameFromNote(_ text: String) -> String {
    let stripped = P.paren.replace(normalizeDashes(text), all: true, with: "").jsTrim()
    let dot = stripped.jsIndexOf(". ")
    let head = dot >= 0 ? stripped.jsSlice(0, dot) : stripped
    return P.trailingDashSpace.replace(head, with: "").jsTrim()
}

/// Results of the per-line steps, keyed by the line's text. Each step depends on that text alone, and between two
/// keystrokes only the edited line changes, so a long log is not re-read line by line on every keystroke (a two-year
/// log took about 26 ms per parse without this, more than a frame). Everything that looks across lines (entries,
/// dates, flags) is still worked out on every parse. Cleared when it grows past `limit` entries.
final class LineMemo<Value>: @unchecked Sendable {
    private var store: [String: (bytes: Int, value: Value)] = [:]
    private let lock = NSLock()
    private let limit = 20_000

    func value(_ key: String, _ make: () -> Value) -> Value {
        lock.lock()
        // Two spellings of one accent are equal as strings, but not as long.
        if let hit = store[key], hit.bytes == key.utf8.count {
            lock.unlock()
            return hit.value
        }
        lock.unlock()
        let made = make()
        lock.lock()
        if store.count >= limit { store.removeAll(keepingCapacity: true) }
        store[key] = (key.utf8.count, made)
        lock.unlock()
        return made
    }
}

private let dayMemo = LineMemo<DayName>()
private let normMemo = LineMemo<String>()
private let dateMemo = LineMemo<ParsedDate?>()
private let exerciseMemo = LineMemo<ExerciseShape?>()
private let setsMemo = LineMemo<ParsedSets>()

/// The texts parsed last. A tap asks for the same one several times (logging a set reads the log it writes to, which is on
/// screen), and nothing in a `Doc` changes once it is made but `finished`, which is the caller's own copy. A text that is
/// new is read on from the one here it shares the most with, so a set logged today reads today's workout only.
private final class ParsedLast: @unchecked Sendable {
    private var docs: [Doc] = []
    private let lock = NSLock()

    /// `text` when it was read lately, and what else was.
    func find(_ text: String) -> (known: Doc?, others: [Doc]) {
        lock.lock()
        defer { lock.unlock() }
        guard let i = docs.firstIndex(where: { isSame($0.text, text) }) else { return (nil, docs) }
        let doc = docs.remove(at: i)
        docs.insert(doc, at: 0)
        return (doc, [])
    }

    func keep(_ doc: Doc) {
        lock.lock()
        defer { lock.unlock() }
        docs.insert(doc, at: 0)
        if docs.count > 3 { docs.removeLast() }
    }
}

private let parsedLast = ParsedLast()

public func parseDoc(_ text: String) -> Doc {
    var text = text
    text.makeContiguousUTF8()
    let (known, others) = parsedLast.find(text)
    if let known { return known }
    let doc = readOn(text, from: others) ?? readDoc(text)
    parsedLast.keep(doc)
    return doc
}

/// What reading a text settles for the workouts after each one. The next version of the text goes on from here.
final class Reading: @unchecked Sendable {
    typealias Latest = (ordinal: Int, month: Int)
    /// Per workout, the day type its first line would be, before knowing which day types the log has.
    fileprivate let provisional: [String?]
    fileprivate let provisionalCounts: [String: Int]
    fileprivate let dayCounts: [String: Int]
    /// Per workout, the latest date up to and with it.
    fileprivate let latest: [Latest]

    fileprivate init(provisional: [String?], provisionalCounts: [String: Int], dayCounts: [String: Int], latest: [Latest]) {
        self.provisional = provisional
        self.provisionalCounts = provisionalCounts
        self.dayCounts = dayCounts
        self.latest = latest
    }
}

/// `text` read on from the one of `known` it shares the most workouts with; nil when none helps.
private func readOn(_ text: String, from known: [Doc]) -> Doc? {
    var best: (doc: Doc, keep: Int)?
    for doc in known where doc.entries.count > 1 {
        let same = sharedBytes(doc.text, text)
        // The workout the first change is in, and the ones after it, are read again.
        var low = 0, high = doc.entries.count
        while low < high {
            let middle = (low + high) / 2
            if doc.entries[middle].dateLine.byte <= same { low = middle + 1 } else { high = middle }
        }
        if low - 1 > best?.keep ?? 0 { best = (doc, low - 1) }
    }
    guard let best else { return nil }
    // One more when the change took a date line away: what is left of that workout belongs to the one before.
    return readDoc(text, after: best.keep, of: best.doc)
        ?? (best.keep > 1 ? readDoc(text, after: best.keep - 1, of: best.doc) : nil)
}

/// `text` with what is between two UTF-16 offsets exchanged for `with`. The log is cut by its bytes, where the lines read
/// from it say they are: in a text with any accent, finding an offset means counting through all of it first, and every
/// edit makes a new one.
func splice(_ text: String, _ from: Int, _ to: Int, _ with: String) -> String {
    guard let doc = parsedLast.find(text).known, let a = byte(at: from, in: doc), let b = byte(at: to, in: doc), a <= b else {
        return text.jsSlice(0, from) + with + text.jsSlice(to)
    }
    let start = doc.text.utf8.index(doc.text.startIndex, offsetBy: a), end = doc.text.utf8.index(doc.text.startIndex, offsetBy: b)
    var out = ""
    out.reserveCapacity(doc.text.utf8.count - (b - a) + with.utf8.count)
    out += doc.text[..<start]
    out += with
    out += doc.text[end...]
    return out
}

/// `text` between two UTF-16 offsets, cut by its bytes like `splice`.
func cut(_ text: String, _ from: Int, _ to: Int) -> String {
    guard let doc = parsedLast.find(text).known, let a = byte(at: from, in: doc), let b = byte(at: to, in: doc), a <= b else {
        return text.jsSlice(from, to)
    }
    let start = doc.text.utf8.index(doc.text.startIndex, offsetBy: a), end = doc.text.utf8.index(doc.text.startIndex, offsetBy: b)
    return String(doc.text[start..<end])
}

/// Nil inside a line whose units are not all one byte.
private func byte(at offset: Int, in doc: Doc) -> Int? {
    guard offset >= 0, offset <= doc.length else { return nil }
    var low = 0, high = doc.lines.count
    while low < high {
        let middle = (low + high) / 2
        if doc.lines[middle].from <= offset { low = middle + 1 } else { high = middle }
    }
    let line = doc.lines[low - 1], bytes = line.text.utf8.count
    if offset == line.to { return line.byte + bytes }
    return offset == line.from || bytes == line.to - line.from ? line.byte + offset - line.from : nil
}

/// Byte for byte: two spellings of one accent are equal as strings.
private func isSame(_ a: String, _ b: String) -> Bool {
    a.utf8.count == b.utf8.count && sharedBytes(a, b) == a.utf8.count
}

/// How many bytes two texts start with that are the same.
func sharedBytes(_ a: String, _ b: String) -> Int {
    var a = a, b = b
    return a.withUTF8 { a in
        b.withUTF8 { b in
            let count = min(a.count, b.count), block = 1024
            guard count > 0, let x = a.baseAddress, let y = b.baseAddress else { return 0 }
            var i = 0
            while i + block <= count, memcmp(x + i, y + i, block) == 0 { i += block }
            while i < count, x[i] == y[i] { i += 1 }
            return i
        }
    }
}

func readDoc(_ text: String) -> Doc { readDoc(text, after: 0, of: nil)! }

/// Reads `text`, taking its first `keep` workouts from `known`, whose text is the same up to the date line after them.
/// Nil when that date line is gone, or when what comes after changes how a workout before it reads: which line names a
/// workout and which exercise names are really day types go by the day types the whole log has at least twice.
private func readDoc(_ text: String, after keep: Int, of known: Doc?) -> Doc? {
    let known = keep > 0 ? known : nil
    let start = known?.entries[keep].dateLine
    var lines = known.map { Array($0.lines[..<(start!.n - 1)]) } ?? []
    let first = lines.count
    var norms: [String] = []
    var from = start?.from ?? 0
    var byte = start?.byte ?? 0
    let rest = byte == 0 ? text : String(text[text.utf8.index(text.startIndex, offsetBy: byte)...])
    for (i, raw) in rest.jsSplit("\n").enumerated() {
        let length = raw.jsLength
        lines.append(Line(n: first + i + 1, from: from, to: from + length, byte: byte, text: raw))
        norms.append(normMemo.value(raw) { normalizeDashes(raw) })
        from += length + 1
        byte += raw.utf8.count + 1
    }

    var year = known?.year
    var shapes: [Int: ExerciseShape] = [:]
    for i in first..<lines.count {
        let line = lines[i]
        let norm = norms[i - first]
        if norm.unicodeScalars.allSatisfy({ isJSSpace($0.value) }) {
            line.kind = .blank
            continue
        }
        let date = dateMemo.value(norm) { parseDate(norm) }
        if i == 0 && date == nil, let y = P.headerYear.exec(norm), let value = Int(y[1] ?? "") {
            line.kind = .header
            year = value
            continue
        }
        if let date {
            line.kind = .date
            line.month = date.month
            line.day = date.day
            line.year = date.year
            // "#2" marks a later workout on the same date. It is not a day name, and lines without it stay session 1.
            let split = splitSessionMarker(date.rest)
            line.rest = split.rest
            line.session = split.session
            continue
        }
        if mightStartWithSuperset(norm), P.superset.test(norm) {
            line.kind = .superset
            continue
        }
        if let notDone = NotDone.read(line.text) {
            // Stays a note: nothing that counts exercises may see it.
            line.notDone = notDone
            continue
        }
        if let cardio = CardioEntry.read(norm) {
            line.kind = .cardio
            line.cardio = cardio
            line.name = cardio.name
            if let sport = cardio.sport { learnSport(sport) }
            continue
        }
        if let shape = exerciseMemo.value(norm, { findExercise(norm) }) {
            line.kind = .exercise
            shapes[i] = shape
        }
    }
    if known != nil, lines[first].kind != .date { return nil }

    var entries = known.map { Array($0.entries[..<keep]) } ?? []
    for i in first..<lines.count where lines[i].kind == .date {
        let line = lines[i]
        let entry = Entry(index: entries.count, dateLine: line, month: line.month!, day: line.day!)
        var j = i + 1
        while j < lines.count && lines[j].kind != .date {
            entry.lines.append(lines[j])
            j += 1
        }
        entries.append(entry)
    }
    let read = entries[keep...]

    func candidatesOf(_ entry: Entry) -> [Line] {
        var out: [Line] = []
        for l in entry.lines.dropFirst() {
            if l.kind == .exercise || l.kind == .superset || l.notDone != nil { break }
            if l.kind == .note && out.count < 3 { out.append(l) }
        }
        return out
    }
    let provisional: [String?] = read.map { e in
        if let rest = e.dateLine.rest, !rest.isEmpty { return normalizeDay(rest).key }
        guard let first = candidatesOf(e).first(where: { $0.n == e.dateLine.n + 1 }) else { return nil }
        return normalizeDay(first.text).key
    }
    /// The counts of `old` with the keys of the workouts read again exchanged for `new`; nil when a key reaches two or
    /// falls below it, which the workouts before have to be read again for.
    func recount(_ old: [String: Int]?, _ gone: [String?], _ new: [String?]) -> [String: Int]? {
        var counts = old ?? [:]
        for case let k? in gone { counts[k] = counts[k] == 1 ? nil : counts[k]! - 1 }
        for case let k? in new { counts[k, default: 0] += 1 }
        guard let old else { return counts }
        for case let k? in gone + new where (old[k, default: 0] >= 2) != (counts[k, default: 0] >= 2) { return nil }
        return counts
    }
    let before = known?.reading
    guard let counts = recount(before?.provisionalCounts, before.map { Array($0.provisional[keep...]) } ?? [], provisional) else {
        return nil
    }

    for e in read {
        var dayLine: Line?
        var dayText = ""
        if let rest = e.dateLine.rest, !rest.isEmpty {
            dayLine = e.dateLine
            dayText = rest
        } else {
            let cands = candidatesOf(e)
            let first = cands.first(where: { $0.n == e.dateLine.n + 1 })
            func keyOf(_ l: Line) -> String? { normalizeDay(l.text).key }
            let firstKey = first.flatMap(keyOf)
            if let first, let firstKey, counts[firstKey, default: 0] >= 2 {
                dayLine = first
            } else {
                dayLine = cands.first(where: { l in
                    guard let k = keyOf(l) else { return false }
                    return counts[k, default: 0] >= 2
                })
                if dayLine == nil, let first, firstKey != nil { dayLine = first }
            }
            if let dayLine {
                dayLine.kind = .day
                dayText = dayLine.text
            }
        }
        e.dayLine = dayLine
        if dayLine != nil {
            let d = normalizeDay(dayText)
            e.dayRaw = d.raw
            e.dayKey = d.key
        }
    }

    for i in first..<lines.count {
        let line = lines[i]
        guard let shape = shapes[i], line.kind == .exercise else { continue }
        let parsed = setsMemo.value(shape.sets) { parseSets(shape.sets) }
        line.sets = parsed.sets
        if let drops = lineDrops(line.text, count: parsed.sets.count) {
            for (n, own) in drops.enumerated() { line.sets?[n].drops = own }
        }
        line.shorthand = parsed.shorthand
        line.setsText = parsed.setsText
        for f in parsed.flags where !line.flags.contains(f) { line.flags.append(f) }
        if let name = shape.name {
            line.name = name
            continue
        }
        let prev = i > 0 ? lines[i - 1] : nil
        var name = ""
        if let prev, prev.kind == .exercise, let prevName = prev.name, !prevName.isEmpty {
            name = prevName
        } else if let prev, prev.kind == .note, prev.notDone == nil {
            name = nameFromNote(prev.text)
        }
        line.name = name
        if !name.isEmpty { line.inherited = true } else { line.flags.append(.noName) }
    }

    guard let dayCounts = recount(before?.dayCounts, known.map { $0.entries[keep...].map(\.dayKey) } ?? [],
                                  read.map(\.dayKey)) else { return nil }
    for l in lines[first...] {
        guard l.kind == .exercise, !l.inherited, let name = l.name, !name.isEmpty else { continue }
        let key = name.lowercased().collapsingJSSpaces()
        if dayCounts[key, default: 0] >= 2 { l.flags.append(.dayAsName) }
        if let last = name.utf16.last, (0x30...0x39).contains(last) { l.flags.append(.missingDash) }
    }

    var latest = before.map { Array($0.latest[..<keep]) } ?? []
    var max = latest.last
    for l in lines[first...] where l.kind == .date {
        let month = l.month!
        let ordinal = month * 31 + l.day!
        if let current = max {
            if ordinal >= current.ordinal {
                max = (ordinal, month)
            } else if current.month - month >= 6 {
                max = (ordinal, month)
            } else {
                l.flags.append(.dateBackwards)
            }
        } else {
            max = (ordinal, month)
        }
        latest.append(max!)
        if let ly = l.year, let year, ly % 100 != year % 100 { l.flags.append(.wrongYear) }
    }

    var flags: [LintFlag] = []
    for l in lines[first...] {
        for code in l.flags { flags.append(LintFlag(line: l.n, code: code, message: code.message)) }
    }
    flags = (known?.flags.prefix { $0.line <= first } ?? [])
        + flags.stableSorted { a, b in a.line != b.line ? a.line < b.line : a.code < b.code }

    for l in lines[first...] { l.settle() }
    for e in read { e.settle() }
    let reading = Reading(provisional: (before.map { Array($0.provisional[..<keep]) } ?? []) + provisional,
                          provisionalCounts: counts, dayCounts: dayCounts, latest: latest)
    return Doc(text: text, lines: lines, entries: entries, year: year, flags: flags,
               cache: known.map { DocCache(from: $0.cache, sharing: keep) } ?? DocCache(), reading: reading)
}

// MARK: - Notes in exercise lines

/// The notes written in brackets on an exercise line. The parser already ignores bracketed text on an exercise
/// line, so notes never change the name or the sets: `Bench (felt heavy)-290-3 (paused)/270-5/` is Bench, two
/// sets, with "felt heavy" on the exercise and "paused" on set 1.
public struct LineNotes: Equatable, Sendable {
    /// Brackets in the name, or standing on their own between or after the sets.
    public var exercise: [String] = []
    /// One per entry of `Line.sets`, in order: the brackets written inside that set, joined with "; ".
    public var sets: [String?] = []

    public init(exercise: [String] = [], sets: [String?] = []) {
        self.exercise = exercise
        self.sets = sets
    }
}

/// The notes on an exercise line, read the same way `findExercise` and `parseSets` read its name and sets, so
/// `sets` lines up with `Line.sets`. Nil when the line is not an exercise.
public func lineNotes(_ raw: String) -> LineNotes? {
    let trimmed = normalizeDashes(raw).jsTrimEnd()
    var found: [String] = []
    var p = trimmed
    if trimmed.utf16.contains(0x28) {
        p = P.paren.replace(trimmed, all: true) { m in
            let whole = m[0] ?? "()"
            found.append(whole.jsSlice(1, -1).jsTrim())
            return mark
        }
    }
    if p.hasSuffixUnit(0x3A) { p = p.jsSlice(0, -1) + "/" }
    var next = 0
    /// The notes of the marks in `s`, in order.
    func take(_ s: String) -> [String] {
        let n = s.utf16.filter { $0 == markUnit }.count
        defer { next += n }
        return Array(found[min(next, found.count)..<min(next + n, found.count)])
    }

    var notes = LineNotes()
    let stripped = removingMarks(p).jsTrim()
    var setsPart: String
    if mightBeNameless(stripped), P.nameless.test(stripped) {
        setsPart = p
    } else {
        let units = Array(p.utf16)
        var cut: Int?
        for i in stride(from: 1, to: units.count, by: 1) {
            if units[i] != dash && units[i] != markUnit { continue }
            let name = removingMarks(String(decoding: units[0..<i], as: UTF16.self)).jsTrim()
            if name.isEmpty { continue }
            if beginsSets(String(decoding: units[(i + 1)...], as: UTF16.self)) {
                cut = i
                break
            }
        }
        guard let cut else { return nil }
        notes.exercise += take(String(decoding: units[0...cut], as: UTF16.self))
        setsPart = String(decoding: units[(cut + 1)...], as: UTF16.self)
    }

    let parsed = parseSets(removingMarks(setsPart))
    let shorthand = parsed.shorthand != nil
    for seg in setsPart.jsSplit("/") {
        let own = take(seg)
        let body = removingMarks(seg).jsTrim()
        if body.isEmpty || body == "-" || shorthand {
            notes.exercise += own
        } else {
            notes.sets.append(own.isEmpty ? nil : own.joined(separator: "; "))
        }
    }
    notes.exercise = notes.exercise.filter { !$0.isEmpty }
    // Keep the two lists in step with what the parser made of the sets, whatever happened above.
    if notes.sets.count != parsed.sets.count {
        notes.exercise += notes.sets.compactMap { $0 }
        notes.sets = Array(repeating: nil, count: parsed.sets.count)
    }
    return notes
}

/// A note as it is typed, which the log keeps on one line: Return ends it, and lines that are pasted become one. Nil: nothing
/// to do.
public func noteTyped(from old: String, to new: String) -> (text: String, done: Bool)? {
    guard new.contains(where: \.isNewline) else { return nil }
    if new.count == old.count + 1, new.filter({ !$0.isNewline }) == old { return (old, true) }
    return (new.split(whereSeparator: \.isNewline).joined(separator: " "), false)
}

/// Text safe to write inside brackets on a line: one line, no brackets or slashes, single spaces.
public func cleanNote(_ raw: String) -> String {
    var s = ""
    for ch in raw {
        switch ch {
        case "(": s.append("[")
        case ")": s.append("]")
        case "/": s.append(" ")
        default: s.append(ch.isNewline ? " " : ch)
        }
    }
    s = s.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    // "(warm-up)" in brackets marks a whole line as warm-ups, so a note that says just that gets a period.
    return ["warm-up", "warmup", "warm up"].contains(s.lowercased()) ? s + "." : s
}
