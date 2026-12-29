import Foundation

/// What is being filled in and not saved yet, a slot for each place that asks for something: the workout of a past day, a
/// number being typed, a goal being set. Written as the app is left, so that it is there again after iOS closed the app
/// (Henry, 2026-12-28). It is only ever put back where it was being filled in. Nothing in here goes into the log.
public struct UnsavedBook: Codable, Equatable, Sendable {
    struct Slot: Codable, Equatable, Sendable {
        /// The day it was last changed on.
        var day: DayDate
        var value: Data
    }

    private(set) var slots: [String: Slot] = [:]

    public init() {}

    public var isEmpty: Bool { slots.isEmpty }

    public func has(_ slot: String) -> Bool { slots[slot] != nil }

    /// Nil when nothing is there, or when it is from a version of the app that kept something else in it.
    public func value<Value: Decodable>(_ slot: String, as type: Value.Type = Value.self) -> Value? {
        slots[slot].flatMap { try? JSONDecoder().decode(Value.self, from: $0.value) }
    }

    /// True when that changed the book.
    @discardableResult
    public mutating func keep<Value: Encodable>(_ slot: String, _ value: Value, on day: DayDate) -> Bool {
        let encoder = JSONEncoder()
        // The same value is the same data, whatever order its parts come in.
        encoder.outputFormatting = .sortedKeys
        guard let data = try? encoder.encode(value), slots[slot]?.value != data else { return false }
        slots[slot] = Slot(day: day, value: data)
        return true
    }

    @discardableResult
    public mutating func drop(_ slot: String) -> Bool { slots.removeValue(forKey: slot) != nil }

    /// Lets go of what was last changed before `day`, but for what is in `lasting`.
    public mutating func clear(before day: DayDate, lasting: Set<String>) {
        slots = slots.filter { $0.value.day >= day || lasting.contains($0.key) }
    }
}

/// Weights and reps changed on the workout screen and not logged, as they stood when the app was left. They go back on the
/// tiles of the same workout, never into the log.
public struct UnloggedSets: Codable, Equatable, Sendable {
    /// One exercise's next set: which one it is, what was suggested for it, and what is on the tiles.
    public struct Next: Codable, Equatable, Sendable {
        public var index: Int
        public var suggested: SetInput
        public var draft: SetInput

        public init(index: Int, suggested: SetInput, draft: SetInput) {
            self.index = index
            self.suggested = suggested
            self.draft = draft
        }
    }

    /// The tiles held a warm-up, or a drop of the last set, in place of the next set.
    public enum Aside: Codable, Equatable, Sendable {
        /// `editing`: the warm-up being changed; `alone`: warm-up mode was only on for that.
        case warmup(SetInput, editing: Int?, alone: Bool)
        case drop(SetInput)
    }

    /// A workout started with nothing logged is in no file yet: it begins again, on `plan` when something was changed.
    public struct Staged: Codable, Equatable, Sendable {
        public var day: String
        /// Another workout on the day of a finished one.
        public var another: Bool
        public var started: Date?
        public var plan: PlannedWorkout?

        public init(day: String, another: Bool, started: Date?, plan: PlannedWorkout?) {
            self.day = day
            self.another = another
            self.started = started
            self.plan = plan
        }
    }

    public var day: DayDate
    /// Which workout they belong to (`AppModel.sessionID`).
    public var session: String
    /// The exercise on screen, by key, and how many sets it had.
    public var lift: String?
    public var done: Int
    public var next: [String: Next]
    public var rpe: Double?
    public var aside: Aside?
    public var staged: Staged?

    public init(day: DayDate, session: String, lift: String?, done: Int, next: [String: Next], rpe: Double? = nil,
                aside: Aside? = nil, staged: Staged? = nil) {
        self.day = day
        self.session = session
        self.lift = lift
        self.done = done
        self.next = next
        self.rpe = rpe
        self.aside = aside
        self.staged = staged
    }

    /// Nothing on the tiles was changed.
    public var isEmpty: Bool { next.isEmpty && rpe == nil && aside == nil && staged == nil }
}
