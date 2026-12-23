import XCTest
@testable import DossierCore

/// A set logged on the Apple Watch goes into its own workout, however late it arrives, and never twice.
final class WatchLogTests: XCTestCase {
    private let now = local(2026, 12, 23, 18)
    private let today = DayDate(year: 2026, month: 12, day: 23)
    private let log = "12/22/26\nPull\nRow-100-8/\n\n12/23/26\nPush\nBench Press-185-8/185-8/\n"

    private func ticket(_ exercise: String = "Bench Press", date: DayDate? = nil, session: Int = 1, warmup: Bool = false,
                        replaces: Bool = false, set: SetInput = SetInput(weight: .number(185), reps: 6)) -> WatchTicket {
        WatchTicket(date: date ?? today, session: session, day: "Push", exercise: exercise, warmup: warmup,
                    replaces: replaces, set: set)
    }

    private func logged(_ text: String, _ t: WatchTicket, _ number: Int, file: StaticString = #filePath,
                        line: UInt = #line) -> String {
        guard case let .logged(out) = logFromWatch(text, t, number: number, defaultSettings, now) else {
            XCTFail("not logged", file: file, line: line)
            return text
        }
        return out
    }

    func testNextSetSameAsThePhone() {
        let out = logged(log, ticket(), 3)
        XCTAssertEqual(out, logSet(log, "Bench Press", ticket().set, defaultSettings, now))
        XCTAssertEqual(logFromWatch(out, ticket(), number: 3, defaultSettings, now), .already)
    }

    func testNumberAlreadyThereIsNeverWrittenAgain() {
        for number in 1...2 { XCTAssertEqual(logFromWatch(log, ticket(), number: number, defaultSettings, now), .already) }
    }

    func testYesterdaysWorkout() {
        let out = logged(log, ticket("Row", date: today.adding(days: -1), set: SetInput(weight: .number(100), reps: 7)), 2)
        XCTAssertEqual(out, log.replacingOccurrences(of: "Row-100-8/", with: "Row-100-8/100-7/"))
    }

    func testWorkoutGoneFromTheLogIsStartedAgain() {
        let before = "12/22/26\nPull\nRow-100-8/\n"
        var t = ticket()
        t.effort = .light
        t.place = .home
        XCTAssertEqual(logged(before, t, 1), before + "\n12/23/26\nPush (light, home)\nBench Press-185-6/\n")
        XCTAssertEqual(logged("", ticket(), 1), "12/23/26\nPush\nBench Press-185-6/\n")
    }

    func testWorkoutOfAnEarlierDayGoesInItsPlace() {
        let out = logged(log, ticket(date: DayDate(year: 2026, month: 12, day: 20)), 1)
        XCTAssertEqual(out, "12/20/26\nPush\nBench Press-185-6/\n\n" + log)
    }

    func testSecondWorkoutOfTheDay() {
        let out = logged(log, ticket("Curl", session: 2), 1)
        XCTAssertEqual(out, log + "\n12/23/26 #2\nPush\nCurl-185-6/\n")
        // The first one of the day stays the first.
        XCTAssertEqual(parseDoc(logged(out, ticket(), 3)).entries[1].session, 1)
    }

    func testWarmups() {
        let set = SetInput(weight: .number(95), reps: 10)
        let one = logged(log, ticket(warmup: true, set: set), 1)
        XCTAssertEqual(warmups(parseDoc(one).entries[1], "Bench Press", defaultSettings), [set])
        XCTAssertEqual(logFromWatch(one, ticket(warmup: true, set: set), number: 1, defaultSettings, now), .already)
        let changed = SetInput(weight: .number(105), reps: 5)
        let edited = logged(one, ticket(warmup: true, replaces: true, set: changed), 1)
        XCTAssertEqual(warmups(parseDoc(edited).entries[1], "Bench Press", defaultSettings), [changed])
        // Sent again, it changes nothing.
        XCTAssertEqual(logFromWatch(edited, ticket(warmup: true, replaces: true, set: changed), number: 1, defaultSettings, now), .already)
        // The working sets are untouched.
        XCTAssertEqual(exercisesOf(parseDoc(edited).entries[1], defaultSettings)[0].sets.count, 2)
    }

    func testNewExerciseAndSuperset() {
        XCTAssertTrue(logged(log, ticket("Dips", set: SetInput(weight: nil, reps: 12)), 1).contains("\nDips-12/"))
        guard case let .logged(out) = logFromWatch(log, ticket("Row"), number: 1, superset: ["Bench Press", "Row"], defaultSettings, now)
        else { return XCTFail("not logged") }
        XCTAssertEqual(out, logSet(log, "Row", ticket().set, defaultSettings, now, superset: ["Bench Press", "Row"]))
    }

    func testNameTheLogCantHold() {
        XCTAssertEqual(logFromWatch(log, ticket("()"), number: 1, defaultSettings, now), .unusable)
    }

    func testTicketSurvivesTheTrip() throws {
        for set in [SetInput(weight: .number(62.5), pair: true, count: 8.5), SetInput(weight: .max, reps: 6),
                    SetInput(weight: nil, reps: 12), SetInput(weight: .number(95), reps: 0, failure: true)] {
            let t = ticket(set: set)
            XCTAssertEqual(try JSONDecoder().decode(WatchTicket.self, from: JSONEncoder().encode(t)), t)
        }
    }
}
