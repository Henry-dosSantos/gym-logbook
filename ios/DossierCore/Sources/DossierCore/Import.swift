import Foundation

// Bringing a plain-text log in from elsewhere (the web app, a notes file): turning the bytes or the pasted text
// into the log's own text, and a short summary to show before it replaces anything. No UIKit.

/// What a log text holds, for the preview before importing.
public struct LogSummary: Equatable, Sendable {
    public let workouts: Int
    /// The oldest and newest workout dates; nil without workouts.
    public let first: Date?
    public let last: Date?
    /// Distinct exercises with at least one usable session.
    public let exercises: Int
    /// The names of the three most-done exercises, most first.
    public let top: [String]

    public init(workouts: Int, first: Date?, last: Date?, exercises: Int, top: [String]) {
        self.workouts = workouts
        self.first = first
        self.last = last
        self.exercises = exercises
        self.top = top
    }
}

/// Counts, date range and most-done exercises of `text`. The log has no years, so they are worked out from `now`
/// (see `entryDates`).
public func summarize(_ text: String, _ now: Date, calendar: Calendar = .current) -> LogSummary {
    let doc = parseDoc(text)
    let dates = entryDates(doc, now, calendar: calendar)
    let list = exerciseList(doc, defaultSettings.aliases)
    return LogSummary(workouts: doc.entries.count, first: dates.min(), last: dates.max(), exercises: list.count,
                      top: list.prefix(3).map(\.name))
}

/// A line of an imported log that could not be fully read. Nothing is dropped: the line stays in the log exactly as
/// written, it just does not count toward stats until it is fixed.
public struct ImportIssue: Equatable, Sendable {
    /// 1-based line number in the imported text.
    public let line: Int
    /// The line as written, trimmed.
    public let text: String
    /// What is wrong with it, one per problem, in plain words.
    public let problems: [String]

    public init(line: Int, text: String, problems: [String]) {
        self.line = line
        self.text = text
        self.problems = problems
    }
}

/// Every line of `text` the parser flagged, one issue per line, in order. Used by the import preview to say up front
/// what could not be read instead of importing it silently.
public func importIssues(_ text: String) -> [ImportIssue] {
    let doc = parseDoc(text)
    var order: [Int] = []
    var byLine: [Int: [String]] = [:]
    for flag in doc.flags {
        if byLine[flag.line] == nil { order.append(flag.line) }
        if byLine[flag.line]?.contains(flag.message) != true { byLine[flag.line, default: []].append(flag.message) }
    }
    return order.compactMap { n in
        guard n >= 1, n <= doc.lines.count else { return nil }
        return ImportIssue(line: n, text: doc.lines[n - 1].text.trimmingCharacters(in: .whitespaces),
                           problems: byLine[n] ?? [])
    }
}

/// Line endings as "\n", and no byte order mark at the start.
public func normalizeImportedText(_ text: String) -> String {
    var s = text
    if s.unicodeScalars.first == "\u{FEFF}" { s.unicodeScalars.removeFirst() }
    return s.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
}

/// The text of a file's bytes: UTF-8, else UTF-16 (with a byte order mark, or when the zero bytes of ASCII text in
/// UTF-16 give it away), else ISO Latin 1, which accepts any bytes. A byte order mark is dropped and "\r\n" and
/// "\r" become "\n". Nil only when the bytes claim to be UTF-16 and are not.
public func cleanImportedText(_ data: Data) -> String? {
    if data.isEmpty { return "" }
    let b = [UInt8](data.prefix(4))
    let decoded: String?
    if b.starts(with: [0xFF, 0xFE]) || b.starts(with: [0xFE, 0xFF]) {
        decoded = String(data: data, encoding: .utf16)
    } else if let guess = utf16Guess(data) {
        // Checked before UTF-8: the zero bytes of UTF-16 text are valid UTF-8.
        decoded = String(data: data, encoding: guess)
    } else if let utf8 = String(data: data, encoding: .utf8) {
        decoded = utf8
    } else {
        decoded = String(data: data, encoding: .isoLatin1)
    }
    return decoded.map(normalizeImportedText)
}

