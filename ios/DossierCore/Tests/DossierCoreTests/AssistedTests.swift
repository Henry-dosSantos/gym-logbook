import XCTest
@testable import DossierCore

/// Assisted pull-ups and dips: the weight is help, so less of it is progress.
final class AssistedTests: XCTestCase {
    private let settings = defaultSettings
    private let now = local(2026, 12, 20, 12)
    private let lift = "Assisted pull ups"

    /// One session per item, a week apart, ending 2026-12-15.
    private func log(_ sessions: [String], name: String = "Assisted pull ups") -> Doc {
        var text = ""
        for (i, sets) in sessions.enumerated() {
            let day = Calendar.current.date(byAdding: .day, value: -7 * (sessions.count - 1 - i), to: local(2026, 12, 15))!
            let c = Calendar.current.dateComponents([.month, .day], from: day)
            text += "\(c.month!)/\(c.day!)/26\nPull\n\(name)-\(sets)/\n\n"
        }
        return parseDoc(text)
    }

    private func set(_ weight: Double?, _ reps: Int) -> SetInput {
        SetInput(weight: weight.map { .number($0) }, reps: reps)
    }

    func testNames() {
        for n in ["Assisted pull ups", "assisted dips", "Pull ups (assisted)", "Band-assisted chin up", "Assist dip machine"] {
            XCTAssertTrue(isAssisted(n), n)
        }
        for n in ["Pull ups", "Weighted pull ups", "Unassisted pull ups", "Non-assisted dips", "Bench"] {
            XCTAssertFalse(isAssisted(n), n)
        }
    }

    func testNextTargetTakesHelpAway() {
        XCTAssertEqual(nextSetTarget(set(50, 10), previous: set(50, 10), range: 6...10, assisted: true), set(45, 9))
        XCTAssertEqual(nextSetTarget(set(50, 8), previous: set(50, 8), range: 6...10, assisted: true), set(50, 9))
        XCTAssertEqual(nextSetTarget(set(5, 10), previous: set(5, 10), range: 6...10, assisted: true), set(nil, 9))
        XCTAssertEqual(nextSetTarget(set(20, 10), previous: set(20, 10), range: 6...10, units: "kg", assisted: true), set(17.5, 9))
        XCTAssertEqual(nextSetTarget(set(50, 10), previous: set(50, 10), range: 6...10), set(55, 9))
    }

    func testPredictionAndHint() {
        let doc = log(["50-10/60-10", "50-10/60-10"])
        XCTAssertEqual(predictedSets(doc, settings, lift, now), [set(45, 9), set(55, 9)])
        let hint = progressionHint(doc, settings, lift, now)
        XCTAssertEqual(hint?.last, set(50, 10))
        XCTAssertEqual(hint?.next, set(45, 9))
    }

    func testLightDayGivesMoreHelp() {
        let doc = log(["50-8/50-8"])
        let light = predictedSets(doc, settings, lift, now, effort: .light)
        XCTAssertEqual(light, [set(60, 9)])
        XCTAssertEqual(prefill(doc, settings, lift, today: [], now, effort: .light).weight, .number(60))
    }

    func testPrefill() {
        XCTAssertEqual(prefill(log(["50-10", "50-10"]), settings, lift, today: [], now).weight, .number(45))
        XCTAssertNil(prefill(log(["5-10", "5-10"]), settings, lift, today: [], now).weight)
        // Well short of last time: more help for the next set.
        let doc = log(["50-10/50-10"])
        XCTAssertEqual(prefill(doc, settings, lift, today: [set(50, 6)], now).weight, .number(55))
        // Between plates: the nearest lower help used before.
        XCTAssertEqual(prefill(log(["42-10", "52-10", "52-10"]), settings, lift, today: [], now).weight, .number(42))
    }

    func testMissedBadly() {
        XCTAssertTrue(missedBadly(suggested: set(50, 10), logged: set(45, 6), assisted: true))
        XCTAssertTrue(missedBadly(suggested: set(50, 10), logged: set(nil, 4), assisted: true))
        XCTAssertFalse(missedBadly(suggested: set(50, 10), logged: set(60, 6), assisted: true))
    }

    func testRecords() {
        func starred(_ sessions: [String]) -> [Int: Int] {
            Dictionary(uniqueKeysWithValues: recordStars(log(sessions), settings).map { ($0.key.entry, $0.value) })
        }
        XCTAssertEqual(starred(["50-8", "60-8"]), [:])
        XCTAssertEqual(starred(["50-8", "50-12/45-6"]), [1: 1])
        XCTAssertEqual(starred(["50-8", "50-9"]), [1: 0])
        XCTAssertEqual(starred(["50-8", "50-8"]), [:])
        XCTAssertEqual(starred(["5-8", "3", "5-12"]), [1: 0])
    }

