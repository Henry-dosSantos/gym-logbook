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
                for (grip, at) in [(StripGrip.start, left + 2), (.middle, (left + right) / 2), (.end, right - 2)] {
                    XCTAssertEqual(strip.grip(at: at, window), grip)
                    for way in [-20.0, 20] {
                        var pull = StripPull(window, on: strip)
                        _ = pull.move([StripFinger(id: 1, landed: at, x: at + way * 0.4)])
                        let next = pull.move([StripFinger(id: 1, landed: at, x: at + way * 1.5)]), now = strip.edges(next)
                        let way = way * 1.5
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

    /// The ends of the window on a strip of four years, in points across it.
    private let years = StripScale(bounds: local(2022, 9, 1)...local(2026, 12, 20), width: 343)
    private func finger(_ id: Int, _ landed: Double, _ x: Double) -> StripFinger { StripFinger(id: id, landed: landed, x: x) }

    func testAnEndMovesFromTheFirstPointAndCatchesUpWithTheFinger() {
        let window = local(2024, 1, 1)...local(2025, 1, 1), (left, right) = years.edges(window)
        for way in [1.0, -1] {
            var pull = StripPull(window, on: years), last = left
            // It is a drag 8 points in: that is no jump, and from there no step is much more than the finger's own.
            for x in stride(from: 8.0, through: 60, by: 0.5) {
                let now = years.edges(pull.move([finger(1, left, left + way * x)]))
                if x == 8 { XCTAssertEqual(now.left, left, accuracy: 0.001) }
                XCTAssertGreaterThanOrEqual((now.left - last) * way, -0.001)
                XCTAssertLessThanOrEqual((now.left - last) * way, 0.76)
                XCTAssertEqual(now.right, right, accuracy: 0.001)
                if x >= 24 { XCTAssertEqual(now.left, left + way * x, accuracy: 0.001) }
                last = now.left
            }
        }
    }

    func testTwoFingersHoldAnEndEach() {
        let window = local(2024, 1, 1)...local(2025, 7, 1), (left, right) = years.edges(window)
        // Both land at once: nothing has moved yet.
        var pull = StripPull(window, on: years)
        XCTAssertEqual(pull.move([finger(1, right + 5, right + 5), finger(2, left - 5, left - 5)]), window)
        // Inwards: each end under its own finger.
        var now = years.edges(pull.move([finger(1, right + 5, right - 15), finger(2, left - 5, left + 7)]))
        XCTAssertEqual(now.left, left + 12, accuracy: 0.001); XCTAssertEqual(now.right, right - 20, accuracy: 0.001)
        // Both the same way: the window moves, as long as it was.
        let long = pull.window.upperBound.timeIntervalSince(pull.window.lowerBound)
        now = years.edges(pull.move([finger(1, right + 5, right - 45), finger(2, left - 5, left - 23)]))
        XCTAssertEqual(now.left, left - 18, accuracy: 0.001); XCTAssertEqual(now.right, right - 50, accuracy: 0.001)
        XCTAssertEqual(pull.window.upperBound.timeIntervalSince(pull.window.lowerBound), long, accuracy: 1)
        // Apart, past both sides of the strip: all of it.
        XCTAssertEqual(pull.move([finger(1, right + 5, 400), finger(2, left - 5, -40)]), years.bounds)
        // Together: ten days, between the fingers.
        let close = pull.move([finger(1, right + 5, 200), finger(2, left - 5, 200)])
        XCTAssertEqual(close.upperBound.timeIntervalSince(close.lowerBound), closestZoom, accuracy: 1)
        XCTAssertTrue(window.contains(close.lowerBound))
    }

    func testAFingerThatJoinsOrLiftsMovesNothing() {
        let window = local(2024, 1, 1)...local(2025, 7, 1), (left, right) = years.edges(window)
        // The first holds the left end, a second takes the right one, wherever beside it that lands.
        for second in [right, right - 40, right + 60] {
            var pull = StripPull(window, on: years)
            _ = pull.move([finger(1, left, left + 8)])
            let alone = pull.move([finger(1, left, left + 30)])
            XCTAssertEqual(pull.move([finger(1, left, left + 30), finger(2, second, second)]), alone)
            let both = pull.move([finger(1, left, left + 40), finger(2, second, second - 10)]), now = years.edges(both)
            XCTAssertEqual(now.left, left + 40, accuracy: 0.001); XCTAssertEqual(now.right, right - 10, accuracy: 0.001)
            // The first lifts, and later the other.
            XCTAssertEqual(pull.move([finger(2, second, second - 10)]), both)
        }
        // From the middle: both ends, and the middle again once the other is gone.
        var pull = StripPull(window, on: years)
        let middle = (left + right) / 2
        _ = pull.move([finger(1, middle, middle + 8)])
        let moved = pull.move([finger(1, middle, middle + 24)])
        XCTAssertEqual(years.edges(moved).left, left + 24, accuracy: 0.001)
        XCTAssertEqual(pull.move([finger(1, middle, middle + 24), finger(2, right + 30, right + 30)]), moved)
        let wider = pull.move([finger(1, middle, middle + 24), finger(2, right + 30, right + 40)])
        XCTAssertEqual(wider.lowerBound, moved.lowerBound)
        XCTAssertEqual(years.edges(wider).right, right + 34, accuracy: 0.001)
        XCTAssertEqual(pull.move([finger(1, middle, middle + 24)]), wider)
        let on = pull.move([finger(1, middle, middle + 14)])
        XCTAssertEqual(on.upperBound.timeIntervalSince(on.lowerBound), wider.upperBound.timeIntervalSince(wider.lowerBound), accuracy: 1)
        XCTAssertEqual(years.edges(on).left, years.edges(wider).left - 10, accuracy: 0.001)
    }

    /// Any fingers at all, many times over: what is shown stays inside the strip, no closer than ten days, and never changes
    /// with a finger that joins or lifts, only with one that moves, and no further than that did.
    func testNothingJumpsUnderAnyFingers() {
        var random = Seeded(state: 11)
        for round in 0..<400 {
            let span: TimeInterval = [10, 40, 400, 1200][round % 4] * 86400
            let start = years.bounds.lowerBound.addingTimeInterval(Double.random(in: 0...300, using: &random) * 86400)
            var pull = StripPull(start...start.addingTimeInterval(span), on: years)
            var down: [StripFinger] = [], next = 0
            for _ in 0..<60 {
                let before = years.edges(pull.window)
                switch Int.random(in: 0..<6, using: &random) {
                case 0 where down.count < 2 && next > 0:
                    next += 1
                    let x = Double.random(in: 0...343, using: &random)
                    down.append(finger(next, x, x))
                case 1 where down.count == 2: down.remove(at: Int.random(in: 0..<2, using: &random))
                default:
                    if down.isEmpty {
                        next += 1
                        let x = Double.random(in: 0...343, using: &random)
                        down = [finger(next, x, x + 8)]
                        XCTAssertEqual(years.edges(pull.move(down)).left, before.left, accuracy: 0.001)
                        continue
                    }
                    var most = 0.0
                    down = down.map {
                        let by = Double.random(in: -12...12, using: &random)
                        most = max(most, abs(by))
                        return finger($0.id, $0.landed, $0.x + by)
                    }
                    let now = years.edges(pull.move(down))
                    XCTAssertLessThanOrEqual(max(abs(now.left - before.left), abs(now.right - before.right)), most * 1.5 + 0.001)
                    let shown = pull.window.upperBound.timeIntervalSince(pull.window.lowerBound)
                    XCTAssertGreaterThanOrEqual(shown, closestZoom - 1)
                    XCTAssertEqual(pull.window.clamped(to: years.bounds), pull.window)
                    continue
                }
                let now = years.edges(pull.move(down))
                XCTAssertEqual(now.left, before.left, accuracy: 0.01); XCTAssertEqual(now.right, before.right, accuracy: 0.01)
            }
        }
    }

    func testAStretchUnderTenDaysDoesNotJumpToTen() {
        let strip = StripScale(bounds: local(2026, 11, 1)...local(2026, 12, 20), width: 343)
        let week = local(2026, 12, 13)...local(2026, 12, 20), left = strip.edges(week).left
        var pull = StripPull(week, on: strip)
        XCTAssertEqual(pull.move([finger(1, left, left + 8)]), week)
        XCTAssertEqual(pull.move([finger(1, left, left + 30)]), week)
        XCTAssertEqual(strip.edges(pull.move([finger(1, left, left - 30)])).left, left - 30, accuracy: 0.001)
    }

    // MARK: How far up and down the chart reaches

    func testTheChartFitsWhatIsOnIt() {
        let loads = [100.0, 200, 150, 160, 90], places = [-1.0, -0.5, 0.2, 0.8, 1.6], none = Array(repeating: false, count: 5)
        let reach = chartReach(loads, at: places, easier: none)
        // The sessions, and the line from the left side on, level with the one before. Not the one before that, nor the next.
        XCTAssertEqual(reach.high, 200); XCTAssertEqual(reach.low, 150)
        // A little of the chart lies left of its left side.
        XCTAssertEqual(chartReach(loads, at: [-1, -0.02, 0.2, 0.8, 1.6], easier: none, beside: 0.03).low, 100)
        // The goal, as far as its line has come out.
        let goal = chartReach([100, 110], at: [0.2, 0.6], easier: [false, false], goal: (150, 0.5))
        XCTAssertEqual(goal.low, 100); XCTAssertEqual(goal.high, 130)
        // The last session long gone by: the goal's line still comes out of it.
        XCTAssertEqual(chartReach([100, 110], at: [-3, -2], easier: [false, false], goal: (150, 1)).high, 150)
        XCTAssertEqual(chartReach([100, 110], at: [2, 3], easier: [false, false]).low, 100)
        XCTAssertEqual(chartReach([], at: [], easier: []).high, 0)
        // Between two sessions far apart: level with the one before.
        let gap = chartReach([100, 200, 300], at: [-4, 5, 9], easier: [false, false, false])
        XCTAssertEqual(gap.low, 100); XCTAssertEqual(gap.high, 100)
        // A step on the way to the goal makes its room as it comes in.
        func step(_ place: Double) -> Double {
            chartReach([100, 110], at: [0.2, 0.6], easier: [false, false], goal: (150, 0.1), stairs: [(130, place)]).high
        }
        XCTAssertEqual(step(1.1), 114); XCTAssertEqual(step(0.97), 120, accuracy: 0.001); XCTAssertEqual(step(0.8), 130)
    }

    /// A light day and an easier one leave through the left side as the chart zooms: the reach follows a little at a time.
    /// Until December 28, 2026 it went from one to the other between two frames.
    func testTheChartsReachNeverJumps() {
        var random = Seeded(state: 5)
        var days: [Double] = [0], loads: [Double] = [100], easier = [false]
        while days.last! < 900 {
            days.append(days.last! + Double.random(in: 2...9, using: &random))
            loads.append(100 + days.last! / 10 + Double.random(in: -30...30, using: &random))
            easier.append(Int.random(in: 0..<8, using: &random) == 0)
        }
        var last: (low: Double, high: Double)?, start = 0.0
        while start < 600 {
            let places = days.map { ($0 - start) / (900 - start) }, reach = chartReach(loads, at: places, easier: easier, margin: reachMargin)
            // Never less than the chart needs standing still.
            let still = chartReach(loads, at: places, easier: easier)
            XCTAssertLessThanOrEqual(reach.low, still.low + 1e-9); XCTAssertGreaterThanOrEqual(reach.high, still.high - 1e-9)
            for i in days.indices where places[i] >= 0 && places[i] <= 1 {
                XCTAssertLessThanOrEqual(reach.low, loads[i] + 1e-9); XCTAssertGreaterThanOrEqual(reach.high, loads[i] - 1e-9)
            }
            if let last {
                // The line comes in level with the workout before the chart. As the next one leaves, that one gives up the
                // little it has lost by standing further off: under 1 lb here, of workouts up to 60 lb apart.
                XCTAssertLessThan(abs(reach.low - last.low), 0.8); XCTAssertLessThan(abs(reach.high - last.high), 0.8)
            }
            last = reach
            start += 0.5
        }
    }

    func testAZoomKnowsWhichWayItGoes() {
        let day = 86400.0, end = local(2026, 12, 20)
        func back(_ days: Double, _ later: Double = 0) -> ClosedRange<Date> {
            end.addingTimeInterval(-days * day)...end.addingTimeInterval(later * day)
        }
        var glide = ZoomGlide(back(100))
        // A finger that trembles, or only moves the stretch, is no zoom.
        for i in 0..<50 { glide.move(to: back(i % 2 == 0 ? 102 : 98.5)) }
        XCTAssertFalse(glide.widens); XCTAssertFalse(glide.widened); XCTAssertEqual(glide.margin, reachMargin)
        // Longer to the left: the right side stands still. To both sides: the day in between.
        glide.move(to: back(200))
        XCTAssertTrue(glide.widens); XCTAssertTrue(glide.byRatio); XCTAssertEqual(glide.still, 1); XCTAssertGreaterThan(glide.margin, reachMargin)
        glide.move(to: back(198.5, 100))
        XCTAssertEqual(glide.still, 0.5, accuracy: 0.001)
        // Back in: not widening, but it has.
        glide.move(to: back(120))
        XCTAssertFalse(glide.widens); XCTAssertTrue(glide.widened); XCTAssertTrue(glide.byRatio)
        // Only ever in: by its length, as before.
        glide = ZoomGlide(back(100))
        glide.move(to: back(60))
        XCTAssertFalse(glide.widens); XCTAssertFalse(glide.widened); XCTAssertFalse(glide.byRatio)
        glide.move(to: back(100))
        XCTAssertTrue(glide.widens); XCTAssertTrue(glide.byRatio)
    }

    /// An end pulled across four years in a fraction of a second, drawn 120 times a second with the app's glides
    /// (`GlidingPlot`). How much a session's speed up or down changes between two frames is what is seen as a step: until
    /// December 29, 2026 as much as a third of the chart on a real log.
    func testZoomingOutFastHasNoSteps() {
        struct Spring {
            var value: Double, speed = 0.0
            init(_ value: Double) { self.value = value }
            mutating func step(to target: Double, _ response: Double) -> Double {
                let w = 2 * Double.pi / response, dt = 1.0 / 120, away = value - target, c = speed + w * away, fade = exp(-w * dt)
                value = target + (away + c * dt) * fade
                speed = (speed - w * c * dt) * fade
                return value
            }
        }
        var random = Seeded(state: 9)
        var days: [Double] = [0], loads: [Double] = [60], easier = [false]
        while days.last! < 1500 {
            days.append(days.last! + Double.random(in: 3...12, using: &random))
            loads.append(60 + days.last! / 15 + Double.random(in: -20...20, using: &random))
            easier.append(Int.random(in: 0..<8, using: &random) == 0)
        }
        let whole = days.last!, tall = 202.0
        func date(_ day: Double) -> Date { Date(timeIntervalSinceReferenceDate: day * 86400) }
        func replay(points: Double, toLeft: Bool, glides: Bool) -> Double {
            var from = toLeft ? whole - 60 : 0, to = toLeft ? whole : 60
            var glide = ZoomGlide(date(from)...date(to))
            func reach(_ from: Double, _ to: Double, _ margin: Double) -> (low: Double, high: Double) {
                chartReach(loads, at: days.map { ($0 - from) / (to - from) }, easier: easier, margin: margin)
            }
            let first = reach(from, to, reachMargin)
            var low = Spring(first.low), high = Spring(first.high), margin = Spring(reachMargin)
            var length = Spring(Foundation.log(to - from)), linear = Spring(to - from), end = Spring(to)
            var before: [Int: Double] = [:], speeds: [Int: Double] = [:], worst = 0.0
            for _ in 0..<160 {
                let step = points / 120 / 294 * whole
                if toLeft { from = max(0, from - step) } else { to = min(whole, to + step) }
                glide.move(to: date(from)...date(to))
                let out = glides && glide.widens, aim = glides ? glide.margin : reachMargin
                let wanted = reach(from, to, aim), time = out ? 0.3 : 0.12, height = out ? 0.25 : 0.4
                let long = linear.step(to: to - from, time), even = exp(length.step(to: Foundation.log(to - from), time))
                let right = end.step(to: to, time), shown = glides && glide.byRatio ? even : long
                let edge = glidedEnd(right, linear: long, length: shown, still: glide.still)
                // Never past what there is.
                XCTAssertLessThan(edge, whole + 0.01); XCTAssertGreaterThan(edge - shown, -0.01)
                let needed = reach(edge - shown, edge, margin.step(to: aim, height))
                let bottom = min(low.step(to: wanted.low, height), needed.low), top = max(high.step(to: wanted.high, height), needed.high)
                let pad = max((top - bottom) * 0.12, top * 0.02, 1)
                var now: [Int: Double] = [:], moved: [Int: Double] = [:]
                for i in days.indices where days[i] >= edge - shown && days[i] <= edge {
                    now[i] = tall * (top + pad - loads[i]) / (top - bottom + pad * 2)
                    guard let was = before[i] else { continue }
                    moved[i] = now[i]! - was
                    if let speed = speeds[i] { worst = max(worst, abs(moved[i]! - speed)) }
                }
                (before, speeds) = (now, moved)
            }
            return worst
        }
        for points in [600.0, 1500, 3000] {
            for toLeft in [true, false] {
                let was = replay(points: points, toLeft: toLeft, glides: false), now = replay(points: points, toLeft: toLeft, glides: true)
                XCTAssertLessThan(now, 16); XCTAssertLessThan(now, was * 0.6)
            }
        }
    }

    /// The strip's window slid through four years in a flick while zoomed in on two months: every session is on the chart
    /// for a frame or two, and the height fitted to those alone went up and down with every one of them. Drawn 120 times a
    /// second with the app's glides, as above.
    func testSlidingFastCloseInKeepsItsHeight() {
        var random = Seeded(state: 9)
        var days: [Double] = [0], loads: [Double] = [60], easier = [false]
        while days.last! < 1500 {
            days.append(days.last! + Double.random(in: 3...12, using: &random))
            loads.append(60 + days.last! / 15 + Double.random(in: -20...20, using: &random))
            easier.append(Int.random(in: 0..<8, using: &random) == 0)
        }
        let whole = days.last!, tall = 202.0
        func date(_ day: Double) -> Date { Date(timeIntervalSinceReferenceDate: day * 86400) }
        func spring(_ value: inout Double, _ speed: inout Double, _ target: Double, _ response: Double) {
            let w = 2 * Double.pi / response, dt = 1.0 / 120, away = value - target, c = speed + w * away, fade = exp(-w * dt)
            value = target + (away + c * dt) * fade
            speed = (speed - w * c * dt) * fade
        }
        /// The farthest the top or bottom of the height went in one frame, and in all, in points.
        func replay(points: Double, span: Double, looksAhead: Bool, races: Bool = false) -> (worst: Double, all: Double, over: Double) {
            var from = whole - span
            var glide = ZoomGlide(date(from)...date(whole)), clock = 0.0
            func reach(_ from: Double, _ margin: Double) -> (low: Double, high: Double) {
                chartReach(loads, at: days.map { ($0 - from) / span }, easier: easier, margin: margin)
            }
            var (low, high) = reach(from, reachMargin), margin = reachMargin, left = from
            var speeds = (0.0, 0.0, 0.0, 0.0), worst = 0.0, all = 0.0, over = 0.0, before: (Double, Double)?
            for i in 0..<240 {
                // Up to speed in a tenth of a second.
                let hurry = min(1, Double(i) / 12)
                from = max(0, from - points * hurry / 120 / 294 * whole)
                clock += 1.0 / 120
                glide.move(to: date(from)...date(from + span), at: clock)
                let aim = looksAhead ? glide.margin : reachMargin, wanted = reach(from, aim)
                let time = races ? glide.timeResponse : 0.12, height = races ? glide.heightResponse : 0.4
                spring(&left, &speeds.0, from, time)
                spring(&margin, &speeds.1, aim, height)
                spring(&low, &speeds.2, wanted.low, height)
                spring(&high, &speeds.3, wanted.high, height)
                let needed = reach(left, max(0, margin))
                let give = looksAhead ? chartGive(margin) : 1
                let bottom = low + give * min(0, needed.low - low), top = high + give * max(0, needed.high - high)
                let pad = max((top - bottom) * 0.12, top * 0.02, 1)
                // Where the top and the bottom of the last frame stand now.
                func y(_ load: Double) -> Double { tall * (top + pad - load) / (top - bottom + pad * 2) }
                // How far what is on the chart now runs off its top or bottom.
                let on = reach(left, 0)
                over = max(over, -y(on.high), y(on.low) - tall)
                if let before {
                    let moved = max(abs(y(before.0)), abs(y(before.1) - tall))
                    worst = max(worst, moved)
                    all += moved
                }
                let now = (top + pad, bottom - pad)
                before = now
            }
            return (worst, all, over)
        }
        for span in [45.0, 90, 180] {
            for points in [150.0, 400, 1000, 3000] {
                let was = replay(points: points, span: span, looksAhead: false), now = replay(points: points, span: span, looksAhead: true)
                XCTAssertLessThan(now.worst, was.worst * 0.75)
                XCTAssertLessThan(now.all, was.all * (span < 60 ? 0.7 : 1))
                // The height hurries and the time takes longer: what comes in no longer runs off the top first.
                let races = replay(points: points, span: span, looksAhead: true, races: true)
                XCTAssertLessThan(races.worst, max(now.worst * 1.05, 20))
                XCTAssertLessThanOrEqual(races.over, max(now.over * 0.75, 1))
            }
        }
    }

    /// Henry's pick (2026-12-30): racing along the strip it shows a longer stretch, and its own again as it slows down.
    func testRacingShowsALongerStretch() {
        let day = 86400.0, first = local(2022, 9, 1), whole = first...first.addingTimeInterval(1500 * day)
        func window(_ from: Double, _ length: Double = 45) -> ClosedRange<Date> {
            first.addingTimeInterval(from * day)...first.addingTimeInterval((from + length) * day)
        }
        var glide = ZoomGlide(window(0)), time = 0.0
        // As slowly as one looks at it: its own stretch.
        for i in 0..<120 { time += 1.0 / 120; glide.move(to: window(Double(i)), at: time) }
        XCTAssertEqual(glide.opening(of: window(119), within: whole), 0)
        // Ten days a frame: what passes in a fifth of a second is on it.
        for i in 0..<120 { time += 1.0 / 120; glide.move(to: window(120 + Double(i) * 10), at: time) }
        XCTAssertEqual(exp(glide.opening(of: window(1310), within: whole)) * 45, 240, accuracy: 2)
        // Never more than there is.
        XCTAssertEqual(exp(glide.opening(of: window(1310), within: window(1200, 200))) * 45, 200, accuracy: 0.001)
        glide.rest()
        XCTAssertEqual(glide.opening(of: window(1310), within: whole), 0)
        // One end pulled is a zoom of one's own.
        glide = ZoomGlide(window(0)); time = 0
        for i in 0..<30 { time += 1.0 / 120; glide.move(to: window(0, 45 + Double(i) * 15), at: time) }
        XCTAssertEqual(glide.opening(of: window(0, 480), within: whole), 0)
    }

    func testTheLongerStretchStaysInsideWhatThereIs() {
        // Around its middle, up against either end, and whole.
        let middle = openedStretch(end: 545, length: 45, opening: Foundation.log(4), within: 0...1000)
        XCTAssertEqual(middle.length, 180, accuracy: 1e-9); XCTAssertEqual(middle.end - 90, 522.5, accuracy: 1e-9)
        XCTAssertEqual(openedStretch(end: 1000, length: 45, opening: 1, within: 0...1000).end, 1000)
        let left = openedStretch(end: 45, length: 45, opening: 1, within: 0...1000)
        XCTAssertEqual(left.end - left.length, 0, accuracy: 1e-9)
        XCTAssertEqual(openedStretch(end: 545, length: 45, opening: 9, within: 0...1000).length, 1000)
        XCTAssertEqual(openedStretch(end: 545, length: 45, opening: 0, within: 0...1000).end, 545)
        // It opens and closes with no jump, also at an end.
        for from in [0.0, 20, 500, 955] {
            var last = openedStretch(end: from + 45, length: 45, opening: 0, within: 0...1000)
            for i in 1...400 {
                let next = openedStretch(end: from + 45, length: 45, opening: Double(i) / 100, within: 0...1000)
                XCTAssertLessThan(abs(next.end - last.end), next.length * 0.011)
                XCTAssertGreaterThanOrEqual(next.end - next.length, -1e-9); XCTAssertLessThanOrEqual(next.end, 1000 + 1e-9)
                last = next
            }
        }
    }

    func testTheHeightLooksAheadOnlyWhileTheWindowRaces() {
        let day = 86400.0, end = local(2026, 12, 20)
        func window(_ back: Double, _ length: Double = 60) -> ClosedRange<Date> {
            end.addingTimeInterval(-(back + length) * day)...end.addingTimeInterval(-back * day)
        }
        var glide = ZoomGlide(window(0)), time = 0.0
        // A day a frame: two charts a second.
        for i in 0..<60 { time += 1.0 / 120; glide.move(to: window(Double(i)), at: time) }
        XCTAssertGreaterThan(glide.margin, 0.5); XCTAssertLessThan(glide.margin, 0.7); XCTAssertEqual(chartGive(glide.margin), 1)
        for i in 0..<60 { time += 1.0 / 120; glide.move(to: window(60 + Double(i) * 15), at: time) }
        XCTAssertGreaterThan(glide.margin, 5); XCTAssertEqual(chartGive(glide.margin), 0)
        XCTAssertEqual(glide.timeResponse, 0.3); XCTAssertEqual(glide.heightResponse, 0.25, accuracy: 1e-9)
        // It stopped there.
        glide.move(to: window(60 + 59 * 15), at: time + 0.5)
        XCTAssertEqual(glide.margin, reachMargin); XCTAssertEqual(chartGive(glide.margin), 1)
        XCTAssertEqual(glide.timeResponse, 0.12); XCTAssertEqual(glide.heightResponse, ZoomGlide.calmHeight)
        // One end pulled, however fast, is a zoom.
        glide = ZoomGlide(window(0)); time = 0
        for i in 0..<30 { time += 1.0 / 120; glide.move(to: window(0, 60 + Double(i) * 15), at: time) }
        XCTAssertEqual(glide.margin, 0.7)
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

/// The same numbers every run.
private struct Seeded: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
