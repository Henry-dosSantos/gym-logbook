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
    var reps: Int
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
    /// `WatchLayout.one` or `WatchLayout.both`, from Settings on the phone.
    var layout: String = WatchLayout.one

    static let idle = WatchState(active: false, exercise: "", setNumber: 1, targetSets: 0, weight: "", unit: "",
                                 reps: 0, failure: false, restEnd: nil, restTotal: 0, needsWeight: false,
                                 cardio: false)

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
}

extension WatchState {
    func encoded() -> Data { (try? JSONEncoder().encode(self)) ?? Data() }
    static func decoded(_ any: Any?) -> WatchState? {
        guard let data = any as? Data else { return nil }
        return try? JSONDecoder().decode(WatchState.self, from: data)
    }
}
