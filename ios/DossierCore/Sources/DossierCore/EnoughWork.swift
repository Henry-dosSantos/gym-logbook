import Foundation

// Whether a workout already has enough for a muscle, so that nothing more is suggested for it: no machine calf raises
// after calf raises. How much is enough is the user's own: as many lifts for the muscle as their workouts usually hold.

/// What a lift mainly works, finer than `BodyPart`: a leg curl after calf raises is something new, more calf raises
/// are not.
enum Muscle: Hashable, Sendable {
    case calves, hamstrings, quads, glutes
    case chest, lats, upperBack, traps, lowerBack
    case frontDelts, sideDelts, rearDelts, rotators
    case biceps, triceps, forearms, abs

    /// How many lifts are enough for someone whose log doesn't tell: one where every exercise is the same movement.
    var usual: Int {
        switch self {
        case .chest, .lats, .upperBack, .quads, .hamstrings, .biceps, .triceps, .abs: return 2
        case .calves, .glutes, .traps, .lowerBack, .frontDelts, .sideDelts, .rearDelts, .rotators, .forearms: return 1
        }
    }
}

private let knownMuscles = NameFacts<Muscle?>()

/// Nil when the name doesn't say, or for a lift of the whole body.
func muscle(_ name: String) -> Muscle? { knownMuscles.fact(name, findMuscle) }

private func findMuscle(_ name: String) -> Muscle? {
    let n = " " + normName(name).replacingOccurrences(of: "-", with: " ").replacingOccurrences(of: "'", with: "") + " "
    func has(_ words: [String]) -> Bool { words.contains { n.contains(" " + $0) } }
    // Before the body part: "Leg press calf raises", "Toe press".
    if has(["calf", "calves", "toe press", "toe raise"]) { return .calves }
    switch bodyPart(name) {
    case .chest: return .chest
    case .triceps: return .triceps
    case .forearms: return .forearms
    case .core: return .abs
    case .biceps: return has(["wrist", "forearm", "ulnar", "reverse"]) ? .forearms : .biceps
    case .legs:
        if has(["leg curl", "hamstring", "rdl", "sldl", "romanian", "stiff leg", "good morning", "nordic"]) { return .hamstrings }
        return has(["glute", "hip ", "abduct", "adduct"]) ? .glutes : .quads
    case .shoulders:
        if has(["rotation"]) { return .rotators }
        if has(["rear delt", "reverse", "face pull"]) { return .rearDelts }
        return has(["lateral", "lat raise", "side raise", "side delt", "upright row"]) ? .sideDelts : .frontDelts
    case .back:
        if has(["shrug"]) { return .traps }
        if has(["deadlift", "back ext", "hyperext", "rack pull"]) { return .lowerBack }
        return has(["row", "t bar"]) ? .upperBack : .lats
    case .fullBody, .other: return nil
    }
}

/// How the user's workouts are put together, as far as suggesting more goes.
struct UsualWork: Sendable {
    /// Lifts for a muscle in one workout.
    fileprivate var enough: [Muscle: Int] = [:]
    /// Lifts done in the same workout more than once, by key.
    fileprivate var together: [String: Set<String>] = [:]

    func enough(_ muscle: Muscle) -> Int { enough[muscle] ?? muscle.usual }
    func pairs(_ a: String, _ b: String) -> Bool { together[a]?.contains(b) == true }
}

/// Learned from the workouts before `before`: those called `dayKey`, and for a muscle that one hardly ever trains, those
/// of any day that did.
func usualWork(_ doc: Doc, _ settings: Settings, dayKey: String?, before: Int) -> UsualWork {
    doc.cache.earlier(before, .work(day: dayKey, aliasIndex(settings.aliases), guests: settings.guests ?? [])) {
        learnedWork(doc, settings, dayKey: dayKey, before: before)
    }
}

private func learnedWork(_ doc: Doc, _ settings: Settings, dayKey: String?, before: Int) -> UsualWork {
    var out = UsualWork(), own: [Muscle: [Int]] = [:], any: [Muscle: [Int]] = [:], seen: [String: [String: Int]] = [:]
    // Newest first.
    for entry in latestWorkouts(doc, before, 100, where: { $0.trains }).reversed() {
        var keys: [String] = [], count: [Muscle: Int] = [:]
        for line in ownLines(entry, settings) {
            guard let name = line.name, cardioSpec(name) == nil else { continue }
            let key = exerciseKey(name, settings.aliases)
            guard !keys.contains(key) else { continue }
            keys.append(key)
            if let muscle = muscle(name) { count[muscle, default: 0] += 1 }
        }
        for a in keys { for b in keys where a != b { seen[a, default: [:]][b, default: 0] += 1 } }
        for (muscle, n) in count {
            if let dayKey, entry.dayKey == dayKey, own[muscle, default: []].count < 12 { own[muscle, default: []].append(n) }
            if any[muscle, default: []].count < 12 { any[muscle, default: []].append(n) }
        }
    }
    for (muscle, all) in any {
        let mine = own[muscle] ?? []
        let counts = (mine.count >= 2 ? mine : all).sorted(by: >)
        // What at least a third of them had: every other workout with two is someone who does two.
        out.enough[muscle] = counts[(counts.count - 1) / 3]
    }
    out.together = seen.mapValues { Set($0.filter { $0.value >= 2 }.keys) }
    return out
}

