import XCTest

/// Edit plan (`PlanEditor`): a day opened, sets tapped, numbers held and slid in the boxes and in the list, All sets, sets
/// and exercises added, taken out, moved and put together, each change undone, and the card closed every way. Run alone
/// with TOUR_ONLY=final TOUR_PART=planner; same marks and films as the final review.
extension LaunchTour {
    /// The exercises of the plan on screen, by their names' buttons.
    var planRows: XCUIElementQuery { app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'planRow.'")) }
    private var planOrder: [String] { planRows.allElementsBoundByIndex.map(\.identifier) }
    private func value(_ label: String) -> String { app.buttons[label].firstMatch.value as? String ?? "" }

    /// An exercise's name with all of it above the boxes.
    private func rowInReach(from first: Int = 0) -> XCUIElement? {
        planRows.allElementsBoundByIndex.dropFirst(first).first { $0.isHittable && $0.frame.minY > 150 && $0.frame.maxY < app.frame.height * 0.5 }
    }

    @discardableResult
    private func upcomingDay() -> Bool {
        tab("history")
        top()
        let days = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Planned' AND NOT (label CONTAINS ', Today')"))
        guard days.count > 0, days.element(boundBy: 0).isHittable else { broken("no coming day", "planner"); return false }
        tapMarked("morph coming day", days.element(boundBy: 0))
        return true
    }

    /// Held in the middle and slid up by `dy` points, slowly, then let go.
    private func slideNumber(_ name: String, _ e: XCUIElement, up dy: CGFloat) {
        let from = e.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        mark("drag \(name)")
        from.press(forDuration: 0.5, thenDragTo: from.withOffset(CGVector(dx: 0, dy: -dy)),
                   withVelocity: XCUIGestureVelocity(rawValue: 90), thenHoldForDuration: 0.3)
        pause(settle)
        alive(name)
    }

    func planReview() {
        tab("today")
        shot("week on Today")
        guard upcomingDay() else { return }
        shot("month")
        guard step("plan card opens", ["Plan day", "Edit plan"]) else { return }
        shot("plan card")
        dump("plan card")
        guard planRows.count > 1 else { return broken("no exercises in the plan", "planner rows") }

        // A set into the boxes, another one, one lower than the boxes reach, and the list left where it was.
        let first = app.buttons["Set 1 weight"].firstMatch
        let y = first.frame.minY
        tapMarked("morph set 1 picked", first)
        shot("set 1 picked")
        // A small phone glides up as far as it takes to show the next set too.
        log("PLAN first set moved \(Int(first.frame.minY - y))")
        if app.frame.height > 800, abs(first.frame.minY - y) > 2 { broken("the list moved for a set that was in view", "set 1 picked") }
        guard let weight = numberTile("Weight"), let reps = numberTile("Reps") else { return broken("no boxes", "boxes") }
        let second = app.buttons["Set 2 reps"].firstMatch
        if second.exists, second.frame.maxY < weight.frame.minY - 90 {
            tapMarked("morph set 2 picked", second); shot("set 2 picked")
            tapMarked("morph set 1 again", first)
        } else { broken("the set after the picked one is under the boxes", "set 2 picked") }

        // Hold and slide: in the box, then in the list. Back to where it was takes the step of Undo away again.
        let was = value("Set 1 weight")
        slideNumber("weight in the box", weight, up: 60)
        let slid = value("Set 1 weight")
        log("PLAN weight \(was) -> \(slid)")
        if slid == was { broken("sliding the weight changed nothing", "slide") }
        shot("weight slid")
        slideNumber("reps in the box", reps, up: 40)
        step("morph undo reps", ["Undo"])
        step("morph undo weight", ["Undo"])
        if value("Set 1 weight") != was { broken("Undo left \(value("Set 1 weight")), not \(was)", "undo") }
        if app.buttons["Undo"].exists { broken("Undo is still there with nothing to undo", "undo") }
        slideNumber("weight in the list", first, up: 50)
        log("PLAN list slide \(was) -> \(value("Set 1 weight"))")
        if value("Set 1 weight") == was { broken("sliding a number in the list changed nothing", "list slide") }

        // The buttons, one step each, and typing.
        step("morph plus", ["Increase weight"]); step("morph minus", ["Decrease weight"])
        tapMarked("weight pad opens", weight)
        shot("weight pad")
        keys("plan weight", "165")
        shot("weight typed")
        step("close weight pad", ["Done"])
        if !value("Set 1 weight").contains("165") { broken("typing 165 left \(value("Set 1 weight"))", "typed") }
        tapMarked("reps pad opens", reps)
        shot("reps pad")
        closeCard("reps pad")
        if step("range card", ["Range"]) { shot("range card"); closeCard("range card") }
        step("morph kilograms", ["Switch between pounds and kilograms"]); shot("kilograms")
        step("morph pounds", ["Switch between pounds and kilograms"])

        // Every set together.
        step("morph all sets", ["All sets"])
        shot("all sets")
        if let all = numberTile("Weight") { slideNumber("all weights", all, up: 40); shot("all sets slid") }
        step("morph all sets off", ["All sets"])
        step("morph set added", ["Add set"]); shot("set added")
        if let gone = find(["Remove set"], wait: 1) { tapMarked("morph set removed", gone); shot("set removed") }
        step("morph undo removal", ["Undo"])

        // The last sets of the page: they must come up over the boxes, and the list glide back as the boxes go.
        for _ in 0..<2 { mark("scroll plan down"); point(app.frame.width * 0.5, app.frame.height * 0.42).press(forDuration: 0.03,
            thenDragTo: point(app.frame.width * 0.56, app.frame.height * 0.14), withVelocity: 900, thenHoldForDuration: 0); pause(1.4) }
        shot("plan end")
        step("morph boxes close at the end", ["Close the boxes"])
        shot("boxes closed")
        let low = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Set ' AND label ENDSWITH ' weight'")).allElementsBoundByIndex
            .last { $0.isHittable && $0.frame.maxY < app.frame.height - 60 }
        if let low {
            tapMarked("morph low set picked", low)
            shot("low set picked")
            log("PLAN low set now at \(Int(low.frame.minY)) to \(Int(low.frame.maxY))")
            if let box = numberTile("Weight"), low.frame.maxY > box.frame.minY - 90 { broken("the picked set is under the boxes", "low set picked") }
            step("morph boxes close", ["Close the boxes"])
        }
        planMoves()
        planCloses()
    }

    /// Exercises moved, joined, split, taken out and added, each undone.
    private func planMoves() {
        for _ in 0..<3 { mark("scroll plan up"); point(app.frame.width * 0.5, app.frame.height * 0.35).press(forDuration: 0.03,
            thenDragTo: point(app.frame.width * 0.45, app.frame.height * 0.8), withVelocity: 1200, thenHoldForDuration: 0); pause(1) }
        let before = planOrder
        guard before.count > 1 else { return }
        let grip = planRows.element(boundBy: 0), next = planRows.element(boundBy: 1)
        let from = grip.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.5))
        let card = next.frame.minY - grip.frame.minY
        // Past the last quarter of the next one, the outline over its middle on the way.
        reorder("plan exercise past the next", from, past: from.withOffset(CGVector(dx: 0, dy: min(card * 1.4, app.frame.height * 0.62))))
        log("PLAN order \(before) -> \(planOrder)")
        if planOrder == before { broken("holding a name and moving it changed nothing", "plan move") }
        step("morph undo move", ["Undo"])
        if planOrder != before { broken("Undo did not put the exercise back", "plan move undone") }
        // Onto the middle of the next: a superset.
        let height = card * 0.95
        reorder("plan superset joined", grip.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.5)),
                past: grip.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.5)).withOffset(CGVector(dx: 0, dy: height)))
        if step("morph superset split", ["Split superset"]) {
            shot("plan split")
            step("morph undo split", ["Undo"])
            shot("plan superset")
            step("morph undo join", ["Undo"])
        } else { broken("dropping one exercise on another made no superset", "plan superset") }
        carry("plan exercise to the edge", planRows.element(boundBy: 0), downTo: app.frame.height - 40)
        step("morph undo carry", ["Undo"])
        for _ in 0..<2 { mark("scroll plan top"); point(app.frame.width * 0.5, app.frame.height * 0.35).press(forDuration: 0.03,
            thenDragTo: point(app.frame.width * 0.45, app.frame.height * 0.8), withVelocity: 1200, thenHoldForDuration: 0); pause(1) }
        if let row = rowInReach() {
            sideways("plan exercise swiped", row, by: -150)
            shot("plan exercise swiped")
            step("morph plan exercise removed", ["Remove exercise"])
            shot("plan exercise removed")
            step("morph undo removed exercise", ["Undo"])
        } else { log("NOT FOUND an exercise to swipe") }
        if let boxes = exact("Close the boxes") { tapMarked("morph boxes away before adding", boxes) }
        if step("add exercise card", ["Add exercise"], scroll: true) {
            shot("add exercise card")
            let choice = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Calf' OR label BEGINSWITH 'Leg' OR label BEGINSWITH 'Lat' OR label BEGINSWITH 'Face'")).allElementsBoundByIndex
                .first { $0.isHittable && !$0.identifier.hasPrefix("planRow.") }
            if let choice { tapMarked("close exercise picked", choice); shot("exercise added"); step("morph undo added", ["Undo"]) }
            else { log("NOT FOUND an exercise to add"); dump("add exercise card"); closeCard("add exercise card") }
        }
        step("morph boxes away", ["Close the boxes"], wait: 1)
    }

    /// Another workout, a rest day and back; the card pulled shut with a change, opened again, and that change taken back.
    private func planCloses() {
        for _ in 0..<4 { mark("scroll plan to its top"); point(app.frame.width * 0.5, app.frame.height * 0.35).press(forDuration: 0.03,
            thenDragTo: point(app.frame.width * 0.45, app.frame.height * 0.8), withVelocity: 1200, thenHoldForDuration: 0); pause(0.8) }
        let names = app.buttons.matching(NSPredicate(format: "label IN {'Push', 'Pull', 'Legs'}"))
        func day() -> XCUIElement? { names.allElementsBoundByIndex.first { $0.isHittable && $0.frame.minY < app.frame.height * 0.35 } }
        if let name = day() {
            let now = name.label
            tapMarked("workout names card", name)
            shot("workout names card")
            if let rest = exact("Rest day") { tapMarked("close picked rest day", rest); shot("rest day") } else { closeCard("workout names card") }
            if let undo = exact("Undo") { tapMarked("morph undo rest day", undo) }
            if day()?.label != now { broken("Undo did not bring \(now) back", "rest day undone") }
        } else { log("NOT FOUND the workout's name"); dump("workout name") }
        let set = app.buttons["Set 1 weight"].firstMatch
        guard set.exists, set.isHittable else { return broken("no first set to change", "plan closes") }
        slideNumber("weight before closing", set, up: 40)
        let kept = value("Set 1 weight")
        shot("before closing")
        let grabber = app.buttons["Dismiss"].firstMatch
        if grabber.exists, grabber.isHittable {
            let start = grabStart(grabber)
            markDragShut("plan card", grabber)
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: reach(grabber, 600))))
            pause(closing); alive("plan card pulled shut")
        }
        if !tabBarReady { broken("the changed plan did not close by a pull", "plan pulled shut"); recover("plan") }
        shot("after a pull")
        guard step("plan card opens again", ["Plan day", "Edit plan"]) else { return }
        log("PLAN kept \(kept), reads \(value("Set 1 weight"))")
        if value("Set 1 weight") != kept { broken("the change was not kept", "plan kept") }
        // One exercise of the day tapped: it opens with its first set in the boxes.
        step("close plan card done", ["Done"])
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS 'lb' AND NOT (label BEGINSWITH 'Set ')")).allElementsBoundByIndex.last { $0.isHittable && $0.frame.maxY < app.frame.height - 90 }
        if let row { tapMarked("plan card opens at an exercise", row); shot("plan at an exercise"); closeCard("plan at an exercise") }
        if step("plan card opens to reset", ["Plan day", "Edit plan"]), let name = day() {
            tapMarked("workout names card again", name)
            step("close reset", ["Reset this day"])
            shot("day reset")
            step("close plan card reset", ["Done"])
        }
        recover("plan")
        shot("history after")
        tab("today")
        shot("today after")
    }
}
