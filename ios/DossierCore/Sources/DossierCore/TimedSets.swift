import Foundation

// Exercises counted by time instead of reps: a plank held for 60 seconds, battle ropes for 2 minutes. The time goes in
// the reps slot of the log ("Plank-60s/"), as `SetMeasure.seconds`. Which one an exercise is counted by can be switched.

// MARK: - Which exercises

private let knownTimed = NameFacts<Bool>()

/// The name says the exercise is held for a time: "Plank", "Wall sit", "Dead hang", "Hollow hold". Not "Plank jacks" or
/// "Hang clean", which are done for reps.
public func namesTime(_ name: String) -> Bool {
    knownTimed.fact(name) { name in
        let words = name.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        guard let last = words.last else { return false }
        func has(_ any: [String]) -> Bool { words.contains(where: any.contains) }
        if has(["plank", "planks"]) {
            return !has(["jack", "jacks", "up", "ups", "row", "rows", "tap", "taps", "walk", "walks", "walkout", "walkouts",
                         "push", "pushup", "pushups", "raise", "raises", "lift", "lifts", "twist", "twists", "rotation",
                         "rotations", "dip", "dips", "drag", "drags", "reach", "reaches", "pull", "saw", "saws", "crunch",
                         "crunches", "kick", "kicks", "knee", "knees", "thrust", "thrusts", "pike", "pikes"])
        }
        if ["hold", "holds", "hang", "hangs", "isometric", "handstand", "handstands"].contains(last) { return true }
        // "Wall sit" and "L-sit", not "L-sit pull ups".
        return ["sit", "sits"].contains(last) && has(["wall", "l"])
    }
}

/// Whether a set of `name` is counted by time: what was last picked for it, else its name, else how it was done last.
public func usesTime(_ doc: Doc, _ settings: Settings, _ name: String) -> Bool {
    let key = exerciseKey(name, settings.aliases)
    if let picked = settings.exercises[key]?.timed { return picked }
    return namesTime(name) || lastMeasures(doc, key, doc.entries.count, settings.aliases)?.allSatisfy {
        if case .seconds? = $0 { return true } else { return false }
    } == true
}

/// Settings with the time or reps choice for an exercise remembered.
public func settingTime(_ settings: Settings, _ name: String, _ timed: Bool) -> Settings {
    var out = settings
    let key = exerciseKey(name, settings.aliases)
    var rule = out.exercises[key] ?? ExerciseSetting()
    rule.timed = timed
    out.exercises[key] = rule
    return out
}

/// What the sets of the exercise's last session before workout `before` were counted by, nil for one with reps.
func lastMeasures(_ doc: Doc, _ key: String, _ before: Int, _ aliases: [[String]]) -> [SetMeasure?]? {
    // From the newest back: asked of every exercise a list offers, after each logged set.
    for group in (doc.cache.groups(doc, aliases)[key] ?? []).reversed() where group.entry.index < before {
        let sets = group.lines.filter(isUsable).flatMap { $0.sets ?? [] }
        if !sets.isEmpty { return sets.map(\.measure) }
    }
    return nil
}

// MARK: - Sets

/// The time a set starts with when nothing says how long.
let firstSeconds: Double = 30

extension SetInput {
    /// The seconds of a timed set.
    public var seconds: Double? {
        if case let .seconds(n)? = measure { return n }
        return nil
    }

    /// The same set for a time.
    func lasting(_ seconds: Double) -> SetInput {
        SetInput(weight: weight, pair: pair, measure: .seconds(seconds))
    }
}

/// `set` as `name` is counted now. Reps from before it was counted by time give way to the time it was done for last, and
/// a time to the last reps once it is counted by reps again. A count that can only have been seconds ("Plank-60/") stays
/// that number. A distance stays unless time or reps was picked for the exercise.
public func timeFitted(_ set: SetInput, _ doc: Doc, _ settings: Settings, _ name: String) -> SetInput {
    let key = exerciseKey(name, settings.aliases)
    let picked = settings.exercises[key]?.timed
    if set.measure != nil, picked == nil { return set }
    let timed = usesTime(doc, settings, name)
    if timed ? set.seconds != nil || set.failure && picked == nil : set.measure == nil { return set }
    let past = sessionsOf(doc, key, doc.entries.count, settings.aliases, true).flatMap(\.sets).compactMap(SetInput.logged)
    if timed {
        if let last = past.last(where: { $0.seconds != nil })?.seconds { return set.lasting(last) }
        return set.lasting(set.count >= 15 ? set.count : firstSeconds)
    }
    var out = set
    out.count = counted(past).last?.count ?? 8
    return out
}

