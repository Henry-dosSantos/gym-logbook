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
    var previous: RestStyle?
    for cycle in 0..<20 {
        var bag = Set<RestStyle>()
        for step in 0..<3 {
            let date = day.adding(days: (cycle * 3 + step) * 4)
            let style = RestDayRotation.style(on: date, defaults: defaults)
            if style == previous || !bag.insert(style).inserted { fail("duplicate illustration") }
            if style != RestDayRotation.style(on: date, defaults: defaults) { fail("changed illustration") }
            let reduced = step == 1
            if RestDayRotation.enter(on: date, reduced: reduced, defaults: defaults) == reduced { fail("motion policy") }
            if RestDayRotation.enter(on: date, reduced: false, defaults: defaults) { fail("replayed entrance") }
            previous = style
        }
        if bag != Set(RestStyle.allCases) { fail("incomplete illustration cycle") }
    }
    if phrases != defaults.data(forKey: "restDayDoodle.phrases") { fail("changed phrase with illustration") }

    for style in RestStyle.allCases {
        let rig = RestMotion(style: style)
        for i in 0...576 {
            let parts = rig.frame(at: Double(i) / 120)
            for p in parts where ![p.p.x,p.p.y,p.sx,p.sy,p.angle].allSatisfy({ $0.isFinite }) {
                fail("non-finite bone")
            }
        }
        let resting = rig.frame(at: 4.8)
        let inhale = rig.frame(at: 4.8, breath: 1)
        for (a,b) in zip(resting,inhale) {
            if a.p.x != b.p.x || a.p.y != b.p.y || (a.sy != b.sy) != (a.layer == "Ribs") {
                fail("breathing displaced a contact")
            }
        }
        for p in rig.frame(at: 3.08) where p.image == "Paw" || p.image == "Hind" {
            let compressed = rig.frame(at: 3.20).first { $0.layer == p.layer }
            if compressed?.p.x != p.p.x || compressed?.p.y != p.p.y { fail("sliding foot") }
        }
    }
    let c = RestMotion(style: .steps)
    // Heel, elbow and chin on the actual flats in SF Heavy's 1000-unit grid.
    for (pixel, lo, hi) in [(201,53,340),(662,929,1093),(1170,1784,1975)] {
        let x = (c.origin + c.scale * Double(pixel) - 130) / 0.114
        if x < Double(lo) || x > Double(hi) { fail("Steps contact outside ink") }
    }
    let widths: [Double] = [320, 375, 440, 382, 433.5, 669]
    for width in widths {
        for saturday in [5,6] {
            let b = RestMotion(style: .week, tileGap: 1440 / width, saturday: saturday)
            let toe = (b.origin + b.scale * 840) * width / 360
            let target: Double = Double(saturday) * (width + 4) / 7 - 2
            if abs(toe - target) > 0.01 { fail("week toe over label") }
        }
    }
    print("Illustrations shuffle independently, settle once, stay planted and respect Reduce Motion.")
}
