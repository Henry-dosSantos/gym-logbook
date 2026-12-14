import DossierCore
import DossierStore
import Foundation

/// Planned workouts, one per day, kept in `plans.json` beside the settings. Apart from the log on purpose: a plan
/// is not a workout until it is done, so it never moves predictions, history or progress. A plan for a day that
/// has passed is dropped on load.
@MainActor
final class PlanStore: ObservableObject {
    static let shared = PlanStore()

    @Published private(set) var plans: [DayDate: PlannedWorkout] = [:]

    private let store: TextStore?

    init() {
        store = try? TextStore.applicationSupport()
        if let data = (try? store?.loadData("plans")) ?? nil,
           let saved = try? JSONDecoder().decode([PlannedWorkout].self, from: data) {
            let today = DayDate(Date())
            for p in saved where p.date >= today { plans[p.date] = p }
        }
    }

    func plan(on day: DayDate) -> PlannedWorkout? { plans[day] }

    func set(_ plan: PlannedWorkout) {
        plans[plan.date] = plan
        save()
    }

    func remove(on day: DayDate) {
        plans[day] = nil
        save()
    }

    private func save() {
        let list = plans.values.sorted { $0.date < $1.date }
        if let data = try? JSONEncoder().encode(list) { try? store?.saveData("plans", data) }
    }
}
