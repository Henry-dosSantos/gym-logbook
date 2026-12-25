import Foundation

// Small helpers that give Swift strings and regular expressions the JavaScript semantics the web core relies on.
// Offsets and lengths are in UTF-16 code units, as in JavaScript and as in UITextView's NSRange, so a cursor
// position from the text view can be passed to `suggest` unchanged.

/// A regular expression with JavaScript's semantics for the patterns used in this package.
/// Patterns write digits as [0-9] because ICU's \d also matches non-ASCII digits and JavaScript's does not.
struct Re: @unchecked Sendable {
    let regex: NSRegularExpression

    init(_ pattern: String, _ flags: String = "") {
        // Only "\n" ends a line, so "$" means the end of the input for single-line text, as in JavaScript.
        var options: NSRegularExpression.Options = [.useUnixLineSeparators]
        if flags.contains("i") { options.insert(.caseInsensitive) }
        do {
            regex = try NSRegularExpression(pattern: pattern, options: options)
        } catch {
            preconditionFailure("Bad pattern \(pattern): \(error)")
        }
    }

    func test(_ s: String) -> Bool {
        regex.firstMatch(in: s, range: NSRange(location: 0, length: s.utf16.count)) != nil
    }

    /// The whole match and its groups (nil for a group that took no part), like RegExp.prototype.exec.
    func exec(_ s: String) -> [String?]? {
        let source = s.asNSString
        guard let m = regex.firstMatch(in: s, range: NSRange(location: 0, length: source.length)) else { return nil }
        return Re.groups(m, source)
    }

    /// Replaces the first match (or every match with `all`) with what `transform` returns for its groups.
    func replace(_ s: String, all: Bool = false, _ transform: ([String?]) -> String) -> String {
        let source = s.asNSString
        let range = NSRange(location: 0, length: source.length)
        let matches: [NSTextCheckingResult]
        if all {
            matches = regex.matches(in: s, range: range)
        } else if let m = regex.firstMatch(in: s, range: range) {
            matches = [m]
        } else {
            matches = []
        }
        if matches.isEmpty { return s }
        var out = ""
        var cursor = 0
        for m in matches {
            out += source.substring(with: NSRange(location: cursor, length: m.range.location - cursor))
            out += transform(Re.groups(m, source))
            cursor = m.range.location + m.range.length
        }
        out += source.substring(from: cursor)
        return out
    }

    func replace(_ s: String, all: Bool = false, with literal: String) -> String {
        replace(s, all: all) { _ in literal }
    }

    private static func groups(_ m: NSTextCheckingResult, _ source: NSString) -> [String?] {
        (0..<m.numberOfRanges).map { i in
            let r = m.range(at: i)
            return r.location == NSNotFound ? nil : source.substring(with: r)
        }
    }
}

/// JavaScript's \s and String.prototype.trim set: WhiteSpace and LineTerminator.
@inline(__always)
func isJSSpace(_ v: UInt32) -> Bool {
    switch v {
    case 0x09...0x0D, 0x20, 0xA0, 0x1680, 0x2000...0x200A, 0x2028, 0x2029, 0x202F, 0x205F, 0x3000, 0xFEFF:
        return true
    default:
        return false
    }
}

extension String {
    /// This text for Foundation, every UTF-16 unit in its place. On Apple's systems `NSString(string:)` leaves out a
    /// byte order mark at the start (pasted text can have one), and a slice to the end then reached past it and crashed.
    var asNSString: NSString {
        let made = NSString(string: self)
        guard made.length != utf16.count else { return made }
        let units = Array(utf16)
        return NSString(characters: units, length: units.count)
    }

    /// Length in UTF-16 code units, like String.prototype.length.
    var jsLength: Int { utf16.count }

    /// String.prototype.slice: UTF-16 offsets, negative counts from the end, out of range clamps.
    func jsSlice(_ start: Int, _ end: Int? = nil) -> String {
        let len = utf16.count
        func clamp(_ i: Int) -> Int { i < 0 ? Swift.max(0, len + i) : Swift.min(i, len) }
        let a = clamp(start)
        let b = clamp(end ?? len)
        guard a < b else { return "" }
        // Whole characters are cut from the text itself: through Foundation the log was copied twice for every edit.
        let from = utf16.index(startIndex, offsetBy: a), to = utf16.index(from, offsetBy: b - a)
        if from.samePosition(in: unicodeScalars) != nil, to.samePosition(in: unicodeScalars) != nil {
            return String(self[from..<to])
        }
        return asNSString.substring(with: NSRange(location: a, length: b - a))
    }

    func jsIndexOf(_ needle: String) -> Int {
        if needle.isEmpty { return 0 }
        let r = asNSString.range(of: needle, options: .literal)
        return r.location == NSNotFound ? -1 : r.location
    }

    func jsLastIndexOf(_ needle: String) -> Int {
        if needle.isEmpty { return jsLength }
        let r = asNSString.range(of: needle, options: [.literal, .backwards])
        return r.location == NSNotFound ? -1 : r.location
    }

    /// String.prototype.startsWith, compared code unit by code unit.
    func jsStartsWith(_ prefix: String) -> Bool { utf16.starts(with: prefix.utf16) }

    func jsIncludes(_ needle: String) -> Bool { jsIndexOf(needle) >= 0 }

