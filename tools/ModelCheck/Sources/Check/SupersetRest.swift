import DossierCore
import Foundation
@testable import Model

/// The rest after a superset round is the longest among its exercises, whichever was logged last.
@MainActor func supersetRests() {
    let m = opened()
    func log(_ reps: Int = 8) { m.draft = SetInput(weight: .number(100), reps: reps); m.logDraft() }
    func expect(_ rest: Int?, _ what: String) {
        let now = m.restEnds == nil ? nil : Int(m.restTotal)
        if now != rest { fail("\(what): rests \(now.map(String.init) ?? "not"), not \(rest.map(String.init) ?? "at all")") }
    }
    /// What the Watch is told before the set has to be the rest the set then starts.
    func logSame(_ rest: Int, _ what: String) {
        let told = m.restAfterSet
        log()
        expect(rest, what)
        if told != Double(rest) { fail("\(what): the watch was told \(told ?? -1)") }
    }
    m.start("Zz day")
    for name in ["Zz Heavy", "Zz Light", "Zz Third"] { m.addToToday([name]) }
    m.setRest("Zz Heavy", 180)
    m.setRest("Zz Light", 60)
    m.joinSuperset("Zz Light", onto: "Zz Heavy")
    m.select("Zz Heavy")
    let rounds = m.targetCount("Zz Heavy")
    if rounds < 2 || m.targetCount("Zz Light") != rounds { fail("the two need as many sets, and more than one") }
    for round in 1...rounds {
        log()
        if m.current != "Zz Light" { fail("round \(round): on \(m.current ?? "nothing"), not the partner") }
        expect(nil, "between the two")
        logSame(180, "after round \(round)")
        if round == 1 {
            // A drop of the set just logged: no rest while it is open, the same one after it.
            m.beginDrop()
            expect(nil, "a drop open")
            let told = m.restAfterSet
            m.logDraft()
            expect(180, "after a drop in a round")
            if told != 180 { fail("a drop in a round: the watch was told \(told ?? -1)") }
            // Longer is kept for the exercise the rest is from; shorter than the other's would never be used.
            m.addRest(15)
            if m.restOffer?.name != "Zz Heavy" || m.restOffer?.seconds != 195 { fail("offers \(String(describing: m.restOffer))") }
            m.beginDrop()
            m.leaveDrop()
            if m.restOffer?.seconds != 195 { fail("a drop left: offers \(String(describing: m.restOffer))") }
            m.addRest(-150)
            if m.restOffer != nil { fail("offers a rest shorter than the partner's: \(String(describing: m.restOffer))") }
        }
    }
    // One more set of the light one, with the round over: its own rest.
    m.select("Zz Light")
    logSame(60, "one more set by itself")

    // The partner couldn't be done: the round passes over it.
    m.addToToday(["Zz Fourth"])
    m.setRest("Zz Fourth", 240)
    m.setRest("Zz Third", 75)
    m.joinSuperset("Zz Fourth", onto: "Zz Third")
    m.setNotDone("Zz Fourth", reason: "machine taken")
    m.select("Zz Third")
    logSame(75, "the partner couldn't be done")
    if m.current != "Zz Third" { fail("went to \(m.current ?? "nothing"), which couldn't be done") }
    print("A superset round rests for its longest exercise.")
}
