@testable import DossierCore
import Foundation
@testable import Model

/// Light, Maintain and Normal picked on Today change the workout there: from the log, a preset nobody has done yet, and a
/// saved plan, where what was typed by hand stays. SHOW=1 prints each list.
@MainActor func efforts() {
    let m = opened(), show = ProcessInfo.processInfo.environment["SHOW"] != nil
    var problems: [String] = []
    func expect(_ holds: Bool, _ what: String) { if !holds { problems.append(what) } }
    typealias Lift = (name: String, sets: [SetInput])
    func weight(_ s: SetInput) -> Double? { if case let .number(w)? = s.weight { return w } else { return nil } }
    /// What Today shows.
    func today() -> [Lift] { m.selectedChoice.map { m.plan(for: $0).map { ($0.name, $0.sets) } } ?? [] }
    func pick(_ e: Effort) -> [Lift] {
        m.chooseEffort(e)
        let lifts = today()
        if show {
            print("  \(e.rawValue):")
            for l in lifts { print("    \(l.name): " + l.sets.map(\.logText).joined(separator: ", ")) }
        }
        // History and the week open the same workout.
        if case let .workout(plan, _) = m.dayContents(m.todayDate) {
            expect(plan.exercises.map(\.sets) == lifts.map(\.sets), "\(e): History shows other sets than Today")
        }
        return lifts
    }
    func same(_ a: [Lift], _ b: [Lift]) -> Bool { a.map(\.name) == b.map(\.name) && a.map(\.sets) == b.map(\.sets) }

    /// Maintain is a set less at the same weights, Light also about 85% of them, and Normal again is as before.
    func follows(_ what: String) {
        if show { print(what) }
        let full = pick(.full), maintain = pick(.maintain), light = pick(.light), back = pick(.full)
        expect(!full.isEmpty, "\(what): nothing on Today")
        expect(same(full, back), "\(what): Normal again is not as before")
        expect(!same(full, light), "\(what): Light changes nothing")
        for (easy, name) in [(maintain, "Maintain"), (light, "Light")] {
            expect(easy.map(\.name) == full.map(\.name), "\(what): \(name) has other exercises")
            for (f, e) in zip(full, easy) {
                expect(e.sets.count == max(1, f.sets.count - 1), "\(what): \(f.name) has \(e.sets.count) sets on \(name), \(f.sets.count) on Normal")
                for (a, b) in zip(f.sets, e.sets) where !isAssisted(m.key(f.name)) {
                    guard let w = weight(a), let l = weight(b) else { continue }
                    let step = weightStep(m.doc, m.settings, f.name)
                    expect(name == "Maintain" ? l == w : l <= w && abs(l - max(step, w * 0.85)) <= step,
                           "\(what): \(f.name) \(w) is \(l) on \(name)")
                }
            }
        }
    }

    if m.doc.entries.isEmpty { m.setSplit(.pushPullLegs) }
    guard let day = m.choices.first(where: { !isRestDay($0.name) && !isActivityDay($0.name) })?.name else { fail("no workout on Today") }
    m.pickToday(normalizeDay(day).key)
    follows("\(day), from the log")

    // The same workout saved as a plan, nothing changed in it by hand but its order.
    _ = pick(.full)
    var plan = m.savedPlan(on: m.todayDate) ?? m.suggestedPlan(day, on: m.todayDate)
    plan.exercises.reverse()
    plan.chosen = true
    try! m.savePlan(plan)
    expect(m.todayPlan != nil, "no plan")
    follows("\(day), saved in another order")

    // One weight typed by hand in it, and an exercise of its own.
    if let i = plan.exercises.firstIndex(where: { $0.sets.count > 1 }) {
        let typed = SetInput(weight: .number(333), reps: 4), own = [typed, typed, typed]
        plan.exercises[i].sets[0] = typed
        plan.exercises.append(PlannedExercise(name: "Zz Press", sets: own))
        try! m.savePlan(plan)
        if show { print("\(day), typed in by hand") }
        let full = pick(.full), light = pick(.light), again = pick(.maintain), back = pick(.full)
        for l in [full, light, again, back] {
            expect(l[i].sets.first == typed && l.last?.sets == own, "by hand: the typed sets changed: \(l[i].sets)")
        }
        expect(same(full, back), "by hand: Normal again is not as before")
        expect(full.count < 3 || !same(full, light), "by hand: Light changes nothing")

        // A set taken off by hand stays off.
        var fewer = m.plans.plan(on: m.todayDate)!
        fewer.exercises[i].sets = Array(plan.exercises[i].sets.dropFirst())
        let j = fewer.exercises.indices.first { $0 != i && fewer.exercises[$0].sets.count > 1 }
        if let j { fewer.exercises[j].sets.removeLast() }
        try! m.savePlan(fewer)
        _ = pick(.light)
        expect(same(pick(.full), fewer.exercises.map { ($0.name, $0.sets) }), "a set taken off came back")
    }

    // A coming day's plan follows as its suggestion does.
    _ = pick(.full)
    let later = m.todayDate.adding(days: 3)
    try! m.savePlan(PlannedWorkout(date: later, dayName: day, exercises: m.suggestedPlan(day, on: later).exercises.reversed()))
    if let coming = m.plans.plan(on: later), !coming.exercises.isEmpty {
        _ = pick(.light)
        expect(m.plans.plan(on: later)?.exercises.map(\.sets) == m.suggestedPlan(day, on: later).exercises.reversed().map(\.sets), "a coming day's plan stays at Normal")
        _ = pick(.full)
        expect(m.plans.plan(on: later) == coming, "a coming day's plan is not as before")
    }
    try! m.removePlan(on: later)

    // Changed during the workout.
    _ = pick(.full)
    plan = m.suggestedPlan(day, on: m.todayDate)
    plan.exercises.removeAll { $0.name == "Zz Press" }
    try! m.removePlan(on: m.todayDate)
    m.pickToday(normalizeDay(day).key)
    plan = m.savedPlan(on: m.todayDate) ?? m.suggestedPlan(day, on: m.todayDate)
    plan.exercises.reverse()
    try! m.savePlan(plan)
    let name = plan.exercises.first { $0.sets.count > 1 }?.name ?? plan.exercises[0].name
    let light = pick(.light).first { $0.name == name }!.sets, full = pick(.full).first { $0.name == name }!.sets
    m.start(day)
    m.select(name)
    expect(m.draft.plain == full[0].plain, "started: \(m.draft.logText) for \(full[0].logText)")
    m.changeEffort(.light)
    expect(m.draft.plain == light[0].plain && m.targetCount(name) == light.count, "Light during a planned workout: \(m.draft.logText) of \(m.targetCount(name)) sets, not \(light[0].logText) of \(light.count)")
    // Left with another exercise and nothing logged: Today is on Light, at its numbers.
    m.addToToday(["Zz Curl"])
    m.leftWorkoutTab()
    expect(m.effort == .light && today().first { $0.name == name }?.sets == light, "left on Light: Today is on \(m.effort)")
    expect(pick(.full).first { $0.name == name }?.sets == full, "left on Light: Normal again is not as before")
    m.start(day)
    m.select(name)
    m.changeEffort(.light)
    m.logDraft()
    m.changeEffort(.full)
    m.select(name)
    if full.count > 1 { expect(m.draft.plain == full[1].plain && m.targetCount(name) == full.count, "Normal again after a set: \(m.draft.logText) of \(m.targetCount(name))") }

    plannedEfforts(m, day, expect)
    loggedEfforts(m, expect)

    guard problems.isEmpty else { fail("efforts:\n  " + problems.joined(separator: "\n  ")) }
    print("ok: Light, Maintain and Normal on Today, \(day)")
}

