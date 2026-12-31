import DossierCore
import Foundation
import SwiftUI

// What the walkthrough says and asks for, and the sample it runs on. How it is drawn and moves along is in
// `Walkthrough.swift` and `WalkthroughOverlay.swift`. No views in here: tools/ModelCheck does every step on Linux.

/// A control the walkthrough highlights. Each is tagged where it is drawn, with `.coachMark`.
enum CoachMark: Hashable {
    case start, weight, plus, logSet, exercise, finish, closeSummary
    case fillRamp, place, rest, drop, card
    case days, editDay, comingDay
    case lift, readout, plot, period, goal
    case logClass
}

/// Something the user did that the app's own state doesn't show from outside.
enum CoachSignal: Hashable {
    case closedSummary, pickedDay, slidChart, zoomedChart, changedPeriod
}

/// One thing to do (or, with `waits` false, to look at) on the real screen.
struct CoachStep: Identifiable, Equatable {
    enum Target: Equatable {
        /// One control, or several highlighted as one.
        case marks([CoachMark])
        case tab(AppTab)
    }

    /// The gesture it asks for: the icon beside the title and the dot that shows it.
    enum Gesture: Equatable {
        case tap, swipe, slide, look

        var symbol: String {
            switch self {
            case .tap: return "hand.tap.fill"
            case .swipe, .slide: return "hand.draw.fill"
            case .look: return "eye.fill"
            }
        }
    }

    let id: String
    let target: Target
    /// The part of it that takes touches, when that is less than what is highlighted (the + of the whole weight tile).
    var touches: CoachMark?
    /// Where the dot shows the gesture, when that is less than what takes touches.
    var dot: CoachMark?
    let title: String
    let text: String
    var gesture = Gesture.tap
    /// The tab it happens on: the walkthrough goes back there if the app ends up somewhere else.
    var tab: AppTab
    /// Straight from the step before on the same screen: the highlight glides over instead of opening up first.
    var glides = false
    /// How long the app has the whole screen after it is done, to show what came of it.
    var pause = 0.35
    /// Left out when its control doesn't turn up (the summary, for someone who was taken past Finish).
    var optional = false
    /// Left out when this already holds (a wide screen shows the chart beside the list).
    var unless: (@MainActor () -> Bool)?
    /// Gets the screen ready before the step is looked for.
    var prepare: (@MainActor (AppModel) -> Void)?
    /// Has the user done it? Compared with how things stood when the step came up.
    var done: (@MainActor (AppModel, Walkthrough.Before) -> Bool)?
    /// What Next does for someone who doesn't do it themselves.
    var perform: (@MainActor (AppModel) -> Void)?

    /// The user has something to do; otherwise Next is the only way on, and the highlighted control doesn't react.
    var waits: Bool { gesture != .look }

    static func == (a: CoachStep, b: CoachStep) -> Bool { a.id == b.id }
}

// MARK: - Topics

extension Walkthrough {
    /// What there is to see, each on its own and in any order. `basics` is the practice workout someone new starts with.
    enum Topic: CaseIterable { case basics, workout, history, progress, classes, beyond }

    /// How things stood when a step came up.
    struct Before {
        var weight: Weight?
        var sets = 0
        var exercise: String?
        var history = 0
    }

    // MARK: The sample

    /// The made-up history a topic runs on, set up as that topic starts.
    static func sample(for topic: Topic, like own: Prefs, classes: [CardioActivity]) -> AppModel {
        let sample = AppModel(sample: SampleLog.text(Date(), units: own.units, classes: classes), prefs: prefs(like: own),
                              settings: SampleLog.settings)
        sample.selectDay(normalizeDay(SampleLog.nextDay).key)
        sample.restOverride = false
        // In the middle of a workout from the start.
        if topic == .workout { sample.start(SampleLog.nextDay) }
        return sample
    }

    /// The sample looks and counts like the user's own app: their units, colors, timer and options. The rest is a plain
    /// Push, Pull, Legs lifter.
    private static func prefs(like own: Prefs) -> Prefs {
        var p = Prefs()
        p.units = own.units
        p.appearance = own.appearance
        p.restTimer = own.restTimer
        p.restSeconds = own.restSeconds
        p.warmupSeconds = own.warmupSeconds
        p.restNotify = false
        p.restHeadsUp = own.restHeadsUp
        p.showRPE = own.showRPE
        p.showOneRM = own.showOneRM
        p.chartsEstimate = own.chartsEstimate
        p.goalLikely = own.goalLikely
        p.powerlifter = own.powerlifter
        p.speedUnit = own.speedUnit
        p.showSummary = own.showSummary
        p.finishedLayout = own.finishedLayout
        p.weekColors = own.weekColors
        p.colorPalette = own.colorPalette
        p.watchLayout = own.watchLayout
        p.split = .pushPullLegs
        p.schedule = Schedule(mode: .rotation, restEvery: 2, guessed: false)
        p.onboarded = true
        p.setupDone = true
        p.tutorialSeen = true
        p.beginnerTipsSeen = true
        p.seenDayHint = true
        p.shakeToReport = false
        p.cooldownButton = false
        p.organization.togglePin(exerciseKey(SampleLog.featured, defaultSettings.aliases))
        return p
    }

