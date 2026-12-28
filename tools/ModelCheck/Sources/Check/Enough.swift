@testable import DossierCore
import Foundation
@testable import Model

/// Calf raises done where the list has seated ones: those are over, and nothing suggests more for the calves. The log is
/// four Legs days of the last weeks, one of them with calf raises (check.sh).
@MainActor func enough() {
    let m = opened()
    let day = ["RDLs", "Leg press", "Seated Calf Raises", "Leg curls"]
    if m.today.started { m.startSession("Legs") } else { m.start("Legs") }
    func list() -> [String] { m.workoutSteps.map(\.name) }
    func expect(_ holds: Bool, _ what: String) {
        if !holds { fail("\(what): \(list()), on screen \(m.current ?? "nothing"), offered \(m.listExtras) \(m.upcoming) \(m.upcomingPlan.map(\.name))") }
    }
    func calves(_ names: [String]) -> [String] { names.filter { $0.lowercased().contains("cal") } }
    func log(_ name: String, _ weight: Double) {
        if m.current.map(m.key) != m.key(name) { m.select(name) }
        m.draft = SetInput(weight: .number(weight), reps: 8)
        m.logDraft()
    }
    expect(list() == day, "the day's list")
    expect(calves(m.listExtras).isEmpty && calves(m.upcoming) == ["Seated Calf Raises"], "one kind of calf raises is enough")

    log("RDLs", 300)
    m.addToToday(["Calf Raises"])
    expect(Set(list()) == Set(day + ["Calf Raises"]), "added, with nothing logged")
    let before = list()
    log("Calf Raises", 200)
    expect(Set(list()) == ["RDLs", "Calf Raises", "Leg press", "Leg curls"] && list().count == 4, "the seated ones are over")
    expect(m.workoutNextName.map { calves([$0]).isEmpty } ?? true, "nor next")
    expect(calves(m.listExtras + m.upcoming + m.upcomingPlan.map(\.name)) == [], "nor offered anywhere")
    expect(calves(m.skippedLifts).isEmpty, "nothing was left out")
    let widget = WidgetPublisher.snapshot(of: m).items.map(\.name)
    expect(calves(widget).count <= 1 && !widget.contains("Seated Calf Raises"), "nor on the widget \(widget)")

    m.undo()
    expect(list() == before, "Undo: where it was, \(before)")
    log("Calf Raises", 200)
    m.addToToday(["Seated Calf Raises"])
    expect(list().contains("Seated Calf Raises") && m.current == "Seated Calf Raises", "added by hand, it is there")
    m.select("Leg press")
    expect(list().contains("Seated Calf Raises"), "and stays")

    let last = list()
    Disk.finish()
    let again = AppModel()
    if again.workoutSteps.map(\.name) != last { fail("after opening the app again: \(again.workoutSteps.map(\.name)), was \(last)") }
    print("What was done in another way is over, and nothing more is offered for it.")
}
