import Foundation

// What a set gained on the same set last time: "+2 reps", "+10 lb", "+15 sec". Only gains are said; a lighter or shorter set
// says nothing.

public struct SetGain: Equatable, Sendable {
    /// "+2 reps", "+½ rep", "+10 lb", and "−10 lb" for an assisted exercise: that much less help.
    public let text: String
    /// "2 more reps than last time", for VoiceOver.
    public let spoken: String
}

/// What `set` gained on `last`, or nil when it gained nothing or the two can't be compared: a set to failure (its reps
/// are not known), a time against reps, a distance, one dumbbell against two, Max against a number, or two different bands.
/// `bodyweight`: the exercise can be done with no weight, so a set without one counts as 0 and added weight is a gain.
public func setGain(_ set: SetInput, over last: SetInput, assisted: Bool = false, bodyweight: Bool = false,
                    units: String = "lb") -> SetGain? {
    guard (set.seconds == nil) == (last.seconds == nil), set.measure == nil || set.seconds != nil,
          last.measure == nil || last.seconds != nil else { return nil }
    let more: Double // weight gained, 0 for the same
    switch (set.weight, last.weight) {
    case (.max, .max), (nil, nil):
        more = 0
    case let (.band(now), .band(before)):
        guard now == before else { return nil }
        more = 0
    case (.band, _), (_, .band):
        return nil
    case let (now, before):
        guard now != .max, before != .max, bodyweight || assisted || (now != nil && before != nil) else { return nil }
        if now != nil, before != nil, set.pair != last.pair { return nil }
        let difference = (now?.value ?? 0) - (before?.value ?? 0)
        more = ((assisted ? -difference : difference) * 100).rounded() / 100
    }
    if more > 0 {
        let amount = "\(jsNumber(more)) \(units)"
        return assisted ? SetGain(text: "\u{2212}\(amount)", spoken: "\(amount) less help than last time")
            : SetGain(text: "+\(amount)", spoken: "\(amount) more than last time")
    }
    if more == 0, let now = set.seconds, let before = last.seconds {
        guard now > before else { return nil }
        let longer = SetMeasure.seconds(now - before).phrase
        return SetGain(text: "+\(longer)", spoken: "\(longer) longer than last time")
    }
    guard more == 0, !set.failure, !last.failure, set.count > last.count, last.count > 0 else { return nil }
    let reps = set.count - last.count
    let word = reps <= 1 ? "rep" : "reps"
    let whole = reps.rounded(.down)
    let half = reps - whole >= 0.5
    let short = half ? (whole == 0 ? "" : jsNumber(whole)) + "\u{00BD}" : jsNumber(whole)
    return SetGain(text: "+\(short) \(word)",
                   spoken: reps == 0.5 ? "half a rep more than last time" : "\(jsNumber(reps)) more \(word) than last time")
}

/// The gain of each of `sets` on the set with the same number in `last`.
public func setGains(_ sets: [SetInput], over last: [SetInput], assisted: Bool = false, bodyweight: Bool = false,
                     units: String = "lb") -> [SetGain?] {
    sets.enumerated().map { index, set in
        last.indices.contains(index)
            ? setGain(set, over: last[index], assisted: assisted, bodyweight: bodyweight, units: units) : nil
    }
}
