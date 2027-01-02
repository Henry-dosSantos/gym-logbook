import XCTest

/// A tap on a day of Today's week (`DayPeek`): opened on every day, changed from one day to another, closed each way,
/// tapped faster than it moves, scrolled with a slanted thumb, and tapped through to History; before, during and after
/// a workout. Run alone with TOUR_ONLY=final TOUR_PART=peek; same marks and films as the final review.
extension LaunchTour {
    func peekReview() {
        tab("today")
        pause(1)
        guard let week = weekOnToday() else { return }
        let detail = app.descendants(matching: .any).matching(identifier: "today.week.detail").firstMatch
        let initial = week.map(\.screenPoint)
        shot("before")
        for (n, day) in week.enumerated() {
            mark("morph day \(n + 1) opens"); day.tap(); pause(1.5)
            XCTAssertTrue(detail.exists, "Weekday \(n + 1) should show one workout in the home card")
            checkWeekPositions(initial, selected: n)
            shot("day \(n + 1) open")
            mark("morph day \(n + 1) closes"); day.tap(); pause(1.3)
            XCTAssertFalse(detail.exists, "Tapping the same day should restore Today")
        }
        alive("every day")
        shot("closed again")
        mark("morph open before the slides"); week[1].tap(); pause(1.4)
        for (from, to) in [(1, 2), (2, 5), (5, 0), (0, 6), (6, 3)] {
            mark("morph slide \(from + 1) to \(to + 1)"); week[to].tap(); pause(1.4)
        }
        shot("after the slides")
        mark("morph closes by a tap beside")
        point(6, app.frame.height * 0.4).tap(); pause(1.3)
        shot("closed beside")
        // Faster than it moves.
        mark("drag five days in a row")
        for n in [0, 3, 6, 2, 5] { week[n].tap() }
        pause(1.6)
        XCTAssertTrue(detail.exists)
        checkWeekPositions(initial, selected: 5)
        shot("after five days in a row")
        mark("drag closed while opening"); week[5].tap(); week[1].tap(); week[1].tap(); pause(1.4)
        XCTAssertFalse(detail.exists, "An interrupted close must leave no old card")
        shot("closed while opening")
        // A thumb's swipe over the open card: it scrolls, or nothing happens. It never closes it or changes the tab.
        mark("morph open to scroll"); week[1].tap(); pause(1.4)
        let y = week[1].screenPoint.y
        let low = point(app.frame.width * 0.62, y - 75), high = point(app.frame.width * 0.74, y - 235)
        mark("scroll in the card")
        low.press(forDuration: 0.03, thenDragTo: high, withVelocity: 700, thenHoldForDuration: 0); pause(1.2)
        shot("scrolled in the box")
        high.press(forDuration: 0.03, thenDragTo: low, withVelocity: 700, thenHoldForDuration: 0); pause(1)
        // The card itself: that day in History.
        mark("morph through to History"); point(app.frame.width * 0.4, y - 90).tap(); pause(2)
        alive("through to History")
        shot("the day in History")
        tab("today"); pause(1.2)
        shot("back on Today")
        peekInWorkout()
    }

    private var weekdayButtons: XCUIElementQuery {
        let names = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
        return app.buttons.matching(NSPredicate(format: names.map { "label BEGINSWITH '\($0), '" }.joined(separator: " OR ")))
    }

    private func checkWeekPositions(_ initial: [CGPoint], selected: Int) {
        let buttons = weekdayButtons.allElementsBoundByIndex.filter { $0.frame.width > 20 }
            .sorted { $0.frame.minX < $1.frame.minX }
        XCTAssertEqual(buttons.count, initial.count)
        for (i, button) in buttons.prefix(initial.count).enumerated() {
            XCTAssertEqual(button.frame.midX, initial[i].x, accuracy: 1)
            XCTAssertEqual(button.frame.midY, initial[i].y, accuracy: 1)
            XCTAssertEqual(button.isSelected, i == selected)
        }
    }

    /// The seven days, left to right, scrolled clear of the button pinned under the page and the tabs.
    private func weekOnToday() -> [XCUICoordinate]? {
        let days = weekdayButtons
        guard days.firstMatch.waitForExistence(timeout: 4) else { broken("no week on Today", "week"); dump("week"); return nil }
        var frames = weekFrames(days)
        for _ in 0..<5 {
            let over = (frames.map(\.maxY).max() ?? 0) - weekFloor()
            guard over > 0 else { break }
            // A thumb's swipe: slanted, over the plan.
            let from = point(app.frame.width * 0.6, app.frame.height * 0.52)
            let to = point(app.frame.width * 0.7, app.frame.height * 0.52 - min(220, max(60, over + 30)))
            from.press(forDuration: 0.03, thenDragTo: to, withVelocity: 600, thenHoldForDuration: 0.1)
            pause(1)
            frames = weekFrames(days)
        }
        guard frames.count == 7 else { broken("\(frames.count) days in the week", "week"); dump("week"); return nil }
        if let low = frames.map(\.maxY).max(), low > weekFloor() { broken("the week can't be scrolled into view", "week") }
        log("WEEK " + frames.map { "\(Int($0.minX)),\(Int($0.minY)),\(Int($0.width)),\(Int($0.height))" }.joined(separator: " "))
        return frames.map { point($0.midX, $0.midY) }
    }

    private func weekFrames(_ days: XCUIElementQuery) -> [CGRect] {
        days.allElementsBoundByIndex.map(\.frame).filter { $0.width > 20 }.sorted { $0.minX < $1.minX }
    }

    /// The top of what covers the page's foot: the pinned button where there is one, or the tabs.
    private func weekFloor() -> CGFloat {
        let labels = ["Start ", "Train anyway", "Back to workout"]
        let pinned = app.buttons.matching(NSPredicate(format: labels.map { "label BEGINSWITH '\($0)'" }.joined(separator: " OR ")))
            .firstMatch
        return min(app.buttons["tab.today"].frame.minY - 6, pinned.exists ? pinned.frame.minY : .infinity)
    }

    private func peekInWorkout() {
        guard step("start workout", ["Start ", "Continue workout"], scroll: true) else { return }
        workoutTop()
        for n in 1...2 { step("log set \(n)", ["Log set"]) }
        recover("log set")
        tab("today"); pause(1.2)
        if let week = weekOnToday(), let today = todayIndex() {
            mark("morph today opens in a workout"); week[today].tap(); pause(1.5)
            shot("today in a workout")
            let next = today == 0 ? 1 : today - 1
            mark("morph slide in a workout"); week[next].tap(); pause(1.4)
            shot("another day in a workout")
            mark("morph closes in a workout"); week[next].tap(); pause(1.3)
        }
        guard step("back to workout", ["Back to workout"]) else { return }
        workoutTop()
        guard step("finish question", ["Finish workout"]) else { return }
        if let yes = find(["Finish"], wait: 2) { tapMarked("summary opens", yes) }
        pause(1.5)
        closeCard("summary")
        recover("summary")
        tab("today"); pause(1.2)
        if let week = weekOnToday(), let today = todayIndex() {
            mark("morph today opens when finished"); week[today].tap(); pause(1.5)
            shot("today when finished")
            mark("morph closes when finished"); week[today].tap(); pause(1.3)
            shot("finished and closed")
        }
    }

    private func todayIndex() -> Int? {
        let day = Calendar(identifier: .gregorian).component(.weekday, from: Date()) - 1
        return day
    }
}
