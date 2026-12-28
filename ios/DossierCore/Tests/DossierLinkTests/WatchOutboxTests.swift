import XCTest
@testable import DossierLink
import DossierCore

final class WatchOutboxTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_798_000_000)

    private func state(_ number: Int, of target: Int = 4, exercise: String = "Bench Press", rest: Double? = 90,
                       othersLeft: Bool = true) -> WatchState {
        WatchState(active: true, exercise: exercise, setNumber: number, targetSets: target, weight: "185", unit: "lb",
                   reps: "8", failure: false, restEnd: nil, restTotal: 0, needsWeight: false, cardio: false,
                   ticket: Data([1]), restAfter: rest, othersLeft: othersLeft)
    }

    func testGoesOnWithoutThePhone() {
        var box = WatchOutbox()
        let phone = state(2)
        box.add(phone, settled: true, at: t0)
        var shown = box.shown(phone)
        XCTAssertEqual(shown.setNumber, 3)
        XCTAssertEqual(shown.restEnd, t0.addingTimeInterval(90))
        XCTAssertEqual(shown.restTotal, 90)
        XCTAssertFalse(shown.held)
        box.add(shown, settled: true, at: t0.addingTimeInterval(120))
        shown = box.shown(phone)
        XCTAssertEqual(shown.setNumber, 4)
        XCTAssertEqual(shown.restEnd, t0.addingTimeInterval(210))
        // The last planned set: which exercise is next is the phone's to say.
        box.add(shown, settled: true, at: t0.addingTimeInterval(240))
        XCTAssertTrue(box.shown(phone).held)
        XCTAssertEqual(box.sets.map(\.number), [2, 3, 4])
        XCTAssertFalse(box.shown(state(2, othersLeft: false)).held)
    }

    func testScreenWaitsForTheFirstTry() {
        var box = WatchOutbox()
        let set = box.add(state(2), settled: true, at: t0)
        XCTAssertEqual(box.shown(state(2), leaving: set.id), state(2))
        XCTAssertEqual(box.shown(state(2)).setNumber, 3)
    }

    func testPhoneFurtherAlongOrElsewhere() {
        var box = WatchOutbox()
        box.add(state(2), settled: true, at: t0)
        // It has the set and only its answer got lost.
        XCTAssertEqual(box.shown(state(3)), state(3))
        XCTAssertEqual(box.shown(state(1)), state(1))
        XCTAssertEqual(box.shown(state(2, exercise: "Squat")), state(2, exercise: "Squat"))
        XCTAssertEqual(box.shown(.idle), .idle)
        XCTAssertEqual(box.sets.count, 1)
    }

    func testRestOfAKeptSet() {
        var box = WatchOutbox()
        let phone = state(2)
        XCTAssertFalse(box.changeRest(phone, by: 30, now: t0))
        box.add(phone, settled: true, at: t0)
        XCTAssertTrue(box.changeRest(phone, by: 30, now: t0.addingTimeInterval(10)))
        XCTAssertEqual(box.shown(phone).restEnd, t0.addingTimeInterval(120))
        XCTAssertEqual(box.shown(phone).restTotal, 120)
        XCTAssertTrue(box.changeRest(phone, by: nil, now: t0.addingTimeInterval(20)))
        XCTAssertEqual(box.shown(phone).restEnd, t0.addingTimeInterval(20))
        XCTAssertFalse(box.changeRest(phone, by: 30, now: t0.addingTimeInterval(25)))
        XCTAssertNil(box.shown(state(2, rest: nil)).restEnd.flatMap { $0 > t0.addingTimeInterval(20) ? $0 : nil })
    }

    func testOutlivesTheAppAndLeavesOnlyWhenConfirmed() throws {
        var box = WatchOutbox()
        let a = box.add(state(2), settled: true, at: t0), b = box.add(state(3), settled: false, at: t0)
        var again = try JSONDecoder().decode(WatchOutbox.self, from: JSONEncoder().encode(box))
        XCTAssertEqual(again, box)
        XCTAssertEqual(WatchOutbox.decoded(box.encoded()), [a, b])
        XCTAssertFalse(again.confirm(["someone else"]))
        XCTAssertTrue(again.confirm([a.id]))
        XCTAssertEqual(again.sets, [b])
    }

    func testWarmupsCountOnTheirOwn() {
        var box = WatchOutbox()
        var phone = state(1)
        phone.warmup = 2
        box.add(phone, settled: true, at: t0)
        XCTAssertEqual(box.shown(phone).warmup, 3)
        XCTAssertEqual(box.shown(state(1)), state(1))
    }

    func testRetriesSlowDown() {
        XCTAssertEqual((0...7).map(watchRetryDelay), [2, 4, 8, 16, 32, 60, 60, 60])
    }

    func testLedgerKeepsTheNewest() {
        var ledger = WatchLedger()
        for i in 0..<700 { ledger.add("\(i)"); ledger.add("\(i)") }
        XCTAssertEqual(ledger.ids.count, 500)
        XCTAssertTrue(ledger.has("699"))
        XCTAssertEqual(ledger.recent.last, "699")
    }

    // MARK: A bad connection

    /// The phone's side with only its files: the log and the ids. `AppModel.receive` does the same around its screens.
    private struct Phone {
        var text = "12/22/26\nPull\nRow-100-8/\n"
        var ledger = WatchLedger()
        let now: Date

        /// `dies`: iOS closes the app between the two saves, so the watch gets no answer.
        mutating func receive(_ sets: [WatchSet], dies: Bool) -> Bool {
            for set in sets where !ledger.has(set.id) {
                let ticket = try! JSONDecoder().decode(WatchTicket.self, from: set.ticket!)
                if case let .logged(new) = logFromWatch(text, ticket, number: set.number, defaultSettings, now) { text = new }
                if dies { return false }
                ledger.add(set.id)
            }
            return true
        }
    }

    /// Whole workouts over a link that loses, repeats, delays and reorders messages, with either app closed at any
    /// moment: every tap is in the log once, in order, with its own reps.
    func testEveryTapOnceOverABadConnection() throws {
        var rng = SystemRandomNumberGenerator()
        let now = Calendar.log.date(from: DateComponents(year: 2026, month: 12, day: 23, hour: 18))!
        var rounds = 0
        for round in 0..<300 {
            var phone = Phone(now: now)
            var box = WatchOutbox()
            var late: [[WatchSet]] = []
            var tapped: [String: [Int]] = [:]
            func deliver(_ sets: [WatchSet], answered: Bool) {
                if phone.receive(sets, dies: Int.random(in: 0..<10, using: &rng) == 0), answered { box.confirm(phone.ledger.recent) }
            }
            for exercise in ["Bench Press", "Dips", "Fly"] {
                for number in 1...4 {
                    let reps = Int.random(in: 1...20, using: &rng)
                    let ticket = WatchTicket(date: DayDate(now), session: 1, day: "Push", exercise: exercise,
                                             set: SetInput(weight: .number(100), reps: reps))
                    var shown = state(number, exercise: exercise)
                    shown.ticket = try JSONEncoder().encode(ticket)
                    box.add(shown, settled: true, at: now)
                    tapped[exercise, default: []].append(reps)
                    for _ in 0..<Int.random(in: 0...3, using: &rng) {
                        switch Int.random(in: 0..<5, using: &rng) {
                        case 0: break // lost
                        case 1: deliver(box.sets, answered: false)
                        case 2: late.append(box.sets) // delivered some other time, by then out of date
                        case 3:
                            if let old = late.randomElement(using: &rng) { deliver(old, answered: Bool.random(using: &rng)) }
                        default: deliver(box.sets, answered: true)
                        }
                    }
                    if Int.random(in: 0..<6, using: &rng) == 0 {
                        box = try JSONDecoder().decode(WatchOutbox.self, from: JSONEncoder().encode(box))
                    }
                }
            }
            for _ in 0..<50 where !box.isEmpty { deliver(box.sets, answered: true) }
            for old in late.shuffled(using: &rng) { deliver(old, answered: true) }
            XCTAssertTrue(box.isEmpty, "round \(round)")
            let doc = parseDoc(phone.text)
            XCTAssertEqual(doc.entries.count, 2, "round \(round)")
            let done = exercisesOf(doc.entries[1], defaultSettings)
            XCTAssertEqual(Dictionary(uniqueKeysWithValues: done.map { ($0.name, $0.sets.map(\.reps)) }), tapped, "round \(round)\n\(phone.text)")
            rounds += 1
        }
        XCTAssertEqual(rounds, 300)
    }

    /// Undone on the phone, and sent once more because the answer was lost: it stays undone.
    func testUndoneSetStaysUndone() throws {
        let now = Calendar.log.date(from: DateComponents(year: 2026, month: 12, day: 23, hour: 18))!
        var phone = Phone(now: now)
        var box = WatchOutbox()
        var shown = state(1)
        shown.ticket = try JSONEncoder().encode(WatchTicket(date: DayDate(now), session: 1, day: "Push", exercise: "Bench Press",
                                                           set: SetInput(weight: .number(185), reps: 8)))
        box.add(shown, settled: true, at: now)
        _ = phone.receive(box.sets, dies: false)
        phone.text = undoSet(phone.text, "Bench Press", defaultSettings, now)
        let after = phone.text
        _ = phone.receive(box.sets, dies: false)
        XCTAssertEqual(phone.text, after)
    }

    func testStartingADrop() throws {
        var now = state(2)
        now.exercises = [WatchExercise(name: "Bench Press", left: 3)]
        XCTAssertFalse(now.opensList)
        now.dropFrom = "s|bench press|0|0"
        XCTAssertTrue(now.opensList)
        XCTAssertFalse(now.canPick)
        XCTAssertEqual(try JSONDecoder().decode(WatchState.self, from: JSONEncoder().encode(now)), now)
        // A set the phone has not got yet has no drop to begin.
        var box = WatchOutbox()
        box.add(now, settled: true, at: t0)
        XCTAssertNil(box.shown(now).dropFrom)
    }

    func testPickingAnotherExercise() throws {
        var now = state(2)
        // From an older iPhone app: no list, and nothing to open.
        XCTAssertFalse(now.canPick)
        now.exercises = [WatchExercise(name: "Bench Press", left: 3)]
        XCTAssertFalse(now.canPick)
        now.exercises?.append(WatchExercise(name: "Dips", left: 1))
        XCTAssertTrue(now.canPick)
        XCTAssertEqual(try JSONDecoder().decode(WatchState.self, from: JSONEncoder().encode(now)), now)
        // A kept set was the last one here: the phone says what is next.
        var box = WatchOutbox()
        box.add(state(4), settled: true, at: t0)
        var last = state(4)
        last.exercises = now.exercises
        XCTAssertFalse(box.shown(last).canPick)
        XCTAssertEqual(WatchExercise(name: "Dips", left: 3).note, "3 sets left")
        XCTAssertEqual(WatchExercise(name: "Dips", left: 1).note, "1 set left")
        XCTAssertEqual(WatchExercise(name: "Dips", left: 0).note, "Done")
        XCTAssertEqual(WatchExercise(name: "Dips", left: 3, notDone: true).note, "Not done")
    }

    /// The watch and the phone are not always the same version: a state without a plan still reads.
    func testIdleStateCarriesTheDay() throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/New_York")!
        let evening = cal.date(from: DateComponents(year: 2026, month: 12, day: 24, hour: 23, minute: 30))!
        let plan = WatchPlan(kind: .workout, date: WatchPlan.dayKey(evening, calendar: cal), name: "Push", exercises: 5,
                             first: "Bench Press", firstSet: "205 \u{00D7} 5")
        XCTAssertEqual(plan.ticket, "2026-12-24|Push")
        XCTAssertTrue(plan.isFor(evening, calendar: cal))
        XCTAssertFalse(plan.isFor(evening.addingTimeInterval(3600), calendar: cal))
        let sent = WatchState.idle(plan)
        let read = try JSONDecoder().decode(WatchState.self, from: JSONEncoder().encode(sent))
        XCTAssertEqual(read, sent)
        XCTAssertFalse(read.active)
        var old = try JSONSerialization.jsonObject(with: JSONEncoder().encode(sent)) as! [String: Any]
        old["plan"] = nil
        let before = try JSONDecoder().decode(WatchState.self, from: JSONSerialization.data(withJSONObject: old))
        XCTAssertEqual(before, .idle)
    }
}
