import Combine
import DossierCore
import DossierLink
import Foundation
import WatchConnectivity

/// The iPhone side of the Apple Watch app. The phone keeps the log; the watch shows the set being built and the
/// rest, and its taps come here as `WatchCommand`s. Each one runs through `LiveWorkoutController.change`, the path the
/// lock screen buttons use, so the phone, the Live Activity and the watch stay in step.
@MainActor
final class WatchLink: NSObject {
    static let shared = WatchLink()

    private var model: AppModel?
    private var cancellable: AnyCancellable?
    private var lastSent: WatchState?
    /// What the watch face was last told (`WatchState.faceKey`).
    private var lastFace: String?

    /// Idempotent. Called at launch next to the Live Activity.
    func attach(_ model: AppModel) {
        guard WCSession.isSupported(), self.model !== model, !model.isSample else { return }
        self.model = model
        let session = WCSession.default
        session.delegate = self
        session.activate()
        cancellable = model.changes
            .debounce(for: .milliseconds(80), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in
                Task { @MainActor in self?.push() }
            }
    }

    /// This iPhone has an Apple Watch, with Dossier on it or not.
    var isPaired: Bool {
        WCSession.isSupported() && WCSession.default.activationState == .activated && WCSession.default.isPaired
    }

    private var state: WatchState { model?.watchState ?? .idle }

    /// Sends the state when it changed. The application context keeps the latest for a watch that is asleep; a
    /// message reaches a watch app that is open right now, faster.
    func push(force: Bool = false) {
        guard model != nil else { return }
        let session = WCSession.default
        guard session.activationState == .activated, session.isPaired, session.isWatchAppInstalled else { return }
        let state = state
        guard force || state != lastSent else { return }
        let payload = state.payload(done: done)
        // Not taken by iOS, it is sent again with the next change.
        lastSent = (try? session.updateApplicationContext(payload)) == nil ? nil : state
        if session.isReachable {
            session.sendMessage(payload, replyHandler: nil, errorHandler: nil)
        } else if session.isComplicationEnabled, state.faceKey != lastFace, session.remainingComplicationUserInfoTransfers > 0 {
            // On the watch face, with the watch app closed: only this wakes it. Without any left today the face follows
            // when the watch app opens.
            session.transferCurrentComplicationUserInfo(payload)
        }
        lastFace = state.faceKey
    }

    /// Runs a message from the watch and answers with the state after it. Everything the watch waits for happens
    /// here, with no `await`: messages run in the order they came, and a set is in the log file before the watch
    /// hears so.
    private func take(_ message: WatchMessage) -> [String: Any] {
        var dealtWith: [String] = []
        var skipped: [String] = []
        LiveWorkoutController.change { model in
            switch message.command {
            case .weightUp: model.weightUp()
            case .weightDown: model.weightDown()
            case .repsUp: model.repsUp()
            case .repsDown: model.repsDown()
            case .log:
                for set in message.sets {
                    let receipt = model.receive(set)
                    if receipt != .later { dealtWith.append(set.id) }
                    if receipt == .skipped { skipped.append(set.id) }
                }
            case .addRest: model.addRest(15)
            case .skipRest: model.skipRest()
            case .start: model.startFromWatch(message.plan)
            case .undo: model.undoFromWatch(message.undo)
            case .drop: model.dropFromWatch(message.drop)
            case .leaveDrop: if model.dropMode { model.leaveDrop() }
            case .pick: model.pickFromWatch(message.exercise)
            // Nothing to change, but a new day may have started since the app last ran.
            case .refresh, nil: break
            }
        }
        let state = state
        // The sets just sent are always named, also one from so long ago that it is no longer among the last ones: the
        // watch would keep it for good.
        let recent = done
        var payload = state.payload(done: recent + dealtWith.filter { !recent.contains($0) })
        // The saved context follows too: it is what the watch app draws first the next time it opens, and how it hears
        // of a set that reached the phone after it closed.
        if state != lastSent || !message.sets.isEmpty {
            lastSent = (try? WCSession.default.updateApplicationContext(payload)) == nil ? nil : state
        }
        payload[WatchKeys.skipped] = skipped
        return payload
    }

