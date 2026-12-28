import DossierLink
import Foundation
import UserNotifications
import WatchConnectivity
import WatchKit
import WidgetKit

/// The watch side of the link to the phone. Holds the latest `WatchState` the phone sent and sends taps back. A set
/// logged here is kept (`WatchOutbox`) and sent again until the phone says it is in the log.
@MainActor
final class PhoneLink: NSObject, ObservableObject {
    static let shared = PhoneLink()

    /// What the screens draw: the phone's last state, moved on by the sets it has not confirmed yet.
    @Published private(set) var state: WatchState = .idle
    /// The phone answered the last tap or push. False shows "Open Dossier on your iPhone".
    @Published private(set) var reachable = true
    /// A Log set tap is on its way to the phone for the first time. The button waits, so a double tap is one set.
    @Published private(set) var logging = false
    /// Start was tapped and the phone has not answered yet.
    @Published private(set) var starting = false
    /// Today's exercises are on screen, to go to another one.
    @Published private(set) var picking = false
    /// Drop set was tapped and the phone has not answered yet.
    @Published private(set) var dropping = false
    /// The one tapped there, until the phone answers.
    @Published private(set) var picked: String?
    /// Sets kept on the watch until the phone has them, apart from the one on its way.
    @Published private(set) var waiting = 0
    /// The state as the phone sent it.
    private var phone: WatchState = .idle
    /// When the phone made `phone` (seconds since 1970).
    private var stamp = 0.0
    private var outbox = WatchOutbox()
    /// The set `logging` is about.
    private var leaving: String?
    private var retry: Task<Void, Never>?
    /// Counts the − and + taps, and the last one not answered yet: until then the numbers on screen are not final.
    private var steps = 0
    private var unanswered: Int?
    private var restTapped = Date.distantPast
    /// A workout state older than this is from another day, not from the workout going on now.
    private static let tooOld: TimeInterval = 8 * 3600
    private static let file = URL.applicationSupportDirectory.appending(path: "sets for the iPhone.json")

    func start() {
        #if DEBUG
        // Simulator screenshots (tools/WatchQA): WATCH_QA names a made-up state to draw, with no phone attached.
        if let name = ProcessInfo.processInfo.environment["WATCH_QA"] {
            state = .sample(name)
            reachable = !name.contains("nophone")
            waiting = name.contains("waiting") ? 1 : 0
            starting = name.contains("starting")
            picking = name.contains("list")
            if name.contains("moves") {
                // Films: what changes on this screen by itself or with a tap.
                Task {
                    try? await Task.sleep(for: .seconds(5))
                    if name.contains("away") { reachable = false } else if name.contains("off") { state = .sample("off") } else { starting = true }
                    try? await Task.sleep(for: .seconds(1.5))
                    reachable = true
                    if name.contains("start") { state = .sample("one"); starting = false } else { state = .sample("push") }
                }
            }
            return
        }
        #endif
        if let saved = try? JSONDecoder().decode(WatchOutbox.self, from: Data(contentsOf: Self.file)) { outbox = saved }
        redraw()
        UNUserNotificationCenter.current().delegate = self
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        session.delegate = self
        session.activate()
    }

    func send(_ command: WatchCommand) {
        switch command {
        case .log:
            log()
            return
        case .start:
            startWorkout()
            return
        case .addRest, .skipRest:
            // The rest after a kept set runs here alone: the phone has not heard of it.
            if outbox.changeRest(phone, by: command == .addRest ? 15 : nil) {
                save()
                redraw()
                return
            }
        default: break
        }
        let session = WCSession.default
        guard session.activationState == .activated, session.isReachable else {
            if session.activationState == .activated { reachable = false }
            return
        }
        var step: Int?
        if [.weightUp, .weightDown, .repsUp, .repsDown].contains(command) {
            steps += 1
            step = steps
            unanswered = steps
        }
        var message = [WatchKeys.command: command.rawValue]
        if command == .undo { message[WatchKeys.undo] = state.undo }
        session.sendMessage(message, replyHandler: { reply in
            let answer = PhoneAnswer(reply)
            Task { @MainActor in
                if step == self.unanswered { self.unanswered = nil }
                self.reachable = true
                self.take(answer)
            }
        }, errorHandler: { _ in
            Task { @MainActor in
                if step == self.unanswered { self.unanswered = nil }
                self.reachable = WCSession.default.isReachable
            }
        })
    }

