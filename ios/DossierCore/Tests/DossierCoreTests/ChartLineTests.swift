import XCTest
@testable import DossierCore

/// The exercise chart's line: the heaviest set of each day, and what was gained since one of them.
final class ChartLineTests: XCTestCase {
    private let now = local(2026, 12, 20)
    private let s = defaultSettings
    private let log = """
    9/10/26
    Legs
    RDLs-365-4/335-4/

    10/21/26
    Legs
    RDLs-405-1/355-6/

    11/17/26
    Legs
    RDLs-405-1/405-2/365-6/365-3/

    12/17/26
    Legs
    RDLs-385-5/

    """

    func testTheLineIsTheHeaviestSetOfTheDay() {
        let doc = parseDoc(log)
        let line = chartedPoints(doc, s, "rdls", now)
        XCTAssertEqual(line.map(\.load), [365, 405, 405, 385])
        XCTAssertEqual(line[2].best, SetInput(weight: .number(405), reps: 2), "the most reps at that weight")
        // Goals, trends and the estimated max go by the best estimate, as before.
        let estimates = progressPoints(doc, s, "rdls", now)
        XCTAssertEqual(estimates[2].best, SetInput(weight: .number(365), reps: 6))
        XCTAssertEqual(line.map(\.oneRm), estimates.map(\.oneRm))
        // The small line and the row beside it say the same as the chart.
        let row = progressList(doc, s, now)[0]
        XCTAssertEqual(row.spark, [365, 405, 405, 385])
        XCTAssertEqual(row.latest, line.last)
    }

    func testTheChartIsOfEveryPlaceAndGoalsKeepToTheGym() {
        let doc = parseDoc("""
        11/1/26
        Legs
        RDLs-365-5/

        11/8/26
        Legs (home)
        RDLs-375-5/

        11/15/26
        Legs (home, light)
        RDLs-315-5/

        11/22/26
        Legs (maintain)
        RDLs-365-5/

        """)
        XCTAssertEqual(chartedPoints(doc, s, "rdls", now).map(\.load), [365, 375], "every place, no light or maintain days")
        XCTAssertEqual(progressList(doc, s, now)[0].spark, [365, 375])
        XCTAssertEqual(progressPoints(doc, s, "rdls", now, everywhere: true).map(\.load), [365, 375])
        XCTAssertEqual(progressPoints(doc, s, "rdls", now).map(\.load), [365])
        XCTAssertEqual(chartedPoints(doc, s, "rdls", now, place: .home).map(\.load), [375])
        let goal = Goal(weight: 400, reps: 5, date: now)
        XCTAssertEqual(goalSessions(doc, s, "rdls", goal, now).map(\.load), [365])
    }

    func testDumbbellPairsStayPairs() {
        let line = chartedPoints(parseDoc("12/1/26\nPush\nDB Bench-80s-5/70s-12/\n"), s, "db bench", now)
        XCTAssertEqual(line.map(\.best), [SetInput(weight: .number(80), pair: true, reps: 5)])
    }

    func testGainSinceIsAgainstTheHeaviestSince() {
        let line = chartedPoints(parseDoc(log), s, "rdls", now)
        XCTAssertEqual(gainSince(line[0], in: line), .weight(40), "the lighter last day changes nothing")
        XCTAssertNil(gainSince(line[1], in: line), "the same weight again is no more")
        XCTAssertNil(gainSince(line[3], in: line))
    }

    func testRecordDays() {
        // The first day has nothing before it, and 405 again is no record.
        XCTAssertEqual(recordMarks(chartedPoints(parseDoc(log), s, "rdls", now)), [false, true, false, false])
        XCTAssertEqual(recordMarks([]), [])
        let help = [60.0, 45, 50, 40].enumerated().map { point($0.offset + 1, .number($0.element), 8, assisted: true) }
        XCTAssertEqual(recordMarks(help), [false, true, false, true])
        let stack = [point(1, .number(200), 8), point(2, .max, 7), point(3, .number(230), 8), point(4, .max, 9)]
        XCTAssertEqual(recordMarks(stack), [false, true, false, true])
        XCTAssertEqual(recordMarks([point(1, nil, 8), point(2, nil, 11), point(3, nil, 11)]), [false, true, false])
    }

