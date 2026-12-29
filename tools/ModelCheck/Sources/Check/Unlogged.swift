@testable import DossierCore
import DossierStore
import Foundation
@testable import Model

/// Weights and reps changed on the workout screen and not logged, when iOS closes the app: they are back on the tiles of the
/// same workout, and never in the log or any other workout.
@MainActor func unlogged() {
    let files = try! LogLocation.documents(), store = try! TextStore.applicationSupport()
    let press = "Zz Barbell Press", row = "Zz Barbell Row", curl = "Zz Curl", day = "Zz day"
    var m = opened()
    func log() -> String { (try! files.load(logFileName)) ?? "" }
    func expect(_ holds: Bool, _ what: String) { if !holds { fail("\(what): on \(m.current ?? "nothing"), \(m.draft), \(m.today)") } }
    /// Left, closed by iOS, and opened again. What the files hold may only be what the app had logged.
    func closed(typing: Bool = false, _ meanwhile: () -> Void = {}) {
        m.saveNow()
        m.keepUnlogged(typing: typing)
        meanwhile()
        let text = m.persistedText
        AppRoute.shared.tab = .today
        m = opened()
        expect(m.text == text && log() == text, "the log is only what was logged")
    }
    func set(_ weight: Double, _ reps: Int) -> SetInput { SetInput(weight: .number(weight), reps: reps) }
    try! m.savePlan(PlannedWorkout(date: m.todayDate, dayName: day, exercises: [press, row].map {
        PlannedExercise(name: $0, sets: [set(100, 8), set(100, 8), set(100, 8)])
    }))
    m.setShowRPE(true)

    // Started and nothing changed: nothing to come back to.
    m.start(day)
    closed()
    expect(!m.beginUnlogged() && !m.sessionActive, "an untouched workout stays away")

    // Nothing changed but a number half typed on a card: the workout is under it again.
    m.start(day)
    closed(typing: true)
    expect(m.beginUnlogged() && m.inWorkout && !m.beginUnlogged(), "the workout under a card")
    expect(m.sessionProvisional && log() == m.persistedText, "with nothing logged")
    m.leftWorkoutTab()
    expect(!m.sessionActive, "left as ever")

    // Changed with nothing logged: exercise, weight, RPE and an added exercise.
    m.start(day)
    m.select(press)
    m.draft = set(107.5, 6)
    m.addToToday([curl])
    m.select(row)
    m.draft = set(62.5, 9)
    m.draftRPE = 8.5
    closed()
    expect(m.beginUnlogged(), "a changed workout begins again")
    expect(m.current.map(m.key) == m.key(row) && m.draft == set(62.5, 9) && m.draftRPE == 8.5, "the exercise on screen")
    expect(m.workoutSteps.contains { m.key($0.name) == m.key(curl) }, "the added exercise")
    m.select(press)
    expect(m.draft == set(107.5, 6), "the other exercise's numbers")
    expect(m.sessionProvisional, "still with nothing logged")

    // One set logged, the next one changed, and one of the other exercise.
    m.logDraft()
    m.select(press)
    m.draft = set(110, 5)
    m.select(row)
    m.draft = set(65, 7)
    closed()
    expect(m.sessionActive && !m.beginUnlogged(), "a logged workout is there at once")
    expect(m.current.map(m.key) == m.key(row) && m.draft == set(65, 7), "the numbers on screen")
    m.select(press)
    expect(m.draft == set(110, 5) && m.currentSets.count == 1, "the second set of the other exercise")

    // The same again: kept once, back every time.
    closed()
    expect(m.current.map(m.key) == m.key(press) && m.draft == set(110, 5), "a second time")

    // That set was logged meanwhile, on the Watch say: the numbers were for it, not for the one after.
    closed { m.logDraft(); m.saveNow() }
    m.select(press)
    expect(m.currentSets.count == 2 && m.draft != set(110, 5), "not for another set")

    // A warm-up on the tiles, and the set waiting behind it.
    m.select(row)
    m.draft = set(70, 4)
    m.setWarmupMode(true)
    m.draft = set(45, 10)
    closed()
    expect(m.warmupMode && m.draft == set(45, 10) && m.currentWarmups.isEmpty, "the warm-up")
    m.setWarmupMode(false)
    expect(m.draft == set(70, 4), "the set after the warm-up")

    // A drop on the tiles.
    m.logDraft()
    m.select(row)
    m.beginDrop()
    m.draft = set(40, 12)
    closed()
    expect(m.dropMode && m.draft == set(40, 12) && m.currentSets.last?.drops.isEmpty == true, "the drop")
    m.leaveDrop()
    m.draftRPE = nil

    // Back as it was suggested, then finished: nothing left to keep.
    m.select(press)
    m.draft = set(1, 1)
    m.keepUnlogged()
    expect(store.loadJSON("unlogged", as: UnloggedSets.self).value != nil, "kept")
    _ = m.finish()
    closed()
    expect(store.loadJSON("unlogged", as: UnloggedSets.self).value == nil && !m.beginUnlogged(), "nothing after Finish")
    print("ok: numbers not logged")
}