    /// Starts the workout on screen. The phone keeps the log, so without it there is nothing to start.
    private func startWorkout() {
        guard !starting, let plan = state.plan, plan.kind == .workout else { return }
        let session = WCSession.default
        guard session.activationState == .activated, session.isReachable else {
            if session.activationState == .activated { reachable = false }
            WKInterfaceDevice.current().play(.failure)
            return
        }
        starting = true
        session.sendMessage([WatchKeys.command: WatchCommand.start.rawValue, WatchKeys.plan: plan.ticket], replyHandler: { reply in
            let answer = PhoneAnswer(reply)
            Task { @MainActor in
                self.reachable = true
                self.take(answer)
                // Not started: the screen shows what the day holds now.
                WKInterfaceDevice.current().play(self.state.active ? .start : .failure)
                self.starting = false
            }
        }, errorHandler: { _ in
            Task { @MainActor in
                self.reachable = WCSession.default.isReachable
                self.starting = false
                WKInterfaceDevice.current().play(.failure)
            }
        })
    }

    // MARK: Another exercise

    /// The phone goes to the exercise too, so not without it, nor before it has every set logged here.
    func openList() {
        guard !picking, !logging, state.opensList else { return }
        guard reachable, waiting == 0 else {
            WKInterfaceDevice.current().play(.failure)
            return
        }
        WKInterfaceDevice.current().play(.click)
        picking = true
    }

    func closeList() {
        guard picking, picked == nil else { return }
        WKInterfaceDevice.current().play(.click)
        picking = false
    }

    func pick(_ name: String) {
        guard picking, picked == nil else { return }
        // The one already on screen: back to it.
        guard name != state.exercise else { return closeList() }
        let session = WCSession.default
        guard session.activationState == .activated, session.isReachable else {
            if session.activationState == .activated { reachable = false }
            WKInterfaceDevice.current().play(.failure)
            return
        }
        WKInterfaceDevice.current().play(.click)
        picked = name
        session.sendMessage([WatchKeys.command: WatchCommand.pick.rawValue, WatchKeys.exercise: name], replyHandler: { reply in
            let answer = PhoneAnswer(reply)
            Task { @MainActor in
                self.reachable = true
                self.picked = nil
                self.take(answer)
                // Not in the workout any more: the list shows what is.
                if self.state.exercise == name { self.picking = false } else { WKInterfaceDevice.current().play(.failure) }
            }
        }, errorHandler: { _ in
            Task { @MainActor in
                self.reachable = WCSession.default.isReachable
                self.picked = nil
                WKInterfaceDevice.current().play(.failure)
            }
        })
    }

    // MARK: Drop set

    /// A drop of the set logged last: the phone works out its numbers and stops the rest, so not without it.
    func dropSet() {
        guard !dropping, !logging, waiting == 0, let from = state.dropFrom else { return }
        let session = WCSession.default
        guard session.activationState == .activated, session.isReachable else {
            if session.activationState == .activated { reachable = false }
            WKInterfaceDevice.current().play(.failure)
            return
        }
        dropping = true
        session.sendMessage([WatchKeys.command: WatchCommand.drop.rawValue, WatchKeys.drop: from], replyHandler: { reply in
            let answer = PhoneAnswer(reply)
            Task { @MainActor in
                self.reachable = true
                self.dropping = false
                self.take(answer)
                // Another set was logged, or this one changed, on the phone meanwhile.
                if self.state.drop != nil { self.picking = false } else { WKInterfaceDevice.current().play(.failure) }
            }
        }, errorHandler: { _ in
            Task { @MainActor in
                self.reachable = WCSession.default.isReachable
                self.dropping = false
                WKInterfaceDevice.current().play(.failure)
            }
        })
    }

