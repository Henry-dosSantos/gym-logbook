import Foundation

// The import review: every line of an imported log that could not be fully read, with a proposed fix. Nothing is
// applied here. The app shows each line, lets the user edit it or take the fix, and only the lines the user
// approved change (see `applyLineEdits`). Lines left alone are imported exactly as written.

/// One flagged line of an imported log and what Dossier would change it to.
public struct ImportFix: Equatable, Sendable, Identifiable {
    public var id: Int { line }
    /// 1-based line number in the imported text.
    public let line: Int
    /// The line exactly as written.
    public let original: String
    /// What is wrong with it, in plain words, one per problem.
    public let problems: [String]
    /// The proposed line, or nil when there is no confident fix (the user can still type one).
    public let suggestion: String?
    /// What the fix does, in a few words ("Removed the stray dash"), or why the line is fine as it is.
    public let note: String?
    /// The line already imports correctly as written (a year that differs from the header): shown, nothing to fix.
    public var informational: Bool { problems == [LintCode.wrongYear.message] }

    public init(line: Int, original: String, problems: [String], suggestion: String?, note: String?) {
        self.line = line
        self.original = original
        self.problems = problems
        self.suggestion = suggestion
        self.note = note
    }
}

/// "Date is in the future": a date past today, usually a mistyped year (8/1/35 for 8/1/25).
public let futureDateMessage = "Date is in the future"

/// Every line of `text` that needs a look, in order, with a proposed fix where there is a confident one.
/// Beyond the parser's own flags, a date after today is flagged, and a date the parser calls backwards is not when
/// the years written on the lines put it in order.
public func importReview(_ text: String, now: Date = Date(), calendar: Calendar = .current) -> [ImportFix] {
    let doc = parseDoc(text)
    let checked = Checked(doc, now, calendar)
    var out: [ImportFix] = []
    for line in doc.lines {
        let problems = checked.problems(line)
        if problems.isEmpty { continue }
        let (suggestion, note) = proposeFix(doc, line, problems, checked)
        out.append(ImportFix(line: line.n, original: line.text, problems: problems.map(\.message),
                             suggestion: suggestion, note: note))
    }
    return out
}

/// The problems left on line `line` of `text` once it reads `replacement`: empty when the line now reads cleanly.
/// For checking an edit as it is typed; the rest of `text` is read as it stands. "Year differs from header" is
/// not counted: it is only a note, since the year written on the line is the one used.
public func reviewProblems(_ text: String, line: Int, replacement: String, now: Date = Date(),
                           calendar: Calendar = .current) -> [String] {
    let edited = applyLineEdits(text, [line: replacement])
    let doc = parseDoc(edited)
    guard line >= 1, line <= doc.lines.count else { return [] }
    return Checked(doc, now, calendar).problems(doc.lines[line - 1]).filter { $0 != .lint(.wrongYear) }.map(\.message)
}

/// `text` with the given lines (1-based) replaced. A replacement is one line: any line break in it becomes a
/// space. Every other line, and every line ending, stays exactly as it was.
public func applyLineEdits(_ text: String, _ edits: [Int: String]) -> String {
    guard !edits.isEmpty else { return text }
    var lines = text.components(separatedBy: "\n")
    for (n, replacement) in edits where n >= 1 && n <= lines.count {
        lines[n - 1] = replacement.replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "\r", with: " ")
    }
    return lines.joined(separator: "\n")
}

// MARK: - Checks

private enum Problem: Equatable {
    case lint(LintCode)
    case future

    var message: String {
        switch self {
        case let .lint(code): return code.message
        case .future: return futureDateMessage
        }
    }
}

/// The dates of a doc, worked out once, for the checks that look across lines.
private struct Checked {
    let doc: Doc
    let today: Date
    let calendar: Calendar
    /// Entry date by the line number of its date line.
    var dates: [Int: Date] = [:]
    /// The entry before each date line, by line number.
    var previous: [Int: Entry] = [:]

    init(_ doc: Doc, _ now: Date, _ calendar: Calendar) {
        self.doc = doc
        self.calendar = calendar
        today = calendar.startOfDay(for: now)
        let all = entryDates(doc, now, calendar: calendar)
        for (i, (entry, date)) in zip(doc.entries, all).enumerated() {
            dates[entry.dateLine.n] = date
            if i > 0 { previous[entry.dateLine.n] = doc.entries[i - 1] }
        }
    }

