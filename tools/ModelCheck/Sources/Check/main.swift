@testable import DossierCore
@testable import DossierLink
import DossierStore
import Foundation
@testable import Model

// Check random SEED STEPS: uses the app at random on the log in its home folder (CFFIXED_USER_HOME). After each step the
//   files must hold what the app shows, and no set may be lost; every few steps a second process opens the app on a copy
//   of the files, and everything it shows must be the same.
// Check answers EXERCISE: what the app shows for the files in its home folder, everything worked out from the start.
// Check killed TIMES: logs sets as fast as it can and is killed (kill -9) at any moment; the log must be whole and hold
//   every set but those of the last instant, and every one the app said was saved.
// Check adding: several exercises put on the list with nothing logged stay on it.
// Check skipping: exercises skipped and a later one logged; the list follows what is done.
// Check holds: a plank from Log cardio, with no workout and during one.
// Check enough: calf raises in place of the list's seated ones; nothing more is suggested for the calves.
// Check restDays: the idle rest-day artwork, its rotation and its pixel grid.
// Check classes: what Today offers after setup's question about classes.
// Check colors: palettes that are gone, and the color wheel's colors.
// Check tutorial: every step of every topic of the tutorial, done on its sample the way Next does it.
// Check drops: drop sets from the button, Undo and the watch.
// Check clearing: Clear day and its Undo, on an old day, a coming one and today.
// Check removing: a workout deleted from Today's name list, and its Undo.
// Check switching: another workout in place of the one under way, and its Undo.
// Check supersets: the rest after a superset round.
// Check sessions: two workouts on one day, over midnight and 4 am, and one from another app.
// Check damaged SEED COUNT: logs nobody could have written, opened, shown, added to and taken in.
// Check emptied: the only workout, deleted, doesn't come back from iCloud. (Check seen: the log once the app was opened.)
// Check joined late|during|none: workouts logged on a new phone before iCloud said whether it has an old log.
// Check efforts: what Light, Maintain and Normal make of today's workout.
// Check coach: workouts from a coach, added to the log and the plans, used and moved on by days.
// Check unlogged: numbers changed and not logged are back after iOS closed the app, and never in the log.
// Check rests: a rest goes on when iOS closed the app in the middle of it, and the Watch's Undo and Siri's know the last set.
// Check hearts: a heart rate from the Watch goes on its class, never to iCloud, and never during a workout.
// Check speed SHORT LONG: a tap on the log in the file LONG may not take much longer than on the one in SHORT.

struct SplitMix: RandomNumberGenerator {
    var seed: UInt64
    mutating func next() -> UInt64 {
        seed &+= 0x9E37_79B9_7F4A_7C15
        var z = seed
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

let arguments = CommandLine.arguments
let home = ProcessInfo.processInfo.environment["CFFIXED_USER_HOME"] ?? ""
// The log is under the one, settings, plans and goals under the other.
guard !home.isEmpty, ProcessInfo.processInfo.environment["HOME"] == home, arguments.count > 1 else {
    fatalError("set HOME and CFFIXED_USER_HOME to a folder for the check, and say what to check")
}

func fail(_ what: String) -> Never {
    print("FAILED: " + what)
    exit(1)
}

func launch(_ arguments: [String], home: String) -> (process: Process, out: Pipe) {
    let p = Process(), out = Pipe()
    p.executableURL = URL(fileURLWithPath: CommandLine.arguments[0])
    p.arguments = arguments
    p.environment = ProcessInfo.processInfo.environment.merging(["HOME": home, "CFFIXED_USER_HOME": home, "AHEAD": "\(Clock.ahead)"]) { $1 }
    p.standardOutput = out
    try! p.run()
    return (p, out)
}

/// How many sets, warm-ups included, the log holds. Read from the start, with nothing kept from before.
func sets(_ log: String) -> Int {
    readDoc(log).lines.reduce(0) { $0 + ($1.sets?.count ?? 0) }
}

@MainActor func opened() -> AppModel {
    let m = AppModel()
    guard m.logProblem == nil else { fail("the log didn't open") }
    return m
}

/// The app on what the files hold. Not opened the usual way: that puts a workout underway in a new order first.
@MainActor func fresh(on exercise: String?) -> [(String, String)] {
    let store = try! TextStore.applicationSupport(), log = (try! LogLocation.documents().load(logFileName)) ?? ""
    let prefs = store.loadJSON("prefs", as: Prefs.self).value ?? Prefs(), settings: Settings? = store.loadJSON("settings").value
    let m = AppModel(sample: log, prefs: prefs, settings: settings ?? defaultSettings)
    // As opened: the workout that is finished, and the effort the day starts at.
    m.setSportName(prefs.sportName)
    try! m.plans.replace(PlanStore.shared.plans)
    // The app has its plans before it works out the days. That may tidy a plan, and the files' are what is compared.
    m.refreshAll()
    try! m.plans.replace(PlanStore.shared.plans)
    // Today's effort may be the one in its plan.
    m.setSportName(prefs.sportName)
    m.goals.putBack(GoalStore.shared.goals, celebrated: GoalStore.shared.celebrated)
    if let exercise { m.select(exercise) }
    return answers(m, prefs, exercise: exercise != nil)
}

MainActor.assumeIsolated {
    switch arguments[1] {
    case "answers":
        let all = fresh(on: arguments.count > 2 ? arguments[2] : nil).map { [$0.0, $0.1] }
        FileHandle.standardOutput.write(try! JSONEncoder().encode(all))
    case "random": RandomUse(seed: UInt64(arguments[2])!).run(steps: Int(arguments[3])!)
    case "log": logWithoutPause()
    case "killed": killed(times: Int(arguments[2])!)
    case "adding": adding()
    case "sessions": sessions()
    case "damaged": damaged(seed: UInt64(arguments[2])!, count: Int(arguments[3])!)
    case "emptied": emptied()
    case "joined": joined(arguments[2])
    case "seen":
        let m = seen()
        _ = (m.saveNow(), UserDefaults.standard.synchronize())
        FileHandle.standardOutput.write(Data(m.persistedText.utf8))
    case "skipping": skipping()
    case "holds": holds()
    case "enough": enough()
    case "hearts": hearts()
    case "drops": drops()
    case "backAndForth": backAndForth()
    case "clearing": clearing()
    case "removing": removing()
    case "switching": switching()
    case "warmups": filledWarmups()
    case "supersets": supersetRests()
    case "rpe": plannedRPE()
    case "planNotes": planNotes()
    case "efforts": efforts()
    case "coach": coach()
    case "unlogged": unlogged()
    case "rests": keptRests()
    case "restDays": restDays()
    case "classes": classes()
    case "colors": colors()
    case "tutorial": tutorial()
    case "times": FileHandle.standardOutput.write(try! JSONEncoder().encode(times()))
    case "speed": speed(short: arguments[2], long: arguments[3])
    default: fail("unknown check")
    }
}
