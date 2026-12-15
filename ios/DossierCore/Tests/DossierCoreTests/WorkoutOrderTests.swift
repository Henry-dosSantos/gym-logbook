import XCTest
@testable import DossierCore

final class WorkoutOrderTests: XCTestCase {
    func testSwipePastAnUnloggedExerciseDefersIt() {
        let order = [
            WorkoutStep(name: "Bench", sets: 2),
            WorkoutStep(name: "Chin ups", sets: 0),
            WorkoutStep(name: "Row", sets: 0),
            WorkoutStep(name: "Curl", sets: 0),
        ]
        let result = swipeWorkout(order, from: 1, forward: true)
        XCTAssertEqual(result.order.map(\.name), ["Bench", "Row", "Curl", "Chin ups"])
        XCTAssertEqual(result.order[result.index].name, "Row")
        XCTAssertEqual(result.order.map(\.sets), [2, 0, 0, 0])
    }

    func testLoggedExerciseStaysPut() {
        let order = [
            WorkoutStep(name: "Bench", sets: 2),
            WorkoutStep(name: "Row", sets: 1),
            WorkoutStep(name: "Curl", sets: 0),
        ]
        let result = swipeWorkout(order, from: 0, forward: true)
        XCTAssertEqual(result.order.map(\.name), ["Bench", "Row", "Curl"])
        XCTAssertEqual(result.index, 1)
    }

    func testSwipeBackDoesNotReorderAndStillReachesADeferredExercise() {
        let order = [
            WorkoutStep(name: "Bench", sets: 2),
            WorkoutStep(name: "Chin ups", sets: 0),
            WorkoutStep(name: "Row", sets: 0),
        ]
        let forward = swipeWorkout(order, from: 1, forward: true)
        XCTAssertEqual(forward.order.map(\.name), ["Bench", "Row", "Chin ups"])
        let back = swipeWorkout(forward.order, from: forward.index, forward: false)
        XCTAssertEqual(back.order.map(\.name), ["Bench", "Row", "Chin ups"])
        XCTAssertEqual(back.order[back.index].name, "Bench")

        var page = forward
        var seen: [String] = []
        for _ in 0..<page.order.count {
            seen.append(page.order[page.index].name)
            page = swipeWorkout(page.order, from: page.index, forward: true)
        }
        XCTAssertTrue(seen.contains("Chin ups"))
    }

    func testLastUnloggedExerciseWrapsWithoutJumpingTheQueue() {
        let order = [
            WorkoutStep(name: "Bench", sets: 2),
            WorkoutStep(name: "Curl", sets: 0),
        ]
        let result = swipeWorkout(order, from: 1, forward: true)
        XCTAssertEqual(result.order.map(\.name), ["Bench", "Curl"])
        XCTAssertEqual(result.order[result.index].name, "Bench")
    }

    func testReconcileKeepsASavedOrderAndAppendsWhatIsNew() {
        let order = reconcileWorkoutOrder(
            saved: ["Row", "Bench", "Curl"],
            logged: [WorkoutStep(name: "Bench", sets: 2)],
            upcoming: ["Curl", "Raise"],
            current: "Row"
        )
        XCTAssertEqual(order.map(\.name), ["Row", "Bench", "Curl", "Raise"])
        XCTAssertEqual(order.map(\.sets), [0, 2, 0, 0])
    }

    func testAVerticalDragIsNotAPage() {
        XCTAssertNil(horizontalPage(dx: 10, dy: 80))
        XCTAssertNil(horizontalPage(dx: 40, dy: 30))
        XCTAssertNil(horizontalPage(dx: 60, dy: 50))
    }

    func testAHorizontalDragIsAPage() {
        XCTAssertEqual(horizontalPage(dx: -80, dy: 10), true)
        XCTAssertEqual(horizontalPage(dx: 90, dy: -12), false)
    }

    func testReconcileDropsAnExerciseThatIsGone() {
        let order = reconcileWorkoutOrder(
            saved: ["Gone", "Bench"],
            logged: [WorkoutStep(name: "Bench", sets: 1)],
            upcoming: [],
            current: nil
        )
        XCTAssertEqual(order.map(\.name), ["Bench"])
    }
}
