import Foundation

// Reads a workout as people write it in Apple Notes ("Push 3/14", "Bench 185x5, 185x4, 165x8") into the log's own
// format, for a note shared into Dossier. What it is not sure of is never guessed into sets: that line stays in the
// workout as a note, exactly as written, and the card shows it before anything is added.

/// How the person who wrote a note writes: from the iPhone's region and the app's settings. Kept with a shared note, so
/// the app reads it the way the card showed it.
public struct NoteStyle: Codable, Equatable, Sendable {
    /// The unit of a weight written without one: "lb" or "kg".
    public var units: String
    /// 14/3 is March 14.
    public var dayFirst: Bool
    /// 82,5 is a weight.
    public var decimalComma: Bool

    public init(units: String, dayFirst: Bool = false, decimalComma: Bool = false) {
        self.units = units
        self.dayFirst = dayFirst
        self.decimalComma = decimalComma
    }

    public init(units: String, locale: Locale) {
        let order = DateFormatter.dateFormat(fromTemplate: "Md", options: 0, locale: locale) ?? "M/d"
        let day = order.firstIndex(of: "d"), month = order.firstIndex(of: "M")
        self.init(units: units, dayFirst: day.flatMap { d in month.map { d < $0 } } ?? false,
                  decimalComma: locale.decimalSeparator == ",")
    }
}

/// A shared note, read.
public struct NoteReading: Equatable, Sendable {
    /// The workouts in the log's format, oldest first, every date with its year.
    public var log: String
    /// Which workout (its place in `log`) has a date the note did not say. Nil when the note dates them all.
    public var undated: Int?

    /// Whether there is a set or a cardio bout in it: something to add.
    public var hasWorkout: Bool {
        parseDoc(log).lines.contains { $0.kind == .cardio || ($0.kind == .exercise && !($0.sets ?? []).isEmpty) }
    }
}

/// The workouts of a note. `day`: the day of a workout the note gives no date, today unless picked. `storeIn`: the
/// unit the log is kept in.
public func readNote(_ note: String, _ now: Date, style: NoteStyle, day: DayDate? = nil, storeIn: String? = nil,
                     calendar: Calendar = .log) -> NoteReading {
    let text = normalizeImportedText(note).replacingOccurrences(of: "\u{2028}", with: "\n")
        .replacingOccurrences(of: "\u{2029}", with: "\n")
    let store = storeIn ?? style.units
    let reader = NoteReader(now: now, style: style, store: store, calendar: calendar)
    if store == style.units, reader.isLog(text) { return NoteReading(log: text, undated: nil) }
    return reader.read(text, day: day ?? DayDate(now, calendar: calendar))
}

// MARK: - Lines