    func testNewBestToday() {
        let doc = log(["50-8", "45-8"])
        XCTAssertEqual(newBests(doc, settings, local(2026, 12, 15, 12)).map(\.set), [set(45, 8)])
        XCTAssertTrue(newBests(log(["50-8", "55-8"]), settings, local(2026, 12, 15, 12)).isEmpty)
    }

    func testProgressRisesAsHelpFalls() {
        let doc = log(["60-8/70-10", "55-8", "50-8", "8"])
        let points = progressPoints(doc, settings, exerciseKey(lift, []), now)
        XCTAssertEqual(points.map(\.oneRm), [-60, -55, -50, 0])
        XCTAssertEqual(points.last?.best, set(nil, 8))
        XCTAssertTrue(points.allSatisfy(\.assisted))
        XCTAssertGreaterThan(trendPerWeek(points) ?? 0, 0)
        XCTAssertEqual(progressList(doc, settings, now).first?.spark, [-60, -55, -50, 0])
    }

    func testGoals() {
        let key = exerciseKey(lift, [])
        let day = local(2027, 3, 1)
        // The estimated mode of a goal saved before counts the same.
        for mode in GoalMode.allCases {
            let goal = Goal(weight: 40, reps: 8, date: day, mode: mode)
            func points(_ sessions: [String]) -> [ProgressPoint] {
                goalPoints(progressPoints(log(sessions), settings, key, now), goal)
            }
            XCTAssertEqual(goalStatus(goal, points(["50-8", "60-8"]), now), .noTrend)
            XCTAssertEqual(goalStatus(goal, points(["50-8", "40-5"]), now), .noTrend)
            XCTAssertEqual(goalStatus(goal, points(["50-8", "40-8"]), now), .reached)
            XCTAssertEqual(goalStatus(goal, points(["50-8", "35-9"]), now), .reached)
            XCTAssertEqual(goalStatus(goal, points(["60-8", "57-8", "54-8", "51-8"]), now), .onPace)
            XCTAssertEqual(reachedChanges(log(["50-8", "40-8", "50-8"]), settings, [key: goal], now).count, 1)
            XCTAssertTrue(reachedChanges(log(["50-8", "60-8"]), settings, [key: goal], now).isEmpty)
        }
        let soon = Goal(weight: 40, reps: 8, date: Calendar.current.date(byAdding: .day, value: 14, to: now)!)
        let slow = goalPoints(progressPoints(log(["52-8", "51-8", "50-8"]), settings, key, now), soon)
        XCTAssertEqual(goalStatus(soon, slow, now), .behind(perWeekNeeded: 5))
        // No help at all.
        let free = Goal(weight: 0, reps: 5, date: day, mode: .actual)
        let done = goalPoints(progressPoints(log(["10-8", "5"]), settings, key, now), free)
        XCTAssertEqual(goalStatus(free, done, now), .reached)
    }

    func testInsight() {
        let today = local(2026, 12, 15, 12)
        XCTAssertEqual(workoutInsight(log(["50-8", "45-8"]), settings, today).headline, "Assisted pull ups PR: 45x8.")
        XCTAssertFalse(workoutInsight(log(["50-8", "60-8"]), settings, today).headline.contains("PR"))
        XCTAssertTrue(workoutInsight(log(["50-8", "50-8", "50-8"]), settings, today).headline.contains("try 55x10"))
    }

    func testWarmupsHaveMoreHelp() {
        let scale = WeightScale(from: "lb", to: "lb")
        let fresh = warmupRamp(parseDoc(""), settings, lift, toward: set(40, 8), before: 0, scale: scale, unit: "lb")
        XCTAssertEqual(fresh?.sets, [set(60, 8), set(50, 5)])
        let typed = parseDoc("12/1/26\nPull\nAssisted pull ups (warm-up)-75-8/\nAssisted pull ups-50-8/\n")
        let own = warmupRamp(typed, settings, lift, toward: set(40, 8), before: 1, scale: scale, unit: "lb")
        XCTAssertEqual(own?.sets, [set(60, 8)])
        // Its shape means nothing for another lift.
        let other = warmupRamp(typed, settings, "Leg press", toward: set(200, 8), before: 1, scale: scale, unit: "lb")
        XCTAssertEqual(other?.source, .suggested)
    }

    func testExport() {
        let text = readableExport(log(["60-10", "50-8"]), settings, now)
        XCTAssertTrue(text.contains("50×8 | – |"), text)
        XCTAssertTrue(text.contains("less is better"))
        XCTAssertFalse(readableExport(log(["60-10"], name: "Bench"), settings, now).contains("less is better"))
    }

    func testGroupGoesByItsOwnName() {
        var grouped = settings
        grouped.aliases = [["Assisted pull ups", "Pull up machine"]]
        XCTAssertEqual(predictedSets(log(["50-10", "50-10"], name: "Pull up machine"), grouped, "Pull up machine", now), [set(45, 9)])
    }
}
