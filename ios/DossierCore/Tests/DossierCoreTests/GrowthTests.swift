import XCTest
@testable import DossierCore

/// A logged set touches one workout. So whatever the app works out after it may not take longer because the log holds
/// more years: Log set once took 180 ms on an iPhone with four years in the log, and would have taken 600 with fifteen.
/// Both logs are timed here, side by side, so the answer is the same on a slow machine.
final class GrowthTests: XCTestCase {
    private let settings = defaultSettings
    private let now = local(2026, 12, 25, 18)

    private func log(workouts: Int) -> String {
        let days: [(String, [String])] = [
            ("Push", ["Bench", "Incline db", "Overhead press", "Db lat raises", "Tricep pushdowns"]),
            ("Pull", ["Deadlift", "Pull ups", "Rows", "Face pulls", "Db curls"]),
            ("Legs", ["Squat", "Leg press", "RDL", "Leg curls", "Calf raises"]),
        ]
        var date = DayDate(year: 2026, month: 12, day: 24).adding(days: -workouts * 2), out = ""
        for n in 0..<workouts {
            date = date.adding(days: 2)
            let (day, names) = days[n % 3]
            out += "\(date.logText)\n\(day)\n"
            for (i, name) in names.enumerated() {
                if i == 0 { out += "\(name) (warm-up)-45-10/\n" }
                let weight = 50 + (n / 9 + i * 7) % 40 * 5
                out += "\(name)-\(weight)-10/\(weight)-9/\(weight)-8/\n"
            }
            out += n % 7 == 0 ? "Note: felt strong\n\n" : "\n"
        }
        return out
    }

    /// Everything a logged set makes the app work out, by name.
    private var after: [(String, (Doc) -> Void)] {
        let s = settings, now = now, aliases = settings.aliases
        return [
            ("today", { _ = todayState($0, s, now) }),
            ("records", { _ = recordStars($0, s) }),
            ("history", { _ = workoutDays($0, s, now) }),
            ("progress", { _ = progressList($0, s, now) }),
            ("a chart", { _ = progressPoints($0, s, "bench", now, place: nil); _ = chartedPoints($0, s, "bench", now, place: nil) }),
            ("an exercise's history", { _ = exerciseHistory($0, s, "bench", now) }),
            ("the exercise list", { _ = exerciseList($0, aliases) }),
            ("the next set", { _ = prefill($0, s, "Bench", today: [], now); _ = predictedNextSet($0, s, "Bench", today: [], now) }),
            ("up next", { _ = upNext($0, s, now, dayKey: "push", place: .gym) }),
            ("the usual exercises", { _ = usualExercises($0, s, now, dayKey: "push", place: .gym) }),
            ("the schedule", { _ = inferSchedule($0, s, now) }),
            ("the week", { _ = weekStrip($0, s, inferSchedule($0, s, now), now) }),
            ("the day types", { _ = dayChoices($0); _ = rankDayTypes($0, $0.entries.count, "push", "") }),
            ("the calendar's days", { _ = entryDays($0, now); _ = entryDates($0, now) }),
            ("places", { _ = customPlaces($0) }),
        ]
    }

    private func ms(_ body: () -> Void) -> Double {
        let d = ContinuousClock().measure(body)
        return Double(d.components.seconds) * 1000 + Double(d.components.attoseconds) / 1e15
    }

    /// The quickest of a few logged sets, for each thing worked out after one; and how long everything takes at first.
    private func times(workouts: Int) -> (sets: [String: Double], first: Double) {
        var text = startSession(log(workouts: workouts), "Push", now)
        let first = ms {
            let doc = parseDoc(text)
            for (_, work) in after { work(doc) }
        }
        var best: [String: Double] = [:]
        func keep(_ what: String, _ t: Double) { best[what] = min(best[what] ?? .infinity, t) }
        for n in 1...5 {
            keep("writing the set", ms { text = logSet(text, "Bench", SetInput(weight: .number(Double(100 + n)), reps: 5), settings, now) })
            var doc = parseDoc("")
            keep("reading the log", ms { doc = parseDoc(text) })
            for (what, work) in after { keep(what, ms { work(doc) }) }
        }
        return (best, first)
    }

    func testALoggedSetTakesNoLongerWithMoreYearsInTheLog() {
        let short = times(workouts: 250), long = times(workouts: 2000)
        for (what, t) in long.sets.sorted(by: { $0.value > $1.value }) {
            // Eight times the workouts: up to three times as long, or next to nothing beside working all of it out once.
            let most = max(3 * short.sets[what]!, long.first / 50)
            print(String(format: "SPEED %8.2f ms, short log %8.2f, at most %8.2f  ", t, short.sets[what]!, most) + what)
            XCTAssertLessThan(t, most, "\(what) takes longer the more workouts the log holds")
        }
        let all = long.sets.values.reduce(0, +)
        print(String(format: "SPEED %8.2f ms in all, %.2f the first time", all, long.first))
        XCTAssertLessThan(all, long.first / 8, "a logged set works out what it didn't change")
    }
}
