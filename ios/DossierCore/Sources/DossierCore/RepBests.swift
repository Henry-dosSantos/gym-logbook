import Foundation

// What an exercise has been done with: the last few weights used, and the most reps with one.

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
