import DossierCore
import Foundation

/// What the widgets are told about the model as it is now.
extension WidgetPublisher {
    private static func plan(for day: DayChoice, _ model: AppModel) -> [WidgetSnapshot.Item] {
        model.plan(for: day).map { item in
            .init(name: item.name, detail: item.set.map { Format.short(model.scale(for: item.name).set($0)) })
        }
    }

    /// What comes after today's workout, as Today will show it then: at that day's effort. With today's own, the easy one after
    /// two weeks away stayed on the widgets for a day the app opened at full weights.
    private static func next(_ day: DayChoice, _ model: AppModel) -> [WidgetSnapshot.Item] {
        let coming = model.todayDate.adding(days: 1)
        let saved = model.savedPlan(on: coming).flatMap { normalizeDay($0.dayName).key == day.key ? $0 : nil }
        return (saved ?? model.suggestedPlan(day.name, on: coming)).exercises.prefix(14).map { item in
            .init(name: item.name, detail: item.sets.first.map { Format.short(model.scale(for: item.name).set($0)) })
        }
    }

    static func snapshot(of model: AppModel) -> WidgetSnapshot {
        var s = WidgetSnapshot()
        s.units = model.prefs.units
        s.look = model.prefs.appearance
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
            for name in model.upcoming where !names.contains(name) { names.append(name) }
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
                s.nextItems = next(day, model)
            }
        }
        s.items = Array(s.items.prefix(14)) // the extra large widget shows up to 14

        let calendar = Calendar.log
        // Carry future dates across midnight even when the app is closed.
        let today = model.todayDate
        let suggestions = model.suggestedDayTypes(through: today.adding(days: 31))
        var schedule: [String: String] = [:]
        // A trip keeps its days whatever is logged or not.
        func word(_ name: String, _ date: DayDate) -> String {
            guard isRestDay(name) else { return name }
            return model.plans.plan(on: date)?.isAway == true ? WidgetSnapshot.away : restDayName
        }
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
                schedule[WidgetSnapshot.dayKey(date.date())] = word(name, date)
            }
        }
        s.schedule = schedule
        // A workout skipped while the app is closed is still the next one.
        s.unopened = (1...6).reduce(into: [:]) { out, offset in
            let date = today.adding(days: offset)
            out[WidgetSnapshot.dayKey(date.date())] = zip([date, date.adding(days: 1)], model.daysIfNothingLogged(by: date)).map { day, name in
                name.map { word($0, day) } ?? "Unplanned"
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