    func testEveryWorkoutHasADotAndNoneTouch() {
        XCTAssertEqual(dotRadius(days: 30), 4)
        XCTAssertEqual(dotRadius(days: 182), 4)
        XCTAssertEqual(dotRadius(days: 365), 2.83, accuracy: 0.01)
        XCTAssertEqual(dotRadius(days: 1500), 2.25)
        for days in stride(from: 10.0, through: 4000, by: 10) {
            XCTAssertGreaterThan(dotRadius(days: days) * 2, chartLineWidth(days: days) * 1.5, "the line hides them")
        }
        XCTAssertEqual(dotRadii([(100, 10), (50, 20), (0, 30)], most: 4), [4, 4, 4], "far apart, all full size")
        XCTAssertEqual(dotRadii([(50, 20), (50, 20)], most: 4), [4, 4], "one over the other is one dot")
        XCTAssertEqual(dotRadii([], most: 4), [])
        // Level, on a slope, and jumping up and down; the latest first.
        for step in stride(from: 1.0, through: 10, by: 0.5) {
            for rise in [0.0, 0.3, 40] {
                let spots = (0..<40).map { (x: 400 - Double($0) * step, y: Double($0 % 2) * rise) }
                let radii = dotRadii(spots, most: 4)
                for i in spots.indices {
                    XCTAssertGreaterThan(radii[i], 0, "workout \(i) has no dot")
                    for j in 0..<i {
                        let apart = hypot(spots[i].x - spots[j].x, spots[i].y - spots[j].y)
                        XCTAssertLessThan(radii[i] + radii[j], apart, "dots \(i) and \(j), \(step) apart")
                    }
                }
            }
        }
    }

    /// Held on a day, swiped up to the closest zoom and back down, a few points at a time.
    func testSwipeZoomKeepsTheDayInPlace() {
        let start = local(2023, 1, 1), end = local(2026, 12, 20)
        let bounds = start...end
        func length(_ w: ClosedRange<Date>) -> Double { w.upperBound.timeIntervalSince(w.lowerBound) }
        for day in [start, local(2024, 5, 1), end] {
            var window = bounds
            func place() -> Double { day.timeIntervalSince(window.lowerBound) / length(window) }
            let held = place()
            for _ in 0..<200 {
                let next = zoomedWindow(window, to: swipedSpan(length(window), by: -3), at: place(), within: bounds)
                XCTAssertLessThanOrEqual(length(next), length(window) + 1)
                window = next
                XCTAssertEqual(place(), held, accuracy: 0.001)
            }
            XCTAssertEqual(length(window), closestZoom, accuracy: 1)
            for _ in 0..<200 {
                window = zoomedWindow(window, to: swipedSpan(length(window), by: 3), at: place(), within: bounds)
                XCTAssertTrue((-0.001...1.001).contains(place()))
            }
            XCTAssertEqual(length(window), length(bounds), accuracy: 1)
        }
        XCTAssertEqual(swipedSpan(100, by: -55), 50, accuracy: 0.001)
    }

    private func point(_ day: Int, _ weight: Weight?, _ count: Double, assisted: Bool = false) -> ProgressPoint {
        ProgressPoint(date: local(2026, 12, day), oneRm: 0, best: SetInput(weight: weight, count: count), setsText: "",
                      dayLabel: "", assisted: assisted)
    }

    func testGainSinceInHelpRepsAndMax() {
        let help = [point(1, .number(60), 8, assisted: true), point(8, .number(45), 8, assisted: true),
                    point(15, .number(50), 8, assisted: true)]
        XCTAssertEqual(gainSince(help[0], in: help), .help(15))
        XCTAssertNil(gainSince(help[1], in: help))
        let bodyweight = [point(1, nil, 8), point(8, nil, 11), point(15, nil, 9)]
        XCTAssertEqual(gainSince(bodyweight[0], in: bodyweight), .reps(3))
        let stack = [point(1, .number(200), 8), point(8, .max, 7), point(15, .max, 9), point(16, .number(230), 8)]
        XCTAssertEqual(gainSince(stack[0], in: stack), .max)
        XCTAssertEqual(gainSince(stack[1], in: stack), .reps(2))
        XCTAssertNil(gainSince(stack[2], in: stack), "a weight is never more than the whole stack")
    }
}
