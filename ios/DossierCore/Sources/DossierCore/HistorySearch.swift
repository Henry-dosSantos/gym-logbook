import Foundation

// Search in History: exercises, workout names and notes, newest first.

/// What a search of the whole log found.
public struct HistoryMatches: Equatable, Sendable {
    /// An exercise, a cardio activity or a workout's name, once however often it was done.
    public struct Name: Equatable, Sendable, Identifiable {
        public let id: String
        /// As last written.
        public let name: String
        public let workouts: Int
        /// The last workout that had it.
        public let last: DayDate
        public let entry: Int
    }
    public struct Note: Equatable, Sendable, Identifiable {
        public let id: Int
        public let text: String
        public let day: DayDate
        public let entry: Int
        public let dayName: String?
        /// What it was written on; nil for a note on the whole workout.
        public let exercise: String?
    }
    public var exercises: [Name] = []
    public var workouts: [Name] = []
    public var notes: [Note] = []
    public var isEmpty: Bool { exercises.isEmpty && workouts.isEmpty && notes.isEmpty }
}

/// Everything in the log a search looks through, worked out once per log: every letter typed only filters it.
public struct HistoryIndex: Sendable {
    let exercises: [HistoryMatches.Name]
    let workouts: [HistoryMatches.Name]
    let notes: [HistoryMatches.Note]

    public init(_ doc: Doc, _ days: [WorkoutDay]) {
        var exercises = Tally(), workouts = Tally()
        var notes: [HistoryMatches.Note] = []
        // Newest first; a day's own note before those on its exercises.
        for day in days.reversed() {
            let entry = doc.entries.indices.contains(day.entry) ? doc.entries[day.entry] : nil
            func add(_ text: String?, on exercise: String?) {
                guard let text = text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return }
                notes.append(.init(id: notes.count, text: text, day: day.date, entry: day.entry, dayName: day.dayName,
                                   exercise: exercise))
            }
            if let name = day.dayName, !name.isEmpty { workouts.add(normalizeDay(name).key ?? normName(name), name, day) }
            // The last one, as the day shows it.
            add(entry?.lines.last { $0.kind == .note && isDayNote($0.text) }.map { dayNote($0.text) }, on: nil)
            for exercise in day.exercises {
                exercises.add(exercise.key, properName(exercise.name), day)
                add(exercise.note, on: properName(exercise.name))
                for note in exercise.setNotes { add(note, on: properName(exercise.name)) }
            }
            for missed in entry?.lines.compactMap(\.notDone) ?? [] { add(missed.reason, on: properName(missed.name)) }
            for name in Set((entry.map(cardioEntries) ?? []).map(\.name)).sorted() {
                exercises.add("cardio " + normName(name), name, day)
            }
        }
        self.exercises = exercises.names
        self.workouts = workouts.names
        self.notes = notes
    }

    /// Everything with every word of `query` in it, anywhere ("pull wide" finds "Wide weighted pull ups"). Names that
    /// start with the search come first. Empty for a search of spaces.
    public func matches(_ query: String) -> HistoryMatches {
        let words = searchWords(query)
        guard !words.isEmpty else { return HistoryMatches() }
        func found(_ text: String) -> Bool { words.allSatisfy { range(of: $0, in: text) != nil } }
        func names(_ all: [HistoryMatches.Name]) -> [HistoryMatches.Name] {
            let kept = all.filter { found($0.name) }
            let starts = kept.filter { range(of: words[0], in: $0.name)?.lowerBound == $0.name.startIndex }
            let first = Set(starts.map(\.id))
            return starts + kept.filter { !first.contains($0.id) }
        }
        return HistoryMatches(exercises: names(exercises), workouts: names(workouts), notes: notes.filter { found($0.text) })
    }
}

/// Where the words of `query` stand in `text`, to show them in color. In order, none over another.
public func searchHits(_ query: String, in text: String) -> [Range<String.Index>] {
    var hits: [Range<String.Index>] = []
    for word in searchWords(query) {
        var from = text.startIndex
        while from < text.endIndex, let hit = range(of: word, in: text, from: from) {
            hits.append(hit)
            from = hit.upperBound
        }
    }
    return hits.sorted { $0.lowerBound < $1.lowerBound }.reduce(into: []) { out, hit in
        if let last = out.last, hit.lowerBound < last.upperBound {
            out[out.count - 1] = last.lowerBound..<max(last.upperBound, hit.upperBound)
        } else {
            out.append(hit)
        }
    }
}

/// Every word of `typed` is in `name`, in any order, whatever the capitals, accents and hyphens ("pulldown lat" finds "Lat
/// Pulldown"). Nothing typed: every name. One rule for every search of exercises.
public func nameHolds(_ name: String, _ typed: String) -> Bool {
    searchWords(typed).allSatisfy { range(of: $0, in: name) != nil }
}

private func searchWords(_ query: String) -> [String] {
    query.split(whereSeparator: { $0.isWhitespace || $0 == "-" }).map(String.init)
}

private func range(of word: String, in text: String, from: String.Index? = nil) -> Range<String.Index>? {
    text.range(of: word, options: [.caseInsensitive, .diacriticInsensitive], range: (from ?? text.startIndex)..<text.endIndex)
}

private func isDayNote(_ line: String) -> Bool {
    line.trimmingCharacters(in: .whitespaces).lowercased().hasPrefix("note:")
}

private func dayNote(_ line: String) -> String {
    String(line.trimmingCharacters(in: .whitespaces).dropFirst("note:".count))
}

/// Counts names while the days are walked newest first, so the first one seen is the last time.
private struct Tally {
    private var order: [String] = []
    private var found: [String: (name: String, last: DayDate, entries: Set<Int>, entry: Int)] = [:]

    mutating func add(_ key: String, _ name: String, _ day: WorkoutDay) {
        if found[key] == nil {
            order.append(key)
            found[key] = (name, day.date, [day.entry], day.entry)
        } else {
            found[key]?.entries.insert(day.entry)
        }
    }

    var names: [HistoryMatches.Name] {
        order.compactMap { key in
            found[key].map { .init(id: key, name: $0.name, workouts: $0.entries.count, last: $0.last, entry: $0.entry) }
        }
    }
}
