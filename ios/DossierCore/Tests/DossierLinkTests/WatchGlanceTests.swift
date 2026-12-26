import XCTest
@testable import DossierLink

final class WatchGlanceTests: XCTestCase {
    private let calendar = Calendar.current
    private func at(_ day: Int, _ hour: Int = 9, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }
    private func active(rest: Date? = nil, number: Int = 2) -> WatchState {
        WatchState(active: true, exercise: "Bench", setNumber: number, targetSets: 4, weight: "275", unit: "lb", reps: "5",
                   failure: false, restEnd: rest, restTotal: 120, needsWeight: false, cardio: false)
    }

    func testRestThenTheSet() {
        let now = at(25), end = now.addingTimeInterval(72)
        let line = WatchGlance.timeline(active(rest: end), made: now, now: now)
        XCTAssertEqual(line.map(\.kind), [.rest, .set, .unknown])
        XCTAssertEqual(line[0].detail, "Set 2 \u{00B7} 275 \u{00D7} 5")
        XCTAssertEqual(line[0].end, end)
        XCTAssertEqual(line[1].date, end)
        XCTAssertEqual(line[1].label, "Set 2 of 4")
        // A set past the plan doesn't read "Set 5 of 4".
        XCTAssertEqual(WatchGlance.timeline(active(number: 5), made: now, now: now)[0].label, "Set 5")
    }

    func testAnOldWorkoutIsForgotten() {
        XCTAssertEqual(WatchGlance.timeline(active(), made: at(24), now: at(25)).map(\.kind), [.unknown])
        XCTAssertEqual(WatchGlance.timeline(nil, made: .distantPast, now: at(25)).map(\.kind), [.unknown])
    }

    func testTimeAway() {
        let plan = WatchPlan(kind: .rest, date: "2026-12-25", name: WatchPlan.away, tomorrow: WatchPlan.away,
                             days: ["2026-12-26": "Away", "2026-12-27": "Pull"])
        let line = WatchGlance.timeline(.idle(plan), made: at(25), now: at(25, 18))
        XCTAssertEqual(line.map(\.kind), [.off, .off, .workout, .unknown])
        XCTAssertEqual(line.map(\.title), ["Away", "Away", "Pull", "Your workout"])
        XCTAssertEqual(line[1].detail, "Tomorrow: Pull")
    }

    func testTheDaysAhead() {
        let plan = WatchPlan(kind: .done, date: "2026-12-25", name: "Push", exercises: 4, tomorrow: "Rest day", sets: 9,
                             days: ["2026-12-26": "Rest day", "2026-12-27": "Pull"])
        let line = WatchGlance.timeline(.idle(plan), made: at(25), now: at(25, 18))
        XCTAssertEqual(line.map(\.kind), [.done, .off, .workout, .unknown])
        XCTAssertEqual(line.map(\.title), ["Push", "Rest day", "Pull", "Your workout"])
        XCTAssertEqual(line[0].detail, "4 exercises, 9 sets")
        XCTAssertEqual(line[1].detail, "Tomorrow: Pull")
        XCTAssertEqual(line[1].date, at(26, 0))
        // The phone has not been heard of since: the day it is now.
        XCTAssertEqual(WatchGlance.timeline(.idle(plan), made: at(25), now: at(27)).first?.title, "Pull")
    }

    func testAShortLineForTheSmallestWatch() {
        let named = WatchPlan(kind: .workout, date: "2026-12-25", name: "Push", exercises: 4, names: "Bench, Incline DB and 2 more")
        let glance = WatchGlance.timeline(.idle(named), made: at(25), now: at(25))[0]
        XCTAssertEqual(glance.detail, "Bench, Incline DB and 2 more")
        XCTAssertEqual(glance.brief, "4 exercises")
    }

    func testWhatWakesTheWatch() {
        var lighter = active()
        lighter.weight = "270"
        XCTAssertEqual(active().faceKey, lighter.faceKey)
        XCTAssertNotEqual(active().faceKey, active(number: 3).faceKey)
        XCTAssertNotEqual(active().faceKey, active(rest: at(25)).faceKey)
    }

    func testKeptForTheWidget() throws {
        let store = try XCTUnwrap(UserDefaults(suiteName: "watch-face-test"))
        defer { store.removePersistentDomain(forName: "watch-face-test") }
        var state = active()
        state.ticket = Data([1])
        WatchFace.save(state, made: at(25), in: store)
        let saved = try XCTUnwrap(WatchFace.load(from: store))
        XCTAssertNil(saved.state.ticket)
        XCTAssertEqual(saved.state.exercise, "Bench")
        XCTAssertEqual(saved.made, at(25))
    }
}
