import XCTest
@testable import DossierCore

// How long one tap costs. AppModel parses the log and works out these values after every edit, so their sum is
// the time between a tap and the screen. Run in release for the real figure:
//   swift test -c release --filter PerformanceTests
// Numbers are printed; the assertion is a generous ceiling that only catches a regression.

private let now = local(2026, 12, 2, 18)

/// Three years of training, four days a week rotating Push, Pull, Legs, Upper; six exercises a day with three or
/// four sets; some light and apartment days; a note now and then. Ends yesterday so today is not started.
private func syntheticLog() -> String {
    let days: [(name: String, exercises: [(String, Int, Int)])] = [
        ("Push", [("Bench", 185, 8), ("Incline db", 60, 10), ("Overhead press", 115, 8), ("Db lat raises", 20, 12),
                  ("Tricep pushdowns", 60, 10), ("Dips", 0, 10)]),
        ("Pull", [("Deadlift", 275, 5), ("Pull ups", 0, 8), ("Rows", 135, 8), ("Face pulls", 40, 15),
                  ("Db curls", 30, 10), ("Hammer curls", 25, 10)]),
        ("Legs", [("Squat", 225, 6), ("Leg press", 360, 10), ("RDL", 185, 8), ("Leg curls", 90, 10),
                  ("Calf raises", 150, 12), ("Hip thrusts", 225, 8)]),
        ("Upper", [("Incline bench", 155, 8), ("Cable rows", 120, 10), ("Machine press", 100, 10),
                   ("Lat pulldowns", 130, 10), ("Skull crushers", 70, 10), ("Preacher curls", 50, 10)]),
    ]
    let cal = Calendar.current
    let start = cal.date(byAdding: .year, value: -3, to: local(2026, 12, 1))!
    var out = ""
    var n = 0
    var day = start
    while day <= local(2026, 12, 1) {
        let weekday = cal.component(.weekday, from: day)
        if [2, 3, 5, 6].contains(weekday) {
            let d = days[n % 4]
            let tag = n % 11 == 0 ? " (light)" : n % 13 == 0 ? " (apartment)" : ""
            out += "\(cal.component(.month, from: day))/\(cal.component(.day, from: day))\n\(d.name)\(tag)\n"
            for (i, ex) in d.exercises.enumerated() {
                let w = ex.1 == 0 ? "" : "\(ex.1 + (n / 8) % 20 * 5)-"
                let sets = (0..<(3 + (i + n) % 2)).map { "\(w)\(max(1, ex.2 - $0))/" }.joined()
                out += "\(ex.0)-\(sets)\n"
            }
            if n % 7 == 0 { out += "Note: felt strong today\n" }
            out += "\n"
            n += 1
        }
        day = cal.date(byAdding: .day, value: 1, to: day)!
    }
    return out
}

final class PerformanceTests: XCTestCase {
    private func ms(_ body: () -> Void) -> Double {
        let d = ContinuousClock().measure(body)
        return Double(d.components.seconds) * 1000 + Double(d.components.attoseconds) / 1e15
    }

    /// One tap as AppModel does it: a fresh parse (the text changed), then every derived value once.
    private func oneTap(_ text: String) -> [(String, Double)] {
        let s = defaultSettings
        var rows: [(String, Double)] = []
        var doc = parseDoc("")
        rows.append(("parseDoc", ms { doc = parseDoc(text) }))
        let d = doc
        var names: [String] = []
        rows.append(("todayState", ms { _ = todayState(d, s, now) }))
        var choices: [DayChoice] = []
        rows.append(("dayChoices", ms { choices = dayChoices(d) }))
        rows.append(("upNext", ms { names = upNext(d, s, now, dayKey: choices.first?.key) }))
        let name = names.first ?? "Bench"
        rows.append(("prefill x4", ms {
            for i in 0..<4 {
                _ = prefill(d, s, name, today: Array(repeating: SetInput(weight: .number(185), reps: 8), count: i), now)
            }
        }))
        rows.append(("lastTime", ms { _ = lastTime(d, s, name, now) }))
        rows.append(("targetSets", ms { _ = targetSets(d, s, name, now) }))
        rows.append(("weightStep", ms { _ = weightStep(d, s, name) }))
        rows.append(("home plan x6", ms { for n in names.prefix(6) { _ = prefill(d, s, n, today: [], now) } }))
        return rows
    }

    func testPerTapCost() {
        let text = syntheticLog()
        print("PERF log: \(text.utf8.count / 1024) KB, \(text.split(separator: "\n").count) lines")
        // Best of five, so a busy machine does not decide the number.
        var best: [(String, Double)] = []
        var bestTotal = Double.infinity
        for _ in 0..<5 {
            let rows = oneTap(text)
            let total = rows.reduce(0) { $0 + $1.1 }
            if total < bestTotal { bestTotal = total; best = rows }
        }
        for (label, t) in best { print(String(format: "PERF %-14@ %8.2f ms", label as NSString, t)) }
        print(String(format: "PERF TOTAL per tap %8.2f ms", bestTotal))
        #if DEBUG
        XCTAssertLessThan(bestTotal, 250, "per-tap work regressed (debug)")
        #else
        XCTAssertLessThan(bestTotal, 100, "per-tap work regressed (release)")
        #endif
    }

    /// The Progress tab, opened once: not part of a tap.
    func testProgressListCost() {
        let doc = parseDoc(syntheticLog())
        var best = Double.infinity
        for _ in 0..<3 { best = min(best, ms { _ = progressList(doc, defaultSettings, now) }) }
        print(String(format: "PERF progressList  %8.2f ms (Progress tab, not per tap)", best))
        #if DEBUG
        XCTAssertLessThan(best, 250)
        #else
        XCTAssertLessThan(best, 100)
        #endif
    }
}
