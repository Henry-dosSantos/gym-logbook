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
    // Force a nose twitch during an inhale and an ear and tail twitch at the
    // same instant. None of them may delay, skip or restart a breath.
    var parts = RestDayScene.motions()
    parts[1].remaining = 1_500
    parts[2].remaining = 1_500
    parts[3].remaining = 920
    var elapsed = 0
    var breaths: [Int] = []
    var visited = Set(parts.map(\.row))
    while elapsed < 4_700 {
        guard let delay = parts.map(\.remaining).min(), delay > 0 else { fail("motion stalled") }
        elapsed += delay
        for i in parts.indices where parts[i].advance(by: delay) {
            if i == 0 { breaths.append(parts[i].row) }
            visited.insert(parts[i].row)
        }
        if elapsed == 1_500 && parts.map(\.row) != [8, 12, 15, 17] { fail("twitched out of turn") }
    }
    if elapsed != 4_700 || breaths != [7, 8, 9, 10, 9, 8, 7, 6] || visited != Set(6...19)
        || parts.contains(where: { $0.row != $0.rest }) {
        fail("the four parts did not loop independently")
    }
    print("Rest day only, all nine scenes, whole display pixels and independent movements.")
}