    func problems(_ line: Line) -> [Problem] {
        var out: [Problem] = []
        for code in line.flags {
            if code == .dateBackwards, inOrderByYear(line) { continue }
            let p = Problem.lint(code)
            if !out.contains(p) { out.append(p) }
        }
        if line.kind == .date, let date = dates[line.n], date > today { out.append(.future) }
        return out
    }

    /// Both this date line and the one before it carry a year, and in full they are in order: "12/30/24" then
    /// "1/2/25" is not backwards, whatever the months say.
    func inOrderByYear(_ line: Line) -> Bool {
        guard line.year != nil, let before = previous[line.n], before.dateLine.year != nil,
              let a = dates[before.dateLine.n], let b = dates[line.n] else { return false }
        return a <= b
    }

    func date(of entry: Entry) -> Date? { dates[entry.dateLine.n] }
}

// MARK: - Fixes

private let strayDash = Re(#"/\s*-\s*(?=[0-9]|max\b|fail)"#, "i")
private let oddSeparator = Re(#"([0-9])\s*[~=_+*]\s*(?=[0-9]|fail)"#, "i")
private let yearOnDate = Re(#"^(\s*[0-9]{1,2}/[0-9]{1,2}/)([0-9]{2,4})"#)

private func proposeFix(_ doc: Doc, _ line: Line, _ problems: [Problem], _ checked: Checked) -> (String?, String?) {
    if problems.contains(.future) {
        guard let fixed = futureFix(line, checked) else { return (nil, "Type the right year") }
        return (fixed.text, "Year \(fixed.year), after the workout before it")
    }
    guard case let .lint(code)? = problems.first else { return (nil, nil) }
    switch code {
    case .wrongYear:
        // The year written on a date line is the one used, so the line already imports as written.
        return (nil, "The year on this line is the one used")
    case .badSet:
        let fixed = strayDash.replace(line.text, all: true, with: "/")
        if fixed != line.text { return (fixed, "Removed the stray dash") }
    case .badNumber:
        let fixed = oddSeparator.replace(line.text, all: true) { g in (g[1] ?? "") + "-" }
        if fixed != line.text { return (fixed, "Typo between weight and reps is now a dash") }
    case .missingDash:
        if let fixed = suggestFix(doc, line) {
            // "Chest flies:40-8/" reads best as "Chest flies-40-8/", not "Chest flies:-40-8/".
            let tidy = fixed.replacingOccurrences(of: ":-", with: "-").replacingOccurrences(of: ": -", with: "-")
            return (tidy, "Added the dash between name and weight")
        }
    case .dateBackwards:
        if let fixed = suggestFix(doc, line) { return (fixed, "Month that keeps the dates in order") }
    case .noName:
        if let fixed = suggestFix(doc, line) { return (fixed, "Name from the exercise with the closest weight") }
    case .dayAsName:
        if let fixed = suggestFix(doc, line) { return (fixed, "Name from the exercise with the closest weight") }
    }
    if let fixed = suggestFix(doc, line), fixed != line.text { return (fixed, nil) }
    return (nil, nil)
}

/// A future date with a written year, moved to the first year that puts it after the workout before it and not
/// past today. Nil when the line has no year of its own or no such year exists.
private func futureFix(_ line: Line, _ checked: Checked) -> (text: String, year: Int)? {
    guard line.year != nil, let month = line.month, let day = line.day,
          let m = yearOnDate.exec(line.text), let head = m[1], let written = m[2] else { return nil }
    let floor = checked.previous[line.n].flatMap(checked.date(of:))
    let start = floor.map { checked.calendar.component(.year, from: $0) }
        ?? checked.calendar.component(.year, from: checked.today)
    for year in [start, start + 1] {
        guard let date = checked.calendar.date(from: DateComponents(year: year, month: month, day: day)),
              date <= checked.today, floor.map({ date >= $0 }) ?? true else { continue }
        let yearText = written.count == 4 ? String(year) : String(format: "%02d", year % 100)
        let rest = String(line.text.dropFirst(head.count + written.count))
        return (head + yearText + rest, year)
    }
    return nil
}
