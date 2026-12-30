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
    let scenes = RestScene.dogs + RestPose.allCases.map(RestScene.cat)
    let pictures = Set(scenes.map(\.image))
    if pictures.count != 7 { fail("six dogs and one cat") }
    let old = Data(#"{"style":"steps","pose":"left"}"#.utf8)
    guard let dog = try? JSONDecoder().decode(RestScene.self, from: old), dog.image == "RestDogLeftSteps"
    else { fail("lost the saved dog on upgrade") }
    var catPoses = Set<RestPose>()
    var previous: RestScene?
    for cycle in 0..<40 {
        var seen = Set<String>()
        for step in 0..<pictures.count {
            let date = day.adding(days: (cycle * pictures.count + step) * 4)
            let scene = RestDayRotation.scene(on: date, defaults: defaults)
            if scene != RestDayRotation.scene(on: date, defaults: defaults) { fail("the picture changed during the day") }
            if scene.style == previous?.style { fail("the same layout twice in a row") }
            if scene.pose == previous?.pose { fail("the pet lying the same way twice in a row") }
            if scene.animal == .cat {
                catPoses.insert(scene.pose)
                if scene.style != .steps || scene.mirrored != (scene.pose == .right) { fail("misplaced cat") }
            }
            seen.insert(scene.image)
            previous = scene
        }
        if seen != pictures { fail("a picture came back before all seven") }
    }
    if catPoses.count != 2 { fail("missing one direction for the cat") }
    if phrases != defaults.data(forKey: "restDayDoodle.phrases") { fail("the picture moved the phrase on") }

    let frames = CatBreath.frames
    let top = CatBreath.side * CatBreath.side - 1
    if frames.first != 0 || frames.last != 0 || Set(frames) != Set(0...top) { fail("incomplete cat breath") }
    if zip(frames, frames.dropFirst()).contains(where: { abs($0 - $1) > 2 }) { fail("jump in cat breath") }
    for row in [RestScene.dayRow, RestScene.DayRow(x: 80, size: 96), RestScene.DayRow(x: 12, size: 135)] {
        for pose in RestPose.allCases {
            let mirrored = pose == .right
            let body = row.cat(mirrored: mirrored)
            // Project the sprite's paw pixels back onto the original 114-point lettering.
            func x(_ pixel: Double) -> Double {
                let offset = pixel * body.width / 459
                let pageX = mirrored ? body.maxX - offset : body.x + offset
                return (pageX - row.x) * 114 / row.size
            }
            let support = mirrored ? 202.0...223.0 : 5.0...39.0
            let overlap = (body.y + 110 * body.height / 204) * 114 / row.size
            if !support.contains(x(43)) || !support.contains(x(77)) || !(102...126).contains(x(354))
                || !(1...3).contains(overlap) { fail("cat's paws missed the lettering") }
        }
    }
    for scene in scenes {
        let body = scene.body
        if body.y >= 0 || body.y + body.height < 3 { fail("\(scene.image) does not lie on its edge") }
        if scene.animal == .dog {
            guard let chest = scene.chest else { fail("missing dog chest") }
            if body.y > -30 { fail("dog below its edge") }
            if chest.y + chest.height > 6 || chest.x < body.x || chest.maxX > body.maxX { fail("\(scene.image) breathes outside itself") }
        }
        if scene.style != .week, body.x < 0 || body.maxX > 360 || scene.ledge + body.y < 0 { fail("\(scene.image) leaves the title") }
    }
    // The whole dog moves by exactly one tile, at every width.
    for width in [320.0, 335, 362, 382, 400, 433.5, 560] {
        let gap = 1440 / width
        let moved = RestScene.shift(saturday: 6, gap: gap) - RestScene.shift(saturday: 5, gap: gap)
        if abs(moved * width / 360 - (width + 4) / 7) > 0.01 { fail("the paw misses the gap before Saturday") }
        for scene in scenes where scene.style == .week && scene.body.x + RestScene.shift(saturday: 5, gap: gap) < 120 {
            fail("no room for the next workout beside the dog")
        }
    }
    print("Six sleeping dogs and one cat, all seven before one comes back, no layout or way of lying twice in a row.")
}
