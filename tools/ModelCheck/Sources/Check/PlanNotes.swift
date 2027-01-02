import DossierCore
import Foundation
@testable import Model

/// The notes of a plan: there before the workout, kept through what happens to the plan, in the log with the first set, and
/// out of it again when that set is taken back.
@MainActor func planNotes() {
    let m = opened()
    func expect(_ holds: Bool, _ what: String) {
        if !holds { fail("plan notes, \(what): \(m.plans.plan(on: m.todayDate).map { "\($0)" } ?? "no plan"), \(m.text.suffix(200))") }
    }
    let press = "Zz Barbell Press", row = "Zz Barbell Row", day = "Zz day", slow = "slow on the way (down), 3/4 depth"
    let set = SetInput(weight: .number(185), reps: 8)
    try! m.savePlan(PlannedWorkout(date: m.todayDate, dayName: day, exercises: [
        PlannedExercise(name: press, sets: [set, set], note: slow), PlannedExercise(name: row, sets: [set]),
    ], note: "Coach: easy"))
    let before = m.text

    m.start(day)
    m.select(press)
    expect(m.shownNote == "Coach: easy" && m.note == nil, "before the first set")
    expect(m.liftNotes(press) == [.init(planned: true, text: slow)] && m.liftNotes(row).isEmpty, "under the name")

    // Nothing logged, and today's list becomes the plan.
    m.addToToday(["Zz Curl"])
    m.leftWorkoutTab()
    let kept = m.plans.plan(on: m.todayDate)
    expect(m.text == before, "nothing of it is in the log")
    expect(kept?.exercises.contains { m.key($0.name) == m.key("Zz Curl") } == true && kept?.note == "Coach: easy"
           && kept?.exercise(press, m.settings.aliases)?.note == slow, "kept in the changed plan")

    // Changed before the first set: still the plan's.
    m.start(day)
    m.select(press)
    m.saveNote("Coach: hard")
    expect(m.note == nil && m.shownNote == "Coach: hard", "changed before the first set")
    m.draft = set
    m.logDraft()
    let logged = { m.today.exercises.first { $0.key == m.key(press) }?.note }
    expect(m.note == "Coach: hard" && sameNote(logged(), slow), "logged with the first set")
    expect(m.liftNotes(press).map(\.planned) == [true], "still under the name")

    // Taken back: as before it, also in the file.
    m.select(press)
    m.undo()
    expect(m.note == nil && m.shownNote == "Coach: hard" && m.sessionProvisional, "the only set undone")
    m.leftWorkoutTab()
    expect(m.text == before, "nothing stays behind")

    // Deleted during the workout, neither comes back; the next exercise brings nothing it doesn't have.
    m.start(day)
    m.select(press)
    m.draft = set
    m.logDraft()
    m.setExerciseNote(press, "")
    m.saveNote("")
    m.select(press)
    m.draft = set
    m.logDraft()
    expect(logged() == nil && m.note == nil && m.shownNote == nil, "deleted for good")
    m.select(row)
    m.draft = set
    m.logDraft()
    expect(m.today.exercises.first { $0.key == m.key(row) }?.note == nil && m.note == nil, "nothing on the next one")
    _ = m.finish()
    if let entry = m.currentEntry { m.deleteWorkout(entry: entry, dateLine: m.dateLine(entry: entry) ?? "") }

    // A note alone, with the usual exercises: kept as the days and the effort change, also read again from the file.
    guard !m.today.started, let usual = m.choices.first(where: { !isRestDay($0.name) && !isActivityDay($0.name) })?.name
    else { fail("plan notes: no workout to plan") }
    var plan = m.suggestedPlan(usual, on: m.todayDate)
    plan.note = "Easy"
    try! m.savePlan(plan)
    m.chooseEffort(.light)
    m.refreshAll()
    expect(m.savedPlan(on: m.todayDate)?.note == "Easy" && m.savedPlan(on: m.todayDate)?.exercises.isEmpty == false, "a note alone")
    let read = try! JSONDecoder().decode(PlannedWorkout.self, from: JSONEncoder().encode(m.plans.plan(on: m.todayDate)!))
    expect(read.note == "Easy", "read from the file")
    m.start(usual)
    expect(m.shownNote == "Easy", "a note alone, in the workout")
    guard let first = m.current else { fail("plan notes: nothing to do") }
    m.draft = set
    m.logDraft()
    expect(m.note == "Easy" && m.today.exercises.contains { $0.key == m.key(first) }, "a note alone, logged")
    print("ok: plan notes")
}
