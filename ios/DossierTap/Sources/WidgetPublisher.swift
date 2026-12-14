import Combine
import DossierCore
import Foundation
import WidgetKit

/// Keeps the widgets' snapshot (`WidgetSnapshot`) in step with the model: rebuilt a second after things settle,
/// written to the App Group only when it changed, then the widgets are asked to redraw.
@MainActor
final class WidgetPublisher {
    static let shared = WidgetPublisher()

    private var watching: AnyCancellable?
    private var lastWritten: WidgetSnapshot?

    func attach(_ model: AppModel) {
        guard watching == nil else { return }
        watching = model.objectWillChange
            .debounce(for: .seconds(1), scheduler: DispatchQueue.main)
            .sink { [weak self, weak model] _ in
                guard let self, let model else { return }
                self.publish(model)
            }
        publish(model)
    }

    func publish(_ model: AppModel) {
        var snapshot = Self.snapshot(of: model)
        // Compare without the time stamp, so an unchanged snapshot is not rewritten.
        snapshot.updated = lastWritten?.updated ?? .distantPast
        guard snapshot != lastWritten else { return }
        snapshot.updated = .now
        guard snapshot.save() else { return }
        lastWritten = snapshot
        WidgetCenter.shared.reloadAllTimelines()
    }

    static func snapshot(of model: AppModel) -> WidgetSnapshot {
        var s = WidgetSnapshot()
        s.units = model.prefs.units
        s.setsToday = model.today.setCount
        s.exercisesToday = model.today.exercises.filter { !$0.sets.isEmpty }.count
        if model.workoutFinished {
            s.phase = .finished
            s.day = model.today.day
            s.items = model.today.exercises.filter { !$0.sets.isEmpty }.map {
                .init(name: properName($0.name), detail: Format.setCount($0.sets.count))
            }
        } else if model.today.started {
            s.phase = .inWorkout
            s.day = model.today.day
            s.current = model.current
            var names: [String] = []
            if let current = model.current { names.append(current) }
            for name in model.next where !names.contains(name) { names.append(name) }
            s.items = names.map { .init(name: properName($0), detail: nil) }
        } else {
            s.phase = .next
            if let day = model.selectedChoice {
                s.day = day.name
                s.items = model.plan(for: day).map {
                    .init(name: $0.name, detail: $0.set.flatMap { Format.weight($0, units: model.prefs.units) })
                }
            }
        }
        s.items = Array(s.items.prefix(8))

        let calendar = Calendar.current
        let cutoff = calendar.date(byAdding: .day, value: -60, to: calendar.startOfDay(for: .now)) ?? .distantPast
        s.workoutDays = model.history.compactMap {
            calendar.date(from: DateComponents(year: $0.year, month: $0.month, day: $0.day))
        }
        .filter { $0 >= cutoff }
        return s
    }
}
