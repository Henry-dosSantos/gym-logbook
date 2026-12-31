@testable import DossierCore
import Foundation
@testable import Model

/// The RPE a plan has for its sets: shown for the next set with RPE turned on, never logged by itself, and kept through a
/// change of today's list and with RPE turned off.
@MainActor func plannedRPE() {
    let m = opened()
    func expect(_ holds: Bool, _ what: String) { if !holds { fail("\(what): \(m.todayPlan.map { "\($0.exercises)" } ?? "no plan"), \(m.today)") } }
    let press = "Zz Barbell Press", row = "Zz Barbell Row", day = "Zz day"
    let set = SetInput(weight: .number(185), reps: 8)
    try! m.savePlan(PlannedWorkout(date: m.todayDate, dayName: day, exercises: [
        PlannedExercise(name: press, sets: [set, set, set], rpes: [7, nil, 9.5]), PlannedExercise(name: row, sets: [set]),
    ]))
    m.setShowRPE(true)
    m.start(day)
    m.select(press)
    expect(m.targetRPE(press) == 7 && m.targetRPE(row) == nil && m.draftRPE == nil, "for the first set")

    // Started, another exercise added, and left again with nothing logged: the list becomes today's plan.
    m.addToToday(["Zz Curl"])
    m.leftWorkoutTab()
    let kept = m.plans.plan(on: m.todayDate)
    expect(kept?.exercises.contains { m.key($0.name) == m.key("Zz Curl") } == true, "the added exercise is in the plan")
    expect(kept?.exercise(press, m.settings.aliases)?.targets == [7, nil, 9.5], "kept in the changed plan")

    m.start(day)
    m.select(press)
    m.draft = set
    m.logDraft()
    expect(m.today.exercises.first { $0.key == m.key(press) }?.rpe(0) == nil, "not logged by itself")
    expect(m.targetRPE(press) == nil, "none for the second")
    m.select(press)
    m.draft = set
    m.logDraft()
    expect(m.targetRPE(press) == 9.5, "for the third")
    m.setShowRPE(false)
    expect(m.targetRPE(press) == nil, "nothing with RPE off")
    m.setShowRPE(true)
    expect(m.targetRPE(press) == 9.5, "back with RPE on")
    otherEfforts(m)
    print("ok: planned RPE")
}

/// Every set keeps its RPE at another effort, today and on a coming day, also once the app was opened again; a set more
/// takes the last one's. What is left out today brings its RPE to the next workout.
@MainActor private func otherEfforts(_ m: AppModel) {
    func expect(_ holds: Bool, _ what: String) { if !holds { fail("RPE, \(what)") } }
    if m.sessionActive { _ = m.finish() }
    if let entry = m.currentEntry { m.deleteWorkout(entry: entry, dateLine: m.dateLine(entry: entry) ?? "") }
    guard !m.today.started, let day = m.choices.first(where: { !isRestDay($0.name) && !isActivityDay($0.name) })?.name
    else { fail("RPE: no workout to plan") }
    m.chooseEffort(.full)
    for date in [m.todayDate, m.todayDate.adding(days: 3)] {
        var plan = m.suggestedPlan(day, on: date, effort: .full)
        guard let i = plan.exercises.firstIndex(where: { $0.sets.count > 2 }) else { fail("RPE: no exercise with three sets") }
        let name = plan.exercises[i].name, n = plan.exercises[i].sets.count
        plan.exercises[i].aim(at: (0..<n).map { $0 == n - 1 ? 9 : 8 })
        try! m.savePlan(plan)
        func now() -> [Double?]? { m.plans.plan(on: date)?.exercise(name, m.settings.aliases)?.targets }
        let full = now()
        expect(full?.count == n, "saved on \(date)")
        m.chooseEffort(.light)
        expect(now() == Array(repeating: 8, count: n - 1), "Light on \(date): \(now() ?? [])")
        m.chooseEffort(.full)
        expect(now() == full, "Normal again on \(date): \(now() ?? [])")

        // Read back from the file on Light, where the last set is gone for good: the set that comes back is like the last.
        m.chooseEffort(.light)
        let read = try! JSONDecoder().decode(PlannedWorkout.self, from: JSONEncoder().encode(m.plans.plan(on: date)!))
        let grown = refitted(read, m.doc, m.settings, m.now, from: .light, to: .full, units: m.prefs.logUnit)
        expect(grown.exercise(name, m.settings.aliases)?.targets == Array(repeating: 8, count: n), "a set more on \(date): \(grown.exercise(name, m.settings.aliases)?.targets ?? [])")
        m.chooseEffort(.full)
        try! m.removePlan(on: date)
    }

    // Left out of today's workout and taken to the next one.
    let set = SetInput(weight: .number(185), reps: 8)
    try! m.savePlan(PlannedWorkout(date: m.todayDate, dayName: day, exercises: [
        PlannedExercise(name: "Zz Barbell Press", sets: [set]), PlannedExercise(name: "Zz Barbell Row", sets: [set], rpes: [7]),
    ]))
    m.start(day)
    m.select("Zz Barbell Press")
    m.draft = set
    m.logDraft()
    _ = m.finish()
    guard let left = m.leftOver() else { fail("RPE: nothing left over") }
    m.carry(left, true)
    expect(m.plans.plan(on: left.day)?.exercise("Zz Barbell Row", m.settings.aliases)?.rpe(0) == 7, "taken to the next workout")
}
