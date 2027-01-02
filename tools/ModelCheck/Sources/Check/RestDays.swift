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

    print("Rest day only, 23 phrases, none twice before all of them.")
}
