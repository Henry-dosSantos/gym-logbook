import Foundation

// One headline for the workout just finished. Compared with recent sessions of the same day type, or, failing
// that, sessions that share an exercise. Deterministic: the same log always picks the same line. No network.

public struct WorkoutInsight: Equatable, Sendable {
    public let headline: String

    public init(headline: String) {
        self.headline = headline
    }
}

/// Epley estimated 1RM. A single is the weight itself.
public func epley1RM(_ weight: Double, _ reps: Double) -> Double? {
    guard weight > 0, reps >= 1 else { return nil }
    if reps == 1 { return weight }
    return weight * (1 + reps / 30)
}

/// The one insight for the session `now` lands in (the latest entry that day). `planned` is the exercise names
/// the day was supposed to include; pass none when there is no plan.
public func workoutInsight(_ doc: Doc, _ settings: Settings, _ now: Date, planned: [String] = [],
                           calendar: Calendar = .current,
                           formatSet: (String, Double, Int) -> String = { _, weight, reps in
                               "\(jsNumber(weight))x\(reps)"
                           }) -> WorkoutInsight {
    guard let current = todayEntry(doc, now, calendar: calendar) else {
        return WorkoutInsight(headline: "Nothing logged yet.")
    }
    let label = current.dayRaw ?? "Workout"
    let exercises = exercisesOf(current, settings)
    let neutral = WorkoutInsight(headline: summaryLine(label, exercises: exercises.count, first: false))
    let prior = Array(doc.entries[..<current.index])
    guard !prior.isEmpty else { return neutral }

    let dates = entryDates(doc, now, calendar: calendar)
    let currentDate = dates.indices.contains(current.index) ? dates[current.index] : now
    let windowStart = calendar.date(byAdding: .day, value: -56, to: currentDate) ?? currentDate
    let comparable = comparableEntries(doc, current, prior, dates, windowStart, settings, calendar)

    var candidates: [Scored] = []
    if let pr = prLine(current, prior, settings, formatSet) { candidates.append(pr) }
    if let stall = stallLine(current, comparable, settings, formatSet) { candidates.append(stall) }
    if let missed = missedLine(current, planned, settings) { candidates.append(missed) }
    if let volume = volumeLine(current, comparable, label, settings) { candidates.append(volume) }
    if let gap = gapLine(currentDate, comparable, dates, label, calendar) { candidates.append(gap) }
    if let drop = dropLine(current, settings) { candidates.append(drop) }
    if current.session == 1, let week = weekLine(doc, currentDate, dates, settings, calendar) { candidates.append(week) }
    if comparable.isEmpty {
        candidates.append(Scored(score: 20, rank: 8, headline: summaryLine(label, exercises: exercises.count, first: true)))
    }
    candidates.append(Scored(score: 10, rank: 9, headline: neutral.headline))

    let best = candidates.max { a, b in
        if a.score != b.score { return a.score < b.score }
        return a.rank > b.rank
    }
    return WorkoutInsight(headline: best?.headline ?? neutral.headline)
}

// MARK: - Scoring

private struct Scored {
    var score: Int
    var rank: Int
    var headline: String
}

private struct LiftSet {
    var name: String
    var key: String
    var weight: Double
    var reps: Int
    var estimate: Double
}

private func summaryLine(_ label: String, exercises: Int, first: Bool) -> String {
    let exerciseText = exercises == 1 ? "1 exercise" : "\(exercises) exercises"
    if first { return "First \(label). \(exerciseText)." }
    return "\(label) logged. \(exerciseText)."
}

private func comparableEntries(_ doc: Doc, _ current: Entry, _ prior: [Entry], _ dates: [Date], _ windowStart: Date,
                              _ settings: Settings, _ calendar: Calendar) -> [Entry] {
    let inWindow: (Entry) -> Bool = { entry in
        guard dates.indices.contains(entry.index) else { return false }
        return dates[entry.index] >= windowStart
    }
    if let key = current.dayKey {
        let same = prior.filter { $0.dayKey == key && inWindow($0) }
        if !same.isEmpty { return same }
    }
    let mine = Set(exercisesOf(current, settings).map(\.key))
    guard !mine.isEmpty else { return [] }
    return prior.filter { entry in
        guard inWindow(entry) else { return false }
        return exercisesOf(entry, settings).contains { mine.contains($0.key) }
    }
}

