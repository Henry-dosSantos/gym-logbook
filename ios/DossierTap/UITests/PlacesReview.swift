import XCTest

/// The user's own places: added, renamed, taken off and put back in Settings, then picked on Today, on the workout page and
/// its options card, and filtered in Progress. Run alone with TOUR_ONLY=final TOUR_PART=places; same marks and films as
/// the final review.
extension LaunchTour {
    func placesReview() {
        tab("settings")
        guard step("Settings Places", ["Places"], scroll: true) else { return }
        shot("places")
        addPlace("iron temple downtown")
        shot("own place added")
        expectRow("Iron Temple Downtown")
        // Two letters over the limit: the field stops, says so, and what it shows is what is saved.
        addPlace("iron temple strength club east x")
        shot("longest name")
        expectRow("Iron Temple Strength Club East")
        if option("Iron Temple Downtown", "Change icon", as: "morph icon card opens") {
            shot("icons")
            if let box = app.textFields.allElementsBoundByIndex.last(where: \.isHittable) {
                box.tap(); box.typeText("tree"); pause(1)
                shot("icons searched")
            }
            step("morph icon picked", ["Tree"])
            shot("icon changed")
        }
        addPlace("work")
        option("Work", "Remove", as: "morph place removed")
        if exact("Put Work back", wait: 1) != nil { broken("a place never used is still offered", "work") }
        option("Home", "Remove", as: "morph place with workouts removed")
        shot("home removed")
        expect("Put Home back")
        step("morph place put back", ["Put Home back"])
        shot("home put back")
        if option("Home", "Rename", as: "rename place card") {
            shot("rename card")
            retypePlace("apartment")
            step("morph name taken", ["Rename"])
            shot("name taken")
            retypePlace("garage gym")
            if let go = exact("Rename") { tapMarked("morph place renamed", go) }
            shot("renamed")
            expectRow("Garage Gym")
        }
        back("Places")

        tab("today")
        top(1)
        pickPlace("today", "Iron Temple Downtown")
        guard step("start workout", ["Start ", "Continue workout"], scroll: true) else { return }
        workoutTop()
        expect("Place, Iron Temple Downtown")
        step("morph log set", ["Log set"])
        allowNotifications()
        workoutTop()
        pickPlace("workout", "Garage Gym")
        if step("options card opens", ["Workout options"]) {
            shot("options card")
            if let own = exact("Iron Temple Downtown") { tapMarked("morph options place", own) }
            shot("options card picked")
            closeCard("options card")
        }
        expect("Place, Iron Temple Downtown")

        // An exercise done at the gym, at the renamed place and now at the new one.
        tab("progress")
        if step("exercise chart", ["Bench", "Weighted Chin Ups", "Squats"], scroll: true) {
            if step("morph places filter", ["Places shown"], scroll: true) {
                shot("places filter")
                if let garage = exact("Garage Gym") { tapMarked("morph garage shown", garage) }
                shot("garage shown")
                step("morph places filter closes", ["Places shown"])
            }
        }
        recover("progress")
    }

    /// A place's row: its name, with "Not set" after it while places switch by themselves.
    private func placeRow(_ name: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label ==[c] %@ OR label BEGINSWITH[c] %@", name, name + ", ")).firstMatch
    }

    private func expectRow(_ name: String) {
        if !placeRow(name).waitForExistence(timeout: 2) { broken("no row for \(name)", name) }
    }

    /// Holds a place's row and picks from the menu that opens.
    @discardableResult
    private func option(_ name: String, _ action: String, as mark: String) -> Bool {
        let row = placeRow(name)
        guard row.waitForExistence(timeout: 3) else { broken("no row for \(name)", name); return false }
        row.press(forDuration: 0.7); pause(1)
        shot("\(name) options")
        guard let pick = exact(action) else { broken("no \(action) for \(name)", name); return false }
        tapMarked(mark, pick)
        return true
    }

    private func expect(_ label: String) {
        if !app.buttons.matching(NSPredicate(format: "label ==[c] %@", label)).firstMatch.waitForExistence(timeout: 2) {
            broken("no \(label)", label)
        }
    }

    private func pickPlace(_ page: String, _ name: String) {
        let icon = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Place, '")).firstMatch
        guard icon.waitForExistence(timeout: 3) else { broken("no place button", page); return }
        tapMarked("morph \(page) place opens", icon)
        shot("\(page) place")
        if let choice = exact(name) { tapMarked("morph \(page) place picked", choice) } else { broken("no \(name) to pick", page) }
        shot("\(page) place picked")
    }

    private func retypePlace(_ text: String) {
        let box = app.textFields.allElementsBoundByIndex.last { $0.isHittable } ?? app.textFields.firstMatch
        box.tap(); pause(1.5)
        let old = (box.value as? String) ?? ""
        box.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count) + text)
        pause(1)
    }

    private func addPlace(_ name: String) {
        guard step("add place card", ["Add a place"], scroll: true) else { return }
        retypePlace(name)
        shot("add card")
        guard let go = exact("Add") else { log("NOT FOUND Add"); dump("add"); return }
        tapMarked("morph \(name) added", go)
    }
}
