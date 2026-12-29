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

    let approved = Set(RestDayScene.phrases)
    if approved.count != 23 { fail("missing or duplicate rest-day phrase") }
    var lastPhrase: String?
    for cycle in 0..<10 {
        var seen = Set<String>()
        for step in 0..<23 {
            let date = day.adding(days: (cycle * 23 + step) * 3)
            let phrase = RestDayScene.phrase(for: date, defaults: defaults)
            let reopened = UserDefaults(suiteName: suite)!
            if RestDayScene.phrase(for: date, defaults: reopened) != phrase { fail("phrase changed on relaunch") }
            if lastPhrase == phrase { fail("repeated the previous rest day's phrase") }
            seen.insert(phrase)
            lastPhrase = phrase
        }
        if seen != approved { fail("incomplete phrase rotation") }
    }

    // Allow for the caption on small and large phones and the closed and open Duo.
    let tile = RestDayScene.tile
    for size in [CGSize(width: 335, height: 196), CGSize(width: 400, height: 421),
                 CGSize(width: 342, height: 193), CGSize(width: 420, height: 299),
                 CGSize(width: 605, height: 323), CGSize(width: 335, height: 92)] {
        for scale in [CGFloat(2), CGFloat(3)] {
            let rect = RestDayScene.placement(in: size, scale: scale)
            let pitch = rect.width * scale / tile.width
            if !CGRect(origin: .zero, size: size).contains(rect) || pitch < 1 ||
                pitch != pitch.rounded() || rect.height * scale != pitch * tile.height {
                fail("rest art does not fit the pixel grid at \(size), \(scale)x")
            }
        }
    }
    // Force all three twitches to overlap the first Z. The ribs must keep
    // moving every 4.7 seconds and the Z must stay on alternate exhales.
    var parts = RestDayScene.motions()
    for i in 1...3 { parts[i].remaining = 2_700 }
    var elapsed = 0
    var inhales: [Int] = [], starts: [Int] = [], ends: [Int] = []
    var visited = Set(parts.map(\.row))
    while elapsed < 18_800 {
        guard let delay = parts.map(\.remaining).min(), delay > 0 else { fail("motion stalled") }
        elapsed += delay
        for i in parts.indices where parts[i].advance(by: delay) {
            let row = parts[i].row
            if row == 8 { inhales.append(elapsed) }
            if row == 19 { starts.append(elapsed) }
            if row == 18 { ends.append(elapsed) }
            visited.insert(row)
        }
        if elapsed == 2_700 && parts.map(\.row) != [8, 10, 13, 16, 19] { fail("twitched out of turn") }
    }
    if inhales != [2_110, 6_810, 11_510, 16_210] || starts != [2_700, 12_100] || ends != [4_700, 14_100]
        || visited != Set(RestDayScene.frameRows) {
        fail("breathing, twitches or Z out of time")
    }
    for row in RestDayScene.frameRows {
        let light = RestDayScene.sheetRow(row, dark: false)
        if RestDayScene.sheetRow(row, dark: true) != row || light != (row <= 18 ? row : row + 9) {
            fail("wrong appearance for sprite row")
        }
    }
    print("Rest day only, nine scenes, 23 phrases, whole display pixels and one Z every other breath.")
}
