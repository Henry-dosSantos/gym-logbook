import Foundation

// A Markdown export of the whole log, written to be pasted into Claude or another AI for analysis: what was
// lifted, in what order, with the progress per exercise up front. Reads a Doc, writes text. No UIKit.

// MARK: - Dates

/// The date of every entry (index for index). An entry written with a year ("12/2/26") has it. For the others the
/// year is worked out from the end: the newest entry is in now's year, or the one before when that would be in
/// the future, and each step back that jumps from an early month to a late one (a Jan entry, then Dec before it)
/// crosses into the previous year. "Jumps" means six months or more, as in the parser's backwards-date check, so
/// one mistyped date cannot shift every older year. An entry without a year right before one with a year is placed
/// on or before it: in that entry's year, or the one before when its month and day are later.
///
/// The header year is not used: the walk already puts the newest entry in the latest year that is not in the
/// future, so anchoring the oldest run to a header year could only move entries later, into the future, or (when
/// the header is stale) to a wrong earlier year.
public func entryDates(_ doc: Doc, _ now: Date, calendar: Calendar = .log) -> [Date] {
    let entries = doc.entries
    guard let newest = entries.last else { return [] }
    let today = calendar.startOfDay(for: now)
    let nowYear = calendar.component(.year, from: today)
    let (nowMonth, nowDay) = calendar.monthDay(today)

    return doc.cache.realDates(doc, calendar, today: today) {
        // Years per entry, newest to oldest.
        var years = [Int](repeating: nowYear, count: entries.count)
        for i in stride(from: entries.count - 1, through: 0, by: -1) {
            let entry = entries[i]
            if let written = entry.year {
                years[i] = written
            } else if entry === newest {
                years[i] = (entry.month, entry.day) > (nowMonth, nowDay) ? nowYear - 1 : nowYear
            } else {
                let next = entries[i + 1]
                if next.year != nil {
                    years[i] = (entry.month, entry.day) > (next.month, next.day) ? years[i + 1] - 1 : years[i + 1]
                } else {
                    years[i] = entry.month - next.month >= 6 ? years[i + 1] - 1 : years[i + 1]
                }
            }
        }
        return years
    }
}

// MARK: - Formatting

private func formatter(_ pattern: String, _ calendar: Calendar) -> DateFormatter {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.calendar = calendar
    f.timeZone = calendar.timeZone
    f.dateFormat = pattern
    return f
}

private func cleanName(_ name: String) -> String {
    var out = ""
    var depth = 0
    for c in name {
        if c == "(" { depth += 1 } else if c == ")" { if depth > 0 { depth -= 1 } } else if depth == 0 { out.append(c) }
    }
    return out.trimmingCharacters(in: .whitespaces).collapsingJSSpaces()
}

private func weightText(_ w: Weight?) -> String {
    switch w {
    case nil: return "BW"
    case .max: return "max"
    case let .band(band): return band.phrase
    case let .number(n): return jsNumber(n)
    }
}

/// "290×4", "BW×10", "max×8", "60 s", "25×60 s". Nil for a set with nothing in it.
private func setText(_ set: SetEntry, markPair: Bool, scale: WeightScale) -> String? {
    var out: String
    if let seconds = set.seconds {
        out = (set.weight == nil ? "" : weightText(scale.weight(set.weight)) + "×") + jsNumber(seconds) + " s"
    } else if let distance = set.distance {
        out = (set.weight == nil ? "" : weightText(scale.weight(set.weight)) + "×") + distance.phrase
    } else if let reps = set.reps {
        out = weightText(scale.weight(set.weight)) + "×" + jsNumber(reps)
    } else if set.weight != nil {
        out = weightText(scale.weight(set.weight))
    } else {
        return nil
    }
    if markPair && set.pair { out += " (pair)" }
    return out
}

