import XCTest
@testable import DossierCore

/// The user's own list of workouts on Today.
final class DayListTests: XCTestCase {
    /// Oldest first, one workout a day from 11/1/26.
    private func log(_ days: [String]) -> Doc {
        parseDoc(days.enumerated().map { "11/\($0.offset + 1)/26\n\($0.element)\nBench-100-8/" }.joined(separator: "\n\n"))
    }
    private func offered(_ doc: Doc, _ list: DayList?, split: [String]? = nil, hidden: [String] = []) -> [String] {
        offeredDays(listedChoices(doc, split: split, list: list, hidden: hidden), list: list, hidden: hidden).map(\.name)
    }
    private let ppl = ["Push", "Pull", "Legs", "Push", "Pull", "Legs"]

    func testWithoutAListNothingChanges() {
        let doc = log(ppl)
        XCTAssertEqual(listedChoices(doc, split: nil, list: nil), dayChoices(doc))
        XCTAssertEqual(offered(doc, nil), ["Push", "Legs", "Pull", "Cardio", "Core class", "Pilates"])
        XCTAssertEqual(offered(doc, nil, hidden: ["cardio", "pull"]), ["Push", "Legs", "Core class", "Pilates"])
        XCTAssertNil(rotationWithout(doc, split: nil, list: nil))
    }

    func testRemovedNamesAreGoneBuiltInOnesToo() {
        let doc = log(["Abs", "Arms"] + ppl)
        var list = DayList(names: offered(doc, nil))
        list.learn(doc)
        for name in ["Cardio", "Core class", "Pilates", "Abs"] { list.remove(name) }
        XCTAssertEqual(offered(doc, list), ["Push", "Legs", "Pull", "Arms"])
        XCTAssertEqual(list.removed, ["Abs", "Pilates", "Core class", "Cardio"])
        // Put back, at the end.
        list.add("Cardio")
        XCTAssertEqual(offered(doc, list), ["Push", "Legs", "Pull", "Arms", "Cardio"])
        XCTAssertFalse(list.removed.contains("Cardio"))
    }

    func testAnyNameCanBeAddedOnce() {
        let doc = log(ppl)
        var list = DayList(names: ["Push", "Pull", "Legs"])
        list.add("Swimming"); list.add("swimming"); list.add("Rest"); list.add("Rest day"); list.add("  ")
        XCTAssertEqual(offered(doc, list), ["Push", "Pull", "Legs", "Swimming"])
        XCTAssertNil(listedChoices(doc, split: nil, list: list).last?.last, "never logged")
    }

    func testOwnOrderKeepsTheNextWorkoutFirstInChoices() {
        let doc = log(ppl)
        var list = DayList(names: ["Push", "Pull", "Legs"])
        list.move("Legs", to: 0)
        XCTAssertEqual(offered(doc, list), ["Legs", "Push", "Pull"], "the list goes by the user's order")
        XCTAssertEqual(listedChoices(doc, split: nil, list: list).first?.name, "Push", "what comes next does not")
        list.move("Legs", to: 99)
        XCTAssertEqual(list.names, ["Push", "Pull", "Legs"])
    }

    func testMoreThanSixAreAllOffered() {
        let names = (1...9).map { "Day \($0)" }
        let doc = log(names)
        XCTAssertEqual(offered(doc, DayList(names: names)), names)
    }

    func testAWorkoutNewSinceJoinsAnOldOneDoesNot() {
        var list = DayList(names: ["Push", "Pull", "Legs"])
        list.learn(log(["Shoulders"] + ppl))
        let doc = log(["Shoulders"] + ppl + ["Shoulders", "Boxing"])
        XCTAssertEqual(offered(doc, list).sorted(), ["Boxing", "Legs", "Pull", "Push"])
    }

    func testTheLastOneStays() {
        var list = DayList(names: ["Push"])
        list.remove("Push")
        XCTAssertEqual(list.names, ["Push"])
    }