private enum N {
    static let comment = Re(#"\(([^)]*)\)"#)
    static let bullet = Re(#"^\s*(?:(?:[-*\u2022\u2023\u25E6\u25AA\u25CF\u00B7\u2713\u2714\u2611\u2610]|\[[ x]?\])\s*(?=[^-\s0-9])|[-*\u2022\u2023\u25E6\u25AA\u25CF\u00B7]\s+|[0-9]{1,2}[.)]\s+(?=[a-z]))"#, "i")
    static let setLabel = Re(#"^\s*set\s*[0-9]+\s*[:.)-]?\s*(?=[0-9])"#, "i")
    static let start = Re(#"(?<![0-9a-z.,])[0-9]"#, "i")
    static let clock = Re(#"(?<![0-9])[0-9]{1,2}:[0-9]{2}(?![0-9])"#)
    static let score = Re(#"^\s*[0-9]+\s*/\s*10\s*$"#)
    /// "Pull ups BW x 10" and "Pull ups BW+25 x 8": the word belongs to the sets.
    static let body = Re(#"(?:^|\s)(?:bw|body\s?weight)\s*(\+|x)?\s*$"#, "i")
    /// Lines with one number that are about something else.
    static let other = Re(#"^(?:day|week|workout|session|phase|block|total|time|weight|body\s?weight|bw|rest|sleep|slept|energy|rpe|rir|calories|protein|steps|age|heart|hr|avg|average|start|started|end|ended|finished|duration)\b"#, "i")
    /// What is left of a set nobody could read, in what would become the name.
    static let leftOver = Re(#"[0-9]{3}|[0-9]\s*@|[0-9]\s*x\s*[0-9]|[0-9]\s*(?:lbs?|kgs?|reps?|sets?|secs?|mins?)\b"#, "i")
    /// Half of a pair of numbers before the sets: "8-" of "8-12", "4 plates x" of "4 plates x 10".
    static let cutOff = Re(#"[0-9]\s*-\s*$|[0-9a-z]\s+x\s*$"#, "i")
    static let setWord = Re(#"^(?:x|lbs?|pounds?|kgs?|kilos?|sets?|reps?|secs?|seconds?|mins?|minutes?|of|at|for|and|to|each|per)\b"#, "i")
    /// A score or a feeling, whose "8/10" is no date.
    static let rating = Re(#"^(?:rpe|rir|sleep|slept|energy|felt|feeling|mood)\b"#, "i")
    /// "Treadmill 20 min", "Run 2 mi 18:30", "Bike 30 min, 8 km".
    static let cardio = Re(#"^([a-z][a-z \-]*?)[\s:,-]+(?:([0-9]+(?:\.[0-9]+)?)\s*(km|k|mi|miles?|kilomet(?:er|re)s?)\b[\s,:-]*(?:in\s+|for\s+)?)?([0-9]{1,3})(?::([0-9]{2})|\s*(?:mins?|minutes?))(?:[\s,]+([0-9]+(?:\.[0-9]+)?)\s*(km|k|mi|miles?|kilomet(?:er|re)s?))?\s*$"#, "i")
    static let year = Re(#"^\s*(20[0-9]{2})\s*$"#)
    static let sessionMark = Re(#"\s*#[0-9]+\s*$"#)
    static let warm = Re(#"^warm(?:ing)?[\s-]*ups?$"#, "i")

    // Dates.
    private static let months = "(jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|june?|july?|aug(?:ust)?|sept?(?:ember)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)"
    static let iso = Re(#"(?<![0-9])(20[0-9]{2})-([0-9]{1,2})-([0-9]{1,2})(?![0-9])"#)
    static let slash = Re(#"(?<![0-9/.x-])([0-9]{1,2})/([0-9]{1,2})(?:/([0-9]{4}|[0-9]{2}))?(?!\s*[/x]|-?[0-9])"#, "i")
    static let dots = Re(#"(?<![0-9.])([0-9]{1,2})\.([0-9]{1,2})\.([0-9]{4}|[0-9]{2})?(?![0-9])"#)
    static let dashes = Re(#"^\s*([0-9]{1,2})-([0-9]{1,2})-([0-9]{4}|[0-9]{2})(?![0-9/-])"#)
    static let monthDay = Re(#"\b"# + months + #"\.?\s+([0-9]{1,2})(?:st|nd|rd|th)?(?![0-9a-z/-])(?:,?\s+(20[0-9]{2})(?![0-9]))?"#, "i")
    static let dayMonth = Re(#"(?<![0-9/x-])([0-9]{1,2})(?:st|nd|rd|th|\.)?\s+(?:of\s+)?"# + months + #"\b\.?(?:,?\s+(20[0-9]{2})(?![0-9]))?"#, "i")
    static let weekday = Re(#"\b(?:mon(?:day)?|tue(?:s|sday)?|wed(?:nesday)?|thu(?:r|rs|rsday)?|fri(?:day)?|sat(?:urday)?|sun(?:day)?)\b\.?"#, "i")
    static let nearDay = Re(#"^\s*(today|yesterday|mon(?:day)?|tue(?:s|sday)?|wed(?:nesday)?|thu(?:r|rs|rsday)?|fri(?:day)?|sat(?:urday)?|sun(?:day)?)\b"#, "i")
    static let monthOrder = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
    static let weekdayOrder = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"]
}

private struct NoteDate {
    var day: DayDate
    /// What else the line says: the workout's name, or its first exercise.
    var rest: String
    /// A line that is certainly a date: the month in words or a year. "3/14 Push" may also be a remark ("5/5 felt
    /// good"), so without this it counts only at the top of a paragraph.
    var sure: Bool
}

private struct NoteReader {
    let now: Date
    let style: NoteStyle
    let store: String
    let calendar: Calendar
    var today: DayDate { DayDate(now, calendar: calendar) }

    init(now: Date, style: NoteStyle, store: String, calendar: Calendar) {
        self.now = now
        self.style = style
        self.store = store
        self.calendar = calendar
    }

    /// One workout while it is being read.
    private struct Work {
        var day: DayDate?
        var name: String?
        var lines: [String] = []
        var hasSets = false
        /// The note's own title stands in `lines`, over the workout's name.
        var titled = false
        /// The exercise the last line was, for sets that stand on lines of their own.
        var last: (name: String, sets: [NoteSet], notes: [String])?
    }

    // MARK: A whole note

    /// Whether the text already is a log, as Dossier exports it, with nothing in it this reader would read better.
    func isLog(_ text: String) -> Bool {
        let doc = parseDoc(text)
        guard !doc.entries.isEmpty, let first = doc.lines.first(where: { $0.kind != .blank }),
              first.kind == .date || first.kind == .header,
              importReview(text, now: now, calendar: calendar).allSatisfy(\.informational) else { return false }
        return doc.entries.allSatisfy { entry in
            entry.lines.contains { $0.kind == .cardio || ($0.kind == .exercise && !($0.sets ?? []).isEmpty) }
        } && doc.lines.allSatisfy { line in
            switch line.kind {
            case .note:
                return sets(line.text, title: false) == nil && cardio(line.text) == nil && date(line.text, headerYear: nil) == nil
            case .exercise: return line.inherited || logged(line.text) != nil
            default: return true
            }
        }
    }

    func read(_ text: String, day: DayDate) -> NoteReading {
        let lines = text.components(separatedBy: "\n").map { $0.jsTrim() }
        var works: [Work] = []
        var headerYear: Int?
        var standing = true
        var pending: (name: String, notes: [String])?

        func change(_ edit: (inout Work) -> Void) {
            if works.isEmpty { works.append(Work()) }
            edit(&works[works.count - 1])
        }
        func add(_ line: String, sets: Bool) {
            change { work in
                work.lines.append(line)
                if sets { work.hasSets = true }
                work.last = nil
            }
        }
        func note(_ line: String) {
            change { work in
                // Before the first exercise a line could be read as the workout's name; in brackets it never is.
                let plain = work.hasSets && isPlainNote(line)
                work.lines.append(plain ? line : "(" + cleanNote(line) + ")")
                work.last = nil
            }
        }
        func addSets(_ found: NoteSets) {
            var name = found.name, notes = found.notes
            if name.isEmpty, let waiting = pending {
                name = waiting.name
                notes = waiting.notes + notes
            }
            pending = nil
            if name.isEmpty {
                // More sets of the exercise above: "Bench", "185x5", "185x4".
                guard var last = works.last?.last else { return note(found.raw) }
                last.sets += found.sets
                last.notes += found.notes
                change { work in
                    work.lines[work.lines.count - 1] = written(last.name, last.sets, last.notes)
                    work.last = last
                }
                return
            }
            change { work in
                work.lines.append(written(name, found.sets, notes))
                work.last = (name: name, sets: found.sets, notes: notes)
                work.hasSets = true
            }
        }

        for (i, line) in lines.enumerated() {
            if line.isEmpty {
                standing = true
                continue
            }
            defer { standing = false }
            if let y = N.year.exec(line), let year = y[1].flatMap({ Int($0) }) {
                headerYear = year
                continue
            }
            let heading = date(line, headerYear: headerYear).flatMap { $0.sure || standing || $0.rest.isEmpty ? $0 : nil }
            // "Push - 3/14" on top of a workout is its heading, and "Dips-10/10/" a line of a log.
            if heading == nil || line.hasSuffix("/"), let kept = logged(line) ?? cardio(line) {
                pending = nil
                add(kept, sets: true)
                continue
            }
            let untitled = works.last.map { $0.name == nil && !$0.hasSets } ?? true
            if let found = heading {
                pending = nil
                let inline = logged(found.rest) ?? cardio(found.rest)
                let sets = inline == nil ? self.sets(found.rest, title: true) : nil
                let name = inline == nil && sets == nil && !found.rest.isEmpty ? found.rest : nil
                if let open = works.last, open.day == nil, !open.hasSets {
                    // "Push" and the date under it are one heading. A title over a dated one ("Gym log") is a note.
                    var work = open
                    work.day = found.day
                    if let title = open.name, name != nil || (found.rest.isEmpty && isTitle(lines, after: i)) {
                        work.lines.insert("(" + cleanNote(title) + ")", at: 0)
                        work.titled = true
                        work.name = nil
                    }
                    if let name { work.name = name }
                    works[works.count - 1] = work
                } else {
                    works.append(Work(day: found.day, name: name))
                }
                if let inline { add(inline, sets: true) }
                if let sets { addSets(sets) }
                continue
            }
            if let found = sets(line, title: untitled) {
                addSets(found)
                continue
            }
            let body = unbulleted(line).jsTrim()
            if hasSetsOnly(lines[(i + 1)...].first { !$0.isEmpty }), !writtenName(body).isEmpty {
                var notes: [String] = []
                let name = N.comment.replace(body, all: true) { m in
                    notes.append((m[1] ?? "").jsTrim())
                    return " "
                }
                pending = (name: name.jsTrim().droppingTail, notes: notes.filter { !$0.isEmpty })
                continue
            }
            if untitled, body.count <= 40, works.last.map({ $0.lines.count == ($0.titled ? 1 : 0) }) ?? true,
               !writtenDay(body).isEmpty {
                change { $0.name = body }
            } else {
                note(line)
            }
        }
        return write(works, day: day)
    }

    /// A line of sets with no exercise named: it belongs to the line above it.
    private func hasSetsOnly(_ line: String?) -> Bool {
        guard let line, logged(line) == nil, date(line, headerYear: nil) == nil else { return false }
        return sets(line, title: false)?.name.isEmpty == true
    }

    /// Whether the line after line `i` names the workout: "3/14", then "Push".
    private func isTitle(_ lines: [String], after i: Int) -> Bool {
        let next = lines[(i + 1)...].filter { !$0.isEmpty }.prefix(2)
        guard let line = next.first, line.count <= 40, logged(line) == nil, cardio(line) == nil,
              date(line, headerYear: nil) == nil, sets(line, title: true) == nil else { return false }
        return next.count < 2 || !hasSetsOnly(next.last)
    }

    private func write(_ works: [Work], day: DayDate) -> NoteReading {
        let kept = works.enumerated().sorted {
            let a = $0.element.day ?? day, b = $1.element.day ?? day
            return a == b ? $0.offset < $1.offset : a < b
        }.map(\.element)
        var seen: [DayDate: Int] = [:]
        let texts = kept.map { work -> String in
            let on = work.day ?? day
            seen[on, default: 0] += 1
            let session = seen[on] ?? 1
            var out = ["\(on.month)/\(on.day)/" + String(format: "%02d", on.year % 100) + (session > 1 ? " #\(session)" : "")]
            let name = work.name.map { writtenDay(properName(N.sessionMark.replace($0, with: ""))) } ?? ""
            if !name.isEmpty { out.append(name) }
            return (out + work.lines).joined(separator: "\n")
        }
        return NoteReading(log: texts.isEmpty ? "" : texts.joined(separator: "\n\n") + "\n",
                           undated: kept.firstIndex { $0.day == nil })
    }

    /// A line the log would keep as a note, in place, below the exercises.
    private func isPlainNote(_ line: String) -> Bool {
        let doc = readDoc("1/1/26\nPush\nBench-1-1/\n" + line)
        return doc.entries.count == 1 && doc.lines.last?.kind == .note
    }

    /// `line` when it already is a line of a log ("Bench-185-5/185-4/", cardio, "Superset:"), its weights in the unit
    /// the log is kept in. Nil for anything else.
    private func logged(_ line: String) -> String? {
        guard !line.isEmpty else { return nil }
        let doc = readDoc("1/1/26\nPush\n" + line)
        guard doc.lines.count == 3 else { return nil }
        let read = doc.lines[2]
        if read.kind == .cardio || read.kind == .superset { return line }
        guard read.kind == .exercise, read.flags.isEmpty, read.shorthand == nil, normalizeDashes(line).contains("/"),
              let name = read.name, name.first.map({ $0.isLetter || $0.isNumber }) == true, name != "Push",
              let found = read.sets, !found.isEmpty,
              // "Lat raise 20-15/20-15" has its weight in the name.
              name.split(separator: " ").last?.contains(where: \.isNumber) != true else { return nil }
        guard store != style.units else { return line }
        let inputs = found.compactMap(SetInput.logged)
        guard inputs.count == found.count, let notes = lineNotes(line) else { return nil }
        let to = WeightScale(from: store, to: style.units)
        let sets = zip(inputs, notes.sets).map { set, note -> String in
            var set = set
            set.weight = to.input(set.weight)
            var words = SetWords(note)
            for i in words.drops.indices { words.drops[i].weight = to.input(words.drops[i].weight) }
            return set.logText + (words.written.map { " (\($0))" } ?? "")
        }
        let said = notes.exercise.filter { !N.warm.test($0) }.map { " (\($0))" }.joined()
        return name + (read.warmup ? " (warm-up)" : "") + "-" + sets.joined(separator: "/") + "/" + said
    }

    /// "- [ ] Bench" without what only draws the list.
    private func unbulleted(_ line: String) -> String { N.bullet.replace(N.bullet.replace(line, with: ""), with: "") }

    /// "Treadmill 20 min" as the log keeps cardio. Something that is not known as cardio needs ten minutes and a short
    /// name, and a time like 18:30 may be a clock's.
    private func cardio(_ raw: String) -> String? {
        guard let m = N.cardio.exec(unbulleted(normalizeDashes(raw)).jsTrim()), let name = m[1]?.jsTrim(),
              let whole = m[4].flatMap({ Double($0) }), !N.other.test(name) else { return nil }
        let seconds = whole * 60 + (m[5].flatMap { Double($0) } ?? 0)
        let known = importedCardio(name, seconds: 1, weighted: false, distance: nil, metric: false) != nil
        guard known || (m[5] == nil && name.split(separator: " ").count <= 3) else { return nil }
        let word = (m[3] ?? m[7]).map { $0.lowercased() == "k" ? "km" : $0 }
        let distance = (m[2] ?? m[6]).flatMap { Double($0) }.flatMap { n in
            word.flatMap(ImportedDistance.unit).map { ImportedDistance(value: n, unit: $0) }
        }
        return importedCardio(name, seconds: seconds, weighted: false, distance: distance, metric: style.units == "kg")?.logText
    }

    private func written(_ name: String, _ sets: [NoteSet], _ notes: [String]) -> String {
        let warm = notes.contains(where: N.warm.test)
        let done = sets.map { $0.logText(store) }.joined(separator: "/")
        let said = notes.filter { !N.warm.test($0) }.map { " (" + cleanNote($0) + ")" }.joined()
        return writtenName(properName(name)) + (warm ? " (warm-up)" : "") + "-" + done + "/" + said
    }

    // MARK: Dates

    /// The date on a line that is a workout's heading.
    private func date(_ raw: String, headerYear: Int?) -> NoteDate? {
        // "14. March" is a date, "1. Bench" a list.
        let plain = normalizeDashes(raw)
        let line = (N.dayMonth.test(plain) ? plain : unbulleted(plain)).jsTrim()
        guard line.count <= 80, !N.rating.test(line) else { return nil }
        func found(_ whole: String?, _ month: Int?, _ day: Int?, _ year: String?, words: Bool = false) -> NoteDate? {
            guard let whole, let month, let day, let cut = line.range(of: whole) else { return nil }
            let typed = year.flatMap { Int($0) }.map { $0 < 100 ? $0 + 2000 : $0 }
            guard let on = resolve(month, day, typed ?? headerYear) else { return nil }
            let left = N.weekday.replace(line.replacingCharacters(in: cut, with: " "), all: true, with: " ")
            let rest = left.collapsingJSSpaces().trimmingCharacters(in: Self.edges)
            return NoteDate(day: on, rest: rest, sure: words || typed != nil)
        }
        func month(_ word: String?) -> Int? {
            word.flatMap { N.monthOrder.firstIndex(of: String($0.lowercased().prefix(3))) }.map { $0 + 1 }
        }
        if let m = N.iso.exec(line) { return found(m[0], m[2].flatMap { Int($0) }, m[3].flatMap { Int($0) }, m[1]) }
        if let m = N.monthDay.exec(line), let hit = found(m[0], month(m[1]), m[2].flatMap { Int($0) }, m[3], words: true) {
            return hit
        }
        if let m = N.dayMonth.exec(line), let hit = found(m[0], month(m[2]), m[1].flatMap { Int($0) }, m[3], words: true) {
            return hit
        }
        if let m = N.slash.exec(line) ?? N.dashes.exec(line), let a = m[1].flatMap({ Int($0) }), let b = m[2].flatMap({ Int($0) }) {
            // "Curl 25 10/10/10" is three sets of ten.
            let threeSame = m[3].flatMap { Int($0) } == a && a == b
            let first = style.dayFirst ? found(m[0], b, a, m[3]) : found(m[0], a, b, m[3])
            let hit = first ?? (style.dayFirst ? found(m[0], a, b, m[3]) : found(m[0], b, a, m[3]))
            guard let hit else { return nil }
            return threeSame && hit.rest.contains(where: \.isNumber) ? nil : hit
        }
        if let m = N.dots.exec(line), let hit = found(m[0], m[2].flatMap { Int($0) }, m[1].flatMap { Int($0) }, m[3]) {
            return hit
        }
        return nearDay(line)
    }

    private static let edges = CharacterSet(charactersIn: " \t-:,.|@()[]&")

    /// "Monday push", "Yesterday": the latest such day. Only a short line with nothing numeric in it.
    private func nearDay(_ line: String) -> NoteDate? {
        guard let m = N.nearDay.exec(line), let word = m[1]?.lowercased(), !line.contains(where: \.isNumber) else { return nil }
        let rest = String(line.jsTrim().dropFirst(word.count)).trimmingCharacters(in: Self.edges)
        guard rest.split(separator: " ").count <= 4 else { return nil }
        let start = calendar.startOfDay(for: now)
        let back: Int
        switch word {
        case "today": back = 0
        case "yesterday": back = 1
        default:
            guard let index = N.weekdayOrder.firstIndex(of: String(word.prefix(3))) else { return nil }
            back = (calendar.component(.weekday, from: start) - 1 - index + 7) % 7
        }
        return calendar.date(byAdding: .day, value: -back, to: start).map {
            NoteDate(day: DayDate($0, calendar: calendar), rest: rest, sure: false)
        }
    }

    /// The day meant: with no year, the last time that date came by.
    private func resolve(_ month: Int, _ day: Int, _ year: Int?) -> DayDate? {
        guard (1...12).contains(month), (1...31).contains(day) else { return nil }
        func real(_ year: Int) -> DayDate? {
            let made = calendar.date(from: DateComponents(year: year, month: month, day: day)).map { DayDate($0, calendar: calendar) }
            return made == DayDate(year: year, month: month, day: day) ? made : nil
        }
        if let year { return real(year) }
        // Eight years hold every date, February 29 too.
        return (0...8).lazy.compactMap { real(today.year - $0) }.first { $0 <= today }
    }

    // MARK: Sets

    /// The exercise on a line and its sets. An empty name: the line has sets only. `title`: the line stands where a
    /// workout's name does, so "Push 2" is one and not two reps.
    func sets(_ raw: String, title: Bool) -> NoteSets? {
        var notes: [String] = []
        var line = N.comment.replace(normalizeDashes(raw), all: true) { m in
            let note = (m[1] ?? "").jsTrim()
            if !note.isEmpty { notes.append(note) }
            return " "
        }
        line = N.setLabel.replace(unbulleted(line), with: "").jsTrim()
        guard line.count <= 200, !N.clock.test(line), !N.score.test(line) else { return nil }
        let whole = line.asNSString
        let starts = N.start.regex.matches(in: line, range: NSRange(location: 0, length: whole.length)).map(\.range.location)
        for at in starts {
            var name = whole.substring(to: at).jsTrim()
            var added = false
            if let body = N.body.exec(name) {
                added = body[1] == "+"
                name = N.body.replace(name, with: "").jsTrim()
            }
            let cut = N.cutOff.test(name)
            name = name.droppingTail
            var scanner = SetScanner(whole.substring(from: at), style, added: added)
            guard let sets = scanner.read() else { continue }
            if sets.lone, title || name.isEmpty || N.other.test(name) { return nil }
            // Something numeric before the sets that could not be read must not vanish into a name ("185x 5, 185x4").
            if N.other.test(name) || (!name.isEmpty && writtenName(name).isEmpty) || name.contains(where: { "/,;".contains($0) })
                || N.leftOver.test(name) || cut {
                return nil
            }
            return NoteSets(name: name, sets: sets.sets, notes: notes, raw: raw)
        }
        // "3x10 squats".
        let words = line.split(separator: " ").map(String.init)
        guard starts.first == 0, let cut = words.firstIndex(where: { $0.first?.isLetter == true && $0.lowercased() != "x" }) else { return nil }
        for end in cut..<words.count {
            let name = words[end...].joined(separator: " ").droppingTail
            guard words[end].first?.isLetter == true, !name.contains(where: \.isNumber), !N.other.test(name),
                  !N.setWord.test(words[end]), !writtenName(name).isEmpty else { continue }
            var scanner = SetScanner(words[..<end].joined(separator: " "), style, added: false)
            guard let sets = scanner.read(), !sets.lone else { continue }
            return NoteSets(name: name, sets: sets.sets, notes: notes, raw: raw)
        }
        return nil
    }
}

private struct NoteSets {
    var name: String
    var sets: [NoteSet]
    var notes: [String]
    var raw: String
}

private struct NoteSet {
    struct Load {
        var value: Double
        var unit: String
        var pair = false
    }
    enum Done {
        case reps(Double)
        case seconds(Double)
        case failure
    }
    var load: Load?
    var done: Done
    var rpe: String?

    /// The set as the log writes it, its weight in the unit the log is kept in.
    func logText(_ store: String) -> String {
        let weight = load.map { Weight.number(WeightScale(from: store, to: $0.unit).stored($0.value)) }
        let pair = load?.pair ?? false
        let set: SetInput
        switch done {
        case let .reps(n): set = SetInput(weight: weight, pair: pair, count: n)
        case let .seconds(n): set = SetInput(weight: weight, pair: pair, measure: .seconds(n))
        case .failure: set = SetInput(weight: weight, pair: pair, reps: 0, failure: true)
        }
        return set.logText + (rpe.map { " (@\($0))" } ?? "")
    }
}

/// Reads what stands after an exercise's name, piece by piece. Everything has to make sense, or none of it is read.
private struct SetScanner {
    private var rest: String
    private let units: String
    private var load: NoteSet.Load?
    /// A weight that has no reps yet.
    private var waiting = false
    private var out: [NoteSet] = []

    init(_ text: String, _ style: NoteStyle, added: Bool) {
        units = style.units
        rest = Self.tidy(text, style)
        // "BW+25 x 8": 25 is a weight, however small.
        if added { rest = S.number.replace(rest) { ($0[1] ?? "") + "w" } }
    }

    /// The words of a set as one letter each: l and k for pounds and kilograms, t seconds, n minutes, f to failure.
    private static func tidy(_ text: String, _ style: NoteStyle) -> String {
        var s = text.lowercased().replacingOccurrences(of: "\u{00D7}", with: "x").replacingOccurrences(of: "*", with: "x")
            .replacingOccurrences(of: "\u{2715}", with: "x")
        if style.decimalComma { s = S.comma.replace(s, all: true) { ($0[1] ?? "") + "." + ($0[2] ?? "") } }
        for (pattern, letter) in S.words { s = pattern.replace(s, all: true, with: letter) }
        return S.times.replace(s, all: true, with: "x").collapsingJSSpaces().jsTrim().trimmingCharacters(in: CharacterSet(charactersIn: ".,;/"))
    }

    /// `lone`: one bare number and nothing else, which is a set only after an exercise's name.
    mutating func read() -> (sets: [NoteSet], lone: Bool)? {
        // "60s, 45s" is a plank; "60s x 10" a pair of dumbbells.
        if S.held.test(rest) { rest = rest.replacingOccurrences(of: "s", with: "t") }
        let lone = S.alone.test(rest)
        while true {
            rest = S.gap.replace(rest, with: "")
            if rest.isEmpty { break }
            guard step(), out.count <= 60 else { return nil }
        }
        guard !waiting, !out.isEmpty else { return nil }
        return (sets: out, lone: lone)
    }

    /// The groups of `pattern` at the start of what is left, which is then done with.
    private mutating func take(_ pattern: Re) -> [String?]? {
        guard let m = pattern.exec(rest), let whole = m[0] else { return nil }
        rest = String(rest.dropFirst(whole.count))
        return m
    }

    private func weigh(_ value: String?, _ mark: String?) -> NoteSet.Load? {
        guard let n = value.flatMap({ Double($0) }), n > 0, n < 5000 else { return nil }
        return NoteSet.Load(value: n, unit: mark == "k" ? "kg" : mark == "l" ? "lb" : units, pair: mark == "s")
    }

    private mutating func add(_ count: Int, _ load: NoteSet.Load?, _ done: NoteSet.Done) -> Bool {
        guard (1...20).contains(count) else { return false }
        if case let .reps(n) = done, n <= 0 || n > 200 || n * 2 != (n * 2).rounded() { return false }
        out += Array(repeating: NoteSet(load: load, done: done), count: count)
        self.load = load
        waiting = false
        return true
    }

    private func number(_ s: String?) -> Double { s.flatMap { Double($0) } ?? 0 }
    private func count(_ s: String?) -> Int { s.flatMap { Int($0) } ?? 0 }

    private mutating func step() -> Bool {
        // How hard the sets just read were: "@8", "RPE 8".
        if !out.isEmpty, !waiting, let m = take(S.rpe), let rpe = m[1] {
            out[out.count - 1].rpe = rpe
            return true
        }
        // "3x10 @ 135", "3x10 at 60 kg". "5x5 @8" is how hard it was.
        if let at = S.setsAt.exec(rest), count(at[1]) <= 12, at[4] != nil || number(at[3]) > 10, let m = take(S.setsAt) {
            guard let weight = weigh(m[3], m[4]) else { return false }
            return add(count(m[1]), weight, .reps(number(m[2])))
        }
        if let m = take(S.chain) {
            let more = (m[3] ?? "").split(separator: "x").map(String.init)
            guard more.count > 2 else {
                // Three numbers: weight, reps, sets ("20x15x3"), or sets, reps, weight ("3x10x135").
                let a = number(m[1]), c = number(more[1])
                if m[4] != nil || (m[2] == nil && a <= 12 && a == a.rounded() && c > a) {
                    guard m[2] == nil, let weight = weigh(more[1], m[4]) else { return false }
                    return add(count(m[1]), weight, .reps(number(more[0])))
                }
                guard let weight = weigh(m[1], m[2]) else { return false }
                return add(count(more[1]), weight, .reps(number(more[0])))
            }
            // "185x5x5x4": the reps of one set after another.
            guard m[4] == nil, let weight = weigh(m[1], m[2]) else { return false }
            return more.allSatisfy { add(1, weight, .reps(number($0))) }
        }
        if let m = take(S.two) {
            let first = number(m[1]), mark = m[4]
            if mark == "l" || mark == "k" {
                // "10x185lb": reps, then the weight.
                guard m[2] == nil, let weight = weigh(m[3], mark) else { return false }
                return add(1, weight, .reps(first))
            }
            let done: NoteSet.Done
            switch (m[3], mark) {
            case ("f"?, _): done = .failure
            case (let n, "t"?), (let n, "s"?): done = .seconds(number(n))
            case (let n, "n"?): done = .seconds(number(n) * 60)
            case (let n, _): done = .reps(number(n))
            }
            let sets = m[2] == nil && first == first.rounded() && (first <= 6 || (waiting && first <= 12))
            guard sets else {
                guard let weight = weigh(m[1], m[2]) else { return false }
                return add(1, weight, done)
            }
            if waiting { return add(Int(first), load, done) }
            // "3x10 135".
            if let w = S.after.exec(rest), w[2] != nil || number(w[1]) >= 20 {
                _ = take(S.after)
                guard let weight = weigh(w[1], w[2]) else { return false }
                return add(Int(first), weight, done)
            }
            return add(Int(first), nil, done)
        }
        // "185-5".
        if let m = take(S.dash) {
            guard m[2] != nil || (number(m[1]) >= 15 && number(m[1]) > number(m[3])), let weight = weigh(m[1], m[2]) else { return false }
            return add(1, weight, .reps(number(m[3])))
        }
        // A weight, then its sets: "135 3x10", "60s 10, 9", "185: 5, 5, 4".
        if !waiting, let m = S.before.exec(rest) {
            let weight = number(m[1]), reps = number(m[4])
            if m[2] != nil || m[3]?.contains(":") == true || m[5] != nil || (weight >= 20 && weight >= 2 * reps) {
                rest = String(rest.dropFirst((m[1] ?? "").count + (m[2] ?? "").count + (m[3] ?? "").count))
                guard let next = weigh(m[1], m[2]) else { return false }
                load = next
                waiting = true
                return true
            }
        }
        if let m = take(S.time) { return add(1, load, .seconds(number(m[1]) * (m[2] == "n" ? 60 : 1))) }
        if take(S.fail) != nil { return add(1, load, .failure) }
        if let m = take(S.bare) {
            let reps = number(m[1])
            return reps <= (load == nil ? 100 : 60) && add(1, load, .reps(reps))
        }
        return false
    }
}

private enum S {
    private static let n = #"([0-9]+(?:\.[0-9]+)?)"#
    static let number = Re("^" + n)
    static let comma = Re(#"([0-9]{2,3}),(25|5|75)(?=\s*(?:kg|lb|x|@|$))"#)
    static let words: [(Re, String)] = [
        (Re(#"(?<=[0-9])\s*(?:kilograms?|kilos?|kgs?)(?![a-wyz])"#), "k"),
        (Re(#"(?<=[0-9])\s*(?:pounds?|lbs?|#)(?![a-wyz])\.?"#), "l"),
        (Re(#"(?<=[0-9])\s*(?:seconds?|secs?)(?![a-wyz])"#), "t"),
        (Re(#"(?<=[0-9])\s*(?:minutes?|mins?)(?![a-wyz])"#), "n"),
        (Re(#"(?<![a-z])(?:to\s+)?(?:failure|fail|amrap)(?![a-z])"#), "f"),
        (Re(#"(?<=[0-9])\s*sets?\s*(?:of|x)?\s*(?=[0-9])"#), "x"),
        (Re(#"(?<![a-wyz])\s*reps?(?![a-wyz])"#), ""),
        (Re(#"\s*(?:@|\bat\b)\s*"#), "@"),
        (Re(#"\s*\bfor\b\s*"#), "x"),
        (Re(#"(?<=x\s?[0-9])\s*sets?$"#), ""),
    ]
    static let times = Re(#"\s*x\s*"#)
    static let gap = Re(#"^(?:[\s,;/+&]+|(?:and|then)\b)+"#)
    static let held = Re(#"^[0-9]+s(?:[\s,;/]+[0-9]+s)*$"#)
    static let alone = Re(#"^[0-9]+(?:\.[0-9]+)?$"#)
    static let rpe = Re(#"^(?:@(?:rpe)?\s*|rpe\s*)((?:[5-9]|10)(?:\.5)?)(?![0-9.xlks])"#)
    static let setsAt = Re(#"^([0-9]+)x"# + n + "@" + n + #"([lk])?(?![0-9.x])"#)
    static let chain = Re("^" + n + #"([lksw])?((?:x[0-9]+(?:\.5)?){2,})([lk])?(?![0-9.x])"#)
    static let two = Re("^" + n + #"([lksw])?x(f|[0-9]+(?:\.[0-9]+)?)([lktns])?(?![0-9.xa-z])"#)
    static let after = Re(#"^\s+"# + n + #"([lk])?(?![0-9.x])"#)
    static let dash = Re("^" + n + #"([lksw])?\s*-\s*([0-9]+(?:\.5)?)(?![0-9.x-])"#)
    /// Groups: the weight, its mark, what stands between, the number after it, and "x" when that begins sets.
    static let before = Re("^" + n + #"([lksw])?([\s:]+-?\s*)([0-9]+)(x)?"#)
    static let time = Re("^" + n + #"([tn])(?![0-9a-z])"#)
    static let fail = Re(#"^f(?![a-z])"#)
    static let bare = Re(#"^([0-9]+(?:\.5)?)(?![0-9.a-z@:-])"#)
}

private extension String {
    /// An exercise's name without the mark before its sets: "Bench:", "Bench -".
    var droppingTail: String { trimmingCharacters(in: CharacterSet(charactersIn: " \t:-,.=@|")) }
}

// MARK: - What the card shows

/// One workout of a read note, in words.
public struct NoteDay: Equatable, Sendable {
    public enum Row: Equatable, Sendable {
        /// "Bench", its sets ("185 × 5", "10 reps") and what was written beside them.
        case exercise(name: String, sets: [String], notes: [String])
        case cardio(name: String, detail: String)
        /// A line that stays as it was written.
        case note(String)
    }

    public var day: DayDate
    public var name: String?
    public var rows: [Row]
}

extension NoteReading {
    /// The workouts as they will stand in the log, in its order.
    public func days(_ now: Date, calendar: Calendar = .log) -> [NoteDay] {
        let doc = parseDoc(log)
        return zip(doc.entries, entryDates(doc, now, calendar: calendar)).map { entry, date in
            NoteDay(day: DayDate(date, calendar: calendar), name: entry.dayRaw.map(properName),
                    rows: entry.lines.dropFirst().compactMap { row($0) })
        }
    }

    private func row(_ line: Line) -> NoteDay.Row? {
        switch line.kind {
        case .exercise:
            let notes = lineNotes(line.text)
            // A drop stands with its set.
            let said = (notes?.sets ?? []).map { note -> String? in
                var words = SetWords(note)
                words.drops = []
                return words.written
            }
            return .exercise(name: properName(line.name ?? "") + (line.warmup ? " (warm-up)" : ""),
                             sets: (line.sets ?? []).compactMap(SetInput.logged).map(pill),
                             notes: ((notes?.exercise ?? []) + said.compactMap { $0 }).filter { !N.warm.test($0) })
        case .cardio:
            return line.cardio.map { .cardio(name: $0.name, detail: $0.summary) }
        case .note:
            let text = line.text.jsTrim()
            let inBrackets = text.hasPrefix("(") && text.hasSuffix(")") && text.dropFirst().dropLast().allSatisfy { !"()".contains($0) }
            return .note(inBrackets ? String(text.dropFirst().dropLast()) : text)
        default:
            return nil
        }
    }

    private func pill(_ set: SetInput) -> String {
        if !set.drops.isEmpty { return ([set.plain] + set.drops).map(pill).joined(separator: " \u{2193} ") }
        guard case let .number(n)? = set.weight else {
            return set.weightText.map { $0 + " \u{00D7} " + set.repsText } ?? set.repsPhrase
        }
        return jsNumber((n * 100).rounded() / 100) + " \u{00D7} " + set.repsText
    }
}
