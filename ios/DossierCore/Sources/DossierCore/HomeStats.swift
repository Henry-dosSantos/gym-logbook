import Foundation

/// Numbers for the wide Today page (iPad): this week, last week's volume against the week before, the run of weeks
/// trained, and this month. Weeks are calendar weeks (they start on the calendar's first weekday).
public struct HomeStats: Equatable, Sendable {
    /// Workouts logged in the week that holds today.
    public var weekWorkouts = 0
    /// Weight times reps over last week's working sets, in the log's unit; the week before it, to compare.
    public var lastWeekVolume = 0.0
    public var priorWeekVolume = 0.0
    /// Weeks in a row with a workout, ending this week (or last week, when this week has none yet).
    public var weekStreak = 0
    /// Workouts and sets in the month that holds today, and the days of the month trained.
    public var monthWorkouts = 0
    public var monthSets = 0
    public var monthDays: Set<Int> = []

    public init() {}
}

/// One past workout in numbers.
public struct SessionTotals: Equatable, Sendable {
    public let date: Date
    public let sets: Int
    public let volume: Double
}

/// Counted sets (warm-ups left out) and weight times reps of an entry. A set without a weight or reps (a timed
/// hold, bodyweight) counts as a set and adds no volume.
func entryTotals(_ entry: Entry) -> (sets: Int, volume: Double) {
    var sets = 0
    var volume = 0.0
    for line in countingLines(entry) {
        for set in line.sets ?? [] {
            sets += 1
            guard set.seconds == nil, let reps = set.reps, reps > 0, let weight = set.weight?.value, weight > 0 else { continue }
            volume += weight * Double(reps) * (set.pair ? 2 : 1)
        }
    }
    return (sets, volume)
}

/// An entry with something logged: an exercise or a cardio line.
private func isWorkout(_ entry: Entry) -> Bool {
    entry.lines.contains { $0.kind == .cardio || countsForHistory($0) }
}

public func homeStats(_ doc: Doc, _ now: Date, calendar: Calendar = .current) -> HomeStats {
    var stats = HomeStats()
    let dates = entryDates(doc, now, calendar: calendar)
    guard let thisWeek = calendar.dateInterval(of: .weekOfYear, for: now)?.start,
          let month = calendar.dateInterval(of: .month, for: now) else { return stats }
    /// Whole weeks back from this one: 0 is this week, 1 last week.
    func weeksBack(_ date: Date) -> Int? {
        guard let start = calendar.dateInterval(of: .weekOfYear, for: date)?.start else { return nil }
        // Rounded, so a daylight saving hour does not turn seven days into six.
        return Int((thisWeek.timeIntervalSince(start) / (7 * 86_400)).rounded())
    }
    var trained = Set<Int>()
    for (entry, date) in zip(doc.entries, dates) where isWorkout(entry) {
        guard let back = weeksBack(date), back >= 0 else { continue }
        trained.insert(back)
        let totals = entryTotals(entry)
        if back == 0 { stats.weekWorkouts += 1 }
        if back == 1 { stats.lastWeekVolume += totals.volume }
        if back == 2 { stats.priorWeekVolume += totals.volume }
        if month.contains(date) {
            stats.monthWorkouts += 1
            stats.monthSets += totals.sets
            stats.monthDays.insert(calendar.component(.day, from: date))
        }
    }
    var week = trained.contains(0) ? 0 : 1
    while trained.contains(week) {
        stats.weekStreak += 1
        week += 1
    }
    return stats
}

/// The latest workout of `dayKey` before today in numbers; nil if that day type was never done.
public func lastSessionTotals(_ doc: Doc, dayKey: String, _ now: Date, calendar: Calendar = .current) -> SessionTotals? {
    let before = todayEntry(doc, now, calendar: calendar)?.index ?? doc.entries.count
    guard let entry = latestEntryWithDayKey(doc, before, dayKey) else { return nil }
    let dates = entryDates(doc, now, calendar: calendar)
    guard dates.indices.contains(entry.index) else { return nil }
    let totals = entryTotals(entry)
    return SessionTotals(date: dates[entry.index], sets: totals.sets, volume: totals.volume)
}
