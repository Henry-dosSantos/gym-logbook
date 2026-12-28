import Foundation

/// A Log set tap on the watch.
public struct WatchSet: Codable, Equatable, Identifiable, Sendable {
    /// Made once for the tap and sent with every try, so the phone knows it has this one.
    public let id: String
    public let at: Date
    public let exercise: String
    /// The set's number (1-based), among the warm-ups for a warm-up.
    public let number: Int
    public let warmup: Bool
    /// `WatchState.ticket` of the set that was on screen.
    public let ticket: Data?
    /// The numbers on screen were the phone's last word. False when a − or + tap was still on its way: the phone, which
    /// gets the taps in order, then knows better than the watch.
    public let settled: Bool
    /// When its rest ends, once Skip or +15 was tapped with the set still here; nil leaves it to the phone.
    public var restEnd: Date?
}

/// The sets logged on the watch that the phone has not confirmed, oldest first. Kept in a file, so they outlive the
/// app; a set only leaves once the phone names it.
public struct WatchOutbox: Codable, Equatable, Sendable {
    public private(set) var sets: [WatchSet] = []

    public init() {}

    public var isEmpty: Bool { sets.isEmpty }

    /// Keeps the set on screen. `shown` is what the watch is drawing.
    @discardableResult
    public mutating func add(_ shown: WatchState, settled: Bool, at now: Date = Date(), id: String = UUID().uuidString) -> WatchSet {
        let set = WatchSet(id: id, at: now, exercise: shown.exercise, number: shown.number, warmup: shown.warmup != nil,
                           ticket: shown.ticket, settled: settled, restEnd: nil)
        sets.append(set)
        return set
    }

    public mutating func add(_ set: WatchSet) { sets.append(set) }

    /// Drops the sets the phone has. True when one was here.
    @discardableResult
    public mutating func confirm(_ done: [String]) -> Bool {
        let before = sets.count
        sets.removeAll { done.contains($0.id) }
        return sets.count < before
    }

    /// What to draw: `phone` is the last state the phone sent, moved on by the sets it had not heard of. `leaving` is a
    /// set whose first try is still under way, which the screen waits for.
    public func shown(_ phone: WatchState, leaving: String? = nil) -> WatchState {
        guard phone.active, !phone.cardio else { return phone }
        var out = phone
        for set in ahead(of: phone, leaving: leaving) {
            // The rest on screen follows this set, which the phone can't take back yet.
            out.undo = nil
            // Nor can a drop go with it before the phone has it.
            out.dropFrom = nil
            // After a drop comes the next set.
            out.drop = nil
            if out.warmup != nil { out.warmup = set.number + 1 } else { out.setNumber = set.number + 1 }
            out.restEnd = set.restEnd ?? phone.restAfter.map { set.at.addingTimeInterval($0) }
            out.restTotal = out.restEnd.map { max(phone.restAfter ?? 0, $0.timeIntervalSince(set.at)) } ?? 0
            let planDone = !set.warmup && phone.targetSets > 0 && set.number >= phone.targetSets
            out.held = phone.movesOn || (planDone && phone.othersLeft)
        }
        return out
    }

    /// The kept sets that come after the phone's: its next number, the one after, and so on.
    private func ahead(of phone: WatchState, leaving: String?) -> [WatchSet] {
        var next = phone.number
        var out: [WatchSet] = []
        for set in sets where set.id != leaving && set.exercise == phone.exercise
            && set.warmup == (phone.warmup != nil) && set.number == next {
            out.append(set)
            next += 1
        }
        return out
    }

    /// Skip or +15 while the rest on screen belongs to a kept set, which the phone knows nothing of yet. `seconds` nil
    /// skips. False when the rest is the phone's.
    @discardableResult
    public mutating func changeRest(_ phone: WatchState, by seconds: Double?, now: Date = Date()) -> Bool {
        guard let last = ahead(of: phone, leaving: nil).last, let i = sets.firstIndex(where: { $0.id == last.id }),
              let end = shown(phone).restEnd, end > now else { return false }
        sets[i].restEnd = seconds.map { end.addingTimeInterval($0) } ?? now
        return true
    }

    public func encoded() -> Data { (try? JSONEncoder().encode(sets)) ?? Data() }

    public static func decoded(_ any: Any?) -> [WatchSet] {
        (any as? Data).flatMap { try? JSONDecoder().decode([WatchSet].self, from: $0) } ?? []
    }
}

/// The phone's list of the sets it has dealt with, newest last, saved beside the log. A set sent again is known by its
/// id even after it was undone, edited or moved on the phone.
public struct WatchLedger: Codable, Equatable, Sendable {
    public private(set) var ids: [String] = []
    private static let kept = 500

    public init() {}

    public func has(_ id: String) -> Bool { ids.contains(id) }

    public mutating func add(_ id: String) {
        guard !has(id) else { return }
        ids.append(id)
        ids = ids.suffix(Self.kept)
    }

    /// Enough for a watch that kept a whole workout, small enough for a message.
    public var recent: [String] { Array(ids.suffix(60)) }
}

/// How long the watch waits before it sends the kept sets again: soon at first, then once a minute.
public func watchRetryDelay(_ attempt: Int) -> Double { min(60, 2 * pow(2, Double(min(attempt, 5)))) }
