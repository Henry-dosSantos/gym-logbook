@testable import DossierCore
@testable import DossierLink
import DossierStore
import Foundation
@testable import Model

@MainActor final class RandomUse {
    var random: SplitMix
    let m = opened()
    private let files = try! LogLocation.documents()
    private var deleted: DeletedExercise?
    private var switched: SwitchedExercise?
    private var merge: DayMerge?
    private var done: [String: Int] = [:]
    private var trail: [String] = []

    init(seed: UInt64) {
        random = SplitMix(seed: seed)
        Disk.waits = false
        Task { await CloudSync.shared.attach(m) }
        wait(0.3)
    }

    /// Lets the app do what it left for later: hear from the writer, work out the tabs, back up.
    private func wait(_ seconds: TimeInterval) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }

    func chance(_ n: Int) -> Bool { Int.random(in: 0..<n, using: &random) == 0 }
    func pick<T>(_ all: [T]) -> T? { all.randomElement(using: &random) }

    func run(steps: Int) {
        for step in 1...steps {
            let before = m.persistedText, had = sets(before)
            let (what, change) = chance(3) ? arrange() : act()
            done[what, default: 0] += 1
            trail = trail.suffix(11) + ["\(what) (\(m.current ?? "none"))"]
            let place = "step \(step), after \(trail.joined(separator: ", "))"
            let now = m.persistedText
            // `change` is how many sets more there may be: nil for what replaces or deletes whole workouts.
            if let change, !change.contains(sets(now) - had) {
                fail("\(place): \(sets(now) - had) sets more, not \(change)\n\(lines(before, now))")
            }
            // Every few steps as when the app is left, otherwise only once the writer is through.
            if chance(6) { if !m.saveNow() { fail("\(place): not saved") } } else { Disk.finish() }
            guard ((try? files.load(logFileName)) ?? nil ?? "") == now else {
                fail("\(place): the file isn't what the app holds")
            }
            if chance(5) { wait(0.02) }
            if step % 4 == 0 || what == "group exercises", !staged { compare(place) }
        }
        unwritable()
        backedUp()
        print("ok: \(steps) steps, \(m.doc.entries.count) workouts, " + done.sorted { $0.key < $1.key }.map { "\($0.value) \($0.key)" }.joined(separator: ", "))
    }

    /// The log's file can't be written for a while: the app says so, keeps the set, and writes it once it can.
    private func unwritable() {
        let file = files.url(for: logFileName), aside = file.appendingPathExtension("aside")
        guard m.persistedText == m.text, let name = m.allNames.first, let entry = m.doc.entries.last?.index else { return }
        try! FileManager.default.moveItem(at: file, to: aside)
        // A folder in its place, which no file can take.
        try! FileManager.default.createDirectory(at: file.appendingPathComponent("x"), withIntermediateDirectories: true)
        m.addToWorkout(entry: entry, [PlannedExercise(name: name, sets: [anySet()])])
        wait(0.1)
        guard m.saveBlocked != nil, !m.saveNow() else { fail("a log that couldn't be written passed as saved") }
        try! FileManager.default.removeItem(at: file)
        try! FileManager.default.moveItem(at: aside, to: file)
        guard m.saveNow(), m.saveBlocked == nil, (try? files.load(logFileName)) == m.persistedText else {
            fail("the log wasn't written once it could be")
        }
    }

    /// iCloud has the log and its setup as they are now, a moment after the app was left.
    private func backedUp() {
        guard CloudSync.shared.status == .on, let folder = ProcessInfo.processInfo.environment["ICLOUD"], m.saveNow() else {
            fail("no iCloud folder")
        }
        wait(0.6)
        let copy = URL(fileURLWithPath: folder + "/Documents/\(logFileName).txt")
        let log = m.persistedText
        guard !log.isEmpty else { return }
        guard (try? Data(contentsOf: copy)) == Data(logForICloud(log).utf8) else { fail("iCloud's copy of the log is an old one") }
        guard (try? Data(contentsOf: setupURL(besideLog: copy))) == m.setupBackup() else { fail("iCloud's copy of the setup is an old one") }
    }

    private func lines(_ a: String, _ b: String) -> String {
        b.split(separator: "\n").map(String.init).difference(from: a.split(separator: "\n").map(String.init)).prefix(20).map { "\($0)" }.joined(separator: "\n")
    }

    /// Started or taken up again, with nothing changed yet: not in the files on purpose. Nor is one finished after midnight,
    /// which stays on Today for a while.
    private var staged: Bool {
        m.persistedText != m.text || (m.today.started && m.prefs.finished == m.today.date && !m.workoutFinished)
            || (m.workoutFinished && m.sessionDate != m.todayDate)
            // Still going from the day before.
            || (travels && m.today.started && m.sessionDate != m.todayDate)
    }

    /// Everything shown here against another process that works all of it out from a copy of the files.
    private func compare(_ place: String) {
        // The same exercise on screen in both.
        let shown = m.today.started ? pick(m.workoutSteps)?.name : nil
        if let shown { m.select(shown) }
        // The effort a day starts at follows the days off: worked out when the app is opened, not after each change.
        m.setSportName(m.prefs.sportName)
        Disk.finish()
        let copy = home + "-copy"
        try? FileManager.default.removeItem(atPath: copy)
        try! FileManager.default.copyItem(atPath: home, toPath: copy)
        let (p, out) = launch(["answers"] + [shown].compactMap { $0 }, home: copy)
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        guard let fresh = try? JSONDecoder().decode([[String]].self, from: data) else { fail("\(place): the app didn't open again") }
        let here = answers(m, m.prefs, exercise: shown != nil)
        for (a, b) in zip(here, fresh) where a.0 != b[0] || a.1 != b[1] {
            let at = zip(a.1, b[1]).prefix { $0 == $1 }.count, from = max(0, at - 160)
            fail("\(place), at \(m.now), finished \(m.prefs.finished ?? "nil"), in the log's reading \(m.doc.finished ?? "nil"), today \(m.today.date) \(m.today.started), staged \(m.isStaged), tiles \(m.current ?? "") \(m.draft.logText): \(a.0) \(b[0])\nopen:  \(a.1.dropFirst(from).prefix(400))\nfresh: \(b[1].dropFirst(from).prefix(400))")
        }
        if here.count != fresh.count { fail("\(place): \(here.count) answers, \(fresh.count) fresh") }
    }

    // MARK: What a person might do

    func anySet() -> SetInput {
        switch Int.random(in: 0..<10, using: &random) {
        case 9: return SetInput(weight: nil, measure: .seconds(Double(Int.random(in: 1...40, using: &random)) * 5))
        case 0: return SetInput(weight: nil, reps: Int.random(in: 1...20, using: &random))
        case 1: return SetInput(weight: .number(95), reps: 0, failure: true)
        case 2: return SetInput(weight: .max, reps: 4)
        case 3: return SetInput(weight: .band(Band(logText: "red band")!), reps: 12)
        default: return SetInput(weight: .number(Double(Int.random(in: 4...60, using: &random)) * 5), reps: Int.random(in: 1...15, using: &random))
        }
    }

    /// An exercise with sets is on screen: cardio and classes have a card of their own.
    var lifting: Bool { m.sessionActive && m.current.map { cardioSpec($0) == nil } ?? false }

    /// What was done, and how many sets more that may make.
    private func act() -> (String, ClosedRange<Int>?) {
        let names = m.allNames, days = ["Push", "Pull", "Legs", "Upper", "Pilates", "Arms (light)", "A Day"]
        let entry = max(0, m.doc.entries.count - 1 - (chance(2) ? 0 : Int.random(in: 0..<30, using: &random)))
        let old = m.doc.entries.isEmpty ? nil : pick(m.workout(entry: entry)?.exercises.map(\.name) ?? [])
        if !m.sessionActive, chance(2) {
            if m.today.started { m.startSession(pick(days)!); return ("start another", 0...0) }
            if let day = pick(m.offeredDays), chance(2) { m.start(day.name) } else { m.start(pick(days)!) }
            return ("start", 0...0)
        }
        switch Int.random(in: 0..<77, using: &random) {
        case 0...17:
            guard lifting else { return ("nothing", 0...0) }
            if m.warmupMode { m.setWarmupMode(false) }
            if m.dropMode { m.leaveDrop() }
            if chance(3) { m.draft = anySet() }
            if m.needsWeight { m.draft.weight = .number(50) }
            m.logDraft()
            if chance(3), let c = m.current { m.setExerciseNote(c, "Set \(m.currentSets.count)") }
            return ("log", 1...1)
        case 18...20: m.undo(); return ("undo", -1...1)
        case 21...25:
            guard let step = pick(m.workoutSteps) else { return ("nothing", 0...0) }
            if chance(2) { m.pickFromWatch(step.name) } else { m.select(step.name) }
            guard m.closestLift != nil else { return ("select", 0...0) }
            m.useClosest()
            m.logDraft()
            return ("log the closest", 1...1)
        case 67, 68:
            guard m.sessionActive else { return ("nothing", 0...0) }
            let some = (0..<3).compactMap { _ in pick(names) } + ["Zz " + pick(["Alpha", "Beta", "Gamma", "Delta"])!]
            m.addToToday(some)
            if let step = pick(m.workoutSteps) { m.select(step.name) }
            let listed = Set(m.workoutSteps.map { m.key($0.name) })
            if let gone = some.first(where: { !listed.contains(m.key($0)) }) { fail("\(gone) was added and is not on the list: \(m.workoutSteps.map(\.name)), added \(m.prefs.added) in \(m.prefs.addedDate), now \(m.sessionID), started \(m.today.started)") }
            return ("add several", 0...0)
        case 69...72:
            guard lifting, m.canDrop else { return ("nothing", 0...0) }
            if !m.dropMode { if chance(2) { m.dropFromWatch(m.watchState.dropFrom) } else { m.beginDrop() } }
            // Whatever happens next happens with a drop on the tiles.
            guard m.dropMode, !chance(4) else { return ("begin a drop", 0...0) }
            let had = m.dropCount
            if chance(3) { m.weightDown() }
            m.logDraft()
            guard m.dropCount == had + 1, !m.dropMode else { fail("a drop wasn't logged: \(m.today)") }
            if chance(4) {
                m.undo()
                guard m.dropCount == had else { fail("Undo didn't take back the drop: \(m.today)") }
            }
            return ("drop", 0...0)
        case 73, 74:
            // Hours later, over midnight, 4 am and into the next year. The app comes back to the front, or was never left:
            // then what is tapped first may be a set of the workout that was on screen all along.
            Clock.ahead += Double(Int.random(in: 1...90, using: &random)) * 600
            let onScreen = lifting && !m.warmupMode && !m.dropMode && !m.needsWeight && m.persistedText == m.text
            if onScreen, chance(2) {
                m.logDraft()
                m.wake()
                return ("later, then log", 1...1)
            }
            m.wake()
            return ("later", 0...0)
        case 26: if let n = pick(names), m.sessionActive { m.select(n) }; return ("select any", 0...0)
        case 67, 68:
            guard let n = pick(m.workoutSteps)?.name ?? pick(names), cardioSpec(n) == nil else { return ("nothing", 0...0) }
            let on = !m.usesTime(n)
            m.setUsesTime(n, on)
            // What is on the tiles is what the exercise counts now.
            if lifting, !m.warmupMode, let c = m.current, m.key(c) == m.key(n), (m.draft.seconds != nil) != on {
                fatalError("\(n) counts \(on ? "time" : "reps") and the tiles show \(m.draft.logText)")
            }
            if on { m.repsUp(); m.repsDown() }
            return ("count \(on ? "time" : "reps")", 0...0)
        case 27:
            guard lifting, !m.currentAssisted else { return ("nothing", 0...0) }
            m.setWarmupMode(true)
            m.draft = SetInput(weight: .number(45), reps: 8)
            _ = m.logWarmupDraft()
            return ("warm-up", 0...1)
        case 28 where chance(3):
            guard let name = m.current, !m.currentWarmups.isEmpty else { return ("nothing", 0...0) }
            let all = m.currentWarmups
            m.deleteWarmups(of: name)
            guard chance(2) else { return ("delete warm-ups", -all.count...0) }
            m.restoreWarmups(all, of: name, at: 0)
            return ("delete warm-ups, undone", 0...0)
        case 28: let n = m.fillRamp(); return ("fill ramp", 0...max(0, n))
        case 29: if !m.currentSets.isEmpty { m.editSet(at: 0, to: anySet()) }; return ("edit", 0...0)
        case 30: if m.currentSets.count > 1 { m.editSet(at: 1, to: nil) }; return ("delete set", -1...0)
        case 31 where chance(3): if let old { m.putDrop(entry: entry, old, to: 0) }; return ("drop in old", 0...0)
        case 31, 32: if let old { m.editSet(entry: entry, old, at: 0, to: anySet()) }; return ("edit old", 0...0)
        case 33: if let old { m.makeWarmup(entry: entry, old, at: 0) }; return ("make warm-up", 0...0)
        case 34: if let old { m.makeWorkingSet(entry: entry, old, warmup: 0) }; return ("make working set", 0...0)
        case 35:
            guard let name = pick(m.today.exercises)?.name else { return ("nothing", 0...0) }
            deleted = m.deleteExerciseForUndo(name)
            return ("delete exercise", -200...0)
        case 36:
            if let d = deleted, m.canUndoDelete(d) { m.undoDeleteExercise(d) }
            deleted = nil
            return ("undo delete", 0...200)
        case 37:
            guard let from = m.current, let to = pick(names), m.sessionActive else { return ("nothing", 0...0) }
            switched = m.switchExercise(from, to: to)
            return ("switch", 0...0)
        case 38:
            if let s = switched, m.canUndoSwitch(s) { m.undoSwitch(s) }
            switched = nil
            return ("undo switch", 0...0)
        case 75, 76:
            guard let day = pick(m.switchNames), let out = m.switchWorkout(to: day) else { return ("nothing", 0...0) }
            guard chance(2) else { return ("switch workout", 0...0) }
            m.undoSwitch(out)
            if m.text != out.before || m.plans.plans != out.kept.plans { fail("Undo of a switched workout left something else") }
            return ("switch workout, undone", 0...0)
        case 39: if let a = pick(names), !m.isNameTaken("New \(a)") { m.renameExercise(a, to: "New \(a)") }; return ("rename exercise", 0...0)
        case 40: 
            guard let a = pick(names), let b = pick(names), a != b else { return ("nothing", 0...0) }
            if chance(3) { m.renameExercise(a, to: b); return ("merge exercises", 0...0) }
            // On screen before, so its notes and records are known already.
            for name in [a, b] { _ = m.lastNote(name); _ = m.chart(for: m.key(name)) }
            m.groupExercises(primary: a, others: [b])
            if chance(3) { m.ungroupExercise(b) }
            return ("group exercises", 0...0)
        case 41: if !m.doc.entries.isEmpty { m.renameWorkout(entry: entry, to: pick(days)!) }; return ("rename workout", 0...0)
        case 42: if m.doc.entries.count > 5 { m.deleteWorkout(entry: entry, dateLine: m.dateLine(entry: entry)!) }; return ("delete workout", nil)
        case 43: m.saveNote(pick(["", "Good", "12/2", "Push"])!); return ("note", 0...0)
        case 44: if let c = m.current { m.setExerciseNote(c, pick(["", "Left shoulder"])!) }; return ("exercise note", 0...0)
        case 45: if !m.currentSets.isEmpty { m.setSetRPE(at: 0, 8.5) }; return ("RPE", 0...0)
        case 46...48:
            // The summary comes up on the word of the first, before the second.
            let completes = m.finishCompletes
            if m.finish() != completes { fail("Finish \(completes ? "completed nothing" : "completed a workout") against what the app said before") }
            return ("finish", 0...0)
        case 49: m.resume(); return ("resume", 0...0)
        case 50: if chance(2) { m.leaveWorkout() } else { m.leftWorkoutTab() }; return ("leave", 0...0)
        case 51:
            let steps = m.workoutSteps.map(\.name)
            if let a = pick(steps), let b = pick(steps), a != b { m.joinSuperset(a, onto: b) }
            return ("superset", 0...0)
        case 52: if let a = pick(m.workoutSteps)?.name { m.leaveSuperset(a, to: 0) }; return ("leave superset", 0...0)
        case 53: m.setPlace(chance(2) ? .gym : .home); return ("place", 0...0)
        case 54: if let n = pick(names) { m.setRepRange(n, 6...10) }; return ("rep range", 0...0)
        case 55:
            if let n = pick(m.progressExercises)?.key {
                let by = Date().addingTimeInterval(8_000_000)
                m.goals.set(m.chart(for: n).times.isEmpty ? Goal(weight: 200, reps: 3, date: by) : Goal(reps: 60, of: .time, date: by), for: n)
            }
            return ("goal", 0...0)
        case 56:
            let day = m.todayDate.adding(days: Int.random(in: 1...6, using: &random))
            if chance(3) { try? m.removePlan(on: day) } else { try? m.savePlan(m.suggestedPlan(pick(days)!, on: day)) }
            // One with an effort of its own, for a coming day or for today.
            if chance(3) {
                let day = m.todayDate.adding(days: Int.random(in: 0...4, using: &random)), effort = Effort.allCases.randomElement(using: &random)!
                var plan = m.suggestedPlan(pick(days)!, on: day, effort: effort)
                plan.effort = effort
                try? m.savePlan(plan)
            }
            // The effort of a workout that is done.
            if chance(3), let entry = pick(m.history)?.entry { m.setEffort(entry: entry, Effort.allCases.randomElement(using: &random)!) }
            return ("plan or effort", 0...0)
        case 57:
            m.logPastWorkout(on: m.todayDate.adding(days: -Int.random(in: 1...20, using: &random)), dayName: pick(days)!,
                             [PlannedExercise(name: pick(names) ?? "Bench", sets: [anySet(), anySet()])])
            return ("past workout", 2...2)
        case 58 where chance(2):
            m.logHold("Plank", [SetInput(weight: nil, measure: .seconds(60)), SetInput(weight: nil, measure: .seconds(45))])
            return ("hold", 2...2)
        case 58:
            m.logCardio(CardioEntry(activity: .walk, place: .outdoor, minutes: 30))
            return ("cardio", 0...0)
        case 59: return watch()
        case 60:
            if let merge { m.unmerge(merge); self.merge = nil } else { merge = m.mergeDayName(pick(days)!, into: pick(days)!) }
            return ("merge days", 0...0)
        case 61...63:
            guard !m.doc.entries.isEmpty else { return ("nothing", 0...0) }
            let day = m.todayDate.adding(days: -Int.random(in: 0...30, using: &random))
            if chance(3) {
                // The log changes while the move is worked out: what was worked out is no longer right.
                var ready = false
                Task { @MainActor in
                    await m.readyMove(entry: entry, to: day)
                    ready = true
                }
                if chance(3), let old { m.editSet(entry: entry, old, at: 0, to: anySet()) }
                while !ready { RunLoop.main.run(until: Date().addingTimeInterval(0.002)) }
            }
            _ = m.moveWorkout(entry: entry, to: day)
            return ("move workout", 0...0)
        default:
            if let copy = pick(m.snapshots), chance(4) { try! m.restore(copy); return ("restore", nil) }
            m.setUnits(m.prefs.units == "kg" ? "lb" : "kg")
            return ("units", 0...0)
        }
    }

    /// A set logged on the watch, sent twice.
    private func watch() -> (String, ClosedRange<Int>?) {
        guard m.sessionActive, let ticket = m.watchTicket, !ticket.replaces, let c = m.current, !m.needsWeight else { return ("nothing", 0...0) }
        let drop = m.dropMode
        let number = m.warmupMode ? m.currentWarmups.count + 1 : m.currentSets.count + (drop ? 0 : 1)
        let tap = WatchSet(id: UUID().uuidString, at: Date(), exercise: c, number: number, warmup: ticket.warmup,
                           ticket: try! JSONEncoder().encode(ticket), settled: true)
        guard m.receive(tap) == .saved else { fail("the watch's set wasn't saved") }
        let log = ((try? files.load(logFileName)) ?? nil) ?? ""
        guard log == m.persistedText else { fail("the watch was told a set is saved that isn't in the file") }
        guard m.receive(tap) == .saved, m.persistedText == log else { fail("a set the watch sent twice was logged twice") }
        return (drop ? "watch drop" : "watch", drop ? 0...0 : 1...1)
    }
}
