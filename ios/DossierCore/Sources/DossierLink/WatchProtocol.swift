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
    /// During a rest: names the set it follows, which Undo takes back. Nil when that set is gone or was changed, and from
    /// an older iPhone app.
    public var undo: String?
    /// Only on the watch (`WatchOutbox.shown`): this exercise's sets are kept here, and what comes next is not known
    /// until the phone answers.
    public var held: Bool
    /// With no workout open: what today holds. Nil from an older iPhone app, or before the app is set up.
    public var plan: WatchPlan?
    /// One light tap ten seconds before the rest ends. Nil, from an older iPhone app, is none.
    public var headsUp: Bool?
    /// The workout's name, and its lifts in order, to pick another one from. Nil from an older iPhone app.
    public var day: String?
    public var exercises: [WatchExercise]?
    /// `reps` is a time: "sec" ("45") or "min" ("2:30"). Nil for reps, and from an older iPhone app.
    public var timeUnit: String?
    /// The phone is on a drop of set `setNumber`: which one. Nil for a set, and from an older iPhone app.
    public var drop: Int?
    /// Names the set a drop would go with, the one logged last. Nil when there is none, and from an older iPhone app.
    public var dropFrom: String?

    public init(active: Bool, exercise: String, setNumber: Int, targetSets: Int, weight: String, unit: String,
                reps: String, failure: Bool, restEnd: Date?, restTotal: Double, needsWeight: Bool, cardio: Bool,
                warmup: Int? = nil, layout: String = WatchLayout.one, ticket: Data? = nil, restAfter: Double? = nil,
                movesOn: Bool = false, othersLeft: Bool = false, upNext: String? = nil, undo: String? = nil,
                held: Bool = false, plan: WatchPlan? = nil, headsUp: Bool? = nil, day: String? = nil,
                exercises: [WatchExercise]? = nil, timeUnit: String? = nil, drop: Int? = nil, dropFrom: String? = nil) {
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
        self.undo = undo
        self.held = held
        self.plan = plan
        self.headsUp = headsUp
        self.day = day
        self.exercises = exercises
        self.timeUnit = timeUnit
        self.drop = drop
        self.dropFrom = dropFrom
    }

    public static let idle = WatchState(active: false, exercise: "", setNumber: 1, targetSets: 0, weight: "", unit: "",
                                        reps: "0", failure: false, restEnd: nil, restTotal: 0, needsWeight: false,
                                        cardio: false)

    /// No workout open, with what the day holds.
    public static func idle(_ plan: WatchPlan?) -> WatchState {
        var state = idle
        state.plan = plan
        return state
    }

    /// The number of the set or warm-up being built.
    public var number: Int { warmup ?? setNumber }

    /// Names the set on screen.
    public var token: String { "\(exercise)|\(warmup.map { "w\($0)" } ?? "\(setNumber)")\(drop.map { "d\($0)" } ?? "")" }

    public var resting: Bool { restEnd.map { $0.timeIntervalSinceNow > 0 } ?? false }

    /// Another lift can be picked: there is one, and it is known what is on screen now.
    public var canPick: Bool { active && !cardio && !held && (exercises?.count ?? 0) > 1 }

    /// The list has something to go to: another lift, or a drop of the set logged last.
    public var opensList: Bool { canPick || (active && !cardio && !held && dropFrom != nil) }
}

/// A lift of the workout under way, in the watch's list of them.
public struct WatchExercise: Codable, Equatable, Sendable {
    public var name: String
    /// Its planned sets still to do.
    public var left: Int
    /// Marked on the phone as one that couldn't be done today.
    public var notDone: Bool

    public init(name: String, left: Int, notDone: Bool = false) {
        self.name = name
        self.left = left
        self.notDone = notDone
    }

    /// Nothing is left to do of it.
    public var over: Bool { notDone || left <= 0 }

