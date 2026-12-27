@testable import DossierCore
import Foundation
@testable import Model

/// A plank logged from the Cardio card: with nothing started, after that, and during a workout.
@MainActor func holds() {
    let m = opened()
    func sec(_ n: Double) -> SetInput { SetInput(weight: nil, measure: .seconds(n)) }
    func expect(_ holds: Bool, _ what: String) { if !holds { fail("\(what): \(m.today), on screen \(m.current ?? "nothing")") } }
    func plank() -> [SetInput] { m.today.exercises.first { $0.key == m.key("Plank") }?.sets ?? [] }
    expect(!m.today.started, "nothing today yet")
    expect(m.isHold("Plank") && !m.isHold("Indoor Walk") && !m.isHold("Bench"), "what is a hold")
    let coming = m.choices.map(\.name), sessions = m.chart(for: m.key("Plank")).times.count
    m.goals.set(Goal(reps: 60, of: .time, date: Date().addingTimeInterval(8_000_000)), for: m.key("Plank"))

    m.logHold("Plank", [sec(60), sec(60)])
    expect(m.today.day == "Cardio" && m.workoutFinished && m.atHome, "a finished Cardio day, on Today")
    expect(plank() == [sec(60), sec(60)], "two sets")
    expect(m.chart(for: m.key("Plank")).times.count == sessions + 1, "one more session on its chart")
    expect(m.lastHold("Plank")?.sets == [sec(60), sec(60)], "the next one opens on it")
    expect(m.goals.goals[m.key("Plank")]?.reachedOn != nil, "its goal is reached")
    expect(m.skippedLifts.isEmpty && m.restEnds == nil, "nothing left to do, and no rest")
    m.logHold("Wall Sit", [sec(45)])
    expect(m.today.exercises.count == 2 && m.workoutFinished, "a second one joins it")

    m.startSession(coming.first { !isActivityDay($0) } ?? "Push")
    let screen = m.current
    m.logHold("Plank", [sec(50)])
    expect(m.sessionActive && m.inWorkout && plank() == [sec(50)], "during a workout it is a set of that workout")
    expect(m.current == screen, "the exercise on screen stays")
    m.select("Plank")
    let next = m.draft
    m.logHold("Plank", [sec(40)])
    expect(plank().count == 2 && m.draft.seconds != nil && next.seconds != nil, "on screen itself")
    Disk.finish()
    let again = AppModel()
    if again.today.exercises != m.today.exercises { fail("after opening the app again: \(again.today)") }
    print("Planks from Log cardio are sets like any other.")
}
