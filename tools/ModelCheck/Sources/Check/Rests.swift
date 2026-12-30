@testable import DossierCore
import DossierStore
import Foundation
@testable import Model

/// A rest under way when iOS closes the app: it goes on in the app opened again, on the iPhone and the Watch, to the same
/// second. And only there: never in another workout, nor once it was skipped.
@MainActor func keptRests() {
    let press = "Zz Barbell Press", row = "Zz Barbell Row", day = "Zz day"
    var m = opened()
    func expect(_ holds: Bool, _ what: String) {
        if !holds { fail("\(what): ends \(m.restEnds as Any), over \(m.restOverSince as Any), aside \(m.restAside as Any), \(m.today)") }
    }
    func same(_ a: Date?, _ b: Date?) -> Bool {
        guard let a, let b else { return a == nil && b == nil }
        return abs(a.timeIntervalSince(b)) < 0.01
    }
    /// Closed by iOS, and opened again.
    func closed() {
        m.saveNow()
        m.keepUnlogged()
        AppRoute.shared.tab = .today
        m = opened()
    }
    func set(_ weight: Double, _ reps: Int) -> SetInput { SetInput(weight: .number(weight), reps: reps) }
    try! m.savePlan(PlannedWorkout(date: m.todayDate, dayName: day, exercises: [press, row].map {
        PlannedExercise(name: $0, sets: [set(100, 8), set(100, 8), set(100, 8), set(100, 8)])
    }))
    m.setRestTimer(true)
    m.setRestSeconds(120)
    m.start(day)
    m.select(press)
    m.logDraft()
    expect(m.restEnds != nil, "a rest after a set")

    // As it was.
    var end = m.restEnds, total = m.restTotal
    closed()
    expect(m.sessionActive && same(m.restEnds, end) && m.restTotal == total && m.restRemaining > 0, "the rest goes on")
    expect(same(m.watchState.restEnd, end) && m.watchState.undo != nil, "on the Watch, with its Undo")

    // Made longer, and opened twice.
    m.addRest(15)
    end = m.restEnds
    total = m.restTotal
    let offer = m.restOffer?.seconds
    closed()
    closed()
    expect(same(m.restEnds, end) && m.restTotal == total && m.restOffer?.seconds == offer && offer != nil, "changed by hand")

    // Set aside by a drop on the tiles, and back once that leaves them.
    m.beginDrop()
    expect(m.restEnds == nil && same(m.restAside, end), "aside for a drop")
    closed()
    expect(m.dropMode && m.restEnds == nil && same(m.restAside, end), "still aside")
    m.leaveDrop()
    expect(same(m.restEnds, end), "back from the drop")

    // It ran out while the app was closed: over, and counted on from then.
    m.addRest(-1000)
    m.wake()
    expect(m.restEnds == nil && m.restOverSince != nil, "over")
    let over = m.restOverSince
    closed()
    expect(m.restEnds == nil && same(m.restOverSince, over), "still over")

    // Skipped: gone.
    m.logDraft()
    m.skipRest()
    closed()
    expect(m.restEnds == nil && m.restOverSince == nil, "a skipped rest stays away")

    // Undo on the Watch after iOS closed the app takes back that set, once.
    m.logDraft()
    let count = m.currentSets.count, id = m.watchState.undo
    closed()
    expect(id != nil && m.watchState.undo == id, "the same set for the Watch's Undo")
    m.undoFromWatch(id)
    m.undoFromWatch(id)
    expect(m.currentSets.count == count - 1 && m.restEnds == nil, "undone once")
    closed()
    expect(m.currentSets.count == count - 1 && m.restEnds == nil && m.lastLogged == nil, "nothing left of it")

    // Siri, with a drop on the tiles and the last set changed on the phone since: the set goes, not only the drop.
    m.select(press)
    m.logDraft()
    m.editSet(at: m.currentSets.count - 1, to: set(95, 5))
    m.beginDrop()
    let sets = m.currentSets.count
    expect(m.dropMode && m.lastLogged == nil, "a drop on a changed set")
    let words = m.undoForSiri()
    expect(m.currentSets.count == sets - 1 && !m.dropMode && words.contains("95 for 5"), "Siri's undo: " + words)
    while m.currentSets.count > 0 { _ = m.undoForSiri() }
    expect(m.undoForSiri() == "There is no set to undo.", "nothing to undo")

    // Finished: no rest in the workout after.
    m.logDraft()
    _ = m.finish()
    closed()
    expect(m.restEnds == nil && m.restOverSince == nil, "none after Finish")
    print("ok: rests kept")
}
