import Foundation

// What an exercise has been done with: the heaviest weight at each number of reps, and the last few weights used.

/// The best weight done for at least `reps` reps, and the first workout that had it.
public struct RepBest: Equatable, Sendable {
    public let reps: Int
    public let set: SetInput
    /// The log entry it was done in.
    public let entry: Int

    public init(reps: Int, set: SetInput, entry: Int) {
        self.reps = reps
        self.set = set
        self.entry = entry
    }
}

/// The heaviest weight done for at least 1, 2, ... `upTo` reps: 275 for 7 is also the best 6 until something heavier is
/// done for 6. An assisted exercise goes by the least help. `sessions` are the exercise's (`exerciseHistory`), in any
/// order. The same weight done again later keeps its first day. Warm-ups, timed sets, sets to failure without a count
/// and "Max" (which has no number) are left out, and a half rep counts as the whole one under it.
public func repBests(_ sessions: [RecentSession], assisted: Bool = false, upTo: Int = 10) -> [RepBest] {
    guard upTo > 0 else { return [] }
    var best: [(score: Double, set: SetInput, entry: Int)?] = Array(repeating: nil, count: upTo)
    for session in sessions.sorted(by: { $0.entryIndex < $1.entryIndex }) {
        for set in session.sets where set.reps >= 1 && !set.failure && set.measure == nil {
            // Without a number there is nothing to compare; for an assisted exercise no weight is no help, the best.
            guard let weight = assisted ? assistance(set.weight) : set.weight?.value, assisted || weight > 0 else { continue }
            let score = assisted ? -weight : weight
            for i in 0..<min(set.reps, upTo) where best[i].map({ score > $0.score }) ?? true {
                best[i] = (score, set, session.entryIndex)
            }
        }
    }
    return best.enumerated().compactMap { i, b in b.map { RepBest(reps: i + 1, set: $0.set, entry: $0.entry) } }
}

/// The different weights an exercise was last done with, the newest first, today's sets included. Only sets written the
/// same way (`pair`), without warm-ups and "Max". A machine is another one at another place, so there only what was done
/// at `place` counts, unless there is nothing; a barbell or dumbbell weighs the same everywhere (`isFreeWeight`).
public func recentWeights(_ doc: Doc, _ settings: Settings, _ name: String, pair: Bool = false, place: Place = .gym,
                          limit: Int = 12) -> [Double] {
    let sessions = sessionsHere(doc, settings, name, place)
    var out: [Double] = []
    for session in sessions.reversed() {
        for set in session.sets.reversed() {
            guard let set = SetInput(set), set.pair == pair, let weight = set.weight?.value, weight > 0,
                  !out.contains(weight) else { continue }
            out.append(weight)
            if out.count == limit { return out }
        }
    }
    return out
}

/// The most reps `set`'s weight was done for, today's sets included, or nil when it never was. Written the same way
/// (`pair`), without warm-ups and sets to failure, and at a machine only what was done at `place`, as in
/// `recentWeights`. Max and bodyweight have no weight to look for.
public func bestReps(_ doc: Doc, _ settings: Settings, _ name: String, at set: SetInput, place: Place = .gym) -> SetInput? {
    guard set.measure == nil, let weight = set.weight?.value, weight > 0 else { return nil }
    var best: SetInput?
    for session in sessionsHere(doc, settings, name, place) {
        for done in counted(session.sets.compactMap(SetInput.init))
        where done.pair == set.pair && abs((done.weight?.value ?? 0) - weight) < 0.01 && done.count > (best?.count ?? 0) {
            best = done
        }
    }
    return best
}

/// Every session of an exercise that says something about a set at `place`: all of them for a barbell or dumbbell, for a
/// machine the ones there, unless there are none.
private func sessionsHere(_ doc: Doc, _ settings: Settings, _ name: String, _ place: Place) -> [Session] {
    let key = exerciseKey(name, settings.aliases)
    let sessions = sessionsOf(doc, key, doc.entries.count, settings.aliases, true)
    guard !isFreeWeight(key) else { return sessions }
    let here = sessions.filter { tagsOf($0.entry).place == place }
    return here.isEmpty ? sessions : here
}