    // MARK: The steps

    static func steps(_ topic: Topic, _ sample: AppModel, classes: [CardioActivity]) -> [CoachStep] {
        switch topic {
        case .basics: return basics(sample)
        case .workout: return duringWorkout(sample)
        case .history: return lookBack(sample)
        case .progress: return charts()
        case .classes: return classes.map(classStep)
        case .beyond: return []
        }
    }

    /// One workout from Start to the summary. Everything in it is something to do, and no more than a new user needs.
    private static func basics(_ sample: AppModel) -> [CoachStep] {
        let step = "\(jsNumber(sample.step)) \(sample.prefs.units)"
        var out = [
            CoachStep(id: "start", target: .marks([.start]), title: "Today is ready",
                      text: "Dossier chooses the workout, every set and the weight to start at. Tap Start \(SampleLog.nextDay).",
                      tab: .today,
                      done: { model, _ in model.sessionActive },
                      perform: { $0.start(SampleLog.nextDay) }),
            CoachStep(id: "plus", target: .marks([.weight]), touches: .plus, title: "Your next set is filled in",
                      text: "It builds on last time. Feeling strong? Tap + to add \(step).",
                      tab: .workout,
                      done: { $0.draft.weight != $1.weight },
                      perform: { $0.weightUp() }),
            CoachStep(id: "log", target: .marks([.logSet]), title: "Do your set, then log it",
                      text: "Tap Log set." + (sample.prefs.restTimer ? " Your rest starts the moment you do." : ""),
                      tab: .workout, glides: true,
                      done: { $0.today.setCount > $1.sets },
                      perform: { $0.logDraft() }),
            CoachStep(id: "swipe", target: .marks([.exercise]), title: "On to the next exercise",
                      text: "Swipe left on the name. A tap on it lets you choose any other.",
                      gesture: .swipe, tab: .workout, glides: true, pause: 0.7,
                      done: { $0.current != $1.exercise },
                      perform: { $0.pageWorkout(forward: true) }),
            CoachStep(id: "finish", target: .marks([.finish]), title: "All done? Finish",
                      text: "The flag is up here the whole workout. Tap it.",
                      tab: .workout,
                      done: { model, _ in model.workoutFinished },
                      perform: { _ = $0.finish() }),
        ]
        if sample.prefs.showSummary {
            out.append(CoachStep(id: "summary", target: .marks([.closeSummary]), title: "Your workout, summed up",
                                 text: "Every set, and any new bests. Tap Close.",
                                 tab: .today, optional: true,
                                 done: { _, _ in shared.signals.contains(.closedSummary) }))
        }
        return out
    }

    /// In a workout that is already going. The two that are easiest to like are done by the user, the rest is pointed at.
    private static func duringWorkout(_ sample: AppModel) -> [CoachStep] {
        // What comes after a set needs one.
        let logged: @MainActor (AppModel) -> Void = { model in
            if model.currentSets.isEmpty { withAnimation(Theme.spring) { model.logDraft() } }
        }
        var out = [
            CoachStep(id: "warmup", target: .marks([.fillRamp]), title: "Warm-ups in one tap",
                      text: "Dossier learns how you warm up. One tap logs them all, or type your own beside it.",
                      tab: .workout, pause: 1.1, optional: true,
                      done: { model, _ in !model.currentWarmups.isEmpty },
                      perform: { $0.fillRamp() }),
            CoachStep(id: "number", target: .marks([.weight]), title: "Tap a number to type it",
                      text: "For a barbell you can also tap the plates on, and it adds them up. Or hold the number and drag up or down.",
                      gesture: .look, tab: .workout),
            CoachStep(id: "place", target: .marks([.place]), title: "Gym or home?",
                      text: "Tap this when you train somewhere else. Barbell and dumbbell sets near the same weight count everywhere. The rest stay separate.",
                      gesture: .look, tab: .workout, glides: true, optional: true),
        ]
        if sample.prefs.restTimer {
            out.append(CoachStep(id: "rest", target: .marks([.rest]), title: "Rest your way",
                                 text: "A set was just logged, so your rest is running. Tap the timer for more or less, and keep that for just this exercise.",
                                 gesture: .look, tab: .workout, optional: true, prepare: logged))
        }
        out += [
            CoachStep(id: "drop", target: .marks([.drop]), title: "Out of strength? Drop set",
                      text: "Tap it to go on right away with less weight. Both count as one set.",
                      tab: .workout, pause: 1.4, optional: true,
                      prepare: logged,
                      done: { model, _ in model.dropMode },
                      perform: { model in if !model.dropMode { model.beginDrop() } }),
            CoachStep(id: "card", target: .marks([.card]), title: "Hold any exercise",
                      text: "That lets you switch it or count time instead of reps. Keep holding and drag it onto another for a superset. Swipe left to delete it.",
                      gesture: .look, tab: .workout, optional: true),
        ]
        return out
    }