/// The set with the highest estimated 1RM (ties: heavier). Without any weighted set, the one with the most reps.
/// For an assisted exercise, the one with the least help and no estimate.
private func bestSet(_ sets: [SetEntry], assisted: Bool) -> (set: SetEntry, oneRm: Double?)? {
    if assisted {
        let scored = sets.compactMap { s in s.reps.flatMap { assistedScore(s.weight, $0) }.map { (set: s, score: $0) } }
        if let top = scored.max(by: { $0.score < $1.score }) { return (top.set, nil) }
    }
    var best: (SetEntry, Double)?
    for s in sets {
        guard let w = s.weight?.value, let r = s.reps, let e = estimate1RM(w, r) else { continue }
        if let b = best, e < b.1 || (e == b.1 && w <= b.0.weight!.value!) { continue }
        best = (s, e)
    }
    if let best { return (best.0, best.1) }
    let rest = sets.filter { $0.reps != nil || $0.measure != nil }
    guard let pick = rest.max(by: { ($0.reps ?? $0.measure?.value ?? 0) < ($1.reps ?? $1.measure?.value ?? 0) }) else { return nil }
    return (pick, nil)
}

private func rounded(_ d: Double?) -> String { d.map { jsNumber(jsRound($0)) } ?? "–" }

private func tagWords(_ tags: DayTags) -> [String] {
    var words: [String] = []
    switch tags.effort {
    case .full: break
    case .light: words.append("Light")
    case .maintain: words.append("Maintain")
    }
    // Every workout names its place, so a reader (or an AI) can compare like with like.
    words.append(tags.place.title)
    return words
}

// MARK: - Export