/// The effort picked in Edit plan: on that workout alone, with it to another day, and Home's own on the day itself.
@MainActor private func plannedEfforts(_ m: AppModel, _ day: String, _ expect: (Bool, String) -> Void) {
    if m.sessionActive { _ = m.finish() }
    // From here on nothing of today is in the way.
    if let entry = m.currentEntry { m.deleteWorkout(entry: entry, dateLine: m.dateLine(entry: entry) ?? "") }
    guard !m.today.started else { return expect(false, "today's workout is still there") }
    if m.effort != .full { m.chooseEffort(.full) }

    let later = m.todayDate.adding(days: 2), usual = m.usualEffort(on: later)
    func coming(_ e: Effort) -> PlannedWorkout {
        var plan = m.suggestedPlan(day, on: later, effort: usual)
        let sets = m.sets(of: plan.exercises, on: later, dayName: day, from: usual, to: e)
        for i in sets.indices { plan.exercises[i].sets = sets[i] }
        plan.effort = e == usual ? nil : e
        return plan
    }
    let normal = coming(.full), light = coming(.light)
    expect(zip(normal.exercises, light.exercises).contains { $0.sets.count > $1.sets.count }, "a coming day: Light takes no set off")
    expect(light.exercises == m.suggestedPlan(day, on: later, effort: .light).exercises, "a coming day: the sets aren't those of a Light day")
    try! m.savePlan(light)
    let at = m.plans.plans.values.first { $0.effort == .light }?.date
    expect(at != nil, "a coming day: Light is not kept")
    if let at {
        expect(m.dayEffort(on: at) == .light && m.dayEffort(on: at.adding(days: 1)) == m.usualEffort(on: at.adding(days: 1)), "Light is on another day too")
        expect(m.savedPlan(on: at)?.exercises == light.exercises, "a coming day: other sets than it was saved with")
        expect(m.effort == .full, "a coming day's Light is on Today")
        // Normal and Light picked on Today don't take it away.
        m.chooseEffort(.maintain); m.chooseEffort(.full)
        expect(m.savedPlan(on: at)?.exercises == light.exercises && m.dayEffort(on: at) == .light, "Today's effort took a coming day's away")
        let data = try! JSONEncoder().encode(m.plans.plan(on: at)!)
        expect((try! JSONDecoder().decode(PlannedWorkout.self, from: data)).effort == .light, "Light is not saved")
        try! m.removePlan(on: at)
    }

    // Today's: Home is on it, and a pick there is the newer word.
    var plan = m.suggestedPlan(day, on: m.todayDate, effort: .light)
    let sets = plan.exercises
    plan.effort = .light
    try! m.savePlan(plan)
    expect(m.effort == .light && m.savedPlan(on: m.todayDate)?.exercises == sets, "today planned Light: Today is on \(m.effort)")
    expect(m.prefs.effort == .full, "Light for one workout is remembered for all")
    m.wake()
    expect(m.effort == .light, "today planned Light: \(m.effort) after another app")
    m.chooseEffort(.maintain)
    m.wake()
    expect(m.effort == .maintain && m.plans.plan(on: m.todayDate)?.effort == nil, "Maintain picked on Today over a planned Light: \(m.effort)")
    m.chooseEffort(.full)
    try! m.savePlan(plan)
    m.pickToday(normalizeDay(day).key)
    try! m.removePlan(on: m.todayDate)
    expect(m.effort == .full, "the Light plan is gone and Today is on \(m.effort)")
}

