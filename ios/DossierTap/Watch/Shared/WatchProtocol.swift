import Foundation

// Compiled into the iPhone app and the Apple Watch app (project.yml). The phone keeps the log: the watch shows the
// set being built and the rest timer, and sends taps back as commands. Nothing is logged on the watch itself.

/// What the watch draws. The phone sends a fresh one after every change.
struct WatchState: Codable, Equatable, Sendable {
    /// A workout is open on the phone. When false the watch says to start one there.
    var active: Bool
    var exercise: String
    /// The set being built (1-based) and how many the plan has.
    var setNumber: Int
    var targetSets: Int
    /// "185", "BW" or "Max", in the lift's unit.
    var weight: String
    /// "lb", "kg", "lb each" or "" (bodyweight, Max).
    var unit: String
    /// "8" or "8.5" (half reps).
    var reps: String
    /// Taken to failure, no count: shows "F" for the reps.
    var failure: Bool
    /// When the rest ends; nil when not resting.
    var restEnd: Date?
    /// The whole rest in seconds, for the ring.
    var restTotal: Double
    /// The exercise needs a weight before Log set works (no weight set, can't be bodyweight).
    var needsWeight: Bool
    /// Cardio is logged on the phone only; the watch just names it.
    var cardio: Bool
    /// The number of the warm-up being built (1-based) while the phone is in warm-up mode; nil for a working set.
    var warmup: Int?
    /// `WatchLayout.one` or `WatchLayout.both`, from Settings on the phone.
    var layout: String = WatchLayout.one

    static let idle = WatchState(active: false, exercise: "", setNumber: 1, targetSets: 0, weight: "", unit: "",
                                 reps: "0", failure: false, restEnd: nil, restTotal: 0, needsWeight: false,
                                 cardio: false)

    /// Names the set on screen. A Log set tap carries it, so a tap that arrives twice, or from a watch still showing
    /// an older set, never logs a second one.
    var token: String { "\(exercise)|\(warmup.map { "w\($0)" } ?? "\(setNumber)")" }

    var resting: Bool { restEnd.map { $0.timeIntervalSinceNow > 0 } ?? false }
}

/// How the watch lays out logging (Settings > Apple Watch on the phone).
enum WatchLayout {
    /// One number at a time: tap weight or reps at the top, then the two big buttons change it. The default.
    static let one = "one"
    /// Weight and reps rows, each with its own round − and +, on one screen.
    static let both = "both"
}

/// A tap on the watch. The phone runs it on its model, the same path as the lock screen buttons.
enum WatchCommand: String, Codable, Sendable {
    case weightUp, weightDown, repsUp, repsDown, log, addRest, skipRest
    /// Ask for the current state (the watch app just opened).
    case refresh
}

enum WatchKeys {
    static let state = "state"
    static let command = "command"
    /// When the phone made the state (seconds since 1970), so one delivered late never replaces a newer one.
    static let stamp = "stamp"
    /// `WatchState.token` of the set a Log set tap was for.
    static let token = "token"
    /// In the reply to Log set: whether a set was logged.
    static let logged = "logged"
}

extension WatchState {
    /// The message or context that carries this state.
    func payload() -> [String: Any] {
        [WatchKeys.state: encoded(), WatchKeys.stamp: Date().timeIntervalSince1970]
    }
    private func encoded() -> Data { (try? JSONEncoder().encode(self)) ?? Data() }
    static func decoded(_ any: Any?) -> WatchState? {
        guard let data = any as? Data else { return nil }
        return try? JSONDecoder().decode(WatchState.self, from: data)
    }
}