/// `a` is only another way of doing `b`: "Calf Raises" and "Seated Calf Raises" (`related`, for the same muscle: "Leg
/// Curls" and "Curls" are not). At another angle it is a lift of its own: people press flat and on an incline in one workout.
private func sameLift(_ a: String, _ b: String) -> Bool {
    let x = bodyPart(a), y = bodyPart(b)
    guard x == y || x == .other || y == .other, muscle(a) == muscle(b) || muscle(a) == nil || muscle(b) == nil else { return false }
    return related(a, b) && angle(a) == angle(b)
}

private func angle(_ name: String) -> Set<String> {
    let words = Set(normName(name).split { !$0.isLetter }.map(String.init))
    return words.intersection(["incline", "decline", "front", "split"])
}

/// `names` without those a workout called `dayKey` that has `listed` needs no more of: another way of doing one of them,
/// or one for a muscle that has as many lifts there as the user's workouts usually give it (`UsualWork`). Two the user
/// does together stay two, a main lift only counts against main lifts (leg extensions don't rule out a leg press), and
/// a name that is listed itself stays.
public func leavingOutEnough(_ names: [String], listed: [String], _ doc: Doc, _ settings: Settings, dayKey: String?,
                             _ now: Date, calendar: Calendar = .log) -> [String] {
    let there = listed.filter { cardioSpec($0) == nil }
    guard !names.isEmpty, !there.isEmpty else { return names }
    let work = usualWork(doc, settings, dayKey: dayKey, before: beforeIndex(doc, now, calendar))
    return names.filter { cardioSpec($0) != nil || !isEnough($0, there, work, settings.aliases, itself: true) }
}

/// The exercises for a workout that has no list yet, out of `names`, the likeliest first: at most `limit`, and no more
/// for a muscle than is enough.
func puttingTogether(_ names: [String], limit: Int, _ work: UsualWork, _ aliases: [[String]]) -> [String] {
    var out: [String] = []
    for name in names where out.count < limit && !isEnough(name, out, work, aliases, itself: false) { out.append(name) }
    return out
}

private func isEnough(_ name: String, _ listed: [String], _ work: UsualWork, _ aliases: [[String]], itself: Bool) -> Bool {
    let key = exerciseKey(name, aliases), keys = listed.map { exerciseKey($0, aliases) }
    if itself, keys.contains(key) { return false }
    if zip(listed, keys).contains(where: { sameLift($0, name) && !work.pairs($1, key) }) { return true }
    guard let muscle = muscle(name) else { return false }
    let main = isMainLift(name)
    return listed.filter { DossierCore.muscle($0) == muscle && (!main || isMainLift($0)) }.count >= work.enough(muscle)
}

/// Which of `open`, exercises on today's list with nothing logged, were done in another way: by one of `done`, which are
/// logged today and not on the list. Calf raises done, the list's machine calf raises are over. Either it is the same
/// lift, or the only one its muscle usually gets here and as big a one. Not two the user does together.
public func doneInAnotherWay(_ open: [String], by done: [String], _ doc: Doc, _ settings: Settings, dayKey: String?,
                             _ now: Date, calendar: Calendar = .log) -> [String] {
    let others = done.filter { cardioSpec($0) == nil }
    guard !open.isEmpty, !others.isEmpty else { return [] }
    let work = usualWork(doc, settings, dayKey: dayKey, before: beforeIndex(doc, now, calendar))
    return open.filter { name in
        guard cardioSpec(name) == nil else { return false }
        return others.contains { other in
            guard !work.pairs(exerciseKey(name, settings.aliases), exerciseKey(other, settings.aliases)) else { return false }
            if sameLift(name, other) { return true }
            guard let muscle = muscle(name), muscle == DossierCore.muscle(other) else { return false }
            return work.enough(muscle) == 1 && isMainLift(name) == isMainLift(other)
        }
    }
}
