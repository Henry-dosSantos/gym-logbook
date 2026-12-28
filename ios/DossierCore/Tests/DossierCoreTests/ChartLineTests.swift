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

    // MARK: Steady and estimated max

    private func days(_ list: [(Date, Double)], assisted: Bool = false) -> [ProgressPoint] {
        list.map { ProgressPoint(date: $0.0, oneRm: 0, best: SetInput(weight: .number($0.1), count: 8), setsText: "", dayLabel: "",
                                 assisted: assisted) }
    }

    func testALighterDayBetweenHeavyOnesIsAnEasierDay() {
        // Chin ups: 90 and 90 between 135s, two light days in a row too.
        let line = days([(local(2025, 7, 10), 135), (local(2025, 7, 24), 90), (local(2025, 7, 30), 90), (local(2025, 8, 5), 140),
                         (local(2025, 8, 12), 90), (local(2025, 8, 19), 145)])
        XCTAssertEqual(easierDays(line), [false, true, true, false, true, false])
        // 10% under is no easier day, a pound more is; the same in kg to the tenth.
        XCTAssertEqual(easierDays(days([(local(2025, 7, 1), 200), (local(2025, 7, 8), 180), (local(2025, 7, 15), 200)])), [false, false, false])
        XCTAssertEqual(easierDays(days([(local(2025, 7, 1), 200), (local(2025, 7, 8), 179), (local(2025, 7, 15), 200)])), [false, true, false])
        XCTAssertEqual(easierDays(days([(local(2025, 7, 1), 90.7), (local(2025, 7, 8), 81.6), (local(2025, 7, 15), 90.7)])), [false, false, false])
        XCTAssertEqual(easierDays([]), [])
        XCTAssertEqual(easierDays(Array(line.prefix(1))), [false])
    }

    func testARealStepBackStaysOnTheLine() {
        // Lighter for weeks: nothing heavy follows within 4 weeks.
        let back = days([(local(2025, 7, 1), 200), (local(2025, 7, 8), 150), (local(2025, 7, 15), 155), (local(2025, 8, 20), 200)])
        XCTAssertEqual(easierDays(back), [false, false, false, false])
        // After a break the first light day has nothing near it to be easier than.
        XCTAssertEqual(easierDays(days([(local(2025, 3, 1), 200), (local(2025, 7, 8), 150), (local(2025, 7, 15), 200)])), [false, false, false])
    }

    func testTheNewestLighterDayWaits() {
        let line = days([(local(2025, 7, 1), 200), (local(2025, 7, 8), 150)])
        XCTAssertEqual(easierDays(line), [false, true])
        // The second in a row is a step back, not another easier day.
        XCTAssertEqual(easierDays(line + days([(local(2025, 7, 15), 150)])), [false, false, false])
        XCTAssertEqual(easierDays(line + days([(local(2025, 7, 15), 205)])), [false, true, false])
    }

    func testEasierDaysInHelpAndMax() {
        // More help is easier.
        let help = days([(local(2025, 7, 1), 50), (local(2025, 7, 8), 70), (local(2025, 7, 15), 45)], assisted: true)
        XCTAssertEqual(easierDays(help), [false, true, false])
        let stack = [point(1, .max, 8), point(8, .number(200), 8), point(15, .max, 6)]
        XCTAssertEqual(easierDays(stack), [false, true, false])
    }

    func testTheEstimatedLineGoesThroughEveryDay() {
        let doc = parseDoc("""
        11/1/26
        Legs
        RDLs-365-5/

        11/8/26
        Legs
        RDLs-225-5/

        11/15/26
        Legs
        RDLs-405-1/355-8/

        11/22/26
        Legs
        RDLs-Max-6/

        """)
        let charted = chartedPoints(doc, s, "rdls", now), weighed = progressPoints(doc, s, "rdls", now, everywhere: true)
        let line = estimatedLine(charted: charted, weighed: weighed)
        XCTAssertEqual(line.map(\.atEstimate), [true, true, true, false])
        XCTAssertEqual(line[2].best, SetInput(weight: .number(355), reps: 8), "the set the estimate is from")
        XCTAssertEqual(line[2].load, estimate1RM(355, 8)!.rounded())
        XCTAssertTrue(line[3].isMax)
        XCTAssertEqual(easierDays(line), [false, false, false, false])
        XCTAssertEqual(easierDays(charted), [false, true, false, false])
        XCTAssertEqual(gainSince(line[0], in: Array(line.prefix(3))), .weight(line[2].load - line[0].load))
        // The small line on Progress is the same one, and each choice keeps its own.
        XCTAssertEqual(progressList(doc, s, now)[0].spark.count, 3)
        let row = progressList(doc, s, now, estimated: true)[0]
        XCTAssertEqual(row.spark.count, 4)
        XCTAssertEqual(Array(row.spark.prefix(3)), line.prefix(3).map(\.load))
        XCTAssertEqual(row.latest, charted.last)
        XCTAssertEqual(progressList(doc, s, now)[0].spark.count, 3)
    }

    // MARK: The strip

    func testTheStripsWindowIsAlwaysBigEnoughAndStaysUnderTheFinger() {
        let bounds = local(2022, 9, 1)...local(2026, 12, 20)
        for width in [300.0, 343, 700] {
            let strip = StripScale(bounds: bounds, width: width)
            let all = strip.edges(bounds)
            XCTAssertEqual(all.left, 0, accuracy: 0.001); XCTAssertEqual(all.right, width, accuracy: 0.001)
            for (from, to) in [(local(2026, 12, 10), local(2026, 12, 20)), (local(2024, 1, 1), local(2024, 1, 11)),
                               (local(2022, 9, 1), local(2022, 9, 11)), (local(2023, 1, 1), local(2025, 1, 1))] {
                let window = from...to, (left, right) = strip.edges(window)
                XCTAssertGreaterThanOrEqual(right - left, StripScale.least)
                XCTAssertGreaterThanOrEqual(left, 0); XCTAssertLessThanOrEqual(right, width + 0.001)
                // The stretch shown is inside it.
                let length = bounds.upperBound.timeIntervalSince(bounds.lowerBound)
                XCTAssertLessThanOrEqual(left, from.timeIntervalSince(bounds.lowerBound) / length * width + 0.001)
                XCTAssertGreaterThanOrEqual(right, to.timeIntervalSince(bounds.lowerBound) / length * width - 0.001)
                // What is held stays under the finger: 20 points across are 20 points on the strip.
                for grip in [StripGrip.start, .middle, .end] {
                    for way in [-20.0, 20] {
                        let next = pulledWindow(window, by: grip, strip.time(way), within: bounds), now = strip.edges(next)
                        let free = grip == .start ? next.lowerBound > bounds.lowerBound && next.upperBound.timeIntervalSince(next.lowerBound) > closestZoom + 1
                            : grip == .end ? next.upperBound < bounds.upperBound && next.upperBound.timeIntervalSince(next.lowerBound) > closestZoom + 1
                            : next.lowerBound > bounds.lowerBound && next.upperBound < bounds.upperBound
                        guard free else { continue }
                        if grip != .end { XCTAssertEqual(now.left - left, way, accuracy: 0.01) }
                        if grip != .start { XCTAssertEqual(now.right - right, way, accuracy: 0.01) }
                    }
                }
                // 44 points of middle, and an end can be taken from outside.
                let middle = stride(from: left, through: right, by: 0.5).filter { strip.grip(at: $0, window) == .middle }
                XCTAssertGreaterThanOrEqual(Double(middle.count) / 2, 43.5)
                XCTAssertEqual(strip.grip(at: left - 20, window), .start)
                XCTAssertEqual(strip.grip(at: right + 20, window), .end)
            }
            XCTAssertEqual(strip.grip(at: 5, bounds), .start)
            XCTAssertEqual(strip.grip(at: width - 5, bounds), .end)
            XCTAssertEqual(strip.grip(at: width * 0.6, bounds), .end)
        }
    }

    func testTwoFingersPinchAndSlideAtOnce() {
        let bounds = local(2022, 9, 1)...local(2026, 12, 20), base = local(2025, 1, 1)...local(2025, 7, 1)
        let length = base.upperBound.timeIntervalSince(base.lowerBound)
        let next = heldWindow(base, to: length / 2, from: 0.25, at: 0.75, within: bounds)
        let day = base.lowerBound.addingTimeInterval(length * 0.25)
        XCTAssertEqual(next.upperBound.timeIntervalSince(next.lowerBound), length / 2, accuracy: 1)
        XCTAssertEqual(day.timeIntervalSince(next.lowerBound) / (length / 2), 0.75, accuracy: 0.001)
        // Past what the period shows, and no further than what was logged.
        XCTAssertEqual(heldWindow(base, to: length, from: 0, at: 40, within: bounds).lowerBound, bounds.lowerBound)
        XCTAssertEqual(heldWindow(base, to: length, from: 0, at: -40, within: bounds).upperBound, bounds.upperBound)
        // At the closest it only slides.
        let close = local(2025, 1, 1)...local(2025, 1, 1).addingTimeInterval(closestZoom)
        XCTAssertEqual(heldWindow(close, to: 3600, from: 0.5, at: 0.5, within: bounds), close)
    }
}
