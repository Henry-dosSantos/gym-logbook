import DossierCore
import Foundation
@testable import Model

/// A workout deleted from Today's name list is gone from it, whatever made Today show it, the log stays as it is, and Undo
/// puts the list, the plans and Today back.
@MainActor func removing() {
    let m = opened()
    let log = m.text
    func offered() -> [String] { m.offeredDays.map(\.name) }
    func shown() -> [String] {
        ["offers \(offered())", "opens on \(m.selectedChoice?.name ?? "nothing")", "plans \(text(m.plans.plans))", "effort \(m.effort)", "rest \(m.todayRest)"]
    }
    func deletes(_ name: String, _ what: String, staysOn: String? = nil) {
        let before = shown()
        guard offered().contains(name) else { fail("\(what): \(name) is not offered: \(before)") }
        for _ in 1...2 {
            let gone = m.removeDay(name)
            if offered().contains(name) { fail("\(what): \(name) is still offered: \(shown())") }
            if m.selectedChoice?.name == name { fail("\(what): Today still opens on \(name)") }
            if let staysOn, m.selectedChoice?.name != staysOn { fail("\(what): Today left \(staysOn): \(shown())") }
            if m.text != log { fail("\(what): the log changed") }
            m.putBack(gone)
            if shown() != before { fail("\(what): Undo left\n\(shown())\nnot\n\(before)") }
        }
    }
    func all(_ kind: String) {
        m.pickWorkout("Push", on: m.todayDate)
        m.selectDay(nil)
        m.pickToday("push")
        deletes("Legs", "\(kind), another one", staysOn: "Push")
        deletes("Push", "\(kind), today's")
        m.pickToday("legs")
        deletes("Push", "\(kind), the one Today had opened on", staysOn: "Legs")
        deletes("Legs", "\(kind), the one picked")
        m.pickToday(nil)
        deletes("Push", "\(kind), on a rest day")
        var plan = m.suggestedPlan("Pull", on: m.todayDate)
        plan.exercises = [PlannedExercise(name: "Zz A", sets: [SetInput(weight: .number(77), reps: 5)])]
        try! m.savePlan(plan)
        m.selectDay(nil)
        deletes("Pull", "\(kind), planned by hand for today")
        deletes("Cardio", "\(kind), never logged")
    }
    m.setSplit(.pushPullLegs)
    m.setSchedule(Schedule(mode: .rotation, restEvery: 7))
    all("rotation")
    m.setSchedule(Schedule(mode: .weekly, weekly: Array(repeating: "Push", count: 7)))
    all("weekly")

    // Down to the last one, which stays.
    for name in offered().dropLast() { m.removeDay(name) }
    let last = offered()
    if last.count != 1 { fail("left: \(last)") }
    m.removeDay(last[0])
    if offered() != last { fail("the last one went: \(offered())") }
    Disk.finish()
    let again = AppModel()
    if again.offeredDays.map(\.name) != last { fail("after opening the app again: \(again.offeredDays.map(\.name))") }
    print("A deleted workout leaves Today's list, and Undo puts it back.")
}