/// UTF-16 without a byte order mark: mostly ASCII text has a zero in every other byte.
private func utf16Guess(_ data: Data) -> String.Encoding? {
    let bytes = [UInt8](data.prefix(512))
    guard bytes.count >= 4 else { return nil }
    var even = 0
    var odd = 0
    for (i, byte) in bytes.enumerated() where byte == 0 { if i % 2 == 0 { even += 1 } else { odd += 1 } }
    let pairs = bytes.count / 2
    if odd * 4 >= pairs, even == 0 { return .utf16LittleEndian }
    if even * 4 >= pairs, odd == 0 { return .utf16BigEndian }
    return nil
}

// MARK: - CSV from other apps

/// A workout history exported as CSV by another app (Strong, Hevy, or any file with the same kind of columns),
/// turned into the Dossier log's own text.
public struct CSVImport: Equatable, Sendable {
    /// The log text, oldest workout first, every date written with its year ("1/15/26").
    public let log: String
    /// "kg" or "lb": from the weight column's name when it has one, else the `units` that were passed in.
    public let units: String
    public let workouts: Int
    /// Rows left out because their date could not be read. Warm-up sets and rows with no exercise, or neither
    /// weight nor reps, are left out too, but they are not mistakes, so they are not counted.
    public let skippedRows: Int
    /// "Strong", "Hevy" or "CSV".
    public let source: String

    public init(log: String, units: String, workouts: Int, skippedRows: Int, source: String) {
        self.log = log
        self.units = units
        self.workouts = workouts
        self.skippedRows = skippedRows
        self.source = source
    }
}

private let csvDateAliases = ["date", "start_time", "start time", "workout date"]
private let csvWorkoutAliases = ["workout name", "title", "workout", "routine"]
private let csvExerciseAliases = ["exercise name", "exercise_title", "exercise"]
private let csvWeightAliases = ["weight", "weight_lbs", "weight (lbs)", "weight_lb", "weight (lb)", "weight_kg",
                                "weight (kg)"]
private let csvRepsAliases = ["reps"]
private let csvOrderAliases = ["set order", "set_index", "set"]
private let csvTypeAliases = ["set_type", "set type"]
private let csvNotesAliases = ["workout notes", "description", "workout_notes"]
private let csvWarmups: Set<String> = ["warmup", "warm up", "warm-up", "w"]