    /// The Live Activity and the widgets, once the watch has its answer.
    private func follow(_ message: WatchMessage) async {
        await LiveWorkoutController.shared.sync()
        if [.log, .start, .undo, .drop, .pick].contains(message.command) { LiveWorkoutController.publishWidgets() }
    }

    private var done: [String] { model?.watchLedger.recent ?? [] }
}

/// A message from the watch, read on the thread it came in on.
private struct WatchMessage: Sendable {
    let command: WatchCommand?
    let sets: [WatchSet]
    /// With `start`: `WatchPlan.ticket` of the workout tapped.
    let plan: String?
    /// With `undo`: `WatchState.undo` of the set tapped away.
    let undo: String?
    /// With `drop`: `WatchState.dropFrom` as it was on the watch.
    let drop: String?
    /// With `pick`: the exercise tapped.
    let exercise: String?

    init(_ message: [String: Any]) {
        command = (message[WatchKeys.command] as? String).flatMap(WatchCommand.init(rawValue:))
        sets = WatchOutbox.decoded(message[WatchKeys.sets])
        plan = message[WatchKeys.plan] as? String
        undo = message[WatchKeys.undo] as? String
        drop = message[WatchKeys.drop] as? String
        exercise = message[WatchKeys.exercise] as? String
    }
}

extension WatchLink: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState,
                             error: Error?) {
        Task { @MainActor in self.push(force: true) }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    /// The watch was switched for another one: start again so the new one gets the state.
    nonisolated func sessionDidDeactivate(_ session: WCSession) { session.activate() }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        Task { @MainActor in self.push(force: true) }
    }

    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in self.push(force: true) }
    }

    /// A tap on the watch. The reply carries the state after it, so the watch redraws without waiting for a push.
    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any],
                             replyHandler: @escaping ([String: Any]) -> Void) {
        let message = WatchMessage(message)
        Task { @MainActor in
            replyHandler(self.take(message))
            await self.follow(message)
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        arrived(WatchMessage(message))
    }

    /// The second way a kept set gets here: watchOS holds it and delivers it when it can, also with the watch app
    /// closed.
    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        arrived(WatchMessage(userInfo))
    }

    private nonisolated func arrived(_ message: WatchMessage) {
        Task { @MainActor in
            _ = self.take(message)
            self.push(force: true)
            await self.follow(message)
        }
    }
}

private extension Optional where Wrapped == Weight {
    /// "Red": a band's color alone.
    var bandColor: String? {
        if case let .band(band)? = self { return band.color?.title }
        return nil
    }
}

