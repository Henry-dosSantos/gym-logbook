import Foundation

// What Dossier shows on a watch face and in the Smart Stack. The watch app keeps the phone's last state where the widget
// extension can read it (`WatchFace`), and the extension makes a timeline of it (`WatchGlance.timeline`).

/// The words of the widget from a moment on.
public struct WatchGlance: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        /// Today's workout, or a class.
        case workout
        /// A set to do.
        case set
        /// Resting until `end`; the label counts it down.
        case rest
        case done
        case off
        /// The phone has not said what this day holds.
        case unknown
    }

    public var date: Date
    public var kind: Kind
    /// "Today", "Set 2 of 4", "Rest", "Completed".
    public var label: String
    /// "Push", "Bench Press".
    public var title: String
    /// "Bench, Incline DB and 2 more", "275 × 5".
    public var detail: String
    /// What stands in for `detail` where it has no room: "4 exercises". Never a cut line.
    public var brief: String?
    /// The number in the round one: the set being done.
    public var number: Int?
    public var end: Date?
    /// The whole rest in seconds, for the ring.
    public var total: Double

    public init(date: Date, kind: Kind, label: String, title: String, detail: String = "", brief: String? = nil,
                number: Int? = nil, end: Date? = nil, total: Double = 0) {
        self.date = date
        self.kind = kind
        self.label = label
        self.title = title
        self.detail = detail
        self.brief = brief
        self.number = number
        self.end = end
        self.total = total
    }

    public static func unknown(_ date: Date) -> WatchGlance {
        WatchGlance(date: date, kind: .unknown, label: "Dossier", title: "Your workout", detail: "Tap to open")
    }

    /// A workout state older than this is from another day, not from the workout going on now.
    public static let tooOld: TimeInterval = 8 * 3600

    /// What to show from `now` on, oldest first: the rest and then the set after it, today's workout, and at each midnight
    /// the next day's, for as many days as the phone has told of. `made`: when the phone made `state`.
    public static func timeline(_ state: WatchState?, made: Date, now: Date, calendar: Calendar = .current) -> [WatchGlance] {
        guard let state else { return [unknown(now)] }
        if state.active {
            let over = made.addingTimeInterval(tooOld)
            guard now < over else { return [unknown(now)] }
            var out: [WatchGlance] = []
            if let end = state.restEnd, end > now, !state.cardio {
                out.append(state.rest(from: now, until: end))
                if end < over { out.append(state.set(from: end)) }
            } else {
                out.append(state.set(from: now))
            }
            return out + [unknown(over)]
        }
        guard let plan = state.plan else { return [unknown(now)] }
        var out = [plan.isFor(now, calendar: calendar) ? plan.glance(now) : plan.ahead(now, calendar: calendar)]
        let start = calendar.startOfDay(for: now)
        for offset in 1...7 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: start) else { break }
            out.append(plan.ahead(day, calendar: calendar))
            if out.last?.kind == .unknown { break }
        }
        return out
    }
}

private extension WatchState {
    var place: String { warmup.map { "Warm-up \($0)" } ?? "Set \(setNumber)" }

    func rest(from date: Date, until end: Date) -> WatchGlance {
        let detail = held ? "" : upNext != nil ? "Next up" : "\(place) \u{00B7} \(shortSet)"
        return WatchGlance(date: date, kind: .rest, label: "Rest", title: upNext ?? exercise, detail: detail,
                           end: end, total: restTotal)
    }

    func set(from date: Date) -> WatchGlance {
        if cardio { return WatchGlance(date: date, kind: .set, label: "Now", title: exercise, detail: "Log it on your iPhone") }
        if held { return WatchGlance(date: date, kind: .set, label: "Now", title: exercise, detail: "Tap to open") }
        if let upNext { return WatchGlance(date: date, kind: .set, label: "Next up", title: upNext, detail: "Tap to open") }
        let count = warmup == nil && targetSets >= setNumber ? "\(place) of \(targetSets)" : place
        return WatchGlance(date: date, kind: .set, label: count, title: exercise,
                           detail: needsWeight ? "Tap to log" : shortSet, number: number)
    }
}

