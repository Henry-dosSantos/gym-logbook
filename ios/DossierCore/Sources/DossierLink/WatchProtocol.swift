import Foundation

// Compiled into the iPhone app and the Apple Watch app. The phone keeps the log: the watch shows the set being built
// and the rest timer, and sends taps back as commands. A set logged on the watch is kept there (`WatchOutbox`) until
// the phone says it is in the log.

/// What the watch draws. The phone sends a fresh one after every change.
public struct WatchState: Codable, Equatable, Sendable {
    /// A workout is open on the phone. When false the watch says to start one there.
    public var active: Bool
    public var exercise: String
    /// The set being built (1-based) and how many the plan has.
    public var setNumber: Int
    public var targetSets: Int
    /// "185", "BW" or "Max", in the lift's unit.
    public var weight: String
    /// "lb", "kg", "lb each" or "" (bodyweight, Max).
    public var unit: String
    /// "8" or "8.5" (half reps).
    public var reps: String
    /// Taken to failure, no count: shows "F" for the reps.
    public var failure: Bool
    /// When the rest ends; nil when not resting.
    public var restEnd: Date?
    /// The whole rest in seconds, for the ring.
    public var restTotal: Double
    /// The exercise needs a weight before Log set works (no weight set, can't be bodyweight).
    public var needsWeight: Bool
    /// Cardio is logged on the phone only; the watch just names it.
    public var cardio: Bool
    /// The number of the warm-up being built (1-based) while the phone is in warm-up mode; nil for a working set.
    public var warmup: Int?
    /// `WatchLayout.one` or `WatchLayout.both`, from Settings on the phone.
    public var layout: String
    /// The set being built as the phone writes it, and the workout it is for. The watch never reads it: it goes back
    /// with the tap.
    public var ticket: Data?
    /// The rest that follows this set, in seconds; nil when none does.
    public var restAfter: Double?
    /// The next set is another exercise's, which only the phone knows: this one is in a superset.
    public var movesOn: Bool
    /// Other exercises have sets left, so one of them comes up once this one's planned sets are done.
    public var othersLeft: Bool
    /// This exercise's planned sets are done: the one that comes next. Nil while it has sets left.
    public var upNext: String?
    /// Only on the watch (`WatchOutbox.shown`): this exercise's sets are kept here, and what comes next is not known
    /// until the phone answers.
    public var held: Bool

    public init(active: Bool, exercise: String, setNumber: Int, targetSets: Int, weight: String, unit: String,
                reps: String, failure: Bool, restEnd: Date?, restTotal: Double, needsWeight: Bool, cardio: Bool,
                warmup: Int? = nil, layout: String = WatchLayout.one, ticket: Data? = nil, restAfter: Double? = nil,
                movesOn: Bool = false, othersLeft: Bool = false, upNext: String? = nil, held: Bool = false) {
        self.active = active
        self.exercise = exercise
        self.setNumber = setNumber
        self.targetSets = targetSets
        self.weight = weight
        self.unit = unit
        self.reps = reps
        self.failure = failure
        self.restEnd = restEnd
        self.restTotal = restTotal
        self.needsWeight = needsWeight
        self.cardio = cardio
        self.warmup = warmup
        self.layout = layout
        self.ticket = ticket
        self.restAfter = restAfter
        self.movesOn = movesOn
        self.othersLeft = othersLeft
        self.upNext = upNext
        self.held = held
    }

    public static let idle = WatchState(active: false, exercise: "", setNumber: 1, targetSets: 0, weight: "", unit: "",
                                        reps: "0", failure: false, restEnd: nil, restTotal: 0, needsWeight: false,
                                        cardio: false)

    /// The number of the set or warm-up being built.
    public var number: Int { warmup ?? setNumber }

    /// Names the set on screen.
    public var token: String { "\(exercise)|\(warmup.map { "w\($0)" } ?? "\(setNumber)")" }

    public var resting: Bool { restEnd.map { $0.timeIntervalSinceNow > 0 } ?? false }
}

/// How the watch lays out logging (Settings > Apple Watch on the phone).
public enum WatchLayout {
    /// One number at a time: tap weight or reps at the top, then the two big buttons change it. The default.
    public static let one = "one"
    /// Weight and reps rows, each with its own round − and +, on one screen.
    public static let both = "both"
}

/// A tap on the watch. The phone runs it on its model, the same path as the lock screen buttons.
public enum WatchCommand: String, Codable, Sendable {
    case weightUp, weightDown, repsUp, repsDown, addRest, skipRest
    /// Carries every set the watch still keeps (`WatchKeys.sets`), oldest first.
    case log
    /// Ask for the current state (the watch app just opened).
    case refresh
}

public enum WatchKeys {
    public static let state = "state"
    public static let command = "command"
    /// When the phone made the state (seconds since 1970), so one delivered late never replaces a newer one.
    public static let stamp = "stamp"
    /// With `WatchCommand.log`: the sets, as `[WatchSet]` in JSON.
    public static let sets = "sets"
    /// With every state: the ids of the last sets the phone has dealt with. The watch stops keeping those.
    public static let done = "done"
    /// In the reply to `WatchCommand.log`: the ids of sets that were not written, because the log already had one with
    /// that number.
    public static let skipped = "skipped"
    /// With a set handed to watchOS to deliver: its id, to find it again.
    public static let id = "id"
}

extension WatchState {
    /// The message or context that carries this state. `done`: see `WatchKeys.done`.
    public func payload(done: [String]) -> [String: Any] {
        [WatchKeys.state: encoded(), WatchKeys.stamp: Date().timeIntervalSince1970, WatchKeys.done: done]
    }
    private func encoded() -> Data { (try? JSONEncoder().encode(self)) ?? Data() }
    public static func decoded(_ any: Any?) -> WatchState? {
        guard let data = any as? Data else { return nil }
        return try? JSONDecoder().decode(WatchState.self, from: data)
    }
}
