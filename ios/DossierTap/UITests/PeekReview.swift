import XCTest

/// A tap on a day of Today's week (`DayPeek`): opened on every day, changed from one day to another, closed each way,
/// tapped faster than it moves, scrolled with a slanted thumb, and tapped through to History; before, during and after
/// a workout. Run alone with TOUR_ONLY=final TOUR_PART=peek; same marks and films as the final review.
extension LaunchTour {
    func peekReview() {
        tab("today")
        pause(1)
        guard let week = weekOnToday() else { return }
        shot("before")
        for (n, day) in week.enumerated() {
            mark("morph day \(n + 1) opens"); day.tap(); pause(1.5)
            shot("day \(n + 1) open")
            mark("morph day \(n + 1) closes"); day.tap(); pause(1.3)
        }
        alive("every day")
        shot("closed again")
        mark("morph open before the slides"); week[1].tap(); pause(1.4)
        for (from, to) in [(1, 2), (2, 5), (5, 0), (0, 6), (6, 3)] {
            mark("morph slide \(from + 1) to \(to + 1)"); week[to].tap(); pause(1.4)
        }
        shot("after the slides")
        mark("morph closes by a tap beside")
        point(app.frame.width / 2, 96).tap(); pause(1.3)
        shot("closed beside")
        // Faster than it moves.
        mark("drag five days in a row")
        for n in [0, 3, 6, 2, 5] { week[n].tap() }
        pause(1.6)
        shot("after five days in a row")
        mark("drag closed while opening"); week[5].tap(); week[1].tap(); week[1].tap(); pause(1.4)
        shot("closed while opening")
        // A thumb's swipe over the open box: it scrolls, or nothing happens. It never closes it or changes the tab.
        mark("morph open to scroll"); week[1].tap(); pause(1.4)
        let y = week[1].screenPoint.y
        let low = point(app.frame.width * 0.62, y - 75), high = point(app.frame.width * 0.74, y - 235)
        mark("scroll in the box")
        low.press(forDuration: 0.03, thenDragTo: high, withVelocity: 700, thenHoldForDuration: 0); pause(1.2)
        shot("scrolled in the box")
        high.press(forDuration: 0.03, thenDragTo: low, withVelocity: 700, thenHoldForDuration: 0); pause(1)
        // The box itself: that day in History.
        mark("morph through to History"); point(app.frame.width * 0.4, y - 90).tap(); pause(2)
        alive("through to History")
        shot("the day in History")
        tab("today"); pause(1.2)
        shot("back on Today")
        peekInWorkout()
    }

    /// The seven days, left to right.
    private func weekOnToday() -> [XCUICoordinate]? {
        let names = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
        let days = app.buttons.matching(NSPredicate(format: names.map { "label BEGINSWITH '\($0), '" }.joined(separator: " OR ")))
        guard days.firstMatch.waitForExistence(timeout: 4) else { broken("no week on Today", "week"); dump("week"); return nil }
        var frames = days.allElementsBoundByIndex.map(\.frame).filter { $0.width > 20 }
        frames.sort { $0.minX < $1.minX }
        guard frames.count == 7 else { broken("\(frames.count) days in the week", "week"); dump("week"); return nil }
        log("WEEK " + frames.map { "\(Int($0.minX)),\(Int($0.minY)),\(Int($0.width)),\(Int($0.height))" }.joined(separator: " "))
        return frames.map { point($0.midX, $0.midY) }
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
