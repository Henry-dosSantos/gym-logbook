import DossierCore
import Foundation
@testable import Model

@MainActor func restDays() {
    let model = opened()
    let day = model.todayDate
    model.setSplit(.pushPullLegs)
    model.pickWorkout("Push", on: day)
    if model.idleRestDay { fail("training day gets a rest-day line") }
    model.pickToday(nil)
    if !model.idleRestDay { fail("rest day missing its line") }
    model.goAway(from: day, until: day.adding(days: 2))
    if model.tripToday == nil || model.idleRestDay { fail("Away should keep the trip card") }
    model.backEarly(on: day)
    model.pickToday(nil)
    if !model.idleRestDay { fail("rest day after coming back") }
    model.start("Push")
    if !model.today.started || model.idleRestDay { fail("started with nothing logged") }
    model.draft = SetInput(weight: .number(50), reps: 8)
    model.logDraft()
    if model.idleRestDay { fail("active workout") }
    if !model.finish() || model.idleRestDay { fail("finished workout") }

    let suite = UUID().uuidString
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    let approved = Set(RestDayPhrases.phrases)
    if approved.count != 23 { fail("missing or duplicate rest-day phrase") }
    var lastPhrase: String?
    for cycle in 0..<10 {
        var seen = Set<String>()
        for step in 0..<23 {
            let date = day.adding(days: (cycle * 23 + step) * 3)
            let phrase = RestDayPhrases.phrase(for: date, defaults: defaults)
            let reopened = UserDefaults(suiteName: suite)!
            if RestDayPhrases.phrase(for: date, defaults: reopened) != phrase { fail("phrase changed on relaunch") }
            if lastPhrase == phrase { fail("repeated the previous rest day's phrase") }
            seen.insert(phrase)
            lastPhrase = phrase
        }
        if seen != approved { fail("incomplete phrase rotation") }
    }

    illustratedRestDays(day, defaults)
    print("Rest day only, 23 phrases, none twice before all of them.")
}

private func illustratedRestDays(_ day: DayDate, _ defaults: UserDefaults) {
    let phrases = defaults.data(forKey: "restDayDoodle.phrases")
    if Set(RestScene.all).count != 6 { fail("six rest day pictures") }
    var previous: RestScene?
    for cycle in 0..<40 {
        var seen = Set<RestScene>()
        for step in 0..<6 {
            let date = day.adding(days: (cycle * 6 + step) * 4)
            let scene = RestDayRotation.scene(on: date, defaults: defaults)
            if scene != RestDayRotation.scene(on: date, defaults: defaults) { fail("the picture changed during the day") }
            if scene.style == previous?.style { fail("the same layout twice in a row") }
            if scene.pose == previous?.pose { fail("the dog lying the same way twice in a row") }
            seen.insert(scene)
            previous = scene
        }
        if seen != Set(RestScene.all) { fail("a picture came back before all six") }
    }
    if phrases != defaults.data(forKey: "restDayDoodle.phrases") { fail("the picture moved the phrase on") }

    for scene in RestScene.all {
        let (dog, chest) = (scene.dog, scene.chest)
        // Fur above and below the edge it lies on. A breath is anchored at the foot of the chest, which stays near that edge.
        if dog.y > -30 || dog.y + dog.height < 3 { fail("\(scene.image) does not lie on its edge") }
        if chest.y + chest.height > 6 || chest.x < dog.x || chest.maxX > dog.maxX { fail("\(scene.image) breathes outside itself") }
        if scene.style != .week, dog.x < 0 || dog.maxX > 360 || scene.ledge + dog.y < 0 { fail("\(scene.image) leaves the title") }
    }
    // The whole dog moves by exactly one tile, at every width.
    for width in [320.0, 335, 362, 382, 400, 433.5, 560] {
        let gap = 1440 / width
        let moved = RestScene.shift(saturday: 6, gap: gap) - RestScene.shift(saturday: 5, gap: gap)
        if abs(moved * width / 360 - (width + 4) / 7) > 0.01 { fail("the paw misses the gap before Saturday") }
        for pose in RestPose.allCases where RestScene(style: .week, pose: pose).dog.x + RestScene.shift(saturday: 5, gap: gap) < 120 {
            fail("no room for the next workout beside the dog")
        }
    }
    print("Six sleeping dogs, all six before one comes back, no layout or way of lying twice in a row.")
}