    func testTodaysPlanIsOfferedThoughTakenOff() {
        let doc = log(ppl)
        var list = DayList(names: ["Push", "Pull", "Legs"])
        list.remove("Legs")
        let planned = [DayChoice(key: "legs", name: "Legs", last: nil, exerciseCount: 3)] + listedChoices(doc, split: nil, list: list)
        XCTAssertEqual(offeredDays(planned, list: list).map(\.name), ["Legs", "Push", "Pull"])
    }

    func testRenameAndMergeFollow() {
        var list = DayList(names: ["Push", "Core class", "Legs"])
        list.remove("Legs")
        list.rename("Core class", to: "Solid Core")
        XCTAssertEqual(list.names, ["Push", "Solid Core"])
        list.rename("Push", to: "Legs")
        XCTAssertEqual(list.names, ["Legs", "Solid Core"])
        XCTAssertEqual(list.removed, [])
        list.rename("Solid Core", to: "Legs")
        XCTAssertEqual(list.names, ["Legs"])
    }

    func testTwoNamesOfOneClassAreOne() {
        let doc = log(ppl + ["Solid Core"])
        let list = DayList(names: ["Push", "Core class"])
        XCTAssertEqual(offered(doc, list).filter { classActivity($0) != nil }, ["Solid Core"])
    }

    func testRotationSkipsWhatWasTakenOff() {
        let doc = log(ppl)
        var list = DayList(names: ["Push", "Pull", "Legs"])
        XCTAssertNil(rotationWithout(doc, split: nil, list: list))
        list.remove("Pull")
        XCTAssertEqual(rotationWithout(doc, split: ["Push", "Pull", "Legs"], list: list), ["Push", "Legs"])
        let now = Calendar.log.date(from: DateComponents(year: 2026, month: 11, day: 8, hour: 12))!
        let coming = scheduleSuggestions(Schedule(mode: .rotation, restEvery: 3), doc, defaultSettings, now,
                                         split: rotationWithout(doc, split: nil, list: list), planned: [:],
                                         through: DayDate(now).adding(days: 10))
        XCTAssertFalse(coming.values.contains("Pull"))
        XCTAssertTrue(coming.values.contains("Push"))
        // Another split chosen later still counts: its days were never taken off.
        XCTAssertNil(rotationWithout(doc, split: ["Upper", "Lower"], list: list))
        // Everything in the rotation taken off: the list goes round.
        XCTAssertEqual(rotationWithout(doc, split: ["Pull"], list: list), ["Push", "Legs"])
    }

    func testSavedAndReadBack() throws {
        var list = DayList(names: ["Push", "Pull"])
        list.remove("Pull")
        XCTAssertEqual(try JSONDecoder().decode(DayList.self, from: JSONEncoder().encode(list)), list)
    }

    func testARenamedClassOrCardioDayStaysOne() {
        XCTAssertNil(classActivity("Studio with Mia"))
        for (old, new) in [("Pilates", "Studio with Mia"), ("Studio with Mia", "Mat hour"), ("Cardio", "Lake loop")] {
            let kept = renamedActivity(old, to: new)!
            learnRenamedActivities([kept.key: kept.kind])
        }
        XCTAssertEqual(classActivity("Studio with Mia"), .pilates)
        XCTAssertEqual(classActivity("mat hour"), .pilates)
        XCTAssertTrue(isCardioDay("Lake loop"))
        XCTAssertFalse(isClassDay("Lake loop"))
        XCTAssertFalse(isCardioDay("Mat hour"))
        // A lifting day has no kind to keep, and a name that says its muscles or its class goes by that.
        for (old, new) in [("Push", "Chest"), ("Pilates", "Leg day"), ("Cardio", "Pilates"), ("Pilates", "Rest"), ("Cardio", "Arms")] {
            XCTAssertNil(renamedActivity(old, to: new).map(\.key))
        }
        forgetRenamedActivity(normalizeDay("Lake loop").key!)
        XCTAssertFalse(isCardioDay("Lake loop"))
        // Pilates can be on the list beside the class that used to be called that.
        var list = DayList(names: ["Push", "Pilates", "Pull"])
        list.rename("Pilates", to: "Mat hour")
        list.add("Pilates")
        XCTAssertEqual(offered(log(ppl), list).filter { isClassDay($0) }, ["Mat hour", "Pilates"])
    }
}
