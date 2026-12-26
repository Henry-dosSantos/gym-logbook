import DossierCore
import DossierStore
import Foundation

/// Planned workouts, one per day, kept in `plans.json` beside the settings. Apart from the log on purpose: a plan
/// is not a workout until it is done, so it never moves predictions, history or progress. Past rest days stay available in History.
@MainActor
final class PlanStore: ObservableObject {
    static let shared = PlanStore()

    @Published private(set) var plans: [DayDate: PlannedWorkout] = [:]

    private let store: TextStore?
    /// The walkthrough's sample history: plans live only as long as this object, never on disk.
    private let inMemory: Bool

    /// Empty, and never saved.
    init(inMemory: Void) {
        store = nil
        self.inMemory = true
    }

    /// As `other` is now, and never saved.
    init(copying other: PlanStore) {
        store = nil
        inMemory = true
        plans = other.plans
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
        locked = store?.isLocked("plans") == true
        guard !locked, let found = store?.loadJSON("plans", as: [PlannedWorkout].self) else { return }
        if let saved = found.value {
            for p in saved where Self.counts(p) { plans[p.date] = p }
        }
        if case .unreadable(let kept) = found { StorageProblem.unreadable("Your planned workouts", kept: kept != nil) }
    }

    func plan(on day: DayDate) -> PlannedWorkout? { plans[day] }

    func set(_ plan: PlannedWorkout) throws {
        try update(plan, on: plan.date)
    }

    /// Several plans in one write (plans brought up to date after a log change).
    func set(_ changed: [PlannedWorkout]) throws {
        guard !changed.isEmpty else { return }
        var next = plans
        for plan in changed { next[plan.date] = plan }
        try save(next)
    }

    /// A plan whose day went by without its workout goes to the next day of it (`plansFollowingSchedule`), also when the app
    /// was closed over that day. After two weeks it is an old one. Rest days stay for History.
    private static func counts(_ plan: PlannedWorkout) -> Bool {
        plan.isRest || plan.date >= DayDate(Date()).adding(days: -14)
    }

    /// The plans of a backup in place of these, less the old ones (as `read` does).
    func putBack(_ saved: [PlannedWorkout]) throws {
        var next: [DayDate: PlannedWorkout] = [:]
        for p in saved where Self.counts(p) { next[p.date] = p }
        try replace(next)
    }

    /// Every plan at once (plans moved to other days).
    func replace(_ next: [DayDate: PlannedWorkout]) throws {
        guard next != plans else { return }
        try save(next)
    }

    func remove(on day: DayDate) throws {
        try update(nil, on: day)
    }

    /// Keeps a plan still being edited, on disk only: nothing on screen changes with it, and if the app is closed for
    /// good meanwhile it is there at the next start. With nothing changed, the file is as it was.
    func keep(_ change: (inout [DayDate: PlannedWorkout]) -> Void) throws {
        var next = plans
        change(&next)
        try write(next)
    }

    private func update(_ plan: PlannedWorkout?, on date: DayDate) throws {
        var next = plans
        next[date] = plan
        try save(next)
    }

    private func save(_ next: [DayDate: PlannedWorkout]) throws {
        try write(next)
        plans = next
    }

    private func write(_ next: [DayDate: PlannedWorkout]) throws {
        guard !inMemory else { return }
        guard let store, !locked else { throw CocoaError(.fileWriteUnknown) }
        let data = try JSONEncoder().encode(next.values.sorted { $0.date < $1.date })
        try store.saveData("plans", data)
    }
}