/// The effort of a workout that is done: its own line alone, what comes next, and all back with X.
@MainActor private func loggedEfforts(_ m: AppModel, _ expect: (Bool, String) -> Void) {
    guard let last = m.history.last(where: { m.effort(entry: $0.entry) == .full && $0.exercises.contains { $0.sets.count > 1 } }),
          m.history.count > 3 else { return }
    let before = m.text, place = m.place(entry: last.entry), coming = m.todayDate.adding(days: 1)
    func next() -> [[SetInput]] { last.exercises.map { m.suggestedSets($0.name, on: coming) } }
    let targets = next()
    m.setEffort(entry: last.entry, .light)
    expect(m.effort(entry: last.entry) == .light && m.place(entry: last.entry) == place, "a past workout: not on Light")
    expect(m.workout(entry: last.entry)?.exercises.map(\.sets) == last.exercises.map(\.sets), "a past workout: its sets changed")
    expect(zip(before.components(separatedBy: "\n"), m.text.components(separatedBy: "\n")).filter { $0 != $1 }.count == 1, "a past workout: more than one line changed")
    if ProcessInfo.processInfo.environment["SHOW"] == "1" {
        for (x, (a, b)) in zip(last.exercises, zip(targets, next())) { print(last.date.logText, x.name, x.sets.map(\.logText), a.map(\.logText), "->", b.map(\.logText)) }
    }
    expect(next() != targets, "a past workout on Light: what is suggested next is as before")
    m.setEffort(entry: last.entry, .full)
    expect(m.text == before && next() == targets, "a past workout: Normal again is not as before")
    m.setEffort(entry: last.entry, .maintain)
    m.revertLog(to: before, since: Date())
    expect(m.text == before && next() == targets, "a past workout: X doesn't bring it back")
}
