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
         "list \(m.workoutSteps.map(\.name))", "next \(m.pageAfterLog().map { "\($0)" } ?? "stays")"]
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

    m.joinSuperset("Zz Third", onto: "Zz Second")
    m.select("Zz Second")
    m.draft = SetInput(weight: .number(50), reps: 10)
    turns("In a superset, first of the round", { m.logDraft() }, { m.undo() })
    m.logDraft()
    m.draft = SetInput(weight: .number(60), reps: 10)
    turns("In a superset, last of the round", { m.logDraft() }, { m.undo() })
    print("ok")
}