private extension WatchPlan {
    func glance(_ date: Date) -> WatchGlance {
        switch kind {
        case .workout:
            let count = exercises == 1 ? "1 exercise" : "\(exercises) exercises"
            return WatchGlance(date: date, kind: .workout, label: "Today", title: name,
                               detail: names ?? (exercises > 0 ? count : "Tap to open"), brief: names == nil ? nil : count)
        case .activity: return WatchGlance(date: date, kind: .workout, label: "Today", title: name, detail: "Tap to open")
        case .rest: return off(date)
        case .done:
            let done = sets.map { "\(exercises == 1 ? "1 exercise" : "\(exercises) exercises"), \($0 == 1 ? "1 set" : "\($0) sets")" }
            return WatchGlance(date: date, kind: .done, label: "Completed", title: name, detail: done ?? "")
        }
    }

    func off(_ date: Date, next: String? = nil) -> WatchGlance {
        let next = next ?? tomorrow
        return WatchGlance(date: date, kind: .off, label: "Today", title: restTitle, detail: next.map { "Tomorrow: \($0)" } ?? "")
    }

    /// A later day, with nothing logged before it.
    func ahead(_ date: Date, calendar: Calendar) -> WatchGlance {
        guard let name = days?[WatchPlan.dayKey(date, calendar: calendar)] else { return .unknown(date) }
        guard name == WatchPlan.restDay || name == WatchPlan.away else {
            return WatchGlance(date: date, kind: .workout, label: "Today", title: name, detail: "Tap to open")
        }
        // Not `tomorrow`: that is the day after the one the plan is for.
        let next = calendar.date(byAdding: .day, value: 1, to: date).flatMap { days?[WatchPlan.dayKey($0, calendar: calendar)] }
        return WatchGlance(date: date, kind: .off, label: "Today", title: name, detail: next.map { "Tomorrow: \($0)" } ?? "")
    }
}

public extension WatchState {
    /// "sec" or "min" for a set done for a time.
    var repsUnit: String { failure ? "failure" : timeUnit ?? (reps == "1" ? "rep" : "reps") }

    /// The set being built as the phone's pills write it: "205 × 5", "60s × 10" for a pair, "12 reps" for bodyweight.
    var shortSet: String {
        guard !needsWeight, weight != "BW" else { return failure ? "Failure" : "\(reps) \(repsUnit)" }
        return "\(weight)\(unit.hasSuffix(" each") ? "s" : "") \u{00D7} \(failure ? "F" : timeUnit.map { "\(reps) \($0)" } ?? reps)"
    }

    /// Changes with what is worth waking the watch for: another set, a rest, another day. Not with each step of the
    /// weight, since watchOS takes only so many a day (50).
    var faceKey: String {
        guard active else {
            guard let plan else { return "idle" }
            return "\(plan.kind.rawValue)|\(plan.ticket)|\(plan.names ?? "")|\(plan.sets ?? 0)|"
                + (plan.days ?? [:]).sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: ",")
        }
        return "\(token)|\(upNext ?? "")|\(restEnd?.timeIntervalSince1970.rounded() ?? 0)"
    }
}

/// The last state, kept in the App Group the watch app shares with its widget extension.
public enum WatchFace {
    public static let group = "group.com.henrydossantos.dossier.tap"
    public static let kind = "DossierWatchFace"
    private static let stateKey = "face.state", madeKey = "face.made"

    public static func save(_ state: WatchState, made: Date, in store: UserDefaults? = UserDefaults(suiteName: group)) {
        var state = state
        // Only the phone reads it, and only from the watch app.
        state.ticket = nil
        state.exercises = nil
        guard let store, let data = try? JSONEncoder().encode(state) else { return }
        store.set(data, forKey: stateKey)
        store.set(made.timeIntervalSince1970, forKey: madeKey)
    }

    public static func load(from store: UserDefaults? = UserDefaults(suiteName: group)) -> (state: WatchState, made: Date)? {
        guard let store, let state = WatchState.decoded(store.data(forKey: stateKey)) else { return nil }
        return (state, Date(timeIntervalSince1970: store.double(forKey: madeKey)))
    }
}
