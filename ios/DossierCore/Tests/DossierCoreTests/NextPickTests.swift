import XCTest
@testable import DossierCore

/// A weight picked for next time, and why a weight went up.
final class NextPickTests: XCTestCase {
    private func n(_ w: Double, _ r: Int) -> SetInput { SetInput(weight: .number(w), reps: r) }
    private let log = "12/16/26\nPull\nHammer Curls-85-7/85-6/\n\n12/23/26\nPull\nHammer Curls-85-8/85-7/\n"
    private let now = local(2026, 12, 28, 9)

    private func picking(_ weight: Double, _ name: String = "Hammer Curls", _ text: String? = nil, entry: Int = 1) -> Settings {
        settingNextPick(defaultSettings, name, weight, in: parseDoc(text ?? log).entries[entry], now)
    }

    func testThePickIsNextTimesWeight() {
        let settings = picking(90)
        XCTAssertEqual(pickedWeight(parseDoc(log), settings, "Hammer Curls", now), 90)
        XCTAssertEqual(predictedSets(parseDoc(log), settings, "Hammer Curls", now), [n(90, 8), n(90, 7)])
        XCTAssertEqual(predictedNextSet(parseDoc(log), settings, "Hammer Curls", today: [], now), n(90, 8))
    }

    func testLaterSetsFollowWhatWasLifted() {
        let text = log + "\n12/28/26\nPull\n", settings = picking(90)
        func next(_ set: SetInput) -> SetInput? {
            predictedNextSet(parseDoc(text), settings, "Hammer Curls", today: [set], now)
        }
        XCTAssertEqual(next(n(90, 8)), n(90, 7))
        XCTAssertEqual(next(n(95, 6)), n(95, 7))
        XCTAssertEqual(next(n(85, 8)), n(85, 7))
    }

    func testStayingAtTheSameWeightHoldsForEverySet() {
        let text = "12/16/26\nPull\nCurls-85-10/85-10/\n\n12/23/26\nPull\nCurls-85-10/85-10/\n"
        XCTAssertEqual(predictedSets(parseDoc(text), defaultSettings, "Curls", now), [n(90, 9), n(90, 9)])
        let settings = picking(85, "Curls", text)
        XCTAssertEqual(predictedSets(parseDoc(text), settings, "Curls", now), [n(85, 10), n(85, 10)])
        XCTAssertEqual(predictedNextSet(parseDoc(text + "\n12/28/26\nPull\n"), settings, "Curls", today: [n(85, 10)], now), n(85, 10))
    }

    func testAPyramidKeepsItsShape() {
        let text = "12/23/26\nPush\nIncline-205-5/185-6/\n"
        let settings = picking(215, "Incline", text, entry: 0)
        XCTAssertEqual(predictedSets(parseDoc(text), settings, "Incline", now), [n(215, 5), n(195, 6)])
    }

    func testItIsOverOnceTheExerciseWasDoneAndBackWhenThatIsUndone() {
        let settings = picking(90), later = local(2026, 12, 30, 9)
        let after = log + "\n12/28/26\nPull\nHammer Curls-90-8/\n"
        XCTAssertNil(pickedWeight(parseDoc(after), settings, "Hammer Curls", later))
        XCTAssertEqual(pickedWeight(parseDoc(log), settings, "Hammer Curls", later), 90)
    }

    func testItDoesNotTouchTheWorkoutItIsPickedIn() {
        let then = local(2026, 12, 23, 18)
        let settings = picking(90)
        XCTAssertNil(pickedWeight(parseDoc(log), settings, "Hammer Curls", then))
        XCTAssertEqual(nextPick(settings, "Hammer Curls", in: parseDoc(log).entries[1], then), 90)
        XCTAssertNil(nextPick(settings, "Hammer Curls", in: parseDoc(log).entries[0], then))
        // A second workout that day is the next time.
        XCTAssertEqual(pickedWeight(parseDoc(log + "\n12/23/26 #2\nArms\n"), settings, "Hammer Curls", then), 90)
    }

    func testAMachinesPickWaitsForItsPlace() {
        let text = "12/23/26\nPull\nCable Rows-150-8/\n"
        let settings = picking(160, "Cable Rows", text, entry: 0)
        XCTAssertNil(pickedWeight(parseDoc(text), settings, "Cable Rows", now, place: .home))
        XCTAssertEqual(pickedWeight(parseDoc(text), settings, "Cable Rows", now), 160)
    }

    func testAPlanTakesThePickedWeight() {
        let settings = picking(95)
        XCTAssertEqual(atPickedWeight([n(85, 9), n(80, 9)], parseDoc(log), settings, "Hammer Curls", now), [n(95, 9), n(90, 9)])
        XCTAssertEqual(atPickedWeight([n(85, 9)], parseDoc(log), defaultSettings, "Hammer Curls", now), [n(85, 9)])
    }

    func testAnAssistedPickIsHelp() {
        let text = "12/23/26\nPull\nAssisted Pull Ups-40-8/50-8/\n"
        let settings = picking(35, "Assisted Pull Ups", text, entry: 0)
        XCTAssertEqual(predictedSets(parseDoc(text), settings, "Assisted Pull Ups", now), [n(35, 8), n(45, 8)])
    }

    func testTakingItBackLeavesNoRule() {
        let settings = settingNextPick(picking(90), "Hammer Curls", nil, in: parseDoc(log).entries[1], now)
        XCTAssertEqual(settings, defaultSettings)
    }

    func testSettingsWithAndWithoutAPickAreRead() throws {
        let settings = picking(90)
        XCTAssertEqual(try JSONDecoder().decode(Settings.self, from: JSONEncoder().encode(settings)), settings)
        let old = try JSONDecoder().decode(ExerciseSetting.self, from: Data(#"{"target":5}"#.utf8))
        XCTAssertNil(old.nextPick)
    }

    func testWhyTheWeightWentUp() {
        let text = "12/16/26\nPush\nIncline-180-10/170-10/\n\n12/23/26\nPush\nIncline-180-10/170-9/\n"
        XCTAssertEqual(firstSetRaise(parseDoc(text), defaultSettings, "Incline", now), Raise(from: n(180, 10), to: n(185, 9), reps: 10))
        XCTAssertNil(firstSetRaise(parseDoc(text), defaultSettings, "Incline", now, effort: .light))
        XCTAssertNil(firstSetRaise(parseDoc(text), picking(180, "Incline", text), "Incline", now))
        XCTAssertNil(firstSetRaise(parseDoc(log), defaultSettings, "Hammer Curls", now))
    }
}
