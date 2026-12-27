@testable import DossierCore
import Foundation
@testable import Model

/// Several exercises added in one go, with nothing logged to them.
@MainActor func adding() {
    let m = opened()
    if m.today.started { m.startSession("Push") } else { m.start("Push") }
    func list() -> [String] { m.workoutSteps.map(\.name) }
    func expect(_ holds: Bool, _ what: String) { if !holds { fail("\(what): \(list()), on screen \(m.current ?? "nothing")") } }
    let day = list(), first = m.current
    expect(day.count > 1 && first != nil, "Push has a list")
    let new = ["Zz One", "Zz Two", "Zz Three"]

    m.addToToday(new + [day[1], "zz one"])
    expect(list() == day + new, "added after the day's own, once each")
    expect(m.current == first, "an exercise with sets to do stays on screen")
    m.select("Zz Two"); m.select(day[0])
    expect(list() == day + new, "still there after looking at another")

    // Left with nothing logged: today's plan has them for the next Start.
    m.leftWorkoutTab()
    expect(!m.today.started, "nothing logged, so not started")
    m.start("Push")
    expect(list() == day + new, "still there after leaving and starting again")

    m.addToToday(["Zz Four"])
    expect(m.current == "Zz Four" && list() == day + new + ["Zz Four"], "a single one comes on screen")
    m.draft = SetInput(weight: .number(50), reps: 8)
    m.logDraft()
    let all = Set(day + new + ["Zz Four"])
    expect(Set(list()) == all && list().count == all.count, "still there after a set")

    m.addToToday(["Zz Five", "Zz Six"])
    let before = list()
    guard let deleted = m.deleteExerciseForUndo("Zz Five") else { fail("Zz Five wasn't deleted") }
    expect(!list().contains("Zz Five"), "deleted")
    m.undoDeleteExercise(deleted)
    expect(list() == before, "Undo of Delete")
    _ = m.deleteExerciseForUndo("Zz Five")
    m.addToToday(["Zz Five"]); m.select(day[0])
    expect(list().contains("Zz Five"), "added again after Delete")

    let kept = list()
    guard let switched = m.switchExercise("Zz Six", to: "Zz Seven") else { fail("Zz Six wasn't switched") }
    expect(list() == kept.map { $0 == "Zz Six" ? "Zz Seven" : $0 }, "switched in its place")
    m.addToToday(["Zz Eight"]); m.select(day[0])
    m.undoSwitch(switched)
    expect(list().contains("Zz Six") && !list().contains("Zz Seven") && list().contains("Zz Eight"), "Undo of Switch keeps what came after")
    m.renameWithUndo("Zz Six", to: "Zz Nine", merged: false)
    expect(list().contains("Zz Nine") && !list().contains("Zz Six"), "renamed")
    m.undoRename()
    expect(list().contains("Zz Six") && !list().contains("Zz Nine"), "Undo of Rename")

    let last = list()
    Disk.finish()
    let again = AppModel()
    if again.workoutSteps.map(\.name) != last { fail("after opening the app again: \(again.workoutSteps.map(\.name)), was \(last)") }
    print("Added exercises stay.")
}