/// The log as Markdown: a header, how to read it, progress per exercise, then every workout, newest first.
/// `units` specifies the display unit for a readable copy.
public func readableExport(_ doc: Doc, _ settings: Settings, _ now: Date, units: String = "lb",
                           calendar: Calendar = .log, from storedUnit: String? = nil) -> String {
    let scale = WeightScale(from: storedUnit ?? units, to: units)
    let long = formatter("EEE, MMM d, yyyy", calendar)
    let short = formatter("MMM d", calendar)
    let dates = entryDates(doc, now, calendar: calendar)
    var out = "# Training log\n\n"
    guard let first = dates.first, let last = dates.last else {
        return out + "Exported \(long.string(from: now)) · weights in \(units)\n\nNo workouts yet.\n"
    }
    let count = doc.entries.count
    out += "Exported \(long.string(from: now)) · \(count) workout\(count == 1 ? "" : "s") from "
        + "\(long.string(from: first)) to \(long.string(from: last)) · weights in \(units)\n\n"
    out += "How to read this: each workout lists its exercises in order, one set per entry as weight × reps. "
        + "\"BW\" is bodyweight. \"(pair)\" means dumbbells and the weight is per hand. \"max\" is the whole stack. "
        + (exerciseList(doc, settings.aliases).contains { isAssisted($0.key) }
            ? "For an assisted exercise the weight is the help the machine gives, so less is better. " : "")
        + "Tags after the day: Light (about 85% of normal weight, one fewer set), Maintain (same weights, one fewer "
        + "set), then where it was: Gym (the main gym, full equipment), Apartment (a small apartment gym with limited equipment), Home (training at home, with its own bar and "
        + "plates)" + customPlaces(doc).map { ", " + $0.title }.joined() + ".\n\n"

    // Progress.
    var rows: [String] = []
    for ex in exerciseList(doc, settings.aliases) {
        let sessions = referenceSessions(doc, ex.key, doc.entries.count, settings.aliases)
        guard let firstSession = sessions.first, let lastSession = sessions.last else { continue }
        func day(_ s: Session) -> String { short.string(from: dates[s.entry.index]) }
        func describe(_ s: Session) -> (text: String, oneRm: Double?) {
            guard let b = bestSet(s.sets, assisted: isAssisted(ex.key)), let text = setText(b.set, markPair: true, scale: scale) else { return ("–", nil) }
            return ("\(day(s)): \(text)", b.oneRm)
        }
        let a = describe(firstSession)
        let z = describe(lastSession)
        let overall = bestSet(sessions.flatMap(\.sets), assisted: isAssisted(ex.key)).flatMap { setText($0.set, markPair: true, scale: scale) } ?? "–"
        let oneRm = a.oneRm == nil && z.oneRm == nil ? "–" : "\(rounded(a.oneRm.map(scale.shown))) → \(rounded(z.oneRm.map(scale.shown)))"
        let name = cleanName(ex.name).replacingOccurrences(of: "|", with: "/")
        rows.append("| \(name) | \(sessions.count) | \(a.text) | \(z.text) | \(overall) | \(oneRm) |")
    }
    out += "## Progress by exercise\n\n"
    out += "| Exercise | Sessions | First | Latest | Best set | Est. 1RM first → latest |\n| --- | --- | --- | --- | --- | --- |\n"
    out += rows.joined(separator: "\n") + (rows.isEmpty ? "" : "\n") + "\n"

    // Workouts.
    out += "## Workouts (newest first)\n"
    for entry in doc.entries.reversed() {
        var title = "### " + long.string(from: dates[entry.index])
        if entry.session > 1 { title += " · Session \(entry.session)" }
        if let day = entry.dayRaw { title += " · " + day }
        for word in tagWords(tagsOf(entry)) { title += " · " + word }
        out += "\n" + title + "\n"

        var order: [String] = []
        var names: [String: String] = [:]
        var parts: [String: [String]] = [:]
        var pairLine: [String: Bool] = [:]
        var notes: [String] = []
        for (i, line) in entry.lines.enumerated() {
            switch line.kind {
            case .exercise where countsForHistory(line):
                let key = exerciseKey(line.name!, settings.aliases)
                if names[key] == nil {
                    order.append(key)
                    names[key] = cleanName(line.name!)
                }
                if line.shorthand != nil {
                    parts[key, default: []].append(line.setsText ?? "")
                } else {
                    let sets = line.sets ?? []
                    let weighted = sets.filter { $0.weight?.value != nil }
                    // Mark the exercise when every weighted set is a pair, else each pair set.
                    let allPair = !weighted.isEmpty && weighted.allSatisfy(\.pair)
                    pairLine[key] = (pairLine[key] ?? true) && allPair
                    let mixed = !allPair && weighted.contains(where: \.pair)
                    parts[key, default: []] += sets.compactMap { set in
                        guard let text = setText(set, markPair: mixed, scale: scale), !set.drops.isEmpty else {
                            return setText(set, markPair: mixed, scale: scale)
                        }
                        let drops = set.drops.map { drop in
                            weightText(scale.weight(drop.weight)) + "×" + (drop.measure?.phrase ?? drop.repsText)
                        }
                        return text + " (drop set: " + drops.joined(separator: ", ") + ")"
                    }
                }
            case .cardio:
                if let cardio = line.cardio { notes.append(cardio.name + ": " + cardio.summary) }
            case .note where line !== entry.dayLine:
                // A note line that only names the exercise on the next line is not a note.
                if i + 1 < entry.lines.count, entry.lines[i + 1].kind == .exercise, entry.lines[i + 1].inherited {
                    continue
                }
                var text = line.text.trimmingCharacters(in: .whitespaces)
                // The app writes its workout note as "Note: …"; drop that so the export doesn't say it twice.
                if text.lowercased().hasPrefix("note:") {
                    text = String(text.dropFirst(5)).trimmingCharacters(in: .whitespaces)
                }
                if !text.isEmpty { notes.append(text) }
            default:
                break
            }
        }
        for key in order {
            let pair = pairLine[key] == true ? " (pair)" : ""
            out += "- \(names[key]!)\(pair): \((parts[key] ?? []).joined(separator: ", "))\n"
        }
        for note in notes { out += "- Note: \(note)\n" }
    }
    return out
}
