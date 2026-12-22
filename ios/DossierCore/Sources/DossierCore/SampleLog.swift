import Foundation

/// A made-up history for the guided walkthrough: about six months of Push, Pull and Legs, ending two days ago, so
/// today is open and Push is next. It is worked out from the date alone, the same every time for a given day, and only
/// ever held in memory. No real person's log is in it.
public enum SampleLog {
    /// How far back the history goes.
    public static let days = 182
    /// The exercise the walkthrough logs, opens the chart of and pins: the first one of the next workout.
    public static let featured = "Bench"

    /// The app's defaults, with Bench worked at the low reps the history below climbs in.
    public static let settings = settingRepRange(defaultSettings, featured, 1...4)
    /// The workout that is next on the day it is made for.
    public static let nextDay = "Push"

    /// One exercise: where its weight starts and ends over the six months, in steps the gym has, and the reps it
    /// climbs through at each weight before going up.
    private struct Lift {
        let name: String
        let pounds: (from: Double, to: Double, step: Double)
        let kilos: (from: Double, to: Double, step: Double)
        let reps: ClosedRange<Int>
        var sets = 3
        /// A weight in each hand, written "60s".
        var each = false
        /// Two lighter warm-up sets first.
        var warmup = false
    }

    private static let split: [(day: String, lifts: [Lift])] = [
        ("Push", [
            Lift(name: featured, pounds: (145, 185, 5), kilos: (65, 85, 2.5), reps: 2...4, sets: 4, warmup: true),
            Lift(name: "Incline DB", pounds: (45, 65, 5), kilos: (20, 30, 2.5), reps: 6...10, each: true),
            Lift(name: "DB Lat Raises", pounds: (15, 25, 5), kilos: (7.5, 12.5, 2.5), reps: 8...12, each: true),
            Lift(name: "Tricep Pushdowns", pounds: (40, 60, 5), kilos: (17.5, 27.5, 2.5), reps: 8...12),
        ]),
        ("Pull", [
            Lift(name: "Lat pulldowns", pounds: (110, 150, 10), kilos: (50, 70, 5), reps: 6...10, warmup: true),
            Lift(name: "Horizontal rows", pounds: (100, 140, 10), kilos: (45, 65, 5), reps: 6...10),
            Lift(name: "Hammer Curls", pounds: (25, 35, 5), kilos: (12.5, 17.5, 2.5), reps: 6...10, each: true),
            Lift(name: "Shrugs", pounds: (60, 80, 5), kilos: (27.5, 37.5, 2.5), reps: 8...12, each: true),
        ]),
        ("Legs", [
            Lift(name: "RDLs", pounds: (155, 215, 10), kilos: (70, 100, 5), reps: 5...8, warmup: true),
            Lift(name: "Leg press", pounds: (230, 340, 10), kilos: (105, 155, 5), reps: 6...10),
            Lift(name: "Leg Extensions", pounds: (90, 130, 10), kilos: (40, 60, 5), reps: 8...12),
            Lift(name: "Leg curls", pounds: (70, 100, 10), kilos: (32.5, 47.5, 5), reps: 8...12),
            Lift(name: "Calf raises", pounds: (135, 180, 5), kilos: (60, 80, 2.5), reps: 8...12),
        ]),
    ]

    /// The log, oldest workout first, in the app's own text format. `units` is "lb" or "kg"; `classes` adds a class
    /// about once a week, each kind in turn.
    public static func text(_ now: Date, units: String = "lb", classes: [CardioActivity] = [],
                            calendar: Calendar = .current) -> String {
        let today = DayDate(now, calendar: calendar)
        // Four workouts a week, counted back from today, and now and then one missed. Yesterday is always a rest day:
        // before 4 AM the app can still take yesterday's workout as the one underway.
        let lifting = (1...days).filter { [0, 2, 3, 5].contains($0 % 7) && !($0 > 10 && $0 % 11 == 8) }
        let kinds = classes.filter(\.isClass)
        let studio = kinds.isEmpty ? [] : stride(from: 4, through: days, by: 7).map { $0 }

        // The rotation runs back from today's Push, so the newest is Legs.
        let order = lifting.enumerated().map { index, back in (back, (split.count - 1 - index % split.count)) }
        let total = split.indices.map { day in order.filter { $0.1 == day }.count }
        var done = split.map { _ in 0 }

        var entries: [(back: Int, lines: [String])] = []
        for (back, day) in order.reversed() {
            let session = done[day]
            done[day] += 1
            entries.append((back, [split[day].day] + split[day].lifts.flatMap {
                lines($0, session: session, of: total[day], units: units)
            }))
        }
        for (index, back) in studio.enumerated() {
            let kind = kinds[index % kinds.count]
            let types = studioClasses(kind)
            let type = types[(index * 3) % types.count]
            let entry = CardioEntry(activity: kind, place: .indoor, minutes: type.minutes,
                                    classType: type.name)
            entries.append((back, [kind.title, entry.logText]))
        }
        entries.sort { $0.back > $1.back }
        return entries.map { back, lines in
            ([today.adding(days: -back, calendar).logText] + lines).joined(separator: "\n")
        }.joined(separator: "\n\n") + "\n"
    }

    /// The exercise's lines in its workout number `session` of `total`: reps climb at one weight, then the weight goes
    /// up a step, with a lighter day now and then so the line on the chart looks like a person's.
    private static func lines(_ lift: Lift, session: Int, of total: Int, units: String) -> [String] {
        let range = units == "kg" ? lift.kilos : lift.pounds
        let steps = ((range.to - range.from) / range.step).rounded()
        // Ends partway through the reps of the last weight, so the next workout asks for one more rep.
        let place = Double(session) / Double(max(1, total - 1)) * (steps + 0.6)
        let span = Double(lift.reps.upperBound - lift.reps.lowerBound)
        var weight = range.from + place.rounded(.down) * range.step
        var reps = lift.reps.lowerBound + Int(((place - place.rounded(.down)) * span).rounded())
        let easy = session % 9 == 5 && session < total - 3
        if easy { weight = max(range.from, weight - range.step) }
        if session % 7 == 3 && session < total - 3 { reps = max(lift.reps.lowerBound, reps - 1) }

        var out: [String] = []
        if lift.warmup {
            let warm = [(0.5, 8), (0.75, 4)].map { share, count in
                "\(number((weight * share / range.step).rounded(.down) * range.step))-\(count)/"
            }
            out.append("\(lift.name) (warm-up)-" + warm.joined())
        }
        let sets = (0..<lift.sets).map { set in
            "\(number(weight))\(lift.each ? "s" : "")-\(max(min(2, reps), reps - (set + 1) / 2))/"
        }
        out.append("\(lift.name)-" + sets.joined())
        return out
    }

    private static func number(_ value: Double) -> String { jsNumber(value) }
}