private let isoDate = Re(#"^([0-9]{4})-([0-9]{2})-([0-9]{2})(?:[ T]([0-9]{1,2}):([0-9]{2})(?::[0-9]{2}(?:\.[0-9]+)?)?\s*(?:Z|[+-][0-9]{2}:?[0-9]{2})?)?$"#)
private let dayFirstDate = Re(#"^([0-9]{1,2}) ([A-Za-z]{3,9}),? ([0-9]{4})(?:,? ([0-9]{1,2}):([0-9]{2}))?$"#)
private let monthFirstDate = Re(#"^([A-Za-z]{3,9}) ([0-9]{1,2}),? ([0-9]{4})(?:,? ([0-9]{1,2}):([0-9]{2})\s*([AaPp][Mm]))?$"#)
private let slashDate = Re(#"^([0-9]{1,2})/([0-9]{1,2})/([0-9]{4})(?:[ T,]+([0-9]{1,2}):([0-9]{2}))?$"#)
private let parenthetical = Re(#"\([^)]*\)"#)

private let monthNumbers: [String: Int] = [
    "jan": 1, "feb": 2, "mar": 3, "apr": 4, "may": 5, "jun": 6, "jul": 7, "aug": 8, "sep": 9, "oct": 10,
    "nov": 11, "dec": 12,
]

private struct CSVDate {
    let year: Int
    let month: Int
    let day: Int
    /// Minutes since midnight, 0 when the date has no time.
    let minutes: Int
}

private func validDay(_ year: Int, _ month: Int, _ day: Int) -> Bool {
    guard (1...12).contains(month), day >= 1, (1900...2200).contains(year) else { return false }
    let leap = (year % 4 == 0 && year % 100 != 0) || year % 400 == 0
    let length = [31, leap ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31][month - 1]
    return day <= length
}

/// The date formats of the apps, tried in order: `yyyy-MM-dd HH:mm:ss`, `yyyy-MM-dd HH:mm`, `yyyy-MM-dd`,
/// `d MMM yyyy, HH:mm`, `MMM d, yyyy, h:mm a`, `MM/dd/yyyy`, `dd/MM/yyyy`. Read by hand (no locale or time zone
/// can move the day), and an impossible day (Feb 30) is not a date.
private func csvDate(_ s: String) -> CSVDate? {
    func int(_ m: [String?], _ i: Int) -> Int? { m.indices.contains(i) ? m[i].flatMap { Int($0) } : nil }
    func make(_ y: Int?, _ mo: Int?, _ d: Int?, _ h: Int?, _ mi: Int?) -> CSVDate? {
        guard let y, let mo, let d, validDay(y, mo, d) else { return nil }
        let hour = h ?? 0
        let minute = mi ?? 0
        guard hour < 24, minute < 60 else { return nil }
        return CSVDate(year: y, month: mo, day: d, minutes: hour * 60 + minute)
    }
    let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
    if let m = isoDate.exec(t) { return make(int(m, 1), int(m, 2), int(m, 3), int(m, 4), int(m, 5)) }
    if let m = dayFirstDate.exec(t) {
        let month = (m[2] ?? "").lowercased().prefix(3)
        return make(int(m, 3), monthNumbers[String(month)], int(m, 1), int(m, 4), int(m, 5))
    }
    if let m = monthFirstDate.exec(t) {
        let month = (m[1] ?? "").lowercased().prefix(3)
        var hour = int(m, 4)
        if let h = hour, let mark = m[6]?.lowercased() {
            guard (1...12).contains(h) else { return nil }
            hour = h % 12 + (mark == "pm" ? 12 : 0)
        }
        return make(int(m, 3), monthNumbers[String(month)], int(m, 2), hour, int(m, 5))
    }
    if let m = slashDate.exec(t) {
        // Month first (US); a first number above 12 can only be the day.
        if let date = make(int(m, 3), int(m, 1), int(m, 2), int(m, 4), int(m, 5)) { return date }
        return make(int(m, 3), int(m, 2), int(m, 1), int(m, 4), int(m, 5))
    }
    return nil
}

/// The rows of CSV text: quoted fields with the delimiter, newlines or doubled quotes inside, "\n", "\r\n" or "\r"
/// between rows. A quote only opens a field when it is the field's first character.
private func csvRows(_ text: String, delimiter: Unicode.Scalar) -> [[String]] {
    let scalars = Array(text.unicodeScalars)
    var rows: [[String]] = []
    var row: [String] = []
    var field = ""
    var quoted = false
    var i = 0
    while i < scalars.count {
        let c = scalars[i]
        if quoted {
            if c == "\"" {
                if i + 1 < scalars.count, scalars[i + 1] == "\"" {
                    field.unicodeScalars.append(c)
                    i += 1
                } else {
                    quoted = false
                }
            } else {
                field.unicodeScalars.append(c)
            }
        } else if c == "\"" && field.isEmpty {
            quoted = true
        } else if c == delimiter {
            row.append(field)
            field = ""
        } else if c == "\n" || c == "\r" {
            if c == "\r", i + 1 < scalars.count, scalars[i + 1] == "\n" { i += 1 }
            row.append(field)
            rows.append(row)
            row = []
            field = ""
        } else {
            field.unicodeScalars.append(c)
        }
        i += 1
    }
    if !field.isEmpty || !row.isEmpty {
        row.append(field)
        rows.append(row)
    }
    return rows
}

private func csvNumber(_ s: String) -> Double? {
    var t = s.trimmingCharacters(in: .whitespacesAndNewlines)
    // "102,5": a decimal comma.
    if t.contains(","), !t.contains(".") { t = t.replacingOccurrences(of: ",", with: ".") }
    guard let value = Double(t), value.isFinite else { return nil }
    return value
}

/// A workout name as a day line: no dashes or slashes (they would turn the line into sets or a date).
private func csvDayName(_ raw: String) -> String {
    var s = raw
    for separator in ["-", "\u{2013}", "\u{2014}", "/", "\n"] { s = s.replacingOccurrences(of: separator, with: " ") }
    return s.trimmingCharacters(in: .whitespaces).collapsingJSSpaces()
}

/// A workout note as one `Note:` line that the parser reads as a note: newlines collapsed, and the characters
/// that could make it look like sets, a date or a day ("- / :" and brackets) softened.
private func csvNote(_ raw: String) -> String {
    var out = ""
    for ch in raw {
        if "-\u{2013}\u{2014}/:".contains(ch) { out += "," } else if "()".contains(ch) { out += " " } else { out.append(ch) }
    }
    let words = out.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).joined(separator: " ")
    return words.replacingOccurrences(of: " ,", with: ",")
}

/// Words that name equipment or a variation: moved in front of the name so the variant stays its own exercise.
private let csvEquipment: Set<String> = [
    "barbell", "dumbbell", "machine", "cable", "smith machine", "kettlebell", "band", "ez bar", "ez-bar", "trap bar",
    "hex bar", "plate loaded", "weighted", "assisted", "landmine", "single arm", "single leg",
]
/// Parentheticals that add nothing to tell lifts apart.
private let csvDropped: Set<String> = ["bodyweight", "other", "none"]

/// The exercise name as the app keeps it. Strong and Hevy put the equipment in parentheses ("Bench Press (Barbell)")
/// and the parser ignores parentheses, which would merge barbell and dumbbell bench into one exercise. So the
/// parenthetical becomes part of the name: equipment in front ("Barbell Bench Press", "Dumbbell Bench Press"),
/// anything else after ("Lat Pulldown Wide Grip"), "(Bodyweight)" and "(Other)" dropped.
func csvExerciseName(_ raw: String) -> String {
    var front: [String] = []
    var back: [String] = []
    var base = raw
    while let open = base.lastIndex(of: "("), let close = base[open...].firstIndex(of: ")") {
        let inner = base[base.index(after: open)..<close].trimmingCharacters(in: .whitespaces)
        base.removeSubrange(open...close)
        let key = inner.lowercased()
        if inner.isEmpty || csvDropped.contains(key) { continue }
        if csvEquipment.contains(key) { front.insert(inner, at: 0) } else { back.insert(inner, at: 0) }
    }
    return cleanExerciseName((front + [base] + back).joined(separator: " "))
}

/// The name as the parser will read it, lowercased, for comparing with the workout name.
private func csvBareName(_ name: String) -> String {
    parenthetical.replace(name, all: true, with: "").trimmingCharacters(in: .whitespaces).collapsingJSSpaces().lowercased()
}

private struct CSVWorkout {
    let year: Int
    let month: Int
    let day: Int
    let minutes: Int
    let order: Int
    let name: String
    var note: String?
    var exercises: [(name: String, sets: [SetInput])] = []
    var positions: [String: Int] = [:]
}

/// A Strong, Hevy or similar CSV export as a Dossier log, or nil when the text is not a CSV with an exercise
/// column (so any other text, a Dossier log included, falls through quickly). The delimiter is ";" when the header
/// line has more of them than commas. Columns are found by name, ignoring case and spaces (see the alias lists
/// above). Rows become workouts by calendar day and workout name, oldest first; each workout is a dated line (with
/// the year), the workout name as the day, one line per exercise in the order first seen with its sets as
/// `weight-reps/`, and the workout notes as a last `Note:` line. A weight of 0 with reps is a bodyweight set (reps
/// only). Warm-ups retain their own tagged lines. Rows without exercise or reps are skipped. Bad dates are
/// counted in `skippedRows`.
///
/// Exercise names take their equipment into the name ("Bench Press (Barbell)" becomes "Barbell Bench Press"), so
/// barbell and dumbbell variants stay separate exercises (see `csvExerciseName`). A workout named like one of its exercises gets " day"
/// added: the parser would otherwise take every such exercise line for a day name and leave it out of the history.
public func convertCSV(_ text: String, units: String, storeIn: String? = nil) -> CSVImport? {
    let clean = normalizeImportedText(text)
    guard let headerLine = clean.split(separator: "\n", omittingEmptySubsequences: true)
        .first(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) else { return nil }
    let delimiter: Unicode.Scalar = headerLine.filter({ $0 == ";" }).count > headerLine.filter({ $0 == "," }).count
        ? ";" : ","

    // Cheap check on the header alone before reading the whole text.
    guard let header = csvRows(String(headerLine), delimiter: delimiter).first else { return nil }
    let names = header.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
    func find(_ aliases: [String]) -> Int? {
        for alias in aliases { if let i = names.firstIndex(of: alias) { return i } }
        return nil
    }
    guard let exerciseColumn = find(csvExerciseAliases) else { return nil }
    let dateColumn = find(csvDateAliases)
    let workoutColumn = find(csvWorkoutAliases)
    let weightColumn = find(csvWeightAliases)
    let repsColumn = find(csvRepsAliases)
    let orderColumn = find(csvOrderAliases)
    let typeColumn = find(csvTypeAliases)
    let notesColumn = find(csvNotesAliases)

    let source = names.contains("workout name") && names.contains("set order") ? "Strong"
        : names.contains("exercise_title") ? "Hevy" : "CSV"
    var outUnits = units
    if let weightColumn {
        if names[weightColumn].contains("kg") { outUnits = "kg" } else if names[weightColumn].contains("lb") { outUnits = "lb" }
    }

    func cell(_ row: [String], _ column: Int?) -> String {
        guard let column, row.indices.contains(column) else { return "" }
        return row[column].trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var workouts: [CSVWorkout] = []
    var byKey: [String: Int] = [:]
    var skipped = 0
    for row in csvRows(clean, delimiter: delimiter).dropFirst() {
        if row.allSatisfy({ $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) { continue }
        let name = csvExerciseName(cell(row, exerciseColumn))
        if name.isEmpty { continue }
        let warm = csvWarmups.contains(cell(row, typeColumn).lowercased()) || cell(row, orderColumn).lowercased() == "w"
        let exercise = warm ? name + " (warm-up)" : name
        // A set needs reps; no weight, or 0, is a bodyweight set.
        guard let reps = csvNumber(cell(row, repsColumn)), reps >= 0.5 else { continue }
        let weight = csvNumber(cell(row, weightColumn)) ?? 0
        guard let when = csvDate(cell(row, dateColumn)) else {
            skipped += 1
            continue
        }

        let day = csvDayName(cell(row, workoutColumn))
        let key = "\(when.year)-\(when.month)-\(when.day)|\(day.lowercased())"
        var index = byKey[key]
        if index == nil {
            index = workouts.count
            byKey[key] = index
            workouts.append(CSVWorkout(year: when.year, month: when.month, day: when.day, minutes: when.minutes,
                                       order: workouts.count, name: day))
        }
        let i = index!
        let scale = WeightScale(from: storeIn ?? outUnits, to: outUnits)
        let set = SetInput(weight: weight > 0 ? .number(scale.stored(weight)) : nil, reps: Int(reps.rounded()))
        let exerciseKey = exercise.lowercased()
        if let position = workouts[i].positions[exerciseKey] {
            workouts[i].exercises[position].sets.append(set)
        } else {
            workouts[i].positions[exerciseKey] = workouts[i].exercises.count
            workouts[i].exercises.append((exercise, [set]))
        }
        if workouts[i].note == nil {
            let note = csvNote(cell(row, notesColumn))
            if !note.isEmpty { workouts[i].note = note }
        }
    }

    workouts.sort {
        ($0.year, $0.month, $0.day, $0.minutes, $0.order) < ($1.year, $1.month, $1.day, $1.minutes, $1.order)
    }
    var exerciseNames = Set<String>()
    for workout in workouts { for exercise in workout.exercises { exerciseNames.insert(csvBareName(exercise.name)) } }

    var blocks: [String] = []
    for workout in workouts {
        let yy = workout.year % 100
        let year = (2000..<2100).contains(workout.year) ? (yy < 10 ? "0\(yy)" : "\(yy)") : "\(workout.year)"
        var lines = ["\(workout.month)/\(workout.day)/\(year)"]
        if !workout.name.isEmpty {
            lines.append(exerciseNames.contains(workout.name.lowercased()) ? workout.name + " day" : workout.name)
        }
        for exercise in workout.exercises {
            lines.append(exercise.name + "-" + exercise.sets.map { $0.logText + "/" }.joined())
        }
        if let note = workout.note { lines.append("Note: " + note) }
        blocks.append(lines.joined(separator: "\n"))
    }
    let log = blocks.isEmpty ? "" : blocks.joined(separator: "\n\n") + "\n"
    return CSVImport(log: log, units: storeIn ?? outUnits, workouts: workouts.count, skippedRows: skipped, source: source)
}

// MARK: - Merging a converted log

/// Instructions for any chatbot. The user pastes a log after this. The app never calls a model itself.
public let aiImportPrompt = """
Convert the workout log I paste after this into Dossier's plain-text format. Output only the result. No commentary, no code fence.

Format:
- A session starts with a date line: month/day or month/day/year. Example: 11/21/26
- A second workout on the same date is its own session. Mark it on the date line: 11/21/26 #2. A third is #3. The first session that day has no mark.
- The next line is the day type, such as Push, Pull, or Legs.
- Then one exercise per line: Name-weight-reps/weight-reps/
- Weight is a number in lb or kg, whichever the log uses. A dumbbell pair ends in s (60s). Bodyweight omits the weight (Chin ups-8/8/). The whole stack is max (Leg press-max-10/).
- A warm-up is its own line and is not a working set: Name (warm-up)-95-5/135-3/
- Use one spelling for each exercise. Drop rest times, notes, and anything that is not a date, a day, or a set.
- Separate sessions with a blank line.

Log:
"""

/// What a converted log contains, and how many of its sessions are not already in `existing`.
public struct ImportCounts: Equatable, Sendable {
    public var sessions: Int
    public var exercises: Int
    public var sets: Int
    /// Sessions whose date is not already in `existing`.
    public var newSessions: Int

    public init(sessions: Int, exercises: Int, sets: Int, newSessions: Int) {
        self.sessions = sessions
        self.exercises = exercises
        self.sets = sets
        self.newSessions = newSessions
    }
}

/// Counts working sets (warm-ups are left out) and how many sessions would be added.
public func importCounts(_ existing: String, _ incoming: String, _ now: Date, calendar: Calendar = .current) -> ImportCounts {
    let extra = parseDoc(normalizeImportedText(incoming))
    let have = sessionKeys(parseDoc(normalizeImportedText(existing)), now, calendar: calendar)
    let dates = entryDates(extra, now, calendar: calendar)
    var fresh = Set<SessionKey>()
    for (entry, date) in zip(extra.entries, dates) {
        let key = SessionKey(day: calendar.startOfDay(for: date), session: entry.session)
        if !have.contains(key) { fresh.insert(key) }
    }
    let sets = extra.entries.reduce(0) { total, entry in
        total + entry.lines.filter(countsForHistory).reduce(0) { $0 + ($1.sets?.count ?? 0) }
    }
    return ImportCounts(sessions: extra.entries.count, exercises: exerciseList(extra, defaultSettings.aliases).count,
                        sets: sets, newSessions: fresh.count)
}

/// Appends sessions from `incoming` that are not already in `existing`. A session is the date plus its number
/// ("11/21/26" is 1, "11/21/26 #2" is 2), so a second workout on a logged day is kept and the first is not replaced.
public func mergeLogs(_ existing: String, _ incoming: String, _ now: Date, calendar: Calendar = .current) -> String {
    let base = normalizeImportedText(existing)
    let extraText = normalizeImportedText(incoming)
    let extra = parseDoc(extraText)
    var seen = sessionKeys(parseDoc(base), now, calendar: calendar)
    let dates = entryDates(extra, now, calendar: calendar)
    var chunks: [String] = []
    for (entry, date) in zip(extra.entries, dates) {
        let key = SessionKey(day: calendar.startOfDay(for: date), session: entry.session)
        guard seen.insert(key).inserted else { continue }
        let last = entry.lines.last(where: { $0.kind != .blank }) ?? entry.dateLine
        chunks.append(extra.text.jsSlice(entry.dateLine.from, last.to))
    }
    guard !chunks.isEmpty else { return base }
    let addition = chunks.joined(separator: "\n\n")
    if base.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        return addition.hasSuffix("\n") ? addition : addition + "\n"
    }
    let gap = base.hasSuffix("\n\n") ? "" : (base.hasSuffix("\n") ? "\n" : "\n\n")
    return base + gap + addition + (addition.hasSuffix("\n") ? "" : "\n")
}

private struct SessionKey: Hashable {
    var day: Date
    var session: Int
}

private func sessionKeys(_ doc: Doc, _ now: Date, calendar: Calendar) -> Set<SessionKey> {
    let dates = entryDates(doc, now, calendar: calendar)
    var keys = Set<SessionKey>()
    for (entry, date) in zip(doc.entries, dates) {
        keys.insert(SessionKey(day: calendar.startOfDay(for: date), session: entry.session))
    }
    return keys
}