/// The sets of the last session `name` was timed in, for each set to come: the same time and weight as last time. A
/// light day eases a weight, and easier days have a set less, as with reps. Never timed, the last session gives as many
/// sets at its weights. Nil without one.
func timedSets(_ doc: Doc, _ settings: Settings, _ name: String, _ sessions: [Session], effort: Effort,
               units: String) -> [SetInput]? {
    func latest(_ takes: @escaping (SetInput) -> Bool) -> [SetInput]? {
        sessions.lazy.reversed().map { $0.sets.compactMap(SetInput.logged).map(\.plain).filter(takes) }.first { !$0.isEmpty }
    }
    let last = latest { $0.seconds != nil } ?? latest { $0.measure == nil && !$0.failure }?.map { timeFitted($0, doc, settings, name) }
    guard var out = last else { return nil }
    if effort == .light {
        let step = weightStep(doc, settings, name, units: units), assisted = isAssisted(exerciseKey(name, settings.aliases))
        out = out.map { lightened($0, step: step, assisted: assisted) }
    }
    if effort != .full, out.count > 1 { out.removeLast() }
    return out
}

/// The timed set after `today`'s: last time's set with that number, with a weight changed today kept. Past last time's
/// sets, the one just done again.
func nextTimedSet(_ last: [SetInput], today: [SetInput]) -> SetInput? {
    guard let done = today.last else { return last.first }
    guard today.count < last.count else {
        return done.seconds != nil ? done : last.last.map { SetInput(weight: done.weight, pair: done.pair, measure: .seconds($0.seconds ?? firstSeconds)) }
    }
    var next = last[today.count]
    let before = last[today.count - 1]
    if done.weight != before.weight || done.pair != before.pair { (next.weight, next.pair) = (done.weight, done.pair) }
    return next
}

// MARK: - Changing one

extension SetMeasure {
    /// Four hours. No set is longer.
    public static let mostSeconds: Double = 14_400

    /// The number as a tile shows it, and what it counts: "45" and "sec", from two minutes on "2:30" and "min".
    public var face: (value: String, unit: String) {
        guard case let .seconds(n) = self, n >= 120, n < 1_000_000, n == n.rounded() else { return (jsNumber(value), unit) }
        let s = Int(n)
        return ("\(s / 60):" + (s % 60 < 10 ? "0" : "") + "\(s % 60)", "min")
    }

    /// What it is, in a word: "time", "distance".
    public var noun: String {
        if case .seconds = self { return "time" }
        return "distance"
    }

    /// The unit behind a number while it is typed: a time with a colon in it is in minutes.
    public func unit(typed text: String) -> String {
        if case .seconds = self { return text.contains(":") ? "min" : "sec" }
        return unit
    }

    /// The seconds typed: "45", "90", "1:30", "10:00". Nil for nothing usable.
    public static func typedSeconds(_ text: String) -> Double? {
        let parts = text.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
        let seconds: Double
        switch parts.count {
        case 1:
            guard let n = Double(text) else { return nil }
            seconds = n
        case 2:
            // "2:" on its way to "2:30" is two minutes.
            guard let m = Int(parts[0]), let s = parts[1].isEmpty ? 0 : Int(parts[1]), m >= 0, (0..<60).contains(s) else { return nil }
            seconds = Double(m) * 60 + Double(s)
        default: return nil
        }
        guard seconds.isFinite, seconds > 0 else { return nil }
        return min(mostSeconds, max(1, (seconds * 10).rounded() / 10))
    }

    /// One press of + or −: to the next 5 seconds, from 2 minutes on 15, from 10 minutes on a whole minute. A distance
    /// goes by 5, or a tenth of a mile or kilometer.
    public func stepped(up: Bool) -> SetMeasure {
        let least: Double, most: Double, step: Double
        switch self {
        case let .seconds(n):
            // Going down from a limit the finer step begins right there.
            let below = up ? n : n - 0.01
            step = below < 120 ? 5 : below < 600 ? 15 : 60
            (least, most) = (5, Self.mostSeconds)
        case let .distance(_, unit):
            step = unit == "km" || unit == "mi" ? 0.1 : 5
            (least, most) = (step, 99_999)
        }
        let at = value / step
        let next = (up ? (at + 1e-6).rounded(.down) + 1 : (at - 1e-6).rounded(.up) - 1) * step
        return with(min(most, max(least, (next * 100).rounded() / 100)))
    }

    /// `steps` presses from here, negative for down. For a hold-and-drag, always worked out from where it began.
    public func stepped(by steps: Int) -> SetMeasure {
        var out = self
        for _ in 0..<min(abs(steps), 2000) { out = out.stepped(up: steps > 0) }
        return out
    }
}
