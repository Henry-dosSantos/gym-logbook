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
    print("ok: planned RPE")
}
