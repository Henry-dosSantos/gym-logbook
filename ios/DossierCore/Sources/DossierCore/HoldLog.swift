import Foundation

// A plank, wall sit or hang logged from Log cardio, outside a workout. It is written as any set of the exercise
// ("Plank-60s/"), so its history, chart and goal are the same ones as in a workout.

/// Offered before the log has any.
public let holdCatalog = ["Plank", "Side Plank", "Wall Sit", "Dead Hang", "Hollow Hold", "Superman Hold"]

/// The exercises Log cardio offers beside the cardio: the ones of the log counted by time, latest first, then the catalog's.
public func holdsToOffer(_ doc: Doc, _ settings: Settings) -> [String] {
    let index = spellingIndex(doc, doc.entries.count, settings.aliases)
    var seen = Set<String>()
    return (index.recent.compactMap { index.latest[$0] } + holdCatalog).filter { name in
        cardioSpec(name) == nil && usesTime(doc, settings, name) && seen.insert(exerciseKey(name, settings.aliases)).inserted
    }.map(properName)
}

/// What the form for a hold opens on: the longest time of `last`, the timed sets of the last session, and as many sets
/// when they were all that long. Else one set.
public func holdStart(_ last: [SetInput]) -> (seconds: Double, sets: Int) {
    let times = last.compactMap(\.seconds)
    guard let longest = times.max() else { return (firstSeconds, 1) }
    return (longest, times.allSatisfy { $0 == longest } ? times.count : 1)
}

/// "3 \u{00D7} 60 sec", or "60 sec, 45 sec" when they differ.
public func holdSummary(_ sets: [SetInput]) -> String {
    let times = sets.compactMap(\.measure).map(\.phrase)
    guard times.count > 1, Set(times).count == 1 else { return times.joined(separator: ", ") }
    return "\(times.count) \u{00D7} \(times[0])"
}

/// Writes `sets` of a hold on today: into the workout there is, else on a Cardio day at `place`.
public func logHold(_ text: String, _ name: String, _ sets: [SetInput], _ settings: Settings, _ now: Date,
                    place: Place = .gym, superset: [String] = [], finished: String? = nil, calendar: Calendar = .log) -> String {
    guard !sets.isEmpty else { return text }
    var out = startDay(text, "Cardio", now, place: place, finished: finished, calendar: calendar)
    var doc = parseDoc(out)
    doc.finished = finished
    guard let entry = todayEntry(doc, now, calendar: calendar)?.index else { return text }
    for set in sets { out = logSet(out, entry: entry, name, set, settings, superset: superset) }
    return out
}
