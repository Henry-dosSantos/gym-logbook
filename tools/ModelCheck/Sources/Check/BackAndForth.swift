@testable import DossierCore
import Foundation
@testable import Model

/// Opposite actions tapped in turn, over and over with nothing between them: each time the app shows exactly what it showed
/// the time before. What the page draws comes from nothing else.
@MainActor func backAndForth() {
    let m = opened()
    func shown() -> [String] {
        [m.text, "on screen \(m.current ?? "nothing")", "tiles \(m.draft.logText) \(m.draftRPE.map { "\($0)" } ?? "")",
         "sets \(m.currentSets.map(\.logText))", "warm-ups \(m.currentWarmups.map(\.logText)) \(m.warmupMode)",
         "drop \(m.dropMode) \(m.canDrop)", "rests \(m.restEnds != nil) \(m.restAside != nil)", "from \(m.arrivedFrom ?? "nothing")",
         "list \(m.workoutSteps.map(\.name))", "started \(m.prefs.sessionStart ?? 0) \(m.today.started) \(m.workoutFinished) \(m.atHome)", "next \(m.pageAfterLog().map { "\($0)" } ?? "stays")"]
    }
    func turns(_ what: String, _ there: () -> Void, _ back: () -> Void) {
        var first: [[String]] = []
        for turn in 1...60 {
            there()
            let out = shown()
            back()
            let home = shown()
            if first.isEmpty {
                if out == home { fail("\(what): nothing happens") }
                first = [out, home]
            } else if [out, home] != first {
                let now = out + home, then = first[0] + first[1]
                let other = zip(then, now).first { $0 != $1 }!
                fail("\(what), time \(turn): first \(other.0), now \(other.1)")
            }
        }
    }
    func log(_ weight: Double) { m.draft = SetInput(weight: .number(weight), reps: 8); m.logDraft() }

    m.start("Zz day")
    for name in ["Zz First", "Zz Second", "Zz Third"] { m.addToToday([name]) }
    m.select("Zz First")
    m.draft = SetInput(weight: .number(100), reps: 8)
    m.logDraft()
    let whole = m.text, began = m.prefs.sessionStart
    let only = m.deletionForUndo("") { m.editSet(at: 0, to: nil) }
    only.map(m.undo)
    if m.text != whole || m.prefs.sessionStart != began || !m.sessionActive || m.current != "Zz First" {
        fail("the only set deleted: Undo doesn't bring the workout back as it was")
    }
    m.undo()
    m.draft = SetInput(weight: .number(100), reps: 8)
    turns("Log set and Undo, the first set", { m.logDraft() }, { m.undo() })
    log(100)
    turns("Log set and Undo, the second set", { m.logDraft() }, { m.undo() })
    turns("Drop set and back out of it", { m.beginDrop() }, { m.leaveDrop() })
    turns("A drop logged and taken back", { m.beginDrop(); m.logDraft() }, { m.undo() })
    turns("Warm-ups on and off", { m.setWarmupMode(true) }, { m.setWarmupMode(false) })
    while m.currentSets.count < m.targetCount("Zz First") - 1 { log(100) }
    turns("Log set and Undo, the last set planned", { m.logDraft() }, { m.undo() })
    log(100)
    turns("Log set and Undo, a set more", { m.logDraft() }, { m.undo() })
    turns("One exercise and the next", { m.select("Zz Second") }, { m.select("Zz First") })
    var gone: DeletedExercise?
    turns("An exercise deleted and brought back", { gone = m.deleteExerciseForUndo("Zz Third") }, { gone.map(m.undoDeleteExercise) })
    turns("An exercise with sets deleted and brought back", { gone = m.deleteExerciseForUndo("Zz First") }, { gone.map(m.undoDeleteExercise) })

    // Undo stands in for a question now, so nothing may be missing after it.
    var out: Deletion?
    let entry = m.currentEntry!
    if !m.logWarmup(SetInput(weight: .number(45), reps: 8), for: "Zz First", seconds: 0) { fail("the warm-up was not logged") }
    turns("A set deleted from its card and brought back", { out = m.deletionForUndo("") { m.editSet(at: 0, to: nil) } }, { out.map(m.undo) })
    turns("A warm-up deleted and brought back", { out = m.deletionForUndo("") { m.editWarmup(entry: entry, "Zz First", at: 0, to: nil) } }, { out.map(m.undo) })
    turns("An exercise deleted in Edit workout and brought back",
          { out = m.deletionForUndo("") { m.removeExercise(entry: entry, "Zz First") } }, { out.map(m.undo) })
    if let old = m.history.last(where: { $0.entry != entry && $0.exercises.contains { $0.sets.count > 1 } }),
       let lift = old.exercises.first(where: { $0.sets.count > 1 }) {
        turns("A set of an old workout deleted and brought back",
              { out = m.deletionForUndo("") { m.editSet(entry: old.entry, lift.name, at: 0, to: nil) } }, { out.map(m.undo) })
        turns("An exercise of an old workout deleted and brought back",
              { out = m.deletionForUndo("") { m.removeExercise(entry: old.entry, lift.name) } }, { out.map(m.undo) })
    } else { fail("no old workout to delete from") }
    m.startRest()
    let ends = m.restEnds
    gone = m.deleteExerciseForUndo("Zz First")
    if m.restEnds != nil { fail("the rest goes on after its exercise") }
    gone.map(m.undoDeleteExercise)
    if m.restEnds != ends { fail("Undo of an exercise doesn't bring its rest back") }
    m.skipRest()
    // After another change Undo would take that back too, so it is not offered.
    out = m.deletionForUndo("") { m.editSet(at: 0, to: nil) }
    log(105)
    let now = m.text
    out.map(m.undo)
    if out.map(m.canUndo) != false || m.text != now { fail("Undo of a set took back a later one") }

    // Log all undone leaves everything as it was, also what comes up on returning to the exercise.
    m.addToToday(["Zz Fourth"])
    m.draft = SetInput(weight: .number(70), reps: 8)
    m.logDraft()
    m.draft = SetInput(weight: .number(225), reps: 7)
    m.logDraft()
    m.undo()
    let tiles = m.draft
    guard let logged = m.logAll("Zz Fourth", [SetInput(weight: .number(20), reps: 9)]) else { fail("Log all did nothing") }
    m.undoLogAll(logged)
    if m.draft != tiles { fail("Log all undone: the tiles hold \(m.draft.logText), not \(tiles.logText)") }
    m.select("Zz First"); m.select("Zz Fourth")
    if m.draft != m.comingSet("Zz Fourth") || m.draft.weight?.value != 70 {
        fail("Log all undone: back on the exercise the tiles hold \(m.draft.logText), not the set suggested")
    }

    m.joinSuperset("Zz Third", onto: "Zz Second")
    m.select("Zz Second")
    m.draft = SetInput(weight: .number(50), reps: 10)
    turns("In a superset, first of the round", { m.logDraft() }, { m.undo() })
    m.logDraft()
    m.draft = SetInput(weight: .number(60), reps: 10)
    turns("In a superset, last of the round", { m.logDraft() }, { m.undo() })
    print("ok")
}
