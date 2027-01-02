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
    /// The workouts by month, one for every year from the first to the last, oldest first.
    public let years: [WorkoutYear]

    public init(workouts: Int, first: Date?, last: Date?, exercises: Int, top: [String], years: [WorkoutYear] = []) {
        self.workouts = workouts
        self.first = first
        self.last = last
        self.exercises = exercises
        self.top = top
        self.years = years
    }
}

/// How many workouts a year holds, month by month.
public struct WorkoutYear: Equatable, Sendable, Identifiable {
    public let year: Int
    /// Twelve counts, January first.
    public let months: [Int]
    public var id: Int { year }
    public var total: Int { months.reduce(0, +) }

    public init(year: Int, months: [Int]) {
        self.year = year
        self.months = months
    }
}

/// `dates` by year and month, oldest year first. A year with none keeps its place between two that have some, up to
/// ten in a row: one mistyped year must not add a thousand empty ones.
public func workoutYears(_ dates: [Date], calendar: Calendar = .log) -> [WorkoutYear] {
    var counts: [Int: [Int]] = [:]
    for date in dates {
        let parts = calendar.dateComponents([.year, .month], from: date)
        guard let year = parts.year, let month = parts.month, (1...12).contains(month) else { continue }
        counts[year, default: Array(repeating: 0, count: 12)][month - 1] += 1
    }
    var out: [WorkoutYear] = []
    for year in counts.keys.sorted() {
        if let before = out.last?.year, year - before <= 11 {
            for empty in (before + 1)..<year {
                out.append(WorkoutYear(year: empty, months: Array(repeating: 0, count: 12)))
            }
        }
        out.append(WorkoutYear(year: year, months: counts[year] ?? []))
    }
    return out
}

/// What a saved copy of the log holds, for the lists of copies: how many workouts, and the last one.
public struct CopySummary: Equatable, Sendable {
    public let workouts: Int
    /// The last workout's name ("Pull"); nil when it has none, or without workouts.
    public let lastName: String?
    public let lastDate: Date?

    public init(workouts: Int, lastName: String?, lastDate: Date?) {
        self.workouts = workouts
        self.lastName = lastName
        self.lastDate = lastDate
    }
}

/// `made` is when the copy was saved: the log has no years, so the last workout is placed on or before that day.
public func summarizeCopy(_ text: String, made: Date, calendar: Calendar = .log) -> CopySummary {
    let doc = parseDoc(text)
    let name = doc.entries.last?.dayRaw ?? ""
    return CopySummary(workouts: doc.entries.count, lastName: name.isEmpty ? nil : name,
                       lastDate: entryDates(doc, made, calendar: calendar).last)
}

/// Counts, date range and most-done exercises of `text`. The log has no years, so they are worked out from `now`
/// (see `entryDates`).
public func summarize(_ text: String, _ now: Date, calendar: Calendar = .log) -> LogSummary {
    let doc = parseDoc(text)
    let dates = entryDates(doc, now, calendar: calendar)
    let list = exerciseList(doc, defaultSettings.aliases)
    return LogSummary(workouts: doc.entries.count, first: dates.min(), last: dates.max(), exercises: list.count,
                      top: list.prefix(3).map(\.name), years: workoutYears(dates, calendar: calendar))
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
    /// False when the weight column names no unit, so `units` is only a guess and the user should be asked.
    public let unitKnown: Bool
    public let workouts: Int
    /// Rows left out because their date could not be read. Rows with no exercise are left out too, but they are not
    /// mistakes, so they are not counted.
    public let skippedRows: Int
    /// Rows left out because they have no reps, no time and no distance.
    public let noRepsRows: Int
    /// "mi", "km" or "m" when the file has distances without a unit and this one was assumed; nil otherwise.
    public let assumedDistanceUnit: String?
    /// "Strong", "Hevy" or "CSV".
    public let source: String

    public init(log: String, units: String, unitKnown: Bool, workouts: Int, skippedRows: Int, noRepsRows: Int,
                assumedDistanceUnit: String? = nil, source: String) {
        self.log = log
        self.units = units
        self.unitKnown = unitKnown
        self.workouts = workouts
        self.skippedRows = skippedRows
        self.noRepsRows = noRepsRows
        self.assumedDistanceUnit = assumedDistanceUnit
        self.source = source
    }
}

private let csvDateAliases = ["date", "start_time", "start time", "workout date"]
private let csvWorkoutAliases = ["workout name", "title", "workout", "routine"]
private let csvExerciseAliases = ["exercise name", "exercise_title", "exercise"]
private let csvWeightAliases = ["weight", "weight_lbs", "weight (lbs)", "weight_lb", "weight (lb)", "weight_kg",
                                "weight (kg)"]
private let csvWeightUnitAliases = ["weight unit", "weight_unit"]
private let csvRepsAliases = ["reps"]
private let csvSecondsAliases = ["seconds", "duration_seconds"]
private let csvDistanceAliases = ["distance", "distance_km", "distance_miles", "distance_meters", "distance (meters)",
                                  "distance (m)", "distance (km)", "distance (miles)", "distance (mi)"]
