import XCTest
@testable import DossierCore

final class HistorySearchTests: XCTestCase {
    private let log = """
    8/13/24
    Push
    Shoulder press-95-8/95-7/
    Note: Light day, shoulder still weird

    12/2/26
    Pull (home)
    Wide weighted pull ups-25-6/25-5 (shoulder felt tight)/
    Curls (new grip)-40s-10/

    12/4/26
    Push
    Overhead shoulder press-100-5/
    Bench-225-5/
    """
    private var index: HistoryIndex {
        let doc = parseDoc(log), now = DateComponents(calendar: .log, year: 2026, month: 12, day: 25).date!
        return HistoryIndex(doc, workoutDays(doc, Settings(aliases: []), now))
    }

    func testFindsExercisesWorkoutsAndNotes() {
        let found = index.matches("shoulder")
        XCTAssertEqual(found.exercises.map(\.name), ["Shoulder Press", "Overhead Shoulder Press"].map { properName($0) })
        XCTAssertTrue(found.workouts.isEmpty)
        XCTAssertEqual(found.notes.map(\.text), ["shoulder felt tight", "Light day, shoulder still weird"])
        XCTAssertEqual(found.notes[1].day, DayDate(year: 2024, month: 8, day: 13))
        XCTAssertNil(found.notes[1].exercise)
    }

    func testEveryWordInAnyOrder() {
        XCTAssertEqual(index.matches("pull wide").exercises.count, 1)
        XCTAssertTrue(index.matches("pull bench").isEmpty)
        XCTAssertTrue(index.matches("   ").isEmpty)
        XCTAssertEqual(index.matches("PUSH").workouts.first?.workouts, 2)
        XCTAssertEqual(index.matches("push").workouts.first?.last, DayDate(year: 2026, month: 12, day: 4))
    }

    func testHits() {
        let text = "Shoulders: shoulder press"
        XCTAssertEqual(searchHits("shoulder press", in: text).map { String(text[$0]) }, ["Shoulder", "shoulder", "press"])
        XCTAssertEqual(searchHits("should shoulder", in: "shoulder").count, 1)
        XCTAssertTrue(searchHits(" ", in: text).isEmpty)
    }
}
