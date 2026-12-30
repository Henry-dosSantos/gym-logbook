@testable import DossierCore
import Foundation
@testable import Model

/// `value` in full, the same in every run: whatever has no order of its own is sorted.
func text(_ value: Any) -> String {
    switch value {
    case let s as String: return s.debugDescription
    case let d as Date: return "\(d.timeIntervalSince1970)"
    case let id as UUID: return id.uuidString.isEmpty ? "" : "id"
    default: break
    }
    let mirror = Mirror(reflecting: value)
    switch mirror.displayStyle {
    case .optional: return mirror.children.first.map { text($0.value) } ?? "nil"
    case .collection, .tuple: return "[" + mirror.children.map { text($0.value) }.joined(separator: ", ") + "]"
    case .set, .dictionary: return "{" + mirror.children.map { text($0.value) }.sorted().joined(separator: ", ") + "}"
    case .struct: return "(" + mirror.children.map { "\($0.label ?? ""): \(text($0.value))" }.joined(separator: ", ") + ")"
    case .enum:
        guard let child = mirror.children.first else { return "\(value)" }
        return "\(child.label ?? "")(\(text(child.value)))"
    default: return "\(value)"
    }
}

/// What the app shows about the log, settings, plans and goals it holds: the same whether it has been open for hours or
/// was just started on the same files. Only what the files decide: no draft, no exercise picked, no rest underway.
@MainActor func answers(_ m: AppModel, _ prefs: Prefs, exercise: Bool) -> [(String, String)] {
    var out: [(String, String)] = []
    func add(_ name: String, _ value: Any) { out.append((name, text(value))) }
    add("log", m.persistedText)
    // Whether setup was done: at launch a log with workouts answers that by itself.
    var kept = prefs
    (kept.onboarded, kept.setupDone) = (true, true)
    add("prefs", kept)
    add("settings", m.settings)
    add("plans", m.plans.plans)
    add("goals", m.goals.goals)
    add("finished", m.workoutFinished)
    add("today", m.today)
    add("effort", m.today.started ? m.todayEffort : m.effort)
    add("sessionDate", m.sessionDate)
    add("history", m.history)
    add("history by date", m.historyByDate)
    add("progress", m.progressExercises)
    add("names", m.allNames)
    add("offered days", m.offeredDays)
    add("day list", m.dayList)
    add("color days", m.colorDays)
    add("workout names", m.workoutNames)
    add("rotation", m.rotationDays as Any)
    add("schedule", m.schedule)
    add("week", m.weekStrip())
    add("cardio", m.todayCardio)
    add("if nothing logged", m.daysIfNothingLogged(by: m.todayDate.adding(days: 6)))
    // What today was to hold is not shown once it has a workout, and goes by the effort picked before that.
    for days in [-40, -2, -1, 0, 1, 2, 5] where days != 0 || !m.today.started {
        let day = m.todayDate.adding(days: days)
        add("day \(days)", m.dayContents(day))
        add("plan \(days)", m.scheduledPlan(on: day) as Any)
    }
    let count = m.doc.entries.count
    for entry in [count - 1, count - 2, count / 2] where entry >= 0 {
        add("workout \(entry)", m.workout(entry: entry) as Any)
        add("date \(entry)", m.entryDate(entry) as Any)
        add("cardio \(entry)", m.cardio(on: entry))
        for name in m.workout(entry: entry)?.exercises.map(\.name) ?? [] {
            add("record \(entry) \(name)", m.recordIndex(entry: entry, name) as Any)
            add("rpe \(entry) \(name)", m.rpes(entry: entry, name))
            add("warm-ups \(entry) \(name)", m.warmups(entry: entry, name))
        }
    }
    for name in m.allNames { add("note \(name)", m.lastNote(name) as Any) }
    // Today's exercises and a different few each time.
    let few = m.allNames.enumerated().filter { ($0.offset + count) % 5 == 0 }.map(\.element)
    for name in Set(m.today.exercises.map(\.name) + few).sorted() {
        add("chart \(name)", m.chart(for: m.key(name)))
        add("coming \(name)", m.comingSet(name))
        add("target \(name)", m.targetCount(name))
        add("hint \(name)", m.progressionHint(name) as Any)
        add("range \(name)", m.repRange(name))
        add("unit \(name)", m.unit(name))
        add("suggested \(name)", m.suggestedSets(name, on: m.todayDate))
    }
    // What depends on the exercise on screen.
    if m.today.started, !exercise { return out }
    if m.today.started {
        add("steps", m.workoutSteps)
        add("logged steps", m.loggedSteps)
        add("list", m.todayList)
        add("sets", m.currentSets)
        add("supports each", m.currentSupportsEach)
        add("ramp", m.currentRamp as Any)
        add("coming up", m.next)
        add("offered next", m.upcoming)
        add("offered beside the workout", m.upcomingPlan)
        add("offered under the list", m.listExtras)
        add("supersets", m.supersets)
    }
    var widgets = WidgetPublisher.snapshot(of: m)
    add("widgets", widgets)
    return out
}
