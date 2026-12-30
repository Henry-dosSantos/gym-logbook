@testable import DossierCore
@testable import DossierLink
import Foundation
@testable import Model

/// Drop sets as they are used: from the button, taken back, from the watch, and in a superset.
@MainActor func drops() {
    let m = opened()
    func lb(_ w: Double, _ reps: Int) -> SetInput { SetInput(weight: .number(w), reps: reps) }
    func expect(_ holds: Bool, _ what: String) { if !holds { fail("\(what): \(m.today), tiles \(m.draft.logText), on screen \(m.current ?? "nothing")") } }
    m.start("Zz day")
    for name in ["Zz Extension", "Zz Curl"] { m.addToToday([name]) }
    m.select("Zz Extension")
    expect(!m.canDrop, "nothing to drop from yet")
    m.draft = lb(230, 9)
    m.logDraft()
    expect(m.canDrop && m.restEnds != nil, "after a set")
    m.draft = lb(240, 6)
    let end = m.restEnds

    m.beginDrop()
    expect(m.dropMode && m.draft == lb(185, 7) && m.restEnds == nil, "a fifth less, and no rest")
    expect(m.droppedFrom == lb(230, 9) && m.dropNumber == 1, "from the set before it")
    m.leaveDrop()
    expect(!m.dropMode && m.draft == lb(240, 6) && m.restEnds == end, "left: the numbers and the rest are back")

    m.beginDrop()
    m.logDraft()
    expect(m.currentSets.count == 1 && m.currentSets[0].drops == [lb(185, 7)], "in its set")
    expect(!m.dropMode && m.draft == lb(240, 6) && m.restEnds != nil, "then the next set, after a rest")
    m.beginDrop()
    expect(m.draft == lb(150, 6), "again, from the drop")
    m.weightDown()
    m.logDraft()
    expect(m.currentSets[0].drops == [lb(185, 7), lb(145, 6)], "a second one")
    m.undo()
    expect(m.currentSets.count == 1 && m.currentSets[0].drops == [lb(185, 7)] && m.restEnds == nil, "Undo takes back the last drop")
    m.beginDrop()
    expect(m.draft == lb(145, 6), "and offers it again")
    m.undo()
    expect(!m.dropMode && m.currentSets[0].drops.count == 1, "Undo leaves a drop not logged yet")
    m.setSetNote(at: 0, "slow")
    m.setSetRPE(at: 0, 8)
    expect(m.currentSets[0].drops == [lb(185, 7)] && m.currentExercise?.setNote(0) == "slow", "note and RPE beside it")
    m.undo()
    m.undo()
    expect(m.currentSets.isEmpty && m.draft == lb(230, 9), "then the set")

    // The rest it set aside runs out meanwhile: told once, by its own count, and still over once the drop is left.
    func wait(_ seconds: TimeInterval) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }
    m.logDraft()
    m.addRest(1 - m.restRemaining)
    let over = m.restEnds, told = m.restFinished
    m.beginDrop()
    expect(m.restEnds == nil && m.restAside == over && m.restFinished == told, "set aside")
    wait(1.6)
    expect(m.dropMode && m.restFinished == told + 1 && m.restOverSince == over && m.restAside == nil, "told as it ran out")
    m.leaveDrop()
    expect(m.restFinished == told + 1 && m.restEnds == nil && m.restOverSince == over, "and not again")
    m.undo()
    // Neither told nor brought back: logged before its end, or switched off.
    m.logDraft()
    m.beginDrop()
    let aside = m.restAside
    m.logDraft()
    expect(aside != nil && m.restAside == nil && m.restEnds != aside && m.restOverSince == nil, "logged: a rest of its own")
    m.beginDrop()
    m.setRestTimer(false)
    m.leaveDrop()
    expect(m.restEnds == nil && m.restAside == nil && m.restFinished == told + 1, "no rests: none")
    m.setRestTimer(true)
    m.undo()
    m.undo()
    expect(m.currentSets.isEmpty && m.draft == lb(230, 9), "all taken back")

    // From the watch, the same tap twice.
    m.logDraft()
    m.beginDrop()
    expect(m.watchState.drop == 1 && m.watchState.setNumber == 1, "the watch says so")
    let tap = WatchSet(id: "drop", at: Date(), exercise: "Zz Extension", number: 1, warmup: false,
                       ticket: try! JSONEncoder().encode(m.watchTicket!), settled: true)
    expect(m.receive(tap) == .saved && m.receive(tap) == .saved, "saved")
    expect(m.currentSets.count == 1 && m.currentSets[0].drops == [lb(185, 7)], "once")
    // One that comes with the phone somewhere else.
    m.beginDrop()
    let late = WatchSet(id: "late", at: Date(), exercise: "Zz Extension", number: 1, warmup: false,
                        ticket: try! JSONEncoder().encode(m.watchTicket!), settled: true)
    m.select("Zz Curl")
    expect(!m.dropMode, "another exercise: no drop")
    expect(m.receive(late) == .saved, "saved late")
    m.select("Zz Extension")
    expect(m.currentSets.count == 1 && m.currentSets[0].drops.count == 2, "in its own set")
    m.undoFromWatch(m.lastLogged?.id)

    // Off to another exercise with nothing dropped, the rest goes on.
    m.logDraft()
    let resting = m.restEnds
    m.beginDrop()
    expect(resting != nil && m.restEnds == nil, "the rest waits")
    m.select("Zz Curl")
    expect(m.restEnds == resting, "the rest goes on with another exercise")
    m.select("Zz Extension")
    // Another name for the exercise takes the drop, or the warm-up, along.
    let next = m.draft
    m.beginDrop()
    let tiles = m.draft
    m.renameExercise("Zz Extension", to: "Zz Kickback")
    expect(m.dropMode && m.draft == tiles, "renamed, the drop still is one")
    m.leaveDrop()
    expect(m.draft == next, "renamed, and back to the working set")
    m.setWarmupMode(true)
    m.draft = lb(45, 8)
    m.renameWithUndo("Zz Kickback", to: "Zz Extension", merged: false)
    expect(m.warmupMode && m.draft == lb(45, 8), "renamed, the warm-up still is one")
    m.undoRename()
    expect(m.warmupMode && m.draft == lb(45, 8), "the name taken back")
    m.setWarmupMode(false)
    expect(m.draft == next, "renamed twice, and back to the working set")
    m.renameExercise("Zz Kickback", to: "Zz Extension")
    m.undo()

    // In a superset the page has moved on: the drop goes with the set just done.
    m.joinSuperset("Zz Curl", onto: "Zz Extension")
    m.select("Zz Extension")
    m.draft = lb(200, 10)
    m.logDraft()
    expect(m.current == "Zz Curl", "on to the other exercise")
    m.beginDrop()
    expect(m.current == "Zz Extension" && m.draft == lb(160, 8), "back for the drop")
    m.leaveDrop()
    expect(m.current == "Zz Curl" && m.canDrop, "and on again")
    m.beginDrop()
    m.logDraft()
    expect(m.current == "Zz Curl" && m.today.exercises.first?.sets.last?.drops == [lb(160, 8)], "logged, then on")

    // Started on the watch: once, and only on the set it showed.
    m.select("Zz Extension")
    let shown = m.watchState
    expect(shown.dropFrom != nil && shown.opensList, "the watch offers one")
    m.dropFromWatch("another set")
    expect(!m.dropMode, "not on another set")
    m.dropFromWatch(shown.dropFrom)
    expect(m.dropMode && m.watchState.drop == 2 && m.watchState.dropFrom == nil, "begun")
    m.dropFromWatch(shown.dropFrom)
    m.logDraft()
    m.dropFromWatch(shown.dropFrom)
    expect(!m.dropMode, "a tap that comes again begins none")
    m.leaveSuperset("Zz Curl", to: 0)

    // The last planned set logged from the watch goes on to the next exercise. Its drop comes back for it, then on again.
    m.addToToday(["Pull Ups"])
    m.select("Pull Ups")
    while m.currentSets.count < m.target - 1 { m.draft = SetInput(weight: nil, reps: 10); m.logDraft() }
    m.draft = SetInput(weight: nil, reps: 10)
    expect(m.logRemotely(advancing: true) && m.current != "Pull Ups", "on to the next")
    let onward = m.current
    m.dropFromWatch(m.watchState.dropFrom)
    expect(m.current == "Pull Ups" && m.draft == SetInput(weight: nil, reps: 8), "back for a drop with no weight")
    m.leaveDrop()
    expect(m.current == onward, "left: on again")
    m.dropFromWatch(m.watchState.dropFrom)
    expect(m.logRemotely(advancing: true) && m.current == onward, "logged: on again")
    m.undo()
    expect(m.current == "Pull Ups" && m.currentSets.last?.drops == [], "Undo goes back to it")

    // By time.
    m.addToToday(["Plank"])
    m.select("Plank")
    m.draft = SetInput(weight: nil, measure: .seconds(60))
    m.logDraft()
    m.beginDrop()
    expect(m.draft == SetInput(weight: nil, measure: .seconds(50)), "a shorter hold")
    m.logDraft()
    expect(m.currentSets.last?.drops == [SetInput(weight: nil, measure: .seconds(50))], "logged as a time")

    // Added to a workout of another day, which nothing else of changes.
    let past = m.doc.entries.count - 4
    if let lift = m.workout(entry: past)?.exercises.first(where: { !$0.sets.isEmpty }) {
        m.putDrop(entry: past, lift.name, to: 0)
        let now = m.workout(entry: past)?.exercises.first { $0.key == lift.key }?.sets ?? []
        expect(now.map(\.plain) == lift.sets.map(\.plain) && now[0].drops.count == lift.sets[0].drops.count + 1, "a drop in an old workout")
    } else { fail("no old workout with sets") }

    // The whole log says the same once opened again, and a set changed keeps its drop.
    m.select("Zz Extension")
    m.editSet(at: 1, to: lb(205, 9))
    expect(m.currentSets[1].drops.first == lb(160, 8) && m.currentSets[1].drops.count == 2, "still there")
    m.beginDrop()
    m.editSet(at: 1, to: nil)
    expect(!m.dropMode, "its set deleted: no drop")
    _ = m.saveNow()
    Disk.finish()
    let again = AppModel()
    if again.today.exercises != m.today.exercises { fail("after opening the app again: \(again.today)") }
    print("Drop sets stay with their set.")
}
