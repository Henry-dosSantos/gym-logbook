@testable import DossierCore
import Foundation
@testable import Model

/// The heart rate of a class, arriving after it was logged.
@MainActor func hearts() {
    let m = opened()
    let bout = CardioEntry(activity: .solidCore, place: .indoor, minutes: 50, classType: "S 50 · Full body", startTime: "11:00")
    let heart = ClassHeart(average: 132, highest: 168, zones: [HeartZone(from: nil, seconds: 600), HeartZone(from: 131, seconds: 900)])
    m.logClass(bout, name: "Solid Core")
    guard m.workoutFinished, m.todayCardio == [bout], let one = m.classesToRead(days: 7).first(where: { $0.bout == bout }) else {
        fail("a class just logged asks for its heart rate")
    }
    let bare = m.text

    // Not while a workout is staged or under way: Undo goes by the log as it was.
    m.startSession("Push")
    m.addHeart(heart, to: one)
    if m.text.contains("eartRate") || !m.classesToRead(days: 7).isEmpty { fail("a heart rate came in during a workout") }
    m.leaveWorkout()

    m.addHeart(heart, to: one)
    if m.todayCardio != [bout.with(heart)] || !m.workoutFinished { fail("the heart rate is on its class: \(m.todayCardio)") }
    if m.classesToRead(days: 7).contains(where: { $0.bout == bout }) { fail("it is read again") }
    if logForICloud(m.text) != logForICloud(bare) { fail("iCloud's copy changed") }
    guard m.saveNow() else { fail("not saved") }
    Disk.finish()
    if AppModel().todayCardio != [bout.with(heart)] { fail("after opening the app again") }
    print("A class gets its heart rate, and iCloud never does.")
}
