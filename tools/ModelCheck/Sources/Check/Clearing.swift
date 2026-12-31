import DossierCore
import Foundation
@testable import Model

/// Clear day takes out every workout of that day and nothing else, a coming day turns into Rest, and Undo puts all of it
/// back, each time.
@MainActor func clearing() {
    let m = opened()
    func set(_ weight: Double) -> SetInput { SetInput(weight: .number(weight), reps: 5) }
    func log(_ workout: String, _ exercise: String) {
        if m.today.started { m.startSession(workout) } else { m.start(workout) }
        m.addToToday([exercise])
        m.select(exercise)
        m.draft = set(100)
        m.logDraft()
    }
    func twice(_ what: String, _ day: DayDate, named name: String) {
        let text = m.text, plans = m.plans.plans, finished = m.workoutFinished, active = m.sessionActive, on = m.current
        let ends = m.restEnds, list = m.workoutSteps.map(\.name)
        for _ in 1...2 {
            guard let gone = m.clearDayForUndo(day) else { fail("\(what): not cleared") }
            if gone.name != name { fail("\(what): the bar says \(gone.name)") }
            if m.historyByDate[day] != nil { fail("\(what): still in History") }
            if !m.canUndoDelete(gone) { fail("\(what): no Undo") }
            m.undoDeleteWorkout(gone)
            if m.text != text { fail("\(what): Undo left another log") }
            if m.plans.plans != plans { fail("\(what): Undo left other plans") }
            if m.workoutFinished != finished || m.sessionActive != active { fail("\(what): Undo left it \(m.workoutFinished) \(m.sessionActive)") }
            if m.current != on || m.restEnds != ends || m.workoutSteps.map(\.name) != list { fail("\(what): Undo left the workout elsewhere") }
        }
    }
    let today = m.todayDate

    // An old day: only its own lines go.
    guard let old = m.history.dropLast(3).last else { fail("no old workout") }
    let others = m.history.filter { $0.date != old.date }.map(\.exercises)
    twice("an old day", old.date, named: old.dayName ?? "Workout")
    guard m.clearDayForUndo(old.date) != nil else { fail("the old day not cleared") }
    if m.history.map(\.exercises) != others { fail("clearing one day changed another") }
    if m.canClear(old.date) || m.clearDayForUndo(old.date) != nil { fail("an empty day is offered again") }

    // Coming days, in the order of the split.
    m.setSplit(.pushPullLegs)
    m.setSchedule(Schedule(mode: .rotation, restEvery: 7))
    func coming(_ day: DayDate) -> String? { m.plans.plan(on: day)?.dayName ?? m.suggestedDayTypes(through: day)[day] }
    let days = (1...4).map { today.adding(days: $0) }
    guard let day = days.first(where: { coming($0).map { !isRestDay($0) } ?? false }), let name = coming(day) else { fail("nothing coming") }
    twice("a coming day", day, named: name)
    var plan = m.suggestedPlan(name, on: day)
    plan.exercises = [PlannedExercise(name: "Zz A", sets: [set(77)])]
    try! m.savePlan(plan)
    twice("a day planned by hand", day, named: name)
    guard let gone = m.clearDayForUndo(day) else { fail("the plan not cleared") }
    if !isRestDay(coming(day)) { fail("a cleared day is \(coming(day) ?? "nothing")") }
    if !days.contains(where: { coming($0) == name }) { fail("\(name) didn't wait for the next day") }
    if m.canClear(day) { fail("a rest day is offered") }
    // Another change of the plans: this Undo would take it back too.
    m.pickWorkout("Zz Else", on: days.last!)
    if m.canUndoDelete(gone) { fail("Undo of a cleared plan would take back a later change") }

    // A weekly schedule: that date rests, the others stay.
    m.setSchedule(Schedule(mode: .weekly, weekly: Array(repeating: "Push", count: 7)))
    let far = today.adding(days: 9)
    twice("a day of the week", far, named: "Push")
    _ = m.clearDayForUndo(far)
    if !isRestDay(coming(far)) || coming(far.adding(days: 1)) != "Push" { fail("the week moved") }

    // Two workouts today: the first finished, the second under way with a rest.
    log("Zz One", "Zz A")
    twice("today under way", today, named: "Zz One")
    if !m.finish() { fail("not finished") }
    twice("today finished", today, named: "Zz One")
    log("Zz Two", "Zz B")
    if m.historyByDate[today]?.count != 2 { fail("not two workouts today") }
    m.startRest()
    twice("two workouts today", today, named: "2 workouts")
    _ = m.clearDayForUndo(today)
    if m.today.started || m.sessionActive || m.restEnds != nil || m.workoutFinished { fail("today goes on after it was cleared") }
    log("Zz Three", "Zz C")
    if m.historyByDate[today]?.count != 1 || !m.sessionActive { fail("no new workout on a cleared day") }
    print("ok")
}
