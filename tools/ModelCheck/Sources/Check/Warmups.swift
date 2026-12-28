@testable import DossierCore
import Foundation
@testable import Model

/// Warm-ups filled in with one tap, taken back, and deleted all at once with Undo.
@MainActor func filledWarmups() {
    let m = opened()
    func lb(_ w: Double, _ reps: Int) -> SetInput { SetInput(weight: .number(w), reps: reps) }
    func expect(_ holds: Bool, _ what: String) { if !holds { fail("\(what): \(m.today), warm-ups \(m.currentWarmups.map(\.logText)), on screen \(m.current ?? "nothing")") } }
    func fill(_ what: String) -> [SetInput] {
        m.draft = lb(225, 5)
        let before = m.currentWarmups.count, count = m.fillRamp()
        expect(count > 1 && m.currentWarmups.count == before + count, what)
        return m.currentWarmups
    }
    m.start("Zz day")
    m.addToToday(["Zz Barbell Press"])
    m.select("Zz Barbell Press")

    // The very first thing logged today: with it gone the workout is as it was, and Undo still brings it all back.
    var filled = fill("filled in")
    m.unfillRamp(filled.count)
    expect(m.currentWarmups.isEmpty && m.current == "Zz Barbell Press", "Undo right after")
    filled = fill("filled in again")
    var log = m.text
    m.deleteWarmups(of: "Zz Barbell Press")
    expect(m.currentWarmups.isEmpty && m.current == "Zz Barbell Press", "all deleted")
    m.restoreWarmups(filled, of: "Zz Barbell Press", at: 0)
    expect(m.currentWarmups == filled && m.text == log, "all back")

    // One typed before the fill stays when the fill is taken back.
    m.deleteWarmups(of: "Zz Barbell Press")
    m.setWarmupMode(true)
    m.draft = lb(45, 12)
    _ = m.logWarmupDraft()
    expect(m.currentWarmups == [lb(45, 12)] && m.restEnds != nil, "one typed, and its rest")
    m.setWarmupMode(false)
    filled = fill("the rest filled in")
    m.unfillRamp(filled.count - 1)
    expect(m.currentWarmups == [lb(45, 12)], "the typed one stays")
    m.deleteWarmups(of: "Zz Barbell Press")
    expect(m.currentWarmups.isEmpty && m.restEnds == nil, "its rest ends with it")

    // After working sets: they stay as they are, and so does their rest.
    filled = fill("filled in for the sets")
    m.draft = lb(225, 5)
    m.logDraft()
    let end = m.restEnds
    log = m.text
    m.deleteWarmups(of: "Zz Barbell Press")
    expect(m.currentWarmups.isEmpty && m.currentSets == [lb(225, 5)] && m.restEnds == end, "only the warm-ups go")
    m.restoreWarmups(filled, of: "Zz Barbell Press", at: 0)
    expect(m.currentWarmups == filled && m.currentSets == [lb(225, 5)] && m.text == log, "back beside the set")

    // With another set logged before Undo, that set stays too.
    m.deleteWarmups(of: "Zz Barbell Press")
    m.draft = lb(230, 4)
    m.logDraft()
    m.restoreWarmups(filled, of: "Zz Barbell Press", at: 0)
    expect(m.currentWarmups == filled && m.currentSets == [lb(225, 5), lb(230, 4)], "back beside a newer set")
    print("ok: filled warm-ups")
}
