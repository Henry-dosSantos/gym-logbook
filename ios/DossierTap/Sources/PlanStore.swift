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

    /// The file was there but locked when the app opened (before the first unlock): read later, never saved over.
    private var locked = false

    init() {
        store = try? TextStore.applicationSupport()
        read()
    }

    func readIfLocked() { if locked { read() } }

    private func read() {
        locked = store?.isLocked("plans") == true
        guard !locked, let found = store?.loadJSON("plans", as: [PlannedWorkout].self) else { return }
        if let saved = found.value {
            let today = DayDate(Date())
            for p in saved where p.date >= today || p.isRest { plans[p.date] = p }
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
        guard let store, !locked else { throw CocoaError(.fileWriteUnknown) }
        var next = plans
        for plan in changed { next[plan.date] = plan }
        let data = try JSONEncoder().encode(next.values.sorted { $0.date < $1.date })
        try store.saveData("plans", data)
        plans = next
    }

    func remove(on day: DayDate) throws {
        try update(nil, on: day)
    }

    private func update(_ plan: PlannedWorkout?, on date: DayDate) throws {
        guard let store, !locked else { throw CocoaError(.fileWriteUnknown) }
        var next = plans
        next[date] = plan
        let data = try JSONEncoder().encode(next.values.sorted { $0.date < $1.date })
        try store.saveData("plans", data)
        plans = next
    }
}