extension AppModel {
    /// The same ticket always gives the same bytes, so a state that didn't change isn't sent again.
    private static let ticketEncoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return encoder
    }()

    /// What the watch shows for the model as it is now.
    var watchState: WatchState {
        guard today.started, !workoutFinished, let current else { return .idle(watchPlan) }
        let shown = displaySet(draft)
        let end = restEnds.flatMap { $0.timeIntervalSinceNow > 0 ? $0 : nil }
        let unit: String
        switch shown.weight {
        case .number: unit = shown.pair ? "\(liftUnit) each" : liftUnit
        // No weight yet on a lift that needs one: the unit still shows under the dash, so the tile reads as a
        // weight to fill in, not as an empty box.
        case nil: unit = needsWeight ? (showsBand ? "band" : liftUnit) : ""
        case .max: unit = ""
        // The color large, the thickness under it.
        case let .band(band): unit = band.color == nil ? "band" : band.thickness?.rawValue ?? "band"
        }
        let inSuperset = !warmupMode && superset(of: current).count >= 2
        return WatchState(
            active: true,
            exercise: current,
            setNumber: dropMode ? currentSets.count : currentSets.count + 1,
            targetSets: target,
            // No weight yet on a lift that needs one: a dash, like the phone's tile (never "BW").
            weight: needsWeight ? "\u{2013}" : shown.weight.bandColor ?? Format.weight(shown.weight),
            unit: unit,
            reps: draft.measure?.face.value ?? draft.countText,
            failure: draft.failure,
            restEnd: prefs.restTimer ? end : nil,
            restTotal: end == nil ? 0 : restTotal,
            needsWeight: needsWeight,
            cardio: cardioSpec(current) != nil,
            warmup: warmupMode ? (warmupEditing ?? currentWarmups.count) + 1 : nil,
            layout: prefs.watchLayout,
            ticket: watchTicket.flatMap { try? Self.ticketEncoder.encode($0) },
            // On to the superset's next exercise: the rest comes when the round is over.
            restAfter: inSuperset && pageAfterLog() == true ? nil : restAfterSet,
            movesOn: inSuperset,
            othersLeft: othersLeft,
            upNext: currentDone && !warmupMode && !dropMode ? workoutNextName : nil,
            undo: prefs.restTimer && end != nil ? lastLogged?.id : nil,
            headsUp: prefs.restHeadsUp,
            day: today.day ?? "Workout",
            exercises: watchExercises,
            timeUnit: draft.measure?.face.unit,
            drop: dropNumber,
            dropFrom: dropToken)
    }

    /// Today's lifts as the workout lists them. Not cardio, which the watch can't log.
    private var watchExercises: [WatchExercise] {
        let missed = notDoneToday
        return workoutSteps.filter { cardioSpec($0.name) == nil }.map { step in
            WatchExercise(name: properName(step.name), left: max(0, targetCount(step.name) - step.sets),
                          notDone: missed[key(step.name)] != nil)
        }
    }

    /// Another exercise tapped on the watch: the phone goes to it too. Only one that is still in today's workout.
    func pickFromWatch(_ name: String?) {
        guard sessionActive, let name, current.map(key) != key(name),
              let step = workoutSteps.first(where: { key($0.name) == key(name) }), cardioSpec(step.name) == nil else { return }
        select(step.name)
    }

    /// What the watch shows while no workout is open: today's workout to start, or a rest day and what comes tomorrow.
    /// Nil before the app is set up, or while the log can't be read.
    var watchPlan: WatchPlan? {
        guard prefs.setupDone, logProblem == nil else { return nil }
        let date = WatchPlan.dayKey(todayDate.date())
        let days = WidgetPublisher.shared.comingDays
        if today.started {
            guard workoutFinished else { return nil }
            return WatchPlan(kind: .done, date: date, name: today.day ?? "Workout",
                             exercises: today.exercises.filter { !$0.sets.isEmpty }.count, tomorrow: tomorrowName,
                             sets: today.setCount > 0 ? today.setCount : nil, days: days)
        }
        if todayRest {
            return WatchPlan(kind: .rest, date: date, name: tripToday == nil ? "" : WatchPlan.away, tomorrow: tomorrowName, days: days)
        }
        guard let day = selectedChoice else { return nil }
        let items = plan(for: day)
        // Logged once it is over, on the iPhone: neither starts a workout.
        if isActivityDay(day.name), items.isEmpty { return WatchPlan(kind: .activity, date: date, name: day.name, days: days) }
        return WatchPlan(kind: .workout, date: date, name: day.name, exercises: items.count, first: items.first?.name,
                         firstSet: items.first.flatMap { item in
                             item.set.map { Format.short(scale(for: item.name).set($0)) }
                         },
                         names: items.isEmpty ? nil : shortList(items.map { properName($0.name) }, limit: 28), days: days)
    }

    private var tomorrowName: String? {
        let day = todayDate.adding(days: 1)
        if plans.plan(on: day)?.isAway == true { return WatchPlan.away }
        return (plans.plan(on: day)?.dayName ?? suggestedDayTypes(through: day)[day]).map { isRestDay($0) ? WatchPlan.restDay : $0 }
    }

    /// Start on the watch, as Start on Today does. Only the workout the watch was showing: the day may have moved on, or
    /// another one been picked here, since.
    func startFromWatch(_ ticket: String?) {
        guard !today.started, let day = selectedChoice, let shown = watchPlan, shown.kind == .workout,
              shown.ticket == ticket else { return }
        begin(day.name)
    }
}
