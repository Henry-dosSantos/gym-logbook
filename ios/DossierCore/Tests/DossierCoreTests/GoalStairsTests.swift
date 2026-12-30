import XCTest
@testable import DossierCore

final class GoalStairsTests: XCTestCase {
    private let calendar = Calendar.log
    private lazy var today = calendar.startOfDay(for: Date(timeIntervalSince1970: 1_800_000_000))
    private func day(_ n: Int) -> Date { calendar.date(byAdding: .day, value: n, to: today)! }

    /// `sessions`: days from today and the value on each.
    private func stairs(_ sessions: [(Int, Double)], _ goal: Double, by end: Int = 100, reachedOn: Int? = nil) throws -> GoalStairs {
        try XCTUnwrap(GoalStairs(GoalSteps(sessions: sessions.map { .init(date: day($0.0), value: $0.1) }, goal: goal, by: day(end),
                                           reached: reachedOn != nil, reachedOn: reachedOn.map(day), today: today, units: "lb")))
    }

    func testStepsUpOnTheirDays() throws {
        let s = try stairs([(-60, 185), (-40, 190), (-30, 200), (-10, 190), (0, 205)], 225)
        XCTAssertEqual(s.steps.map(\.weight), [185, 195, 205, 215])
        XCTAssertEqual(s.steps.map(\.date), [day(-60), day(-30), day(0), day(50)])
        XCTAssertEqual(s.steps.map(\.done), [true, true, true, false])
        XCTAssertEqual(try XCTUnwrap(s.now).y, 0.5, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(s.now).x, 60.0 / 160, accuracy: 0.001)
        XCTAssertEqual(s.goal, .init(x: 1, y: 1))
        // Along, up, along, up; the lighter day in between makes no dip.
        XCTAssertEqual(s.climbed.map(\.y), [0, 0, 0.25, 0.25, 0.5])
        XCTAssertEqual(s.ahead.map(\.y), [0.5, 0.5, 0.75, 0.75, 1])
        XCTAssertEqual(s.climbed.last, s.ahead.first)
    }

    /// Henry's bench: 316 on the way from 310 to 320 stands over the step it left.
    func testBetweenTwoSteps() throws {
        let s = try stairs([(-90, 291), (-81, 300), (-69, 315), (-15, 316)], 320, by: 1)
        XCTAssertEqual(s.steps.map(\.weight), [291, 300, 310])
        XCTAssertEqual(s.climbed.last, s.now)
        XCTAssertLessThan(try XCTUnwrap(s.now).y, 1)
        XCTAssertEqual(s.ahead.count, 3)
    }

    func testReached() throws {
        let s = try stairs([(-60, 185), (-30, 205), (-20, 225), (0, 200)], 225, reachedOn: -20)
        XCTAssertEqual(s.now, s.goal)
        XCTAssertEqual(s.to, day(-20))
        XCTAssertEqual(s.climbed.last, s.goal)
        XCTAssertTrue(s.ahead.isEmpty)
    }

    /// Reached before the sessions shown: level, never steps running back in time.
    func testReachedLongAgo() throws {
        let s = try stairs([(-60, 185), (0, 200)], 225, reachedOn: -100)
        XCTAssertTrue(s.steps.isEmpty)
        XCTAssertEqual(s.climbed, [.init(x: 0, y: 1), .init(x: 1, y: 1)])
    }

    func testPastItsDay() throws {
        let between = try stairs([(-60, 185), (-20, 205)], 225, by: -3)
        XCTAssertTrue(between.ahead.isEmpty)
        XCTAssertEqual(between.steps.map(\.weight), [185, 195, 205])
        // Trained since: the graph goes on to the latest session.
        let since = try stairs([(-60, 185), (0, 205)], 225, by: -30)
        XCTAssertEqual(since.goal.x, 0.5, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(since.now).x, 1)
        // No step left before the goal.
        XCTAssertTrue(try stairs([(-60, 185), (-20, 222)], 225, by: -3).ahead.isEmpty)
    }

    func testLittleOrNothingToShow() throws {
        let none = try stairs([], 225)
        XCTAssertNil(none.now)
        XCTAssertTrue(none.climbed.isEmpty && none.ahead.isEmpty)
        let one = try stairs([(0, 205)], 225)
        XCTAssertEqual(one.now, .init(x: 0, y: 0))
        XCTAssertEqual(one.climbed, [.init(x: 0, y: 0)])
        // Strong enough on paper: level with the goal.
        let strong = try stairs([(-9, 230), (0, 230)], 225)
        XCTAssertEqual(strong.now?.y, 1)
        XCTAssertTrue(strong.climbed.isEmpty)
        XCTAssertEqual(strong.ahead.count, 2)
        // The last day, with today's session.
        XCTAssertEqual(try stairs([(0, 205)], 225, by: 0).goal.x, 1)
    }

    func testLessHelp() throws {
        let s = try stairs([(-60, -60), (0, -35)], 0)
        XCTAssertEqual(s.steps.map(\.weight), [-60, -50, -25])
        XCTAssertEqual(try XCTUnwrap(s.now).y, 25.0 / 60, accuracy: 0.001)
    }

    /// Any log: always inside the graph, never back in time and never down.
    func testAlwaysUpAndOnward() throws {
        var seed: UInt64 = 7
        func random(_ n: Int) -> Int { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Int(seed >> 33) % n }
        for _ in 0..<3000 {
            var at = -random(120) - 1
            var sessions: [(Int, Double)] = []
            while at <= 0, sessions.count < 12 { sessions.append((at, Double(150 + random(100)))); at += 1 + random(20) }
            let goal = Double(170 + random(100)), reached = random(4) == 0
            let s = try stairs(sessions, goal, by: random(150) - 30, reachedOn: reached ? -random(120) : nil)
            for line in [s.climbed, s.ahead] {
                for (a, b) in zip(line, line.dropFirst()) {
                    XCTAssertGreaterThanOrEqual(b.x, a.x)
                    XCTAssertGreaterThanOrEqual(b.y, a.y)
                }
                XCTAssertTrue(line.allSatisfy { (0...1).contains($0.x) && (0...1).contains($0.y) })
            }
        }
    }
}