    // MARK: Log set

    /// Keeps the set on screen first, then sends it: from here on it can't be lost.
    private func log() {
        guard !logging, state.active, !state.held, !state.needsWeight, !state.cardio else { return }
        let set = outbox.add(state, settled: unanswered == nil)
        save()
        leaving = set.id
        let session = WCSession.default
        guard session.activationState == .activated, session.isReachable else {
            if session.activationState == .activated { reachable = false }
            keep(set.id)
            return
        }
        logging = true
        redraw()
        sendSets()
        // Never stuck waiting: with no answer the watch goes on with the set kept here.
        Task {
            try? await Task.sleep(for: .seconds(5))
            self.keep(set.id)
        }
    }

    /// The phone did not answer for this set. It is safe on the watch, so the wrist says done and the rest starts.
    private func keep(_ id: String) {
        guard leaving == id else { return }
        logging = false
        leaving = nil
        WKInterfaceDevice.current().play(.success)
        redraw()
        queue()
        tryAgain()
    }

    /// Sends every kept set, oldest first. Sending one the phone already has is harmless: it knows them by id.
    private func sendSets() {
        let session = WCSession.default
        guard !outbox.isEmpty, session.activationState == .activated, session.isReachable else { return }
        let ids = outbox.sets.map(\.id)
        session.sendMessage([WatchKeys.command: WatchCommand.log.rawValue, WatchKeys.sets: outbox.encoded()],
                            replyHandler: { reply in
            let answer = PhoneAnswer(reply)
            Task { @MainActor in
                self.reachable = true
                self.take(answer)
                // Answered, but not saved: the iPhone can't open its files until it is unlocked for the first time.
                if let leaving = self.leaving, ids.contains(leaving) { self.keep(leaving) }
            }
        }, errorHandler: { _ in
            Task { @MainActor in
                self.reachable = WCSession.default.isReachable
                if let leaving = self.leaving, ids.contains(leaving) { self.keep(leaving) }
            }
        })
    }

    /// Hands the kept sets to watchOS as well, which delivers them when it can, also with this app closed.
    private func queue() {
        let session = WCSession.default
        guard session.activationState == .activated else { return }
        let queued = Set(session.outstandingUserInfoTransfers.compactMap { $0.userInfo[WatchKeys.id] as? String })
        for set in outbox.sets where set.id != leaving && !queued.contains(set.id) && !handedOver.contains(set.id) {
            handedOver.insert(set.id)
            var one = WatchOutbox()
            one.add(set)
            session.transferUserInfo([WatchKeys.command: WatchCommand.log.rawValue, WatchKeys.sets: one.encoded(),
                                      WatchKeys.id: set.id])
        }
    }
    private var handedOver: Set<String> = []

    /// Sends the kept sets again and again, further apart each time, for as long as the app runs and one is here.
    private func tryAgain() {
        retry?.cancel()
        retry = Task {
            var attempt = 0
            while !Task.isCancelled, !self.outbox.isEmpty {
                try? await Task.sleep(for: .seconds(watchRetryDelay(attempt)))
                guard !Task.isCancelled else { return }
                attempt += 1
                self.sendSets()
            }
        }
    }

    /// The phone may be back: the kept sets go first, then the question where things are.
    private func askAgain() {
        if !outbox.isEmpty {
            sendSets()
            queue()
            tryAgain()
        }
        send(.refresh)
    }

    private func save() {
        try? FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
        try? JSONEncoder().encode(outbox).write(to: Self.file, options: .atomic)
    }

