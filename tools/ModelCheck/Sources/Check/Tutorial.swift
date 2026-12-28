import DossierCore
import Foundation
@testable import Model

/// Every step of every topic of the tutorial (`WalkthroughSteps.swift`), done on its own sample the way Next does it. What
/// only the screen can tell (a chart slid along, a day tapped, a summary closed) is left to the app.
@MainActor func tutorial() {
    let kinds: [CardioActivity] = [.solidCore, .pilates]
    for units in ["lb", "kg"] {
        for (timer, summary) in [(true, true), (false, false)] {
            var own = Prefs()
            own.units = units
            own.restTimer = timer
            own.showSummary = summary
            for topic in Walkthrough.Topic.allCases {
                let m = Walkthrough.sample(for: topic, like: own, classes: kinds)
                func expect(_ holds: Bool, _ what: String) {
                    if !holds { fail("tutorial, \(topic), \(units), timer \(timer): \(what). On screen \(m.current ?? "nothing"), \(m.today)") }
                }
                let steps = Walkthrough.steps(topic, m, classes: kinds)
                let ids = steps.map(\.id)
                expect(Set(ids).count == ids.count, "two steps of one name")
                expect(steps.count <= 7, "\(steps.count) steps is more than anyone wants to tap through")
                expect(ids.contains("rest") == (timer && topic == .workout), "the rest step goes with the timer")
                expect(ids.contains("summary") == (summary && topic == .basics), "the summary's step goes with the summary")
                CoachMarkView.shown = []
                for step in steps {
                    // The class card opens by itself a moment later.
                    if topic == .classes {
                        m.classToLog = ClassToLog(name: step.id == "class.pilates" ? "Pilates" : "Core class")
                    } else {
                        step.prepare?(m)
                    }
                    Walkthrough.shared.signals = []
                    let before = Walkthrough.Before(weight: m.draft.weight, sets: m.today.setCount, exercise: m.current, history: m.history.count)
                    switch step.id {
                    case "start": expect(!m.sessionActive && m.history.count > 90, "today is open, over a full log")
                    case "log": expect(m.current == SampleLog.featured && m.restEnds == nil, "the first set of Bench is next")
                    case "warmup": expect(m.sessionActive && m.rampToFill.count > 1 && m.currentRamp?.learned == true, "warm-ups to fill in, learned from the log")
                    case "number": expect(m.draft.weight != nil && !m.warmupMode, "a weight on the tile")
                    case "rest": expect(m.today.setCount == 1 && m.restEnds != nil, "a set is logged and its rest is running")
                    case "drop": expect(m.today.setCount == 1 && m.canDrop, "one set to drop from")
                    case "card": expect(m.workoutSteps.count > 2, "a list of exercises to hold")
                    case "edit": expect(m.route.historyDay.map { m.historyByDate[$0] != nil } == true, "a day with a workout is open")
                    case "plan":
                        let day = m.route.historyDay
                        let name = day.flatMap { m.suggestedDayTypes(through: $0)[$0] }
                        expect(day.map { $0 > m.todayDate && m.historyByDate[$0] == nil } == true, "a coming day is open")
                        expect(name.map { !isRestDay($0) && !m.suggestedPlan($0, on: day!).exercises.isEmpty } == true, "with exercises on it")
                    default: break
                    }
                    guard step.waits else { continue }
                    let screens = ["summary", "days", "lift", "slide", "period"].contains(step.id)
                    if !screens { expect(step.done?(m, before) == false, "\(step.id) is done before it is") }
                    step.perform?(m)
                    if !screens { expect(step.done?(m, before) == true, "Next on \(step.id) doesn't do it") }
                    if step.id == "days" { expect(m.route.historyDay.map { m.historyByDate[$0] != nil } == true, "Next picks a day with a workout") }
                    if step.id == "drop" {
                        expect(m.dropMode && m.restEnds == nil, "less weight, no rest")
                        expect(!steps.isEmpty && m.currentSets.count == 1, "still one set")
                    }
                }
                m.skipRest()
            }
        }
    }
    print("ok")
}
