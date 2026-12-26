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

    func testGainSinceInHelpRepsAndMax() {
        func point(_ day: Int, _ weight: Weight?, _ count: Double, assisted: Bool = false) -> ProgressPoint {
            ProgressPoint(date: local(2026, 12, day), oneRm: 0, best: SetInput(weight: weight, count: count), setsText: "",
                          dayLabel: "", assisted: assisted)
        }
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