private let csvDistanceUnitAliases = ["distance unit", "distance_unit"]
private let csvOrderAliases = ["set order", "set_index", "set"]
private let csvTypeAliases = ["set_type", "set type"]
private let csvNotesAliases = ["workout notes", "description", "workout_notes"]
private let csvSetNotesAliases = ["exercise_notes", "exercise notes", "notes"]
private let csvSupersetAliases = ["superset_id"]
private let csvPairAliases = ["per hand"]
private let csvWarmups: Set<String> = ["warmup", "warm up", "warm-up", "w"]
private let csvDrops: Set<String> = ["drop set", "dropset", "drop-set", "drop", "d"]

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

private let clockTime = Re(#"^([0-9]{1,2}):([0-5][0-9])(?::[0-9]{2})?$"#)

/// "18:00", also from "18:00:00" and "6:05", as a class keeps when it began. Nil for no time of day.
private func csvClock(_ s: String) -> String? {
    guard let m = clockTime.exec(s), let hour = m[1].flatMap({ Int($0) }), hour < 24, let minutes = m[2] else { return nil }
    return (hour < 10 ? "0" : "") + "\(hour):" + minutes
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

/// The unit written behind a weight itself: "60 kg".
private func csvWeightUnit(_ word: String) -> String? {
    let unit = word.lowercased().drop { !$0.isLetter }
    return unit.hasPrefix("kg") || unit.hasPrefix("kilo") ? "kg" : unit.hasPrefix("lb") || unit.hasPrefix("pound") ? "lb" : nil
}

private func csvNumber(_ s: String) -> Double? {
    var t = s.trimmingCharacters(in: .whitespacesAndNewlines)
    // "1,102.5" or "1.102,5": the last separator is the decimal one.
    if let comma = t.lastIndex(of: ","), let dot = t.lastIndex(of: ".") {
        t = t.replacingOccurrences(of: comma < dot ? "," : ".", with: "")
    }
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
    var tags = DayTags()
    var note: String?
    var exercises: [CSVExercise] = []
    var positions: [String: Int] = [:]
}

private struct CSVExercise {
    let name: String
    /// Each set as the log writes it, and what goes in its brackets.
    var sets: [(text: String, words: SetWords)] = []
    /// A cardio bout's whole line; it has no sets.
    var cardio: String?
    var note: String?
    var superset = ""

    var line: String {
        if let cardio { return cardio }
        // The same words on every set are about the exercise.
        var note = note, sets = sets
        if sets.count > 1, let same = sets[0].words.note, sets.allSatisfy({ $0.words.note == same }) {
            note = [note, same].compactMap { $0 }.joined(separator: "; ")
            for i in sets.indices { sets[i].words.note = nil }
        }
        return name + (note.map { " (\($0))" } ?? "") + "-" + sets.map { set in
            set.text + (set.words.written.map { " (\($0))" } ?? "") + "/"
        }.joined()
    }
}

/// A Strong, Hevy or similar CSV export as a Dossier log, or nil when the text is not a CSV with an exercise
/// column (so any other text, a Dossier log included, falls through quickly). The delimiter is ";" when the header
/// line has more of them than commas. Columns are found by name, ignoring case and spaces (see the alias lists
/// above). Rows group by day, workout name and session start when known, oldest first; each workout is a dated line (with
/// the year), the workout name as the day, one line per exercise in the order first seen with its sets as
/// `weight-reps/`, and the workout notes as a last `Note:` line. A weight of 0 with reps is a bodyweight set (reps
/// only). RPE, notes, drops and Hevy's supersets come along. Warm-ups retain their own tagged lines. A row with a time or a distance in place of reps is a set that says so
/// ("Plank-60s/", "Farmers Walk-70-40m/"), or a cardio line when it is a run, a bike and the like. Rows without an
/// exercise are skipped, and those with nothing done are counted in `noRepsRows`. Bad dates are counted in
/// `skippedRows`.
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
    let startColumn = find(["start_time", "start time"])
    let sessionColumn = find(["workout session"])
    let classStartColumn = find(["class start"]), zonesColumn = find(["heart rate zones"])
    let workoutColumn = find(csvWorkoutAliases)
    let weightColumn = find(csvWeightAliases)
    let weightUnitColumn = find(csvWeightUnitAliases)
    let repsColumn = find(csvRepsAliases)
    let secondsColumn = find(csvSecondsAliases)
    let distanceColumn = find(csvDistanceAliases)
    let distanceUnitColumn = find(csvDistanceUnitAliases)
    let orderColumn = find(csvOrderAliases)
    let typeColumn = find(csvTypeAliases)
    let notesColumn = find(csvNotesAliases)
    let setNotesColumn = find(csvSetNotesAliases)
    let rpeColumn = find(["rpe"])
    let supersetColumn = find(csvSupersetAliases)
    let pairColumn = find(csvPairAliases)
    // Only the app's own spreadsheet has both, and leaves the place empty when there is only the gym.
    let effortColumn = find(["effort"]), placeColumn = effortColumn == nil ? nil : find(["place"])

    let source = names.contains("workout name") && names.contains("set order") ? "Strong"
        : names.contains("exercise_title") ? "Hevy" : "CSV"
    let sessionStart = startColumn ?? (source == "Strong" ? dateColumn : nil)
    var outUnits = units
    var unitKnown = false
    if let weightColumn {
        if names[weightColumn].contains("kg") {
            (outUnits, unitKnown) = ("kg", true)
        } else if names[weightColumn].contains("lb") {
            (outUnits, unitKnown) = ("lb", true)
        }
    }

    func cell(_ row: [String], _ column: Int?) -> String {
        guard let column, row.indices.contains(column) else { return "" }
        return row[column].trimmingCharacters(in: .whitespacesAndNewlines)
    }

    let rows = csvRows(clean, delimiter: delimiter).dropFirst()
    /// The unit a row's own "Weight Unit" column gives.
    func rowUnit(_ row: [String]) -> String? {
        let word = cell(row, weightUnitColumn).lowercased()
        return csvWeightUnit(word) ?? csvWeightUnit(cell(row, weightColumn))
    }
    if !unitKnown, let unit = rows.lazy.compactMap(rowUnit).first { (outUnits, unitKnown) = (unit, true) }
    let metric = outUnits == "kg"
    let headerDistanceUnit = distanceColumn.flatMap { column in
        ImportedDistance.unit(names[column].replacingOccurrences(of: "distance", with: ""))
    }
    var assumedDistanceUnit: String?

    var workouts: [CSVWorkout] = []
    var byKey: [String: Int] = [:]
    var skipped = 0
    var noReps = 0
    for row in rows {
        if row.allSatisfy({ $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) { continue }
        let name = csvExerciseName(cell(row, exerciseColumn))
        if name.isEmpty { continue }
        let warm = csvWarmups.contains(cell(row, typeColumn).lowercased()) || cell(row, orderColumn).lowercased() == "w"
        let exercise = warm ? name + " (warm-up)" : name
        let drop = csvDrops.contains(cell(row, typeColumn).lowercased()) || cell(row, orderColumn).lowercased() == "d"
        // Strong writes its rest timers and notes as rows of their own; those are not sets.
        if ["rest timer", "note"].contains(cell(row, orderColumn).lowercased()) { continue }
        func amount(_ column: Int?) -> Double? {
            csvNumber(cell(row, column)).flatMap { $0 > 0 && $0 < 1_000_000 ? $0 : nil }
        }
        // A set needs reps, else a time or a distance; no weight, or 0, is a bodyweight set.
        // Half reps are the smallest the app counts.
        let reps = amount(repsColumn).flatMap { $0 >= 0.5 ? ($0 * 2).rounded() / 2 : nil }
        let failure = cell(row, repsColumn).lowercased() == "failure"
        let seconds = amount(secondsColumn)
        let distance = amount(distanceColumn)
        if reps == nil, !failure, seconds == nil, distance == nil {
            noReps += 1
            continue
        }
        let given = cell(row, weightColumn)
        var weight = csvNumber(csvWeightUnit(given) == nil ? given : String(given.prefix { !$0.isLetter }))
            .flatMap { $0 < 1_000_000 ? $0 : nil } ?? 0
        // Help is written as a weight taken off.
        if weight < 0, isAssisted(name) { weight = -weight }
        guard let when = csvDate(cell(row, dateColumn)) else {
            skipped += 1
            continue
        }

        let day = csvDayName(cell(row, workoutColumn))
        // Strong repeats the workout start in Date. A generic Date may instead time individual sets.
        let start = cell(row, sessionStart) + "|" + cell(row, sessionColumn)
        let key = "\(when.year)-\(when.month)-\(when.day)|\(start)|\(day.lowercased())"
        var index = byKey[key]
        if index == nil {
            index = workouts.count
            byKey[key] = index
            workouts.append(CSVWorkout(year: when.year, month: when.month, day: when.day, minutes: when.minutes,
                                       order: workouts.count, name: day,
                                       tags: DayTags(effort: Effort(rawValue: cell(row, effortColumn).lowercased()) ?? .full,
                                                     place: Place(cell(row, placeColumn)) ?? .gym)))
        }
        let i = index!
        let scale = WeightScale(from: storeIn ?? outUnits, to: rowUnit(row) ?? outUnits)
        let load: Weight? = weight > 0 ? .number(scale.stored(weight))
            : given.lowercased() == "max" ? .max : Band(logText: given).map { .band($0) }
        let pair = weight > 0 && cell(row, pairColumn).lowercased() == "yes"
        var went = distance.map { value -> ImportedDistance in
            if let unit = ImportedDistance.unit(cell(row, distanceUnitColumn)) ?? headerDistanceUnit {
                return ImportedDistance(value: value, unit: unit)
            }
            // No unit anywhere: a big number is meters, a small one goes with the weights (miles with pounds).
            return ImportedDistance(value: value, unit: value >= 100 ? "m" : metric ? "km" : "mi")
        }
        var set: SetInput?
        var cardioLine: String?
        let remark = cleanNote(cell(row, setNotesColumn))
        var words = SetWords(rpe: csvNumber(cell(row, rpeColumn)).flatMap { (1...10).contains($0) ? $0 : nil },
                             note: remark.isEmpty ? nil : normalizeDashes(remark))
        if failure || reps != nil {
            set = SetInput(weight: load, pair: pair, count: reps ?? 0, failure: failure)
        } else {
            var own = load == nil && source == "CSV"
                ? exportedCardio(cell(row, exerciseColumn), note: cell(row, setNotesColumn), seconds: seconds ?? 0, distance: went) : nil
            if own?.activity.isClass == true {
                own?.startTime = csvClock(cell(row, classStartColumn))
                own?.heartRateZones = HeartZone.read(cell(row, zonesColumn))
            }
            let cardio = own ?? importedCardio(cell(row, exerciseColumn), seconds: seconds ?? 0, weighted: load != nil,
                                               distance: went, metric: metric)
            let guessed = ImportedDistance.unit(cell(row, distanceUnitColumn)) == nil && headerDistanceUnit == nil
            // Nobody carries a weight for 40 miles.
            if cardio == nil, guessed, seconds != nil || load != nil, let value = distance, value >= 5 {
                went = ImportedDistance(value: value, unit: "m")
            }
            if guessed, let went, assumedDistanceUnit == nil || went.unit != "m" { assumedDistanceUnit = went.unit }
            if let cardio {
                cardioLine = cardio.logText
            } else if let seconds {
                set = SetInput(weight: load, pair: pair, measure: .seconds((seconds * 10).rounded() / 10))
                if let went { words.note = [went.setMeasure.phrase, words.note].compactMap { $0 }.joined(separator: "; ") }
            } else if let went {
                set = SetInput(weight: load, pair: pair, measure: went.setMeasure)
            }
        }
        let exerciseKey = exercise.lowercased()
        if let cardioLine {
            workouts[i].exercises.append(CSVExercise(name: exercise, cardio: cardioLine))
        } else if let set {
            let position = workouts[i].positions[exerciseKey] ?? workouts[i].exercises.count
            if position == workouts[i].exercises.count {
                workouts[i].positions[exerciseKey] = position
                workouts[i].exercises.append(CSVExercise(name: exercise, superset: cell(row, supersetColumn)))
            }
            // Hevy's note is the exercise's, on every row of it.
            if let setNotesColumn, names[setNotesColumn].hasPrefix("exercise"), let note = words.note {
                if workouts[i].exercises[position].note == nil { workouts[i].exercises[position].note = note }
                words.note = nil
            }
            // A drop goes with the set above it; with none there it is a set.
            if drop, let last = workouts[i].exercises[position].sets.indices.last {
                workouts[i].exercises[position].sets[last].words.drops.append(set)
            } else {
                workouts[i].exercises[position].sets.append((set.logText, words))
            }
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
    for workout in workouts { for exercise in workout.exercises where exercise.cardio == nil { exerciseNames.insert(csvBareName(exercise.name)) } }

    var blocks: [String] = []
    var lastDate = "", session = 0
    for workout in workouts {
        let yy = workout.year % 100
        let year = (2000..<2100).contains(workout.year) ? (yy < 10 ? "0\(yy)" : "\(yy)") : "\(workout.year)"
        let date = "\(workout.month)/\(workout.day)/\(year)"
        session = date == lastDate ? session + 1 : 1
        lastDate = date
        let numbered = session > 1 && (sessionStart != nil || sessionColumn != nil)
        var lines = [numbered ? "\(date) #\(session)" : date]
        if workout.name.isEmpty, workout.exercises.allSatisfy({ $0.cardio != nil }) {
            lines.append("Cardio")
        } else if !workout.name.isEmpty {
            lines.append((exerciseNames.contains(workout.name.lowercased()) ? workout.name + " day" : workout.name) + tagText(workout.tags))
        }
        let groups = workout.exercises.map(\.superset)
        var before = ""
        for (i, exercise) in workout.exercises.enumerated() {
            // Next to another one of the same superset; a blank line ends it.
            let joined = !groups[i].isEmpty && ((i > 0 && groups[i - 1] == groups[i]) || (i + 1 < groups.count && groups[i + 1] == groups[i]))
            let group = joined ? groups[i] : ""
            if group != before { lines.append(joined ? "Superset:" : "") }
            before = group
            lines.append(exercise.line)
        }
        if let note = workout.note { lines.append("Note: " + note) }
        blocks.append(lines.joined(separator: "\n"))
    }
    let log = blocks.isEmpty ? "" : blocks.joined(separator: "\n\n") + "\n"
    return CSVImport(log: log, units: storeIn ?? outUnits, unitKnown: unitKnown, workouts: workouts.count,
                     skippedRows: skipped, noRepsRows: noReps, assumedDistanceUnit: assumedDistanceUnit, source: source)
}

// MARK: - Merging a converted log

/// A short log written the way people keep gym notes: remarks mixed into the workout name and exercise lines.
/// Shown in `aiImportPrompt` as the "before" half of its example.
public let aiImportExampleInput = """
3/4/26
Power push-feeling fatigued from 2 exams today
Bench(slow)275-3/255-4/
Incline DB(higher incline)-95-6/95-6/
Tricep pushdowns-170-6/180-6/190-5/

3/6/26
Got 4 hours of sleep. Taking it easy.
RDLS-315-8/315-5/(grip gave out)
Leg extensions
max-10/max-9/

3/7/26
Legs at home with my brother
Rdls-335-5/315-4/
3x10 leg curls at 90
30 minute walk 3.5 mph 6 degree incline
"""

/// `aiImportExampleInput` converted. Tests parse it, so the example the chatbot copies is known to read cleanly.
public let aiImportExampleOutput = """
3/4/26
Power push
Bench (slow)-275-3/255-4/
Incline DB (higher incline)-95-6/95-6/
Tricep pushdowns-170-6/180-6/190-5/
Note: Feeling fatigued from 2 exams today.

3/6/26
Legs
RDLs-315-8/315-5 (grip gave out)/
Leg extensions-max-10/max-9/
Note: Got 4 hours of sleep. Taking it easy.

3/7/26
Legs (home)
RDLs-335-5/315-4/
Leg curls-90-10/90-10/90-10/
{cardio}{"activity":"walk","place":"indoor","minutes":30,"speed":3.5,"speedUnit":"mph","incline":6}
Note: With my brother.
"""

/// Instructions for any chatbot. The user pastes a log after this. The app never calls a model itself.
/// The main job is keeping names and notes apart: the line after a date becomes the workout's name, so a remark
/// left there ("Got 4 hours of sleep") turns into a workout called that.
public let aiImportPrompt = """
Convert the workout log I paste after this into Dossier's plain-text format. This takes two replies from you.
Reply 1 is a review: the changes you want to make to my information, for me to approve. No log yet.
Reply 2 comes after I answer: the finished log. Output only the result. No commentary, no code fence. If the log is too long for one reply, stop at the end of a session and I will ask you to continue.

The most important rule: keep names and notes apart. Workout names and exercise names are short labels that repeat across many workouts. Everything else the person wrote is a note: how they felt, sleep, stress, where they trained, who with, the time, why a set went badly, plans for next time. Never leave a note inside a name, and never throw a note away.

Sessions
- A session starts with a date line: month/day/year, such as 11/21/26. Nothing else goes on it, except #2 for a second workout on the same date (11/21/26 #2) and #3 for a third. The first session that day has no mark.
- The line right after the date is the workout name and nothing else: the training day in one to three words, such as Push, Pull, Legs, Upper, Heavy pull, Power push, Cardio. Words for the kind of training (Heavy, Power) stay in the name. A light or deload day gets the tag (light) after the name: Legs (light). A workout at home gets the tag (home): Push (home). Both together are one group: Push (light, home). A tag already written as (place: Iron Temple) stays exactly as it is. Any other place (at the gym, at a friend's), people (with a friend), times (at 11 pm), and words like quick, short, again, continued move to the note.
- Spell each workout name the same way everywhere (always Legs, never legs or Leg day in other sessions).
- If that line has no training day in it, only a remark such as "Got 4 hours of sleep", name the session from its exercises, using a name the log already uses for that kind of day. The remark goes to the note.
- The session note is the last line of the session and starts with Note: followed by every remark about that session, joined with periods, in the person's own words. This includes remarks written on their own lines between exercises. Inside a note write commas instead of - / or :. Leave the Note line out when there are no remarks.
- Separate sessions with one blank line.

Exercises
- One exercise per line: Name-weight-reps/weight-reps/
- Weight is a number in lb or kg, whichever the log uses. A dumbbell pair ends in s (60s). Bodyweight leaves the weight out (Chin ups-8/8/). The whole stack is max (Leg press-max-10/). A set taken to failure with no rep count is failure (Dips-failure/, Curls-35-failure/).
- A set held for time has the seconds in place of reps, with an s: Plank-60s/45s/ or with a weight Plank-25-60s/. A carry or sled measured by distance has the distance: Farmers walk-70-40m/ or 50yd.
- Every exercise line starts with its name. If the log puts the name on one line and the sets on the next, join them. Write out set counts: 3x8 at 135 is 135-8/135-8/135-8/.
- An exercise name is the movement only. Use one spelling for each exercise across the whole log (RDLs, never RDLS or Rdls in other sessions). Keep words that make it a different movement: Neutral pull ups and Pull ups are two exercises.
- A remark about the whole exercise goes in parentheses right after the name: Bench (felt heavy)-225-5/225-4/. A remark about one set goes in parentheses right after that set, before its slash: RDLs-315-5 (grip gave out)/295-6/. Parentheses inside a remark become square brackets.
- A drop set (less weight right after a set, with no rest) stays with its set, in brackets: Leg extensions-230-9 (drop 185-7)/ or, dropped twice, 230-9 (drop 185-7, 145-6)/
- A warm-up is its own line and is not a working set: Name (warm-up)-95-5/135-3/
- For a superset, write a line Superset: and then each exercise on its own line below it.
- Drop rest times.

Cardio
- A walk, run, ride, row or other cardio bout is one line: {cardio} and then JSON, such as {cardio}{"activity":"walk","place":"indoor","minutes":30,"speed":3.5,"speedUnit":"mph","incline":6}
- activity is one of walk, jog, row, cycling, stairClimber, elliptical, other. place is indoor or outdoor (a treadmill or bike machine is indoor; a walk around the neighborhood is outdoor). minutes is required. Add only what the log says: speed with speedUnit (mph or km/h), incline in percent, distance with distanceUnit (mi or km), resistance, cadence.
- A session with only cardio is named Cardio. Anything that is not a bout, such as a sauna, goes to the note.

How to work. Do steps 1 to 4 before reply 1, in your own thinking if you have it.
Step 1, read. Read the whole log first. Make two lists: every workout name and every exercise name, with how many times each appears. Find spellings of the same thing (RDLS, Rdls and RDL's; legs and Leg day). Note whether the log uses lb or kg, and the year, so a date like 3/4 gets the right year.
Step 2, convert. Write the log in the format above, using one spelling per name. Put sessions in date order, oldest first.
Step 3, lint. Check every line of your draft against this list and write down each line that fails:
- Each date line is month/day/year and nothing else (apart from #2 or #3). Dates never go backwards. No two sessions share a date unless the later one has #2.
- The line after each date is a workout name of one to three words from your list. It holds no feelings, sleep, people, times or places other than the (light), (home) and (place: ...) tags.
- Every exercise line is Name-weight-reps/ with a dash after the name and a slash after every set. The name never ends in a number. Outside brackets no set has more than one weight and one reps value. Weights are numbers, Ns, max, or left out for bodyweight; reps are whole numbers, failure, a time (60s) or a distance (40m).
- No exercise is named after a workout day (Legs, Push, Pull) and no workout is named after an exercise.
- Every exercise name is spelled the same as in your list.
- Count the sets of each exercise in the original and in your draft. They must match, except warm-ups, which are on their own (warm-up) line.
- Every remark from the original is in your draft once: in a Note line, or in parentheses after a name or a set. Nothing was dropped and nothing was made up. Note lines hold no - / or :.
- Each cardio line is {cardio} followed by valid JSON with an activity from the list and minutes.
- Nothing else is in the draft apart from Superset: lines: no headings, no commentary, no code fence, no blank line inside a session.
Step 4, find problems in the original. Writing my log in this format is not a change. Changing what it says is. Find every place where the draft has to change or guess my information: spellings merged into one name, a date with a missing or doubtful year, dates out of order, a number that looks like a typo (2250 for 225, 8 reps written as 80), a set where it is unclear which number is the weight and which the reps, a line you could not read, an exercise with no sets, anything you would have to leave out.

Reply 1. The review. I read it on a phone, so make every change easy to spot and give me the context, not a long explanation. Use Markdown. For each problem, in order:
- A heading with its number, a few words on what it is and the date: ### 2. Bench weight looks like a typo, 3/6/26
- "That day, as I wrote it:" then that whole session from my original log, every line exactly as I wrote it, in a code block. Put  <-- here  at the end of each line the change is about.
- The change as a diff code block: each line as I wrote it starting with "- ", each line as you would write it starting with "+ ".
- Why: one short sentence.
- A line with only --- before the next problem.
For example:
### 2. Bench weight looks like a typo, 3/6/26
That day, as I wrote it:
```
3/6/26
Push
Bench-2250-5/225-5/  <-- here
Dips-8/8/
```
```diff
- Bench-2250-5/225-5/
+ Bench-225-5/225-5/
```
Why: 2250 lb is ten times your other Bench sets.
---
A name spelled several ways is one problem: in the diff, one "- " line per spelling with how many times it appears (- RDLS  x9), and one "+ " line with the spelling you would use. Show one of those days in full as the context and list the other dates on one line under it. No intro paragraph and no summary. End with exactly this line: Reply "Approve all" to accept every suggestion, or tell me the numbers to change. If you found nothing, say so in one line and end with the same line.
Reply 2. When I answer, use every suggestion I approved ("Approve all" approves them all). For anything I did not approve, keep what I wrote, in the format. Run step 3 again on the lines you changed, fix what fails, and repeat until nothing fails. Then reply with the finished log only.

Example. This log:
\(aiImportExampleInput)

becomes:
\(aiImportExampleOutput)

Log:
"""

/// What a converted log contains, and how many of its sessions are not already in `existing`.
public struct ImportCounts: Equatable, Sendable {
    public var sessions: Int
    public var exercises: Int
    public var sets: Int
    /// Sessions `mergeLogs` would add: those that are not already in `existing`.
    public var newSessions: Int

    public init(sessions: Int, exercises: Int, sets: Int, newSessions: Int) {
        self.sessions = sessions
        self.exercises = exercises
        self.sets = sets
        self.newSessions = newSessions
    }
}

/// Counts working sets (warm-ups are left out) and how many sessions would be added.
public func importCounts(_ existing: String, _ incoming: String, _ now: Date, calendar: Calendar = .log) -> ImportCounts {
    let extra = parseDoc(normalizeImportedText(incoming))
    let fresh = newSessions(parseDoc(normalizeImportedText(existing)), extra, now, calendar: calendar).count
    let sets = extra.entries.reduce(0) { total, entry in
        total + entry.lines.filter(countsForHistory).reduce(0) { $0 + ($1.sets?.count ?? 0) }
    }
    return ImportCounts(sessions: extra.entries.count, exercises: exerciseList(extra, defaultSettings.aliases).count,
                        sets: sets, newSessions: fresh)
}

/// Adds the sessions of `incoming` that are not already in `existing`, each in its place by date: the log runs oldest
/// first, and what is newest (the next workout, today's sets) is read from its end, so older history must not land
/// after newer workouts. On a day that is already logged, a session that is the same workout as one of that day's (see
/// `WorkoutShape.match`) stays out, and any other is added as that day's next one ("11/21/26 #2"), so importing the same file
/// twice adds nothing and a second workout is not lost. What `existing` holds is not changed or reordered.
public func mergeLogs(_ existing: String, _ incoming: String, _ now: Date, calendar: Calendar = .log) -> String {
    let base = normalizeImportedText(existing)
    let extra = parseDoc(normalizeImportedText(incoming))
    let doc = parseDoc(base)
    let fresh = newSessions(doc, extra, now, calendar: calendar)
    let expected = sessionKeys(doc, now, calendar: calendar).union(fresh.map(\.key))
    guard !fresh.isEmpty else { return base }
    let sorted = fresh.enumerated().sorted {
        $0.element.key == $1.element.key ? $0.offset < $1.offset : $0.element.key < $1.element.key
    }.map(\.element)
    let empty = base.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    // A date with no year reads its year from the workout after it, so a session that moves gets its year written.
    let inOrder = empty && sorted.map(\.entry.index) == fresh.map(\.entry.index)
    let chunks = sorted.map { item in
        let last = item.entry.lines.last(where: { $0.kind != .blank }) ?? item.entry.dateLine
        let date = item.entry.dateLine
        let text = item.key.session == item.entry.session ? extra.text.jsSlice(date.from, last.to)
            : withSession(date.text, item.key.session) + extra.text.jsSlice(date.to, last.to)
        return (key: item.key, text: inOrder || item.entry.year != nil ? text : withYear(text, item.key.day, calendar))
    }
    if empty { return chunks.map(\.text).joined(separator: "\n\n") + "\n" }

    // The workout being logged is the last one in the log, so what is added on its day goes before it.
    let open = todayEntry(doc, now, calendar: calendar).map { calendar.startOfDay(for: entryDates(doc, now, calendar: calendar)[$0.index]) }
    let merged = placing(chunks, in: doc, open: open, now, calendar: calendar)
    guard doc.entries.contains(where: { $0.year == nil }) else { return merged }
    // The same for the log's own dates: when a new neighbor would change the year one of them reads as, write it.
    if sessionKeys(parseDoc(merged), now, calendar: calendar) == expected { return merged }
    var dated = base
    for (entry, date) in zip(doc.entries, entryDates(doc, now, calendar: calendar)).reversed() where entry.year == nil {
        let line = entry.dateLine
        dated = dated.jsSlice(0, line.from) + withYear(line.text, date, calendar) + dated.jsSlice(line.to)
    }
    return placing(chunks, in: parseDoc(dated), open: open, now, calendar: calendar)
}

/// `chunks` (oldest first) written into the log, each before the first workout that is later than it, or before the
/// first one of its day when that day is `open`.
private func placing(_ chunks: [(key: SessionKey, text: String)], in doc: Doc, open: Date?, _ now: Date, calendar: Calendar) -> String {
    let keys = zip(doc.entries, entryDates(doc, now, calendar: calendar)).map { entry, date in
        SessionKey(day: calendar.startOfDay(for: date), session: entry.session)
    }
    var out = ""
    var from = 0
    var after: [String] = []
    for chunk in chunks {
        guard let next = keys.firstIndex(where: { chunk.key < $0 || (chunk.key.day == open && $0.day == open) }) else {
            after.append(chunk.text)
            continue
        }
        let at = doc.entries[next].dateLine.from
        if at > from {
            out += doc.text.jsSlice(from, at)
            from = at
        }
        out += chunk.text + "\n\n"
    }
    out += doc.text.jsSlice(from)
    guard !after.isEmpty else { return out }
    let gap = out.hasSuffix("\n\n") ? "" : (out.hasSuffix("\n") ? "\n" : "\n\n")
    return out + gap + after.joined(separator: "\n\n") + "\n"
}

/// "11/21/26 Push" as "11/21/26 Push #2", in place of any number it has.
private func withSession(_ dateLine: String, _ session: Int) -> String {
    let line = dateLine.jsTrimEnd()
    let bare = line.range(of: "\\s#[0-9]+$", options: .regularExpression).map { String(line[..<$0.lowerBound]) } ?? line
    return bare.jsTrimEnd() + " #\(session)"
}

/// The workouts of a log by their day.
private func sessionsByDay(_ doc: Doc, _ now: Date, calendar: Calendar) -> [Date: [Entry]] {
    zip(doc.entries, entryDates(doc, now, calendar: calendar)).reduce(into: [:]) {
        $0[calendar.startOfDay(for: $1.1), default: []].append($1.0)
    }
}

/// The sessions of `extra` that `doc` has already, each with the place of its own there. Each logged workout stands for one
/// incoming session at most, the closest one.
func matchedSessions(_ doc: Doc, _ extra: Doc, _ now: Date, calendar: Calendar) -> [Int: Int] {
    let logged = sessionsByDay(doc, now, calendar: calendar)
    let incoming = zip(extra.entries, entryDates(extra, now, calendar: calendar)).map { (entry: $0, day: calendar.startOfDay(for: $1)) }
    var known: [Int: Int] = [:]
    for (day, sessions) in Dictionary(grouping: incoming, by: \.day) {
        guard let entries = logged[day] else { continue }
        let mine = entries.map(WorkoutShape.init)
        var pairs: [(match: Double, mine: Int, theirs: Int)] = []
        for session in sessions {
            let shape = WorkoutShape(session.entry)
            for (i, own) in mine.enumerated() {
                if let match = own.match(shape) { pairs.append((match, i, session.entry.index)) }
            }
        }
        var used = Set<Int>()
        for pair in pairs.sorted(by: { ($1.match, $0.theirs, $0.mine) < ($0.match, $1.theirs, $1.mine) })
        where !used.contains(pair.mine) && known[pair.theirs] == nil {
            used.insert(pair.mine)
            known[pair.theirs] = entries[pair.mine].index
        }
    }
    return known
}

/// The sessions of `extra` that `doc` does not have, in the order written, each with the day and number it gets.
private func newSessions(_ doc: Doc, _ extra: Doc, _ now: Date, calendar: Calendar) -> [(key: SessionKey, entry: Entry)] {
    let logged = sessionsByDay(doc, now, calendar: calendar)
    let known = matchedSessions(doc, extra, now, calendar: calendar)
    let incoming = zip(extra.entries, entryDates(extra, now, calendar: calendar)).map { (entry: $0, day: calendar.startOfDay(for: $1)) }
    var taken = logged.mapValues { Set($0.map(\.session)) }
    var out: [(key: SessionKey, entry: Entry)] = []
    for (entry, day) in incoming where known[entry.index] == nil {
        var session = entry.session
        // Two workouts on one new date without a "#2" both come in as they are written. On a day already logged the
        // number has to be free.
        if let count = logged[day]?.count, let used = taken[day], used.contains(session) || session <= count {
            session = max(count, used.max() ?? 1) + 1
        }
        taken[day, default: []].insert(session)
        out.append((SessionKey(day: day, session: session), entry))
    }
    return out
}

/// What a workout holds, for telling whether two on the same day are one workout logged in two places.
private struct WorkoutShape {
    let name: String?
    /// How often each set was done, by its numbers alone and with its exercise.
    var sets: [String: Int] = [:]
    var lifts: [String: Int] = [:]
    var exercises = Set<String>()
    var count = 0

    init(_ entry: Entry) {
        // "Push Day" in one app is "Push" in the other.
        name = entry.dayKey.map { $0.hasSuffix(" day") ? String($0.dropLast(4)) : $0 }
        func add(_ exercise: String, _ set: String) {
            sets[set, default: 0] += 1
            lifts[exercise + "|" + set, default: 0] += 1
            exercises.insert(exercise)
            count += 1
        }
        for line in entry.lines {
            if let cardio = line.cardio {
                add(cardio.classType ?? cardio.sport ?? cardio.activity.rawValue, "cardio \(cardio.minutes.rounded())")
            } else if countsForHistory(line), let name = line.name {
                let key = exerciseKey(name, defaultSettings.aliases)
                exercises.insert(key)
                for set in line.sets ?? [] {
                    // To a tenth, so a weight changed from pounds to kilograms and back is still the same.
                    let weight: String
                    switch set.weight {
                    case nil: weight = ""
                    case let .number(n)?: weight = jsNumber((n * 10).rounded() / 10)
                    case .max?: weight = "max"
                    case let .band(band)?: weight = band.logText
                    }
                    add(key, weight + "-" + (set.measure?.logText ?? (set.failure ? "failure" : jsNumber(set.reps ?? 0))))
                }
            }
        }
    }

    /// How alike the two are, or nil when they are two workouts. The same name needs one exercise or set in common.
    /// Without it, half of the smaller one's sets have to be in the other and be a quarter of the bigger one (a walk
    /// on its own is not the lifting day that ended with one), or (exercises go by other names in another app) half of
    /// the bigger one's numbers, and at least three.
    func match(_ other: WorkoutShape) -> Double? {
        func common(_ a: [String: Int], _ b: [String: Int]) -> Int { a.reduce(0) { $0 + min($1.value, b[$1.key] ?? 0) } }
        let same = common(lifts, other.lifts)
        let numbers = common(sets, other.sets)
        let score = Double(same * 2 + numbers) / Double(max(1, max(count, other.count)))
        if name == other.name, name != nil || (count == 0 && other.count == 0) {
            let empty = exercises.isEmpty || other.exercises.isEmpty
            if empty || numbers > 0 || !exercises.isDisjoint(with: other.exercises) { return 1 + score }
        }
        if same > 0, same * 2 >= min(count, other.count), same * 4 >= max(count, other.count) { return score }
        return numbers >= 3 && numbers * 2 >= max(count, other.count) ? score : nil
    }
}

/// "12/5 Push" as "12/5/26 Push": the year written after the month and day the text starts with.
private func withYear(_ text: String, _ date: Date, _ calendar: Calendar) -> String {
    guard let found = text.range(of: "^\\s*[0-9]{1,2}/[0-9]{1,2}", options: .regularExpression) else { return text }
    let year = String(format: "/%02d", calendar.component(.year, from: date) % 100)
    return String(text[..<found.upperBound]) + year + String(text[found.upperBound...])
}

private struct SessionKey: Hashable, Comparable {
    var day: Date
    var session: Int

    static func < (a: SessionKey, b: SessionKey) -> Bool { a.day == b.day ? a.session < b.session : a.day < b.day }
}

private func sessionKeys(_ doc: Doc, _ now: Date, calendar: Calendar) -> Set<SessionKey> {
    let dates = entryDates(doc, now, calendar: calendar)
    var keys = Set<SessionKey>()
    for (entry, date) in zip(doc.entries, dates) {
        keys.insert(SessionKey(day: calendar.startOfDay(for: date), session: entry.session))
    }
    return keys
}
