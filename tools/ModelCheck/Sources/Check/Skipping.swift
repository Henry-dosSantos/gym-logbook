@testable import DossierCore
import Foundation
@testable import Model

/// Exercises skipped, then a later one logged: today's list follows what is done, from the first set on.
@MainActor func skipping() {
    let m = opened()
    let all = ["Zz A", "Zz B", "Zz C", "Zz D", "Zz E", "Zz F"]
    func list() -> String { m.workoutSteps.map { String($0.name.suffix(1)) }.joined() }
    func expect(_ wanted: String, _ what: String) { if list() != wanted { fail("\(what): \(list()), not \(wanted)") } }
    func log(_ name: String) {
        m.select("Zz " + name)
        m.draft = SetInput(weight: .number(50), reps: 8)
        m.logDraft()
    }
    if m.today.started { m.startSession("Zz day") } else { m.start("Zz day") }
    m.addToToday(all)
    expect("ABCDEF", "as added")
    log("A")
    expect("ABCDEF", "the first one logged")

    // Skipped with the button, three times.
    for _ in 1...4 { m.goNext() }
    if m.current != "Zz E" { fail("four skips went to \(m.current ?? "nothing")") }
    expect("ABCDEF", "skipping alone moves nothing")
    log("E")
    expect("AEBCDF", "one set after skipping three")
    if m.workoutNextName != "Zz B" { fail("next is \(m.workoutNextName ?? "nothing"), not the first one skipped") }
    m.undo()
    expect("ABCDEF", "that set undone")
    log("E"); log("E"); log("E")
    expect("AEBCDF", "more sets move nothing")

    // A warm-up starts an exercise too.
    m.select("Zz D")
    if !m.logWarmup(SetInput(weight: .number(20), reps: 8), for: "Zz D", seconds: 0) { fail("no warm-up logged") }
    expect("AEDBCF", "a warm-up")
    log("D")
    expect("AEDBCF", "its first set")
    log("A")
    expect("AEDBCF", "back to one begun before")

    // Dragged down and skipped to: still the next one done.
    m.moveStep("Zz B", to: 5)
    expect("AEDCFB", "dragged to the end")
    log("B")
    expect("AEDBCF", "the dragged one logged")

    // A superset goes up whole, in its order.
    m.addToToday(["Zz G"])
    m.joinSuperset("Zz G", onto: "Zz F")
    expect("AEDBCFG", "a superset made")
    log("G")
    expect("AEDBFGC", "its second exercise logged first")

    m.renameWithUndo("Zz E", to: "Zz H", merged: false)
    expect("AHDBFGC", "renamed in its place")
    m.undoRename()
    expect("AEDBFGC", "rename undone")

    Disk.finish()
    let again = AppModel()
    if again.workoutSteps.map(\.name) != m.workoutSteps.map(\.name) { fail("another order after opening the app again: \(again.workoutSteps.map(\.name))") }

    m.setAutomaticOrder(false)
    m.addToToday(["Zz I", "Zz J"])
    log("J")
    expect("AEDBFGCIJ", "Keep my order")
    print("The list follows what is done.")
}