private func workingSets(_ entry: Entry) -> [(name: String, key: String, weight: Double, reps: Int, pair: Bool)] {
    var out: [(String, String, Double, Int, Bool)] = []
    for line in countingLines(entry) {
        guard let name = line.name else { continue }
        for set in line.sets ?? [] {
            guard set.seconds == nil, let reps = set.reps, reps >= 1, let weight = set.weight?.value, weight > 0 else { continue }
            out.append((name, exerciseKey(name, []), weight, Int(reps), set.pair))
        }
    }
    return out
}

private func keyedSets(_ entry: Entry, _ settings: Settings) -> [(name: String, key: String, weight: Double, reps: Int, pair: Bool)] {
    workingSets(entry).map { ($0.name, exerciseKey($0.name, settings.aliases), $0.weight, $0.reps, $0.pair) }
}

private func volume(of sets: [(name: String, key: String, weight: Double, reps: Int, pair: Bool)]) -> Double {
    sets.reduce(0) { $0 + $1.weight * Double($1.reps) * ($1.pair ? 2 : 1) }
}

private func bestLift(_ sets: [(name: String, key: String, weight: Double, reps: Int, pair: Bool)]) -> [String: LiftSet] {
    var best: [String: LiftSet] = [:]
    for set in sets {
        guard let estimate = epley1RM(set.weight, Double(set.reps)) else { continue }
        let lift = LiftSet(name: set.name, key: set.key, weight: set.weight, reps: set.reps, estimate: estimate)
        if let old = best[set.key] {
            if estimate > old.estimate + 0.01 || (abs(estimate - old.estimate) <= 0.01 && set.weight > old.weight) {
                best[set.key] = lift
            }
        } else {
            best[set.key] = lift
        }
    }
    return best
}

private func prLine(_ current: Entry, _ prior: [Entry], _ settings: Settings,
                      _ formatSet: (String, Double, Int) -> String) -> Scored? {
    let nowSets = keyedSets(current, settings)
    let currentBest = bestLift(nowSets)
    guard !currentBest.isEmpty else { return nil }
    var history: [String: (estimate: Double, repsAt: [Double: Int])] = [:]
    for entry in prior {
        for set in keyedSets(entry, settings) {
            var slot = history[set.key] ?? (0, [:])
            if let estimate = epley1RM(set.weight, Double(set.reps)) { slot.estimate = max(slot.estimate, estimate) }
            slot.repsAt[set.weight] = max(slot.repsAt[set.weight] ?? 0, set.reps)
            history[set.key] = slot
        }
    }
    var hits: [LiftSet] = []
    for (key, lift) in currentBest {
        guard let before = history[key] else { continue }
        let heavier = lift.estimate > before.estimate + 0.01
        let moreReps = lift.reps > (before.repsAt[lift.weight] ?? 0) && before.repsAt[lift.weight] != nil
        if heavier || moreReps { hits.append(lift) }
    }
    guard !hits.isEmpty else { return nil }
    let ordered = hits.sorted { a, b in
        if a.estimate != b.estimate { return a.estimate > b.estimate }
        return a.name < b.name
    }
    let lead = ordered[0]
    let line: String
    if ordered.count == 1 {
        line = "\(lead.name) PR: \(formatSet(lead.name, lead.weight, lead.reps))."
    } else {
        line = "\(ordered.count) PRs. \(lead.name) \(formatSet(lead.name, lead.weight, lead.reps)) led them."
    }
    return Scored(score: 100 + min(30, (ordered.count - 1) * 10), rank: 0, headline: line)
}

private func stallLine(_ current: Entry, _ comparable: [Entry], _ settings: Settings,
                      _ formatSet: (String, Double, Int) -> String) -> Scored? {
    guard comparable.count >= 2 else { return nil }
    let currentSets = keyedSets(current, settings)
    let byKey = Dictionary(grouping: currentSets, by: \.key)
    let main = byKey.max { volume(of: $0.value) < volume(of: $1.value) }?.key
    let keys = [main].compactMap { $0 } + byKey.keys.filter { $0 != main }.sorted()
    for key in keys {
        guard let top = bestLift(currentSets.filter { $0.key == key }).values.first else { continue }
        var run = 1
        for entry in comparable.reversed() {
            guard let earlier = bestLift(keyedSets(entry, settings).filter { $0.key == key }).values.first,
                  abs(earlier.weight - top.weight) < 0.01, earlier.reps == top.reps else { break }
            run += 1
        }
        guard run >= 3 else { continue }
        let drop = top.weight >= 20 ? 5.0 : 2.5
        let nextWeight = top.weight - drop
        let nextReps = top.reps + 2
        let line = "\(top.name) stalled at \(formatSet(top.name, top.weight, top.reps)) for \(run) sessions; try \(formatSet(top.name, nextWeight, nextReps)) next time."
        return Scored(score: 70, rank: 1, headline: line)
    }
    return nil
}

