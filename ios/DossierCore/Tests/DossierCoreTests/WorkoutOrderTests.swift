import XCTest
@testable import DossierCore

final class WorkoutOrderTests: XCTestCase {
    func testSwipePastAnUnloggedExerciseLeavesItInPlace() {
        let order = [
            WorkoutStep(name: "Bench", sets: 2),
            WorkoutStep(name: "Chin ups", sets: 0),
            WorkoutStep(name: "Row", sets: 0),
            WorkoutStep(name: "Curl", sets: 0),
        ]
        let result = swipeWorkout(order, from: 1, forward: true)
        XCTAssertEqual(result.order.map(\.name), ["Bench", "Chin ups", "Row", "Curl"])
        XCTAssertEqual(result.index, 2)
        XCTAssertEqual(result.order[result.index].name, "Row")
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

    func testSwipeBackReturnsToTheSameExercise() {
        let order = [
            WorkoutStep(name: "Bench", sets: 2),
            WorkoutStep(name: "Incline dumbbell", sets: 0),
            WorkoutStep(name: "Dumbbell lat raises", sets: 0),
        ]
        let forward = swipeWorkout(order, from: 1, forward: true)
        XCTAssertEqual(forward.order.map(\.name), order.map(\.name))
        XCTAssertEqual(forward.index, 2)
        let back = swipeWorkout(forward.order, from: forward.index, forward: false)
        XCTAssertEqual(back.index, 1)
        XCTAssertEqual(back.order[back.index].name, "Incline dumbbell")
    }

    func testATimelineStaysPutWhenYouSwipeForwardAndBack() {
        let names = ["Bench", "Fly", "Incline dumbbell", "Dumbbell lat raises"]
        let order = names.map { WorkoutStep(name: $0, sets: 0) }
        var index = 2
        var seen = [index]
        for forward in [true, false, true] {
            let page = swipeWorkout(order, from: index, forward: forward)
            XCTAssertEqual(page.order.map(\.name), names)
            index = page.index
            seen.append(index)
        }
        XCTAssertEqual(seen, [2, 3, 2, 3])
        XCTAssertEqual(order[seen[1]].name, "Dumbbell lat raises")
        XCTAssertEqual(order[seen[2]].name, "Incline dumbbell")
        XCTAssertEqual(order[seen[3]].name, "Dumbbell lat raises")
    }

    func testThePlanOrderDoesNotMoveWhenTheCurrentExerciseChanges() {
        let template = ["Bench", "Fly", "Incline dumbbell", "Dumbbell lat raises"]
        let logged = [WorkoutStep(name: "Bench", sets: 1)]
        let onThird = fixedWorkoutOrder(template: template, logged: logged,
                                        upcoming: ["Fly", "Dumbbell lat raises"], current: "Incline dumbbell")
        let onFourth = fixedWorkoutOrder(template: template, logged: logged,
                                         upcoming: ["Fly", "Incline dumbbell"], current: "Dumbbell lat raises")
        XCTAssertEqual(onThird.map(\.name), template)
        XCTAssertEqual(onFourth.map(\.name), template)
    }

    func testLastExerciseWrapsToTheFirst() {
        let order = [
            WorkoutStep(name: "Bench", sets: 2),
            WorkoutStep(name: "Curl", sets: 0),
        ]
        let result = swipeWorkout(order, from: 1, forward: true)
        XCTAssertEqual(result.order.map(\.name), ["Bench", "Curl"])
        XCTAssertEqual(result.index, 0)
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
