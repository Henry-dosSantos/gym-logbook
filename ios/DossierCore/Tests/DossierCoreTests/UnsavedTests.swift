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