private func missedLine(_ current: Entry, _ planned: [String], _ settings: Settings) -> Scored? {
    let done = Set(exercisesOf(current, settings).map(\.key))
    guard let name = planned.first(where: { !done.contains(exerciseKey($0, settings.aliases)) && !cleanExerciseName($0).isEmpty }) else {
        return nil
    }
    return Scored(score: 60, rank: 2, headline: "\(name) was on the plan and didn't get logged.")
}

private func volumeLine(_ current: Entry, _ comparable: [Entry], _ label: String, _ settings: Settings) -> Scored? {
    let sample = Array(comparable.suffix(3))
    guard !sample.isEmpty else { return nil }
    let currentVolume = volume(of: keyedSets(current, settings))
    let past = sample.map { volume(of: keyedSets($0, settings)) }
    let average = past.reduce(0, +) / Double(past.count)
    guard average > 0 else { return nil }
    let pct = (currentVolume - average) / average * 100
    guard abs(pct) >= 10 else { return nil }
    let rounded = Int(pct.rounded())
    let direction = rounded > 0 ? "up" : "down"
    let versus = sample.count == 1 ? "your last \(label)" : "your last \(sample.count) \(label) days"
    var line = "Volume \(direction) \(abs(rounded))% vs \(versus)."
    if rounded > 0, let carrier = carrierName(current, sample, settings) {
        line += " \(carrier) carried it."
    }
    let extra = min(15, max(0, abs(rounded) - 10))
    return Scored(score: 50 + extra, rank: 3, headline: line)
}

private func carrierName(_ current: Entry, _ sample: [Entry], _ settings: Settings) -> String? {
    let now = Dictionary(grouping: keyedSets(current, settings), by: \.key)
    var best: (name: String, delta: Double)?
    for (key, sets) in now {
        let mine = volume(of: sets)
        let past = sample.map { volume(of: keyedSets($0, settings).filter { $0.key == key }) }
        let average = past.reduce(0, +) / Double(sample.count)
        let delta = mine - average
        if best == nil || delta > best!.delta { best = (sets[0].name, delta) }
    }
    guard let best, best.delta > 0 else { return nil }
    return best.name
}

private func gapLine(_ currentDate: Date, _ comparable: [Entry], _ dates: [Date], _ label: String,
                     _ calendar: Calendar) -> Scored? {
    guard let last = comparable.last, dates.indices.contains(last.index) else { return nil }
    let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: dates[last.index]),
                                       to: calendar.startOfDay(for: currentDate)).day ?? 0
    if days >= 14 {
        return Scored(score: 45, rank: 4, headline: "\(days) days since your last \(label). Ease the first sets in.")
    }
    if (3...6).contains(days) {
        return Scored(score: 24, rank: 7, headline: "\(days) days since your last \(label). You're recovered.")
    }
    return nil
}

private func dropLine(_ current: Entry, _ settings: Settings) -> Scored? {
    let sets = keyedSets(current, settings)
    let grouped = Dictionary(grouping: sets, by: \.key)
    guard let main = grouped.max(by: { volume(of: $0.value) < volume(of: $1.value) }) else { return nil }
    let reps = main.value.map(\.reps)
    guard let first = reps.first, let last = reps.last, first - last >= 3 else { return nil }
    let name = main.value[0].name
    return Scored(score: 40, rank: 5, headline: "\(name) fell from \(first) to \(last) reps across the sets.")
}

private func weekLine(_ doc: Doc, _ currentDate: Date, _ dates: [Date], _ settings: Settings,
                      _ calendar: Calendar) -> Scored? {
    guard let start = calendar.date(byAdding: .day, value: -6, to: calendar.startOfDay(for: currentDate)) else { return nil }
    var days = Set<Date>()
    for (entry, date) in zip(doc.entries, dates) where !exercisesOf(entry, settings).isEmpty {
        let day = calendar.startOfDay(for: date)
        if day >= start && day <= calendar.startOfDay(for: currentDate) { days.insert(day) }
    }
    guard days.count == 3 || days.count == 4 else { return nil }
    let word = days.count == 1 ? "workout" : "workouts"
    return Scored(score: 35, rank: 6, headline: "\(days.count) \(word) this week.")
}
