@testable import DossierCore
import Foundation
@testable import Model

/// A coach's workouts: what was done goes into the log, what is to come into the plans, on their own dates.
@MainActor func coach() {
    var m = opened()
    func expect(_ holds: Bool, _ what: String) { if !holds { fail("coach, \(what)") } }
    let today = m.todayDate, old = today.adding(days: -900), log = m.text
    let first = today.adding(days: 2), second = today.adding(days: 5)
    let known = exerciseList(m.doc, m.settings.aliases)[0].name
    expect(m.coachPrompt.contains(today.logText) && m.coachPrompt.contains(properName(known)), "the prompt knows the day and the names")

    // A plan of one's own on the second day.
    let set = SetInput(weight: .number(50), reps: 12)
    try! m.savePlan(PlannedWorkout(date: second, dayName: "Zz own", exercises: [PlannedExercise(name: "Zz Mine", sets: [set])]))
    let answer = """
    Here are your workouts:
    \(old.logText)
    Zz upper
    Zz Press-100-5/100-5/

    \(today.logText)
    {plan}
    Zz upper
    Zz Press (slow)-110-5 (@8)/110-5 (@9)/
    \(known)-?-7/?-7/
    Note: From Sam

    \(first.logText)
    {plan}
    Zz lower
    Zz Squat-200-5/200-5/200-5/

    \(second.logText)
    {plan}
    Zz upper
    Zz Press-120-5/
    """
    let workouts = readIncoming(answer, m.now)
    expect(workouts.count == 4, "all read")
    let seen = m.incoming(workouts, [:])
    expect(m.text == log && seen.effects == [0: .logged, 1: .planned, 2: .planned, 3: .joinsPlan("Zz own", added: 1)], "the preview: \(seen.effects)")
    try! m.addIncoming(workouts, [:])
    expect(m.text.contains("Zz Press-100-5/100-5/") && log.split(separator: "\n").allSatisfy { m.text.contains($0) }, "the log keeps what it had")
    expect(m.todayPlan?.dayName == "Zz upper" && m.todayPlan?.note == "From Sam", "today's plan: \(String(describing: m.todayPlan))")
    expect(m.todayPlan?.exercise(known, m.settings.aliases)?.sets.first?.weight != nil, "an open weight is filled in")
    expect(m.plans.plan(on: second)?.exercises.map(\.name) == ["Zz Mine", "Zz Press"], "joins the plan of the second day")
    let saved = m.plans.plans, text = m.text
    try! m.addIncoming(workouts, [:])
    expect(m.text == text && m.plans.plans == saved, "the same answer again adds nothing")

    // Opened again, and used.
    m = opened()
    expect(m.plans.plan(on: first) == saved[first], "there once the app was opened again")
    m.renameExercise("Zz Squat", to: "Zz Deep Squat")
    expect(m.plans.plan(on: first)?.assigned?.names == ["Zz Deep Squat"], "goes by the new name")
    m.chooseEffort(.light)
    expect(m.todayPlan?.exercise("Zz Press", m.settings.aliases)?.sets.first?.weight == .number(110), "the coach's weight stays on Light")
    m.chooseEffort(.full)
    m.setShowRPE(true)
    m.start("Zz upper")
    m.select("Zz Press")
    expect(m.targetRPE("Zz Press") == 8, "the RPE of the first set")
    expect(m.plannedSets("Zz Press")?.first == SetInput(weight: .number(110), reps: 5), "the sets of today")
    m.draft = SetInput(weight: .number(110), reps: 5)
    m.logDraft()
    _ = m.finish()
    expect(m.incoming(workouts, [:]).effects[1] == .todayTaken, "today is taken")

    // Days off push other workouts back, not these.
    Clock.ahead += 86_400
    m = opened()
    expect(m.plans.plan(on: first)?.exercises.map(\.name) == ["Zz Deep Squat"], "on its date after a day")
    Clock.ahead += 2 * 86_400
    m = opened()
    expect(m.plans.plan(on: second)?.exercises.count == 2, "on its date after three days")
    expect(!m.plans.plans.contains { $0.key > first && $0.value.exercises.contains { $0.name == "Zz Deep Squat" } }, "a missed one isn't moved on")
    print("ok: workouts from a coach")
}
