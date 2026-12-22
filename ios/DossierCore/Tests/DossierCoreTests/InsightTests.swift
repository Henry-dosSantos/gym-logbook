import XCTest
@testable import DossierCore

final class InsightTests: XCTestCase {
    private let settings = defaultSettings

    /// Henry: no total volume. Three times the sets of last time, no best and no stall: the line is about something else.
    func testMoreSetsAreNotReportedAsVolume() {
        let text = """
        10/20/26
        Pull
        Row-100-10/

        11/3/26
        Pull
        Row-100-9/

        11/10/26
        Pull
        Row-100-8/100-8/100-8/
        """
        let line = workoutInsight(parseDoc(text), settings, local(2026, 11, 10, 18)).headline
        XCTAssertFalse(line.localizedCaseInsensitiveContains("volume"), line)
        XCTAssertFalse(line.isEmpty)
    }

    /// Three workouts in a week, nothing else to say: no count of them, only the neutral line the summary hides.
    func testWorkoutsThisWeekAreNotCounted() {
        let text = """
        11/5/26
        Pull
        Row-100-10/

        11/8/26
        Push
        Bench-100-8/

        11/10/26
        Pull
        Row-100-9/
        """
        let line = workoutInsight(parseDoc(text), settings, local(2026, 11, 10, 18)).headline
        XCTAssertEqual(line, "Pull logged. 1 exercise.")
    }

    func testAPRIsTheLine() {
        let text = """
        10/1/26
        Pull
        Row-100-10/
        Bench-100-5/

        10/20/26
        Pull
        Row-100-10/
        Bench-100-5/

        11/10/26
        Pull
        Row-220-10/
        Bench-150-5/
        """
        let line = workoutInsight(parseDoc(text), settings, local(2026, 11, 10, 18)).headline
        XCTAssertTrue(line.contains("PR"), line)
    }

    func testATopSetRepeatedThreeTimesIsAStall() {
        let text = """
        10/1/26
        Pull
        Chin ups-210-2/

        10/20/26
        Pull
        Chin ups-210-2/

        11/10/26
        Pull
        Chin ups-210-2/
        """
        let line = workoutInsight(parseDoc(text), settings, local(2026, 11, 10, 18)).headline
        XCTAssertTrue(line.contains("stalled"), line)
        XCTAssertTrue(line.contains("210x2"), line)
        XCTAssertTrue(line.contains("205x4"), line)
    }

    func testNoHistoryFallsBackToANeutralSummary() {
        let text = """
        11/10/26
        Pull
        Row-100-8/100-8/
        """
        let line = workoutInsight(parseDoc(text), settings, local(2026, 11, 10, 18)).headline
        XCTAssertEqual(line, "Pull logged. 1 exercise.")
    }

    func testASecondSessionTheSameDayStaysItsOwnWorkout() {
        let morning = """
        11/10/26
        Pull
        Row-100-8/
        """
        let text = """
        11/10/26
        Pull
        Row-100-8/

        11/10/26 #2
        Abs
        Raise-20-10/
        """
        let doc = parseDoc(text)
        XCTAssertEqual(doc.entries.map(\.session), [1, 2])
        XCTAssertEqual(doc.entries.map(\.dayKey), ["pull", "abs"])
        XCTAssertEqual(doc.entries[0].dateLine.text.trimmingCharacters(in: .whitespaces), "11/10/26")
        let line = workoutInsight(doc, settings, local(2026, 11, 10, 21)).headline
        XCTAssertTrue(line.hasPrefix("First Abs"), line)
        let added = startSession(morning, "Abs", local(2026, 11, 10, 21))
        XCTAssertTrue(added.contains("11/10/26 #2"))
        XCTAssertTrue(added.hasPrefix(morning.trimmingCharacters(in: .whitespacesAndNewlines)))
        let days = workoutDays(doc, settings, local(2026, 11, 10, 21))
        XCTAssertEqual(days.count, 2)
        XCTAssertEqual(Set(days.map { "\($0.year)-\($0.month)-\($0.day)" }).count, 1)
    }

    func testMidnightResumeAndNewSessionUseDifferentDates() {
        let last = "12/31/26\nPush\nBench-135-8/\n"
        let now = local(2027, 1, 1, 1)
        XCTAssertEqual(todayEntry(parseDoc(last), now)?.day, 31)
        XCTAssertEqual(startDay(last, "Push", now), last)
        let next = startSession(last, "Pull", now)
        XCTAssertEqual(next, last + "\n1/1/27\nPull\n")
        XCTAssertEqual(todayEntry(parseDoc(next), now)?.day, 1)
        XCTAssertTrue(startSession(next, "Core", now).contains("1/1/27 #2"))
    }

    func testAnOldDateLineIsUnchanged() {
        let text = "8/12 push at 11 pm\nBench-295-5/275-6/\n"
        let doc = parseDoc(text)
        XCTAssertEqual(doc.text, text)
        XCTAssertEqual(doc.entries[0].session, 1)
        XCTAssertEqual(doc.entries[0].dayKey, "push at 11 pm")
    }
}
