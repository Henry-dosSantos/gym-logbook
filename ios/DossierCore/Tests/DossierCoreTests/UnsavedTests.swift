@testable import DossierCore
import Foundation
import XCTest

final class UnsavedTests: XCTestCase {
    let today = DayDate(year: 2026, month: 12, day: 28)

    func testComesBackFromTheFileAsItWas() throws {
        var book = UnsavedBook()
        XCTAssertTrue(book.keep("past", ["Bench", "Squat"], on: today))
        XCTAssertTrue(!book.keep("past", ["Bench", "Squat"], on: today), "the same again is no change")
        XCTAssertTrue(book.keep("past", ["Bench"], on: today))
        let read = try JSONDecoder().decode(UnsavedBook.self, from: JSONEncoder().encode(book))
        XCTAssertTrue(read == book)
        XCTAssertTrue(read.value("past", as: [String].self) == ["Bench"])
        XCTAssertTrue(read.value("past", as: Int.self) == nil, "something else in it is nothing")
        XCTAssertTrue(read.value("goal", as: Int.self) == nil)
    }

    func testSameDraftUsedOnANewDaySurvivesTheCutoff() {
        var book = UnsavedBook()
        let tomorrow = today.adding(days: 1)
        book.keep("goal", 100, on: today)
        XCTAssertTrue(book.keep("goal", 100, on: tomorrow))
        book.clear(before: tomorrow, lasting: [])
        XCTAssertEqual(book.value("goal", as: Int.self), 100)
    }

    func testCutoffIsFourOnBothClockChanges() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/New_York"))
        for (month, day) in [(3, 8), (11, 1)] {
            let today = DayDate(year: 2026, month: month, day: day)
            for hour in [3, 4] {
                let time = DateComponents(year: 2026, month: month, day: day, hour: hour, minute: 30)
                let now = try XCTUnwrap(calendar.date(from: time))
                XCTAssertEqual(UnsavedBook.cutoff(at: now, calendar: calendar), hour < 4 ? today.adding(days: -1, calendar) : today)
            }
        }
    }

    func testDroppedIsGone() {
        var book = UnsavedBook()
        book.keep("card", "225", on: today)
        XCTAssertTrue(book.has("card"))
        XCTAssertTrue(book.drop("card"))
        XCTAssertTrue(!book.drop("card"))
        XCTAssertTrue(book.isEmpty)
    }

    func testANewDayKeepsOnlyWhatLasts() {
        var book = UnsavedBook()
        book.keep("past", 1, on: today)
        book.keep("card", 2, on: today)
        book.keep("goal", 3, on: today.adding(days: 1))
        book.clear(before: today, lasting: ["past"])
        XCTAssertTrue(book.has("card"))
        book.clear(before: today.adding(days: 1), lasting: ["past"])
        XCTAssertTrue(book.has("past") && book.has("goal") && !book.has("card"))
    }

    func testUnloggedSetsKeepEveryKindOfSet() throws {
        let sets = [SetInput(weight: .number(102.5), pair: true, reps: 8), SetInput(weight: .max, reps: 12),
                    SetInput(weight: nil, measure: .seconds(75)), SetInput(weight: nil, reps: 5)]
        for set in sets {
            let kept = UnloggedSets(day: today, session: "12/28/26#1", lift: "bench", done: 1,
                                    next: ["bench": .init(index: 1, suggested: sets[0], draft: set)], rpe: 8.5,
                                    aside: .warmup(set, editing: 2, alone: true),
                                    staged: .init(day: "Push", another: true, started: Date(timeIntervalSince1970: 5), plan: nil))
            XCTAssertEqual(try JSONDecoder().decode(UnloggedSets.self, from: JSONEncoder().encode(kept)), kept)
        }
        XCTAssertTrue(UnloggedSets(day: today, session: "", lift: "bench", done: 0, next: [:]).isEmpty)
    }
}

/// A rest kept for when iOS closes the app in the middle of it.
final class KeptRestTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    private func rest(_ source: RestSource? = .working) -> KeptRest {
        KeptRest(session: "12/30#1", end: start.addingTimeInterval(90), total: 90, length: 90, source: source,
                 exercise: "Bench", floor: 0, changed: false)
    }

    func testWhatItIsLater() {
        func state(_ seconds: TimeInterval, _ session: String = "12/30#1") -> KeptRest.Now {
            rest().state(at: start.addingTimeInterval(seconds), session: session, limit: 600)
        }
        XCTAssertEqual(state(0), .running)
        XCTAssertEqual(state(89), .running)
        XCTAssertEqual(state(90), .over)
        XCTAssertEqual(state(689), .over)
        XCTAssertEqual(state(690), .gone)
        XCTAssertEqual(state(10, "12/30#2"), .gone, "another workout")
        XCTAssertEqual(state(-3600), .gone, "the clock was set back an hour")
    }

    func testReadsBackAsItWas() throws {
        for source in [RestSource.working, .warmup("bench", 2), nil] {
            let kept = rest(source)
            XCTAssertEqual(try JSONDecoder().decode(KeptRest.self, from: JSONEncoder().encode(kept)), kept)
        }
    }
}