    private func redraw() {
        let shown = outbox.shown(phone, leaving: leaving)
        if state != shown { state = shown }
        let kept = outbox.sets.filter { $0.id != leaving }.count
        if waiting != kept { waiting = kept }
        // The workout was finished, or left with one exercise.
        if picking, !shown.opensList { picking = false }
        face()
    }

    // MARK: Watch face

    private var faceState: WatchState?
    private var faceReload: Task<Void, Never>?

    /// Hands the state to the widget on the watch face. A held or often tapped button is one redraw, once it is over.
    private func face() {
        var now = state
        now.ticket = nil
        now.undo = nil
        now.dropFrom = nil
        now.exercises = nil
        guard stamp > 0, now != faceState else { return }
        faceState = now
        WatchFace.save(now, made: Date(timeIntervalSince1970: stamp))
        faceReload?.cancel()
        faceReload = Task {
            try? await Task.sleep(for: .milliseconds(600))
            if !Task.isCancelled { WidgetCenter.shared.reloadAllTimelines() }
        }
    }

    /// watchOS woke the app for something from the phone: stays until it is in, and the face has it.
    func takeInBackground() async {
        for _ in 0..<40 {
            try? await Task.sleep(for: .milliseconds(250))
            let session = WCSession.default
            if session.activationState == .activated, !session.hasContentPending { break }
        }
        // What came in last is handed over on the main thread after the session is empty.
        try? await Task.sleep(for: .milliseconds(200))
        await faceReload?.value
    }

    /// Ten seconds to go: a light one.
    func tapRestEnding() { WKInterfaceDevice.current().play(.click) }

    /// The rest is over: one tap on the wrist, whichever of the app's own timer and the iPhone's notification is first.
    func tapRestOver() {
        guard Date().timeIntervalSince(restTapped) > 5 else { return }
        restTapped = Date()
        WKInterfaceDevice.current().play(.notification)
    }

    /// The app came on screen: drop a workout left from another day, and ask the phone for now.
    func woke() {
        if phone.active, stamp > 0, Date().timeIntervalSince1970 - stamp > Self.tooOld {
            phone = .idle
            redraw()
        }
        // Not in reach yet (the link takes a moment to come up): sessionReachabilityDidChange asks instead.
        let session = WCSession.default
        if session.activationState == .activated, session.isReachable { askAgain() }
    }

    /// Something came from the phone: which sets it has, then where things are.
    fileprivate func take(_ answer: PhoneAnswer) {
        if let leaving, answer.done.contains(leaving) {
            // The wrist says what happened. A set the phone already had is no new set: look at the screen.
            WKInterfaceDevice.current().play(answer.skipped.contains(leaving) ? .failure : .success)
            self.leaving = nil
            logging = false
        }
        if outbox.confirm(answer.done) {
            save()
            for transfer in WCSession.default.outstandingUserInfoTransfers
            where (transfer.userInfo[WatchKeys.id] as? String).map(answer.done.contains) == true { transfer.cancel() }
        }
        if let state = answer.state {
            let made = answer.stamp ?? Date().timeIntervalSince1970
            // The saved context can arrive after a message sent later. More than a minute older means the phone's clock
            // was set back, so that one counts.
            if made >= stamp || stamp - made >= 60 {
                stamp = made
                phone = state.active && Date().timeIntervalSince1970 - made > Self.tooOld ? .idle : state
            }
        }
        redraw()
    }
}

/// What the phone sent, read on the thread it came in on.
private struct PhoneAnswer: Sendable {
    let state: WatchState?
    let stamp: Double?
    let done: [String]
    let skipped: [String]

    init(_ message: [String: Any]) {
        state = WatchState.decoded(message[WatchKeys.state])
        stamp = message[WatchKeys.stamp] as? Double
        done = message[WatchKeys.done] as? [String] ?? []
        skipped = message[WatchKeys.skipped] as? [String] ?? []
    }
}

