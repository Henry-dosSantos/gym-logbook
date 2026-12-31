import DossierCore
import DossierLink
import Foundation
@testable import Model

/// The rest of what a person might do: Settings, places, the days on Today, Progress's groups, plans, and what is undone
/// from a bar that slides in.
extension RandomUse {
    /// Hours or days go by between two actions, and the iPhone flies to another time zone.
    var travels: Bool { ProcessInfo.processInfo.environment["TRAVEL"] != nil }

    /// What was done, and how many sets more that may make (nil for what replaces whole workouts).
    func arrange() -> (String, ClosedRange<Int>?) {
        let names = m.allNames, days = m.offeredDays.map(\.name), name = pick(names), day = pick(days)
        let some = [0, 1, 1, 2, 3].randomElement(using: &random)!
        let entry = max(0, m.doc.entries.count - 1 - (chance(2) ? 0 : Int.random(in: 0..<30, using: &random)))
        func effort() -> Effort { Effort.allCases.randomElement(using: &random)! }
        func weekdays() -> [Int] { (1...7).filter { _ in chance(3) } }
        switch Int.random(in: 0..<(travels ? 61 : 51), using: &random) {
        case 0: m.setSchedule(Schedule(mode: .rotation, restEvery: Int.random(in: 1...7, using: &random))); return ("rotation", 0...0)
        case 1:
            m.setSchedule(Schedule(mode: .weekly, weekly: (0..<7).map { _ in chance(3) ? restDayName : pick(days) ?? restDayName }))
            return ("weekly schedule", 0...0)
        case 2: m.setSplit(SplitPreset.allCases.filter { $0 != .custom }.randomElement(using: &random)!); return ("split", 0...0)
        case 3: m.changeDayList { $0.add(self.pick(["Arms", "Yoga", "Full body", "legs"])!) }; return ("add a day", 0...0)
        case 4: if let day { m.changeDayList { $0.remove(day) } }; return ("remove a day", 0...0)
        case 5: if let day { m.changeDayList { $0.move(day, to: some) } }; return ("move a day", 0...0)
        case 6: if let day { m.renameListedDay(day, to: pick(["Arms", "Legs", "Chest day", "Ünder 12/3", "Rest"])!) }; return ("rename a day", 0...0)
        case 7: if let day { m.setDayColor(day, slot: Int.random(in: 0..<8, using: &random)) }; return ("day color", 0...0)
        case 8:
            guard let day, !m.today.started else { return ("nothing", 0...0) }
            m.selectDay(normalizeDay(day).key)
            guard let picked = m.selectedChoice, picked.key == normalizeDay(day).key else { fail("\(day) was picked, and Today shows \(m.selectedChoice?.name ?? "nothing")") }
            m.start(picked.name)
            // Left again it would still be the pick, which is in no file.
            if m.sessionProvisional { m.leaveWorkout(); m.selectDay(nil); m.refreshAll() }
            return ("pick a day", 0...0)
        case 9...11:
            let own = Place(pick(["Garage", "Hotel", "Büro"])!)!, all = m.places
            switch some {
            case 0: m.addPlace(own)
            case 1: m.setPlace(pick(all)!)
            case 2: m.removePlace(pick(all)!)
            default: m.renamePlace(pick(all)!, to: own)
            }
            guard m.places.contains(.gym) else { fail("no gym among the places: \(m.places)") }
            return ("places", 0...0)
        case 12: if let name { m.setUnavailable(name, chance(2)) }; return ("not here", 0...0)
        case 13: m.setSportDays(weekdays()); m.setSportEffort(effort()); return ("sport", 0...0)
        case 14:
            m.setExtraTraining((0..<some).map { ExtraTraining(name: "Sport \($0)", days: weekdays(), effort: effort()) })
            return ("more sports", 0...0)
        case 15: 
            let new = effort()
            if m.today.started { m.changeEffort(new) } else { m.chooseEffort(new) }
            // A look at another app.
            m.wake()
            if m.today.started ? m.todayEffort != new : m.effort != new { fail("\(new) was picked and it is \(m.effort)") }
            return ("effort", 0...0)
        case 16: m.setPowerlifter(chance(2)); m.setAutomaticOrder(chance(2)); return ("switches", 0...0)
        case 17: m.setTopReps(Int.random(in: 5...15, using: &random)); return ("top reps", 0...0)
        case 18: m.setWeightToAdd(pick([1, 2.5, 5, 10])!); return ("weight to add", 0...0)
        case 19: m.setProgressUnit(pick(["lb", "kg"])!); return ("Progress's unit", 0...0)
        case 20: if lifting { m.toggleLiftUnit() }; return ("the lift's unit", 0...0)
        case 21: m.setChartsEstimate(chance(2)); m.setGoalLikely(chance(2)); return ("graph line", 0...0)
        case 22: if let name { m.setHidden(name, chance(2)) }; return ("hide", 0...0)
        case 23, 24:
            guard let item = pick(m.progressExercises) else { return ("nothing", 0...0) }
            m.organizeProgress { all in
                switch some {
                case 0: all.move(item, from: nil, to: self.pick(["Mine", "Chest", "mine ", "Back"])!)
                case 1: all.renameGroup(self.pick(all.allGroups)!, to: self.pick(["Mine", "Other", "Hers"])!)
                default: all.move(item, from: all.groups(for: item).sorted().first, to: self.pick(all.allGroups)!)
                }
            }
            return ("groups", 0...0)
        case 25: if let name { m.setNextTime(name, chance(3) ? nil : 105) }; return ("next time", 0...0)
        case 26: if let name { m.setBar(name, pick([35, 45, 55])!, unit: "lb") }; return ("bar", 0...0)
        case 27: if let name { m.setUsesBand(name, chance(2)) }; return ("band", 0...0)
        case 28:
            let start = m.firstFreeDay.adding(days: some), end = start.adding(days: Int.random(in: 0...9, using: &random))
            m.goAway(from: start, until: end)
            guard m.trip(on: start) != nil else { fail("no time away on \(start.logText)") }
            return ("time away", 0...0)
        case 29:
            if m.tripToday != nil {
                m.backEarly(on: m.todayDate)
                if m.tripToday != nil { fail("still away after coming back early") }
            }
            return ("back early", 0...0)
        case 30: 
            let coming = m.todayDate.adding(days: some), held = m.plans.plan(on: coming), all = m.plans.plans
            guard let day else { return ("nothing", 0...0) }
            // An exercise added to the plan by hand comes with the very sets the plan would have.
            for ex in m.suggestedPlan(day, on: coming).exercises where !isActivityDay(day) && m.starterNames(day) == nil {
                let added = m.suggestedSets(ex.name, on: coming)
                if added != ex.sets { fail("\(ex.name) on \(coming.logText): \(ex.sets), added by hand \(added)") }
            }
            guard (try? m.savePlan(m.suggestedPlan(day, on: coming))) != nil else { return ("nothing", 0...0) }
            try? m.putBackPlan(held, on: coming)
            if m.plans.plan(on: coming) != all[coming] { fail("the plan put back isn't the one before: \(String(describing: m.plans.plan(on: coming))) \(String(describing: all[coming]))") }
            return ("plan put back", 0...0)
        case 31: _ = m.repeatWorkout(entry: entry); return ("repeat", 0...0)
        case 32, 33:
            guard !m.doc.entries.isEmpty else { return ("nothing", 0...0) }
            let before = m.persistedText, finished = m.workoutFinished, plans = m.plans.plans, staged = m.persistedText != m.text
            guard let gone = m.deleteWorkoutForUndo(entry: entry, dateLine: m.dateLine(entry: entry)!) else { return ("nothing", nil) }
            guard chance(2) else { return ("delete for undo", nil) }
            m.undoDeleteWorkout(gone)
            if !staged, m.persistedText != before { fail("a deleted workout didn't come back as it was") }
            if m.workoutFinished != finished { fail("a deleted workout came back \(finished ? "open" : "finished")") }
            if m.plans.plans != plans {
                let lost = plans.filter { m.plans.plans[$0.key] != $0.value }, new = m.plans.plans.filter { plans[$0.key] != $0.value }
                fail("a deleted workout's plans didn't come back: \(text(lost)), now \(text(new))")
            }
            return ("delete, undone", nil)
        case 34...36:
            guard m.sessionActive, let step = pick(m.workoutSteps), cardioSpec(step.name) == nil else { return ("nothing", 0...0) }
            let before = m.persistedText, order = m.workoutSteps.map(\.name), all = m.setsToLogAll(step.name, planned: m.suggestedSets(step.name, on: m.todayDate))
            guard let logged = m.logAll(step.name, all) else { return ("nothing", 0...0) }
            guard chance(2), m.canUndoLogAll(logged) else { return ("log all", all.count...all.count) }
            m.undoLogAll(logged)
            if m.persistedText != before { fail("Log all wasn't undone") }
            if m.sessionActive, m.workoutSteps.map(\.name) != order { fail("Log all undone, \(m.atHome) \(m.sessionProvisional): \(m.workoutSteps.map(\.name)), was \(order)") }
            return ("log all, undone", 0...0)
        case 37: 
            guard m.sessionActive, let step = pick(m.workoutSteps) else { return ("nothing", 0...0) }
            let had = m.workoutSteps.map(\.name).sorted()
            // Move up and Move down, behind the dots of its card.
            if chance(2) {
                let keys = m.workoutSteps.map { m.key($0.name) }, key = m.key(step.name)
                let groups = m.supersets.map { $0.map(m.key) }
                guard let place = shiftedPlace(of: key, in: keys, groups: groups, up: chance(2)) else { return ("nothing", 0...0) }
                var after = keys.filter { $0 != key }
                after.insert(key, at: place)
                m.moveStep(key, to: place)
                let now = m.workoutSteps.map { m.key($0.name) }
                if now != after { fail("\(key) moved to \(place) left \(now), not \(after)") }
                if Set(m.supersets.map { Set($0.map(m.key)) }) != Set(groups.map(Set.init)) { fail("moving \(key) changed the supersets \(groups) to \(m.supersets)") }
                return ("move up or down", 0...0)
            }
            m.moveStep(step.name, to: some)
            if m.workoutSteps.map(\.name).sorted() != had { fail("an exercise got lost on its way") }
            return ("move a step", 0...0)
        case 38: 
            guard m.sessionActive else { return ("nothing", 0...0) }
            let steps = m.workoutSteps.map(\.name), had = m.supersets
            guard let a = pick(steps), let b = pick(steps), m.key(a) != m.key(b) else { return ("nothing", 0...0) }
            m.joinSuperset(a, onto: b)
            m.undoSuperset()
            if m.supersets.map({ $0.map(m.key) }) != had.map({ $0.map(m.key) }) { fail("a superset undone left \(m.supersets), was \(had)") }
            return ("superset, undone", 0...0)
        case 39...41:
            guard lifting, !m.warmupMode, !m.dropMode else { return ("nothing", 0...0) }
            switch Int.random(in: 0..<8, using: &random) {
            case 0: m.setMax()
            case 1: m.weightUp()
            case 2: m.weightDown()
            case 3: if let from = m.dragWeightStart { m.dragWeight(from: from, steps: Int.random(in: -30...30, using: &random)) }
            case 4: m.dragReps(from: m.draft.count, measure: m.draft.measure, steps: Int.random(in: -30...30, using: &random))
            case 5: if m.draft.measure == nil { m.toggleFailure() }
            case 6: if m.currentSupportsEach { m.togglePair() }
            default: m.repsUp()
            }
            if let w = m.draft.weight?.value, w <= 0 { fail("\(w) on the tiles") }
            if m.draft.measure == nil, !m.draft.failure, !(0.5...999).contains(m.draft.count) { fail("\(m.draft.count) reps on the tiles") }
            if m.needsWeight { m.draft.weight = .number(50) }
            let was = m.currentSets.count
            m.logDraft()
            if m.currentSets.count != was + 1, m.arrivedFrom == nil { fail("\(m.draft) wasn't logged") }
            return ("tiles, logged", 1...1)
        case 42:
            m.startRest()
            if let left = m.beginRestTurn() { m.endRestTurn(at: chance(3) ? nil : Int(left) + 15) }
            m.addRest(pick([-15, 15, -900])!)
            if m.restRemaining < 0 { fail("a rest of \(m.restRemaining)") }
            return ("rest", 0...0)
        case 43:
            guard !m.doc.entries.isEmpty, let old = pick(m.workout(entry: entry)?.exercises.map(\.name) ?? []) else { return ("nothing", 0...0) }
            m.removeExercise(entry: entry, old)
            return ("remove exercise", -200...0)
        case 44:
            guard !m.cardio(on: entry).isEmpty else { return ("nothing", 0...0) }
            m.removeCardio(entry: entry, bout: 0)
            return ("remove cardio", 0...0)
        case 45:
            let bout = RecordedBout(id: UUID().uuidString, start: m.now.addingTimeInterval(-Double(some) * 86_400 - 3600),
                                    activity: .jog, place: .outdoor, minutes: 31.4, meters: 5012)
            guard m.addRecorded(bout) else { fail("a run from the Watch wasn't added") }
            if !m.boutsToOffer([bout]).isEmpty { fail("a run in the log is offered again") }
            if chance(2) { m.removeRecorded(bout) }
            return ("run from the Watch", 0...0)
        case 46: if m.sessionActive { m.rename(pick(["Push", "Arms", "Legs", ""])!) }; return ("rename today", 0...0)
        case 50:
            let day = pick([m.todayDate.adding(days: some), m.workout(entry: entry)?.date ?? m.todayDate])!
            let before = m.persistedText, plans = m.plans.plans, staged = m.persistedText != m.text
            guard let gone = m.clearDayForUndo(day) else { return ("nothing", 0...0) }
            if m.historyByDate[day] != nil { fail("\(day.logText) was cleared and has a workout") }
            guard chance(2), m.canUndoDelete(gone) else { return ("clear day", nil) }
            m.undoDeleteWorkout(gone)
            if !staged, m.persistedText != before { fail("a cleared day didn't come back as it was") }
            if m.plans.plans != plans { fail("a cleared day's plans didn't come back") }
            return ("clear day, undone", nil)
        case 47, 51...:
            guard travels else { m.wake(); return ("wake", 0...0) }
            if chance(3) {
                let zone = pick(["America/New_York", "Asia/Tokyo", "Pacific/Auckland", "America/Los_Angeles", "Asia/Kolkata", "Pacific/Honolulu"])!
                // The process that opens the files after it stands there too.
                setenv("TZ", zone, 1)
                tzset()
                NSTimeZone.resetSystemTimeZone()
                NSTimeZone.default = TimeZone(identifier: zone)!
            } else {
                Clock.ahead += Double(Int.random(in: 1...60, using: &random)) * 3600
            }
            m.wake()
            return ("later or elsewhere, \(m.todayDate.logText)", nil)
        case 48: m.followSchedule(); return ("follow the schedule", 0...0)
        default: m.setRestSeconds(pick([30, 120, 300])!); if let name { m.keepRest(); _ = m.workingRest(name) }; return ("rest length", 0...0)
        }
    }
}
