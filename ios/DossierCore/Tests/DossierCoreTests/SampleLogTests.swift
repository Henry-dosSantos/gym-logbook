import XCTest
@testable import DossierCore

/// The walkthrough's sample history. Every day it could be opened on must give the same start: Push next, Bench first,
/// nothing logged today.
final class SampleLogTests: XCTestCase {
    private let mornings = [local(2026, 12, 22, 9), local(2026, 12, 22, 1), local(2027, 1, 1, 23), local(2028, 2, 29, 12),
                            local(2027, 3, 14, 3), local(2026, 11, 1, 8)]

    func testNothingTodayOrYesterdayAndPushIsNext() {
        for now in mornings {
            for units in ["lb", "kg"] {
                let doc = parseDoc(SampleLog.text(now, units: units, classes: [.solidCore, .pilates]))
                XCTAssertNil(todayEntry(doc, now))
                XCTAssertEqual(doc.entries.last?.dayRaw, "Legs")
                XCTAssertEqual(dayChoices(doc, split: SplitPreset.pushPullLegs.days).first?.name, SampleLog.nextDay)
                XCTAssertEqual(dayChoices(doc).first?.name, SampleLog.nextDay)
                XCTAssertEqual(usualExercises(doc, SampleLog.settings, now, dayKey: "push").first, SampleLog.featured)
            }
        }
    }

    /// The schedule the app works out from it never calls today a rest day, whatever day of the week it is.
    func testTodayIsATrainingDay() {
        for offset in 0..<14 {
            let now = local(2026, 12, 15 + offset, 10)
            for classes in [[], [CardioActivity.solidCore, .pilates]] {
                let doc = parseDoc(SampleLog.text(now, classes: classes))
                let today = DayDate(now)
                let days = scheduleSuggestions(inferSchedule(doc, SampleLog.settings, now), doc, SampleLog.settings, now,
                                               split: SplitPreset.pushPullLegs.days, through: today)
                XCTAssertEqual(days[today], SampleLog.nextDay, "\(now)")
            }
        }
    }

    func testEveryLineReads() {
        let now = mornings[0]
        for units in ["lb", "kg"] {
            let text = SampleLog.text(now, units: units, classes: [.solidCore, .pilates])
            let doc = parseDoc(text)
            let days = doc.entries.map { DayDate(year: $0.year ?? 0, month: $0.month, day: $0.day) }
            XCTAssertEqual(days, days.sorted())
            XCTAssertEqual(Set(days).count, days.count, "two workouts on one day")
            XCTAssertGreaterThan(doc.entries.count, 90)
            for entry in doc.entries {
                XCTAssertNotNil(entry.dayRaw)
                for line in entry.lines { XCTAssertFalse(line.kind == .note || !line.flags.isEmpty, line.text) }
            }
            XCTAssertEqual(Set(doc.entries.compactMap(\.dayRaw)), ["Push", "Pull", "Legs", "Core class", "Pilates"])
        }
    }

    func testBenchClimbsAndTheNextSetIsARecordAway() throws {
        let now = mornings[0]
        for (units, first, last, next) in [("lb", 145.0, 185.0, 185.0), ("kg", 65.0, 85.0, 85.0)] {
            let doc = parseDoc(SampleLog.text(now, units: units))
            let points = progressPoints(doc, SampleLog.settings, exerciseKey(SampleLog.featured, SampleLog.settings.aliases), now)
            XCTAssertGreaterThan(points.count, 25)
            let sets = doc.entries.flatMap(countingLines).filter { $0.name == SampleLog.featured }.compactMap { $0.sets?.first }
                .compactMap(SetInput.init)
            XCTAssertEqual(sets.first?.weight, .number(first))
            XCTAssertEqual(sets.last?.weight, .number(last))
            let plan = try XCTUnwrap(predictedSets(doc, SampleLog.settings, SampleLog.featured, now, units: units))
            XCTAssertEqual(plan.count, 4)
            XCTAssertEqual(plan.first?.weight, .number(next))
            XCTAssertEqual(plan.first?.reps, 4)
        }
    }

    func testClassesOnlyWhenAsked() {
        let now = mornings[0]
        XCTAssertFalse(SampleLog.text(now).contains("{cardio}"))
        let pilates = parseDoc(SampleLog.text(now, classes: [.pilates]))
        XCTAssertEqual(Set(pilates.entries.compactMap(\.dayRaw)), ["Push", "Pull", "Legs", "Pilates"])
        XCTAssertGreaterThan(pilates.entries.filter { $0.dayRaw == "Pilates" }.count, 20)
        // The lifting around them does not move.
        XCTAssertEqual(pilates.entries.filter { $0.dayRaw != "Pilates" }.count, parseDoc(SampleLog.text(now)).entries.count)
    }

    func testSameDaySameLog() {
        XCTAssertEqual(SampleLog.text(local(2026, 12, 22, 8)), SampleLog.text(local(2026, 12, 22, 20)))
    }
}
