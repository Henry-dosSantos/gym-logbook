import DossierCore
import Foundation
@testable import Model

/// Today's workout switched for another: its exercises come, everything logged stays, and Undo puts all of it back.
@MainActor func switching() {
    let m = opened()
    func list() -> [String] { m.workoutSteps.map(\.name) }
    func body() -> [String] {  // today's own lines, without its name
        let entry = m.doc.entries[m.currentEntry!]
        return entry.lines.filter { $0 !== entry.dateLine && $0 !== entry.dayLine && $0.kind != .blank }.map(\.text)
    }
    func shown() -> [String] {
        [m.text, m.persistedText, "on \(m.current ?? "nothing")", "tiles \(m.draft.logText)", "list \(list())",
         "supersets \(m.supersets)", "pinned \(m.prefs.pinnedKeys)", "rest \(m.restEnds != nil)", "sets \(m.currentSets.map(\.logText))",
         "plans \(text(m.plans.plans))", "effort \(m.effort) \(m.todayEffort)", "provisional \(m.sessionProvisional)"]
    }
    func expect(_ holds: Bool, _ what: String) { if !holds { fail("\(what): \(list()), on screen \(m.current ?? "nothing")\n\(body())") } }
    func usual(_ name: String) -> [String] { m.predictedItems(name).map(\.name) }
    func log(_ weight: Double) { m.draft = SetInput(weight: .number(weight), reps: 8); m.logDraft() }
    /// There and back five times, the same each time, and there once more.
    func switches(_ name: String, _ what: String) {
        let home = shown(), lines = m.today.started ? body() : []
        var there: [String]?
        for _ in 1...5 {
            guard let out = m.switchWorkout(to: name) else { fail("\(what): not switched") }
            expect(m.today.day == name, "\(what): called \(m.today.day ?? "nothing")")
            expect(Set(body()).subtracting(["Superset:"]) == Set(lines).subtracting(["Superset:"]), "\(what): what was logged changed from \(lines)")
            let now = shown()
            if let there, there != now { fail("\(what): another result the second time\n\(zip(there, now).first { $0 != $1 }!)") }
            there = now
            guard m.canUndoSwitch(out) else { fail("\(what): no Undo") }
            m.undoSwitch(out)
            let back = shown()
            if back != home { fail("\(what): Undo left \(zip(home, back).first { $0 != $1 }!)") }
        }
        if m.switchWorkout(to: name) == nil { fail("\(what): not switched") }
    }
    func has(_ names: [String]) -> Bool { Set(names.map(m.key)).isSubset(of: Set(list().map(m.key))) }
    guard m.switchWorkout(to: "Legs") == nil else { fail("switched with no workout under way") }
    let push = usual("Push"), legs = usual("Legs"), pull = usual("Pull")
    guard push.count > 2, legs.count > 2, pull.count > 2 else { fail("no lists: \(push) \(legs) \(pull)") }

    // Nothing logged yet: just as if the other one had been started.
    m.start("Legs")
    let started = (list(), m.current)
    m.leftWorkoutTab()
    m.start("Push")
    guard m.switchWorkout(to: "push") == nil else { fail("switched to itself") }
    m.addToToday(["Zz Push only"])
    _ = m.deleteExerciseForUndo(push[1])
    switches("Legs", "nothing logged")
    expect(list() == started.0 && m.current == started.1, "not the list Start gives: \(started)")
    expect(m.sessionProvisional, "a switch alone is no workout")
    m.leftWorkoutTab()
    if m.today.started || m.selectedChoice?.name != "Legs" { fail("left with nothing logged, Today shows \(m.selectedChoice?.name ?? "nothing")") }

    // Two sets and a warm-up in, another exercise marked, one added, a superset made.
    m.start("Push")
    let first = list()[0], third = list()[2]
    m.select(first)
    if !m.logWarmup(SetInput(weight: .number(45), reps: 8), for: first, seconds: 0) { fail("no warm-up") }
    log(100); log(105)
    m.setNotDone(third, reason: "Taken")
    m.addToToday(["Zz Added"])
    m.joinSuperset("Zz Added", onto: first)
    m.startRest()
    switches("Legs", "two sets in")
    expect(list().first == first, "what was logged comes first")
    expect(!list().contains("Zz Added") && list().contains(third), "only what the log has stays")
    expect(has(legs), "all of Legs is there: \(legs)")
    expect(m.current.map { legs.map(m.key).contains(m.key($0)) } == true && m.currentSets.isEmpty, "the first of Legs is on screen")
    expect(m.restEnds != nil, "the rest went on")
    m.skipRest()
    // A set logged on it ends the Undo and stays through the next switch.
    guard let out = m.switchWorkout(to: "Pull") else { fail("not switched to Pull") }
    log(50)
    if m.canUndoSwitch(out) { fail("Undo would take the set along") }
    let all = Set(list())
    Disk.finish()
    let again = AppModel()
    if Set(again.workoutSteps.map(\.name)) != all || again.today.day != "Pull" { fail("opened again: \(again.workoutSteps.map(\.name)), was \(list())") }
    switches("Push", "back to the first")
    expect(m.current == first || m.currentSets.isEmpty, "half done, and part of it again")
    expect(has(push), "all of Push is back: \(push)")

    // A name with nothing behind it, and cardio.
    m.changeDayList { $0.add("Zz New") }
    expect(m.switchNames.contains("Zz New") && !m.switchNames.contains { classActivity($0) != nil }, "offered \(m.switchNames)")
    switches("Zz New", "never done")
    switches("Cardio", "cardio")
    expect(m.current.flatMap { cardioSpec($0) } != nil, "cardio on screen")
    if !m.finish() { fail("not finished") }
    if m.switchWorkout(to: "Legs") != nil { fail("a finished workout was switched") }

    // A second workout today, and a Legs planned by hand for another day, which today's takes over.
    m.startSession("Push")
    log(80)
    switches("Legs", "the second workout")
    _ = m.finish()
    _ = m.clearDayForUndo(m.todayDate)
    m.setSplit(.pushPullLegs)
    m.setSchedule(Schedule(mode: .rotation, restEvery: 7))
    let coming = (1...6).map { m.todayDate.adding(days: $0) }
    guard let day = coming.first(where: { m.suggestedDayTypes(through: $0)[$0] == "Legs" }) else { fail("no Legs coming") }
    var plan = m.suggestedPlan("Legs", on: day)
    plan.exercises = [PlannedExercise(name: "Zz Planned", sets: [SetInput(weight: .number(77), reps: 5)])]
    try! m.savePlan(plan)
    m.start("Push")
    log(90)
    let mine = m.current!
    switches("Legs", "with a plan")
    expect(list() == [mine, "Zz Planned"] && m.current == "Zz Planned", "today takes the plan made for the next Legs")
    print("ok")
}