    /// Trims by UTF-16 units (every JavaScript space is one unit) and returns self when there is nothing to trim,
    /// which is nearly always.
    func jsTrim() -> String {
        let u = utf16
        var a = u.startIndex
        var b = u.endIndex
        while a < b, isJSSpace(UInt32(u[a])) { a = u.index(after: a) }
        while b > a, isJSSpace(UInt32(u[u.index(before: b)])) { b = u.index(before: b) }
        if a == u.startIndex && b == u.endIndex { return self }
        return String(self[a..<b])
    }

    // The parser trims every line, set and token, and almost none have spaces to remove: return the string itself
    // then, rather than building a copy (this was most of the parse time on a long log).

    func jsTrimStart() -> String {
        let u = utf16
        var a = u.startIndex
        while a < u.endIndex, isJSSpace(UInt32(u[a])) { a = u.index(after: a) }
        return a == u.startIndex ? self : String(self[a...])
    }

    func jsTrimEnd() -> String {
        let u = utf16
        var b = u.endIndex
        while b > u.startIndex, isJSSpace(UInt32(u[u.index(before: b)])) { b = u.index(before: b) }
        return b == u.endIndex ? self : String(self[..<b])
    }

    /// /^\s/.test(s)
    var startsWithJSSpace: Bool {
        guard let first = unicodeScalars.first else { return false }
        return isJSSpace(first.value)
    }

    /// s.replace(/\s+/g, ' ')
    func collapsingJSSpaces() -> String {
        var out = String.UnicodeScalarView()
        var inSpace = false
        for u in unicodeScalars {
            if isJSSpace(u.value) {
                if !inSpace { out.append(" ") }
                inSpace = true
            } else {
                out.append(u)
                inSpace = false
            }
        }
        return String(out)
    }

    func removingAll(_ needle: String) -> String {
        replacingOccurrences(of: needle, with: "", options: .literal)
    }

    /// s.replace(/^-/, '')
    func droppingLeadingDash() -> String { hasPrefixUnit(0x2D) ? jsSlice(1) : self }

    func hasPrefixUnit(_ unit: UInt16) -> Bool { utf16.first == unit }
    func hasSuffixUnit(_ unit: UInt16) -> Bool { utf16.last == unit }

    /// String.prototype.split on a one-unit ASCII separator. Splits on UTF-16 units, so a "\n" inside "\r\n"
    /// counts (Swift treats "\r\n" as one Character, which Character-based splitting would not break).
    func jsSplit(_ separator: Character) -> [String] {
        let sep = separator.utf8.first!
        let u = utf8
        var parts: [String] = []
        var start = u.startIndex
        var i = start
        while i < u.endIndex {
            if u[i] == sep {
                parts.append(String(self[start..<i]))
                start = u.index(after: i)
                i = start
            } else {
                i = u.index(after: i)
            }
        }
        parts.append(String(self[start..<u.endIndex]))
        return parts
    }

    /// Runs of characters that pass `keep`, like s.split(/[^...]+/).filter(Boolean) for ASCII classes.
    func asciiWords(_ keep: (UInt16) -> Bool) -> [String] {
        var words: [String] = []
        var current: [UInt16] = []
        for u in utf16 {
            if keep(u) {
                current.append(u)
            } else if !current.isEmpty {
                words.append(String(decoding: current, as: UTF16.self))
                current.removeAll()
            }
        }
        if !current.isEmpty { words.append(String(decoding: current, as: UTF16.self)) }
        return words
    }
}

/// String(n) for a JavaScript number: 305 prints as "305", 302.5 as "302.5".
public func jsNumber(_ d: Double) -> String {
    if d.isNaN { return "NaN" }
    if d.isInfinite { return d < 0 ? "-Infinity" : "Infinity" }
    if d == d.rounded(.towardZero) && Swift.abs(d) < 1e15 { return String(Int64(d)) }
    return "\(d)"
}

/// Math.round: halves round up (towards +infinity), unlike Swift's .rounded().
func jsRound(_ d: Double) -> Double { (d + 0.5).rounded(.down) }

/// A sort that keeps equal elements in their original order, like Array.prototype.sort.
extension Array {
    public func stableSorted(by areInIncreasingOrder: (Element, Element) -> Bool) -> [Element] {
        enumerated()
            .sorted { a, b in
                if areInIncreasingOrder(a.element, b.element) { return true }
                if areInIncreasingOrder(b.element, a.element) { return false }
                return a.offset < b.offset
            }
            .map(\.element)
    }
}

extension Calendar {
    /// The calendar the log is written in. Dates in the log are Gregorian ("12/2/26") whatever calendar the iPhone is
    /// set to: with a Buddhist, Japanese or Islamic one, a workout was written in that calendar's years and months and
    /// never found again as today's. Time zone, language and first weekday stay the phone's.
    public static var log: Calendar { log(on: .current) }

    static func log(on phone: Calendar) -> Calendar {
        guard phone.identifier != .gregorian else { return phone }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = phone.timeZone
        calendar.locale = phone.locale
        calendar.firstWeekday = phone.firstWeekday
        return calendar
    }

    /// Month (1-12) and day of `date`, like getMonth() + 1 and getDate() in local time.
    func monthDay(_ date: Date) -> (month: Int, day: Int) {
        let c = dateComponents([.month, .day], from: date)
        return (c.month ?? 0, c.day ?? 0)
    }
}