/// With the wrist down, this app stays the frontmost one for two minutes, longer than most rests, and watchOS hands it
/// the iPhone's rest notification instead of showing it. With nobody listening the end of a rest was silent.
extension PhoneLink: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        Task { @MainActor in self.tapRestOver() }
        completionHandler([])
    }
}

extension PhoneLink: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState,
                             error: Error?) {
        let saved = PhoneAnswer(session.receivedApplicationContext)
        let reachable = session.isReachable
        Task { @MainActor in
            self.take(saved)
            self.reachable = reachable
            // The context can be old if the phone changed while the watch app was closed: ask for now.
            self.askAgain()
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        let answer = PhoneAnswer(applicationContext)
        Task { @MainActor in self.take(answer) }
    }

    /// Sent for the watch face while this app was closed.
    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        let answer = PhoneAnswer(userInfo)
        Task { @MainActor in self.take(answer) }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        let answer = PhoneAnswer(message)
        Task { @MainActor in
            self.reachable = true
            self.take(answer)
        }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        let reachable = session.isReachable
        Task { @MainActor in
            self.reachable = reachable
            if reachable { self.askAgain() }
        }
    }
}

#if DEBUG
private extension WatchState {
    /// Made-up states for simulator screenshots, comma separated: "both,long", "rest", "idle".
    static func sample(_ name: String) -> WatchState {
        var s = WatchState(active: true, exercise: "Bench Press", setNumber: 3, targetSets: 4, weight: "185",
                           unit: "lb", reps: "8", failure: false, restEnd: nil, restTotal: 0, needsWeight: false,
                           cardio: false, day: "Push", exercises: [
                               WatchExercise(name: "Bench Press", left: 2), WatchExercise(name: "Incline Dumbbell Press", left: 0),
                               WatchExercise(name: "Single Arm Cable Lateral Raises", left: 3),
                               WatchExercise(name: "Triceps Pushdown", left: 1), WatchExercise(name: "Dips", left: 3, notDone: true)])
        for part in name.split(separator: ",") {
            switch part {
            case "idle": s = .idle
            case "push", "activity", "off", "done":
                let long = name.contains("long"), part = name.contains("moves") ? "push" : part
                s = .idle(WatchPlan(
                    kind: part == "push" ? .workout : part == "activity" ? .activity : part == "off" ? .rest : .done,
                    date: WatchPlan.dayKey(.now), name: part == "activity" ? "Pilates" : long ? "Shoulders and Arms" : "Push",
                    exercises: 5, first: long ? "Single Arm Cable Lateral Raises" : "Bench Press",
                    firstSet: long ? "112.5s \u{00D7} 12" : "205 \u{00D7} 5", tomorrow: long ? "Lower Body Strength" : "Pull"))
            case "both": s.layout = WatchLayout.both
            case "rest":
                s.restEnd = Date().addingTimeInterval(75)
                s.restTotal = 90
                s.undo = "sample"
                s.dropFrom = "sample"
            case "drop":
                s.setNumber = 2
                s.drop = 1
                s.weight = "145"
                s.reps = "6"
            case "long" where s.active:
                s.exercise = "Single Arm Cable Lateral Raises"
                s.weight = "112.5"
                s.unit = "lb each"
                s.reps = "12"
                s.setNumber = 10
                s.targetSets = 12
            case "noweight":
                s.weight = "\u{2013}"
                s.unit = "lb"
                s.needsWeight = true
            case "failure": s.failure = true
            case "held": s.held = true
            case "next": s.upNext = "Incline Dumbbell Press"
            case "half": s.reps = "8.5"
            case "warmup":
                s.warmup = 2
                s.weight = "135"
                s.reps = "5"
            case "max":
                s.weight = "Max"
                s.unit = ""
            case "cardio":
                s.cardio = true
                s.exercise = "Treadmill walk"
            default: break
            }
        }
        return s
    }
}
#endif
