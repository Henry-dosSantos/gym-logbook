import DossierCore
import DossierStore
import Foundation

/// The goals, one per exercise (keyed by exercise key), kept in `goals.json`, and which of them have already been
/// celebrated. No UIKit.
@MainActor
final class GoalStore: ObservableObject {
    static let shared = GoalStore()

    @Published private(set) var goals: [String: Goal] = [:]
    @Published private(set) var celebrated: [String: Bool] = [:]

    private let store: TextStore?
    /// The walkthrough's sample history: goals live only as long as this object, never on disk.
    private let inMemory: Bool

    private struct Saved: Codable {
        var goals: [String: Goal] = [:]
        var celebrated: [String: Bool] = [:]
    }

    /// Empty, and never saved.
    init(inMemory: Void) {
        store = nil
        self.inMemory = true
    }

    /// As `other` is now, and never saved.
    init(copying other: GoalStore) {
        store = nil
        inMemory = true
        goals = other.goals
        celebrated = other.celebrated
    }

    /// The file was there but locked when the app opened (before the first unlock): read later, never saved over.
    private(set) var locked = false

    init() {
        inMemory = false
        store = try? TextStore.applicationSupport()
        read()
    }

    func readIfLocked() { if locked { read() } }

    private func read() {
        locked = store?.isLocked("goals") == true
        guard !locked, let found = store?.loadJSON("goals", as: Saved.self) else { return }
        if let saved = found.value {
            goals = saved.goals
            celebrated = saved.celebrated
        }
        if case .unreadable(let kept) = found { StorageProblem.unreadable("Your goals", kept: kept != nil) }
    }

    /// Saves a goal; a new or changed goal can be celebrated again. Saving the same target again (only the date
    /// moved, or nothing changed) keeps a reached goal reached and celebrated.
    func set(_ goal: Goal, for key: String) {
        var goal = goal
        if let old = goals[key], old.sameTarget(as: goal) {
            goal.reachedOn = old.reachedOn
        } else {
            goal.reachedOn = nil
            celebrated[key] = false
        }
        goals[key] = goal
        save()
    }

    /// Keeps each goal's reached day in step with the log, after every change to it: a goal the log reaches is
    /// marked reached and stays reached through later lighter sessions; editing the workout that reached it so it
    /// no longer does opens the goal again (and it can be celebrated again when reached).
    func recordReached(_ doc: Doc, _ settings: Settings, _ now: Date) {
        guard !goals.isEmpty else { return }
        let changes = reachedChanges(doc, settings, goals, now)
        guard !changes.isEmpty else { return }
        for (key, day) in changes {
            goals[key]?.reachedOn = day
            if day == nil { celebrated[key] = false }
        }
        save()
    }

    func remove(for key: String) {
        goals[key] = nil
        celebrated[key] = nil
        save()
    }

    /// Undo of `remove`, unless there is a new one by now.
    func bringBack(_ goal: Goal, celebrated was: Bool?, for key: String) {
        guard goals[key] == nil else { return }
        goals[key] = goal
        celebrated[key] = was
        save()
    }

    /// After a rename: the goal follows the exercise, unless the new name already has one.
    func move(from old: String, to new: String) {
        guard old != new, let goal = goals[old] else { return }
        if goals[new] == nil {
            goals[new] = goal
            celebrated[new] = celebrated[old]
        }
        goals[old] = nil
        celebrated[old] = nil
        save()
    }

    /// The goals of a backup in place of these.
    func putBack(_ saved: [String: Goal], celebrated: [String: Bool]) {
        goals = saved
        self.celebrated = celebrated
        save()
    }

    func markCelebrated(_ key: String) {
        celebrated[key] = true
        save()
    }

    private func save() {
        guard !inMemory, !locked else { return }
        let saved = Saved(goals: goals, celebrated: celebrated)
        guard let store else { return StorageProblem.saveFailed("goals", CocoaError(.fileWriteUnknown)) }
        Disk.write("goals") { try store.saveJSON("goals", saved) } done: { error in
            if let error { StorageProblem.saveFailed("goals", error) } else { StorageProblem.recovered("goals") }
        }
    }
}
