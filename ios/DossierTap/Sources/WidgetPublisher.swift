import Combine
import DossierCore
import DossierLink
import Foundation
import WidgetKit

/// Keeps the widgets' snapshot (`WidgetSnapshot`) in step with the model: rebuilt a second after things settle,
/// written to the App Group only when it changed, then the widgets are asked to redraw.
@MainActor
final class WidgetPublisher {
    static let shared = WidgetPublisher()

    private var watching: AnyCancellable?
    private var lastWritten: WidgetSnapshot?
    private var lastControl: LogSetState?
    private let writer = DispatchQueue(label: "widget-snapshot", qos: .utility)

    func attach(_ model: AppModel) {
        guard watching == nil, !model.isSample else { return }
        watching = model.objectWillChange
            .debounce(for: .seconds(1), scheduler: DispatchQueue.main)
            .sink { [weak self, weak model] _ in
                LaunchGate.whenCalm {
                    guard let self, let model else { return }
                    self.publish(model, wait: false)
                }
            }
        // The first snapshot (built from the whole log, then a file write) waits for the launch intro to finish.
        LaunchGate.afterIntro { [weak self, weak model] in
            guard let self, let model else { return }
            self.publish(model, wait: false)
        }
    }

    /// `wait`: iOS may stop the app any moment, so the file is written before this returns. While the app is in use it
    /// is written off the main thread, where it stopped whatever was moving a second after a change.
    func publish(_ model: AppModel, wait: Bool = true) {
        publishControl(model, wait: wait)
        QuickActions.publish(model)
        var snapshot = Self.snapshot(of: model)
        // Compare without the time stamp, so an unchanged snapshot is not rewritten.
        snapshot.updated = lastWritten?.updated ?? .distantPast
        guard snapshot != lastWritten else {
            // The one before may still be on its way to the file.
            if wait { writer.sync {} }
            return
        }
        snapshot.updated = .now
        lastWritten = snapshot
        // The watch face goes by the coming days too.
        WatchLink.shared.push()
        let ready = snapshot
        let write: @Sendable () -> Void = {
            if ready.save() {
                WidgetCenter.shared.reloadAllTimelines()
            } else {
                Task { @MainActor in WidgetPublisher.shared.notWritten(ready) }
            }
        }
        if wait { writer.sync(execute: write) } else { writer.async(execute: write) }
    }

    /// The coming days for the watch face (`WatchPlan.days`).
    var comingDays: [String: String]? {
        guard let days = lastWritten?.unopened else { return nil }
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: .now)
        return (1...6).reduce(into: [:]) { out, offset in
            guard let date = calendar.date(byAdding: .day, value: offset, to: start),
                  let name = days[WidgetSnapshot.dayKey(date)]?.first, name != "Unplanned" else { return }
            out[WatchPlan.dayKey(date)] = isRestDay(name) ? WatchPlan.restDay : name
        }
    }

    /// The set the Log set control would log now.
    private func publishControl(_ model: AppModel, wait: Bool) {
        let state = LogSetState(line: model.controlLine)
        guard state != lastControl else { return }
        lastControl = state
        let write: @Sendable () -> Void = {
            if state.save() { ControlCenter.shared.reloadControls(ofKind: LogSetState.kind) }
        }
        if wait { writer.sync(execute: write) } else { writer.async(execute: write) }
    }

    /// Tried again with the next change.
    private func notWritten(_ snapshot: WidgetSnapshot) {
        if lastWritten == snapshot { lastWritten = nil }
    }

    private static func plan(for day: DayChoice, _ model: AppModel) -> [WidgetSnapshot.Item] {
        model.plan(for: day).map { item in
            .init(name: item.name, detail: item.set.map { Format.short(model.scale(for: item.name).set($0)) })
        }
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
                s.items = plan(for: day, model)
            }
        }
        if s.phase != .next {
            // The log's own rule: a finished workout ends with its day, one still going at 4 AM. Finished past
            // midnight, it stays a few minutes (`finishedLate`). What the widgets show from then on, if the app is
            // not opened before that.
            let start = Calendar.current.startOfDay(for: .now)
            let sameDay = model.today.date == "\(model.todayDate.month)/\(model.todayDate.day)"
            let hour = s.phase == .finished ? 0 : 4
            s.until = !sameDay && s.phase == .finished ? Date.now.addingTimeInterval(10 * 60)
                : Calendar.current.date(byAdding: DateComponents(day: sameDay ? 1 : 0, hour: hour), to: start)
            if s.phase == .finished, let day = model.selectedChoice {
                s.nextDay = day.name
                s.nextItems = Array(plan(for: day, model).prefix(14))
            }
        }
        s.items = Array(s.items.prefix(14)) // the extra large widget shows up to 14

        let calendar = Calendar.log
        // Carry future dates across midnight even when the app is closed.
        let today = model.todayDate
        let suggestions = model.suggestedDayTypes(through: today.adding(days: 31))
        var schedule: [String: String] = [:]
        for offset in 0...31 {
            let date = today.adding(days: offset)
            var name = model.plans.plan(on: date)?.dayName ?? suggestions[date]
            if offset == 0 {
                if let logged = model.history.last(where: { $0.date == date }) {
                    name = logged.dayName ?? "Workout"
                } else if name == nil, !model.today.started {
                    name = model.todayRest ? restDayName : model.selectedChoice?.name
                }
            }
            if let name {
                schedule[WidgetSnapshot.dayKey(date.date())] = isRestDay(name) ? restDayName : name
            }
        }
        s.schedule = schedule
        // A workout skipped while the app is closed is still the next one.
        s.unopened = (1...6).reduce(into: [:]) { out, offset in
            let date = today.adding(days: offset)
            out[WidgetSnapshot.dayKey(date.date())] = model.daysIfNothingLogged(by: date).map {
                $0.map { isRestDay($0) ? restDayName : $0 } ?? "Unplanned"
            }
        }
        let cutoff = calendar.date(byAdding: .day, value: -60, to: calendar.startOfDay(for: .now)) ?? .distantPast
        s.workoutDays = model.history.compactMap {
            calendar.date(from: DateComponents(year: $0.year, month: $0.month, day: $0.day))
        }
        .filter { $0 >= cutoff }
        return s
    }
}
