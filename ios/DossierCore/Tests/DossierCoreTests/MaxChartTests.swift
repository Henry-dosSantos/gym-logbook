import XCTest
@testable import DossierCore

/// Sessions done with a machine's whole stack ("max-10") on the charts.
final class MaxChartTests: XCTestCase {
    private let now = local(2026, 12, 20)
    private let log = """
    11/1/26
    Legs
    Leg Extensions-200-10/210-8/

    11/8/26
    Legs
    Leg Extensions-230-8/

    11/15/26
    Legs
    Leg Extensions-max-8/max-7.5/

    12/13/26
    Legs
    Leg Extensions-max-10/230-8/230-9/

    """

    func testMaxSessionsAreCharted() {
        let doc = parseDoc(log), s = defaultSettings
        let points = chartedPoints(doc, s, "leg extensions", now)
        XCTAssertEqual(points.map(\.isMax), [false, false, true, true])
        XCTAssertEqual(points.map(\.best.count), [8, 8, 8, 10])
        XCTAssertEqual(points[0].best.weight, .number(210))
        // Goals and trends keep to weights.
        XCTAssertEqual(progressPoints(doc, s, "leg extensions", now).map(\.best.weight), [.number(200), .number(230), .number(230)])
        let row = progressList(doc, s, now)[0]
        XCTAssertEqual(row.latest?.best.weight, .max)
        XCTAssertEqual(row.spark.count, 4)
        XCTAssertEqual(row.spark, row.spark.sorted())
    }

    func testMaxStandsAboveEveryWeight() throws {
        let scale = try XCTUnwrap(MaxScale(weights: [175, 230], reps: [7, 14, 10]))
        XCTAssertGreaterThan(scale.base, 230)
        XCTAssertGreaterThan(scale.load(7), scale.base)
        XCTAssertGreaterThan(scale.load(14), scale.load(10))
        XCTAssertEqual(scale.reps(scale.load(10)), 10, accuracy: 1e-9)
        let only = try XCTUnwrap(MaxScale(weights: [], reps: [8, 10]))
        XCTAssertEqual(only.load(10) - only.load(8), 2)
        XCTAssertNil(MaxScale(weights: [100], reps: []))
        // One weight only: the reps still get room.
        XCTAssertGreaterThan(try XCTUnwrap(MaxScale(weights: [230], reps: [8])).load(8), 230)
    }

    func testCurrentAndOlder() {
        func item(_ name: String, _ date: Date?) -> ExerciseProgress {
            ExerciseProgress(key: name, name: name, latest: nil, spark: [], lastDate: date)
        }
        let all = [item("a", local(2026, 6, 20)), item("b", local(2026, 3, 20)), item("c", local(2026, 3, 19)), item("d", nil)]
        let split = currentAndOlder(all, in: all)
        XCTAssertEqual(split.current.map(\.key), ["a", "b"])
        XCTAssertEqual(split.older.map(\.key), ["c", "d"])
        XCTAssertEqual(currentAndOlder([all[3]], in: [all[3]]).current.count, 1)
    }

    // MARK: What the iPhone's search says

    func testExerciseFacts() throws {
        let doc = parseDoc(log + """

        12/14/26
        Pull
        Bench-300-1/225-8/
        Pull ups-8/12/

        12/19/26
        Pull
        Bench-225-3/
        Pull ups-9/7/
        Assisted Dips-60-8/40-6/

        """)
        let facts = exerciseFacts(doc, defaultSettings, now)
        func fact(_ name: String) throws -> ExerciseFact { try XCTUnwrap(facts.first { $0.name.lowercased() == name }) }
        let bench = try fact("bench")
        XCTAssertEqual(bench.best?.weight, .number(300))
        XCTAssertEqual(bench.last?.weight, .number(225))
        XCTAssertEqual(bench.last?.count, 3)
        XCTAssertEqual(bench.lastDate.map { Calendar.log.component(.day, from: $0) }, 19)
        let machine = try fact("leg extensions")
        XCTAssertEqual(machine.best?.weight, .max)
        XCTAssertEqual(machine.best?.count, 10)
        let pullUps = try fact("pull ups")
        XCTAssertNil(pullUps.best?.weight)
        XCTAssertEqual(pullUps.best?.count, 12)
        XCTAssertEqual(pullUps.last?.count, 7)
        // Less help is better.
        XCTAssertEqual(try fact("assisted dips").best?.weight, .number(40))
    }
}