    private static func lookBack(_ sample: AppModel) -> [CoachStep] {
        // The newest workout in the log, and the next one after today.
        let last = sample.history.last?.date
        let today = DayDate(sample.now)
        let next = sample.suggestedDayTypes(through: today.adding(days: 10)).filter { $0.key > today && !isRestDay($0.value) }.keys.min()
        return [
            CoachStep(id: "history", target: .tab(.history), title: "Look back",
                      text: "Every workout is kept by day. Tap History.",
                      tab: .today,
                      done: { model, _ in model.route.tab == .history },
                      perform: { $0.route.tab = .history }),
            CoachStep(id: "days", target: .marks([.days]), title: "Choose a day",
                      text: "Filled days are workouts you did, outlined ones are coming up. Tap one, or hold and slide across them.",
                      tab: .history, pause: 1.2,
                      done: { _, _ in shared.signals.contains(.pickedDay) },
                      perform: { if let last { $0.route.openDay(last) } }),
            CoachStep(id: "edit", target: .marks([.editDay]), title: "Fix anything later",
                      text: "Change a set, add an exercise you forgot, or move the whole workout to another day.",
                      gesture: .look, tab: .history, optional: true,
                      // Whatever day was picked, one with a workout.
                      prepare: { if CoachMarkView.find(.editDay) == nil, let last { $0.route.openDay(last) } }),
            CoachStep(id: "plan", target: .marks([.comingDay]), title: "Plan ahead",
                      text: "Coming days follow your order. Tap the name for another workout or a rest day, and Edit plan to change the exercises.",
                      gesture: .look, tab: .history, optional: true,
                      prepare: { if let next { $0.route.openDay(next) } }),
        ]
    }

    private static func charts() -> [CoachStep] {
        let bench = SampleLog.featured
        return [
            CoachStep(id: "progress", target: .tab(.progress), title: "See how far you’ve come",
                      text: "Every exercise has its own chart. Tap Progress.",
                      tab: .today,
                      done: { model, _ in model.route.tab == .progress },
                      perform: { $0.route.tab = .progress }),
            CoachStep(id: "lift", target: .marks([.lift]), title: "Open a lift",
                      text: "Tap \(bench). It’s pinned, so it stays on top.",
                      tab: .progress, pause: 0.5,
                      unless: { CoachMarkView.find(.plot) != nil },
                      prepare: { $0.route.progressExercise = nil },
                      done: { _, _ in CoachMarkView.find(.plot) != nil },
                      perform: { $0.route.progressExercise = bench }),
            CoachStep(id: "slide", target: .marks([.readout, .plot]), touches: .plot, title: "Slide along the line",
                      text: "Move a finger across the chart to read any day.",
                      gesture: .slide, tab: .progress,
                      done: { _, _ in shared.signals.contains(.slidChart) },
                      perform: { _ in }),
            CoachStep(id: "period", target: .marks([.plot, .period]), dot: .period, title: "Go back, or zoom in",
                      text: "Drag the strip to move through time, or pull one of its ends to zoom. Two fingers on the chart do both.",
                      gesture: .slide, tab: .progress, glides: true, pause: 0.45,
                      done: { _, _ in shared.signals.contains(.changedPeriod) || shared.signals.contains(.zoomedChart) },
                      perform: { _ in }),
            CoachStep(id: "goal", target: .marks([.goal]), title: "Aim for a number",
                      text: "Give a lift a goal and a date. The chart shows how close you are.",
                      gesture: .look, tab: .progress, glides: true),
        ]
    }

    private static func classStep(_ kind: CardioActivity) -> CoachStep {
        CoachStep(id: "class.\(kind.rawValue)", target: .marks([.logClass]),
                  title: "Been to \(kind == .pilates ? "Pilates" : "a core class")?",
                  text: "Choose it as the workout on Today to get this card, with the class and how long it was. Tap Log class.",
                  tab: .today, pause: 0.6,
                  prepare: { model in
                      Task { @MainActor in
                          // The first class's card has to be gone before the second one's comes up.
                          for _ in 0..<30 where shared.coverUp { try? await Task.sleep(for: .milliseconds(50)) }
                          if model.classToLog == nil { model.classToLog = ClassToLog(name: kind.title) }
                      }
                  },
                  done: { $0.classToLog == nil && $0.history.count > $1.history },
                  perform: { model in
                      model.logClass(CardioEntry(activity: kind, place: .indoor, minutes: 50,
                                                 classType: studioClasses(kind).first?.name), name: kind.title)
                      model.classToLog = nil
                  })
    }
}
