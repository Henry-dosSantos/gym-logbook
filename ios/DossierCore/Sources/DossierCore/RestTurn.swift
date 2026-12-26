import Foundation

/// The rest ring turned by a finger, in steps of 15 seconds. Once round is the length of the rest; past a full ring it
/// goes on, up to 30 minutes. It never goes under 15 seconds (or under what was left): turning doesn't end a rest.
public struct RestTurn: Equatable, Sendable {
    public static let step = 15

    /// Seconds left when the ring was taken, and what a full ring stands for.
    private let start: Double
    private let lap: Double
    /// Rounds turned since.
    private var turned = 0.0
    /// The time it stands at. Nil until the first step: a ring that was only touched changes nothing.
    public private(set) var seconds: Int?

    public init(left: Double, lap: Double) {
        start = max(0, left)
        self.lap = max(1, lap)
    }

    /// Where the ring's end is, in rounds from the top.
    public var rounds: Double { raw / lap }

    private var raw: Double {
        let least = min(start, Double(Self.step))
        return min(max(start + turned * lap, least), max(start, 1800))
    }

    /// The finger went round by `rounds`, the short way: from just before the top to just after it is a little forward.
    public mutating func turn(by rounds: Double) {
        guard rounds.isFinite else { return }
        turned += rounds - rounds.rounded()
        let now = Self.stepped(raw)
        if seconds != nil || now != Self.stepped(start) { seconds = now }
    }

    private static func stepped(_ seconds: Double) -> Int {
        max(step, Int((seconds / Double(step)).rounded()) * step)
    }

    /// The whole rest, from its first second, once `length` with `left` to go was turned to `seconds`: what can be kept
    /// for the exercise.
    public static func length(of length: Double, left: Double, turnedTo seconds: Int) -> Double {
        Double(stepped(max(0, length - left) + Double(seconds)))
    }
}