    /// "3 sets left", "Done".
    public var note: String {
        if notDone { return "Not done" }
        return left <= 0 ? "Done" : left == 1 ? "1 set left" : "\(left) sets left"
    }
}

/// The end of a rest: its last seconds are shown larger, alone ("10", not "0:10"), and begin with a light tap.
public let restHeadsUp = 10

/// What the day holds while no workout is open, for the watch's first screen.
public struct WatchPlan: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable {
        /// A workout to start.
        case workout
        /// Cardio or a class: logged on the iPhone, once it is over.
        case activity
        case rest
        /// Today's workout is finished.
        case done
    }

    public var kind: Kind
    /// The day it is for, as `WatchPlan.dayKey` writes it: a watch that has not heard from the phone since yesterday
    /// must not offer yesterday's workout.
    public var date: String
    /// "Push"; empty on a rest day, `away` on a day of a trip.
    public var name: String
    /// How many exercises the workout has.
    public var exercises: Int
    /// The first exercise, and its first set in short ("205 × 5"); nil without one.
    public var first: String?
    public var firstSet: String?
    /// Tomorrow's workout, "Rest day" or "Away". Only on a rest day or once today's is done; nil when nothing is planned.
    public var tomorrow: String?
    /// The workout's exercises in one short line, for the watch face.
    public var names: String?
    /// The sets done, once today's workout is; `exercises` counts what was done then.
    public var sets: Int?
    /// The coming days by `dayKey`, each with the workout it holds when nothing is logged before it, `restDay` or `away`. The
    /// watch face goes by it on days the iPhone app is not opened.
    public var days: [String: String]?

    public static let restDay = "Rest day"
    /// A day of a trip: a rest day under another name.
    public static let away = "Away"

    /// What a rest day is called: "Rest day" or "Away".
    public var restTitle: String { name.isEmpty ? Self.restDay : name }

    public init(kind: Kind, date: String, name: String = "", exercises: Int = 0, first: String? = nil,
                firstSet: String? = nil, tomorrow: String? = nil, names: String? = nil, sets: Int? = nil,
                days: [String: String]? = nil) {
        self.kind = kind
        self.date = date
        self.name = name
        self.exercises = exercises
        self.first = first
        self.firstSet = firstSet
        self.tomorrow = tomorrow
        self.names = names
        self.sets = sets
        self.days = days
    }

    /// "2026-12-24", by the calendar on the wrist or in the pocket.
    public static func dayKey(_ date: Date, calendar: Calendar = .current) -> String {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        let p = gregorian.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", p.year ?? 0, p.month ?? 0, p.day ?? 0)
    }

    /// Names the workout to start: its day and its name.
    public var ticket: String { "\(date)|\(name)" }

    public func isFor(_ date: Date, calendar: Calendar = .current) -> Bool {
        self.date == Self.dayKey(date, calendar: calendar)
    }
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
    /// Start today's workout. Carries the plan it was tapped on (`WatchKeys.plan`): the phone starts that one or, when
    /// the day holds something else by now, nothing.
    case start
    /// Take back the set the rest follows. Carries its name (`WatchKeys.undo`): any other set stays.
    case undo
    /// A drop set of the set logged last. Carries its name (`WatchKeys.drop`): after any other set, nothing.
    case drop
    /// Back out of a drop that isn't logged.
    case leaveDrop
    /// Go to another exercise of today's workout. Carries its name (`WatchKeys.exercise`).
    case pick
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
    /// With `WatchCommand.start`: the workout's name and day, as `WatchPlan.ticket` writes them.
    public static let plan = "plan"
    /// With `WatchCommand.undo`: `WatchState.undo` as it was on screen.
    public static let undo = "undo"
    /// With `WatchCommand.drop`: `WatchState.dropFrom` as it was on screen.
    public static let drop = "drop"
    /// With `WatchCommand.pick`: the exercise's name, as `WatchState.exercises` has it.
    public static let exercise = "exercise"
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
