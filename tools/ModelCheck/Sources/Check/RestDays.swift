import DossierCore
import Foundation
@testable import Model

@MainActor func restDays() {
    let model = opened()
    let day = model.todayDate
    model.setSplit(.pushPullLegs)
    model.pickWorkout("Push", on: day)
    if model.idleRestDay { fail("training day shows the dog") }
    model.pickToday(nil)
    if !model.idleRestDay { fail("rest day missing the dog") }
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
    var previous: RestDayScene?
    for cycle in 0..<20 {
        var pairs = Set<RestDayScene>()
        for round in 0..<3 {
            var poses = Set<RestDayScene.Pose>(), settings = Set<RestDayScene.Setting>()
            for step in 0..<3 {
                let date = day.adding(days: 2 * (cycle * 9 + round * 3 + step))
                let scene = RestDayScene.pick(for: date, defaults: defaults)
                if scene != RestDayScene.pick(for: date, defaults: UserDefaults(suiteName: suite)!) {
                    fail("rest scene changed on the same day")
                }
                if scene.pose == previous?.pose || scene.setting == previous?.setting { fail("back-to-back repeat") }
                poses.insert(scene.pose)
                settings.insert(scene.setting)
                pairs.insert(scene)
                previous = scene
            }
            if poses.count != 3 || settings.count != 3 { fail("incomplete rest-day round") }
        }
        if pairs.count != 9 { fail("incomplete rest-day cycle") }
    }

    // The art's available space, after the controls and phone or Duo margins.
    let tile = RestDayScene.tile
    for size in [CGSize(width: 335, height: 217), CGSize(width: 400, height: 442),
                 CGSize(width: 342, height: 214), CGSize(width: 420, height: 320),
                 CGSize(width: 605, height: 344), CGSize(width: 335, height: 92)] {
        for scale in [CGFloat(2), CGFloat(3)] {
            let rect = RestDayScene.placement(in: size, scale: scale)
            let pitch = rect.width * scale / tile.width
            if !CGRect(origin: .zero, size: size).contains(rect) || pitch < 1 ||
                pitch != pitch.rounded() || rect.height * scale != pitch * tile.height {
                fail("rest art does not fit the pixel grid at \(size), \(scale)x")
            }
        }
    }
    print("Rest day only, all nine scenes, no back-to-back repeats and whole display pixels.")
}
