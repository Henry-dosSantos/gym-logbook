import DossierCore
import Foundation
import UIKit
import WatchConnectivity

/// TEMPORARY, never merged: thousands of random actions on the app's own model, half of them as Watch taps, checking
/// after each that no earlier workout changed and that the text reads back as what is on screen.
@MainActor
enum QAMonkey {
    private static var out: FileHandle?

    static func say(_ s: String) {
        if out == nil {
            let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("monkey.txt")
            FileManager.default.createFile(atPath: url.path, contents: nil)
            out = try? FileHandle(forWritingTo: url)
        }
        try? out?.write(contentsOf: Data((s + "\n").utf8))
    }

    static func start(_ model: AppModel) {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-qaMonkey"), args.count > i + 2 else { return }
        let mode = args[i + 1], seed = UInt64(args[i + 2]) ?? 1
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(4))
            if mode == "rest" { await rest(model) } else { await run(model, seed: seed, steps: Int(mode) ?? 1000) }
        }
    }

    /// A 90 second rest that outlasts the background time iOS gives, as after a Watch tap with the app closed.
    static func rest(_ model: AppModel) async {
        model.setRestSeconds(90)
        model.begin("Push")
        if let name = model.liveOrder.first(where: { cardioSpec($0) == nil }) { model.select(name) }
        model.draft.weight = .number(100)
        let logged = await watch(.log, model)
        say("REST started, logged \(logged), background time \(UIApplication.shared.backgroundTimeRemaining > 9999 ? "unlimited" : "limited")")
        for _ in 0..<150 {
            try? await Task.sleep(for: .seconds(1))
            let left = UIApplication.shared.backgroundTimeRemaining
            say("tick state \(UIApplication.shared.applicationState.rawValue) left \(left > 9999 ? -1 : Int(left)) rest \(model.restRemaining)")
        }
        say("REST done")
    }

    static func watch(_ command: WatchCommand, _ model: AppModel, token: String? = nil) async -> Bool {
        await withCheckedContinuation { (c: CheckedContinuation<Bool, Never>) in
            var message: [String: Any] = [WatchKeys.command: command.rawValue]
            if command == .log { message[WatchKeys.token] = token ?? model.watchState.token }
            WatchLink.shared.session(WCSession.default, didReceiveMessage: message) { reply in
                c.resume(returning: reply[WatchKeys.logged] as? Bool ?? false)
            }
        }
    }

    static func run(_ model: AppModel, seed: UInt64, steps: Int) async {
        var x = seed &* 0x9E37_79B9_7F4A_7C15 | 1
        func r(_ n: Int) -> Int {
            x ^= x << 13; x ^= x >> 7; x ^= x << 17
            return Int(x % UInt64(max(1, n)))
        }
        let names = ["21s", "Bench", "Max", "Push", "Row [cable] - slow", "12/22", "Curl (warm-up)", "RDLs", "\u{1F4AA} Press", "Treadmill walk", "Dips/Chins", "Squats"]
        model.setRestSeconds(2)
        /// Every workout before today's, as written.
        func older() -> String {
            guard let entry = todayEntry(model.doc, model.now) else { return model.text.trimmingCharacters(in: .whitespacesAndNewlines) }
            return String(decoding: Array(model.text.utf16.prefix(entry.dateLine.from)), as: UTF16.self).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let base = older()
        var problems = 0, logs = 0
        var deleted: DeletedExercise?
        for step in 0..<steps {
            let before = model.today.setCount
            var did = ""
            let list = model.liveOrder
            let any = list.isEmpty ? "Bench" : list[r(list.count)]
            switch r(30) {
            case 0: did = "begin"; if !model.today.started { model.begin(names[r(names.count)]) }
            case 1: did = "begin2"; if r(6) == 0 { model.begin(names[r(names.count)], newSession: true) }
            case 2, 3, 4, 5:
                did = "watch log"
                let token = model.watchState.token
                if await watch(.log, model, token: token) {
                    logs += 1
                    // The same tap arriving twice never logs twice.
                    let count = model.today.setCount
                    if r(3) == 0, model.watchState.token != token, await watch(.log, model, token: token), model.today.setCount != count {
                        problems += 1; say("PROBLEM \(step): a repeated Watch tap logged again")
                    }
                }
            case 6, 7: did = "phone log"; if !model.needsWeight { model.logDraft() }
            case 8: did = "watch up"; _ = await watch(r(2) == 0 ? .weightUp : .repsUp, model)
            case 9: did = "watch down"; _ = await watch(r(2) == 0 ? .weightDown : .repsDown, model)
            case 10: did = "watch rest"; _ = await watch(r(2) == 0 ? .addRest : .skipRest, model)
            case 11: did = "select"; model.select(any)
            case 12: did = "new exercise"; if model.today.started { model.select(cleanExerciseName(names[r(names.count)])) }
            case 13: did = "weight"; model.draft.weight = [Weight.number(Double(r(400)) / 2 + 2.5), .number(100), .max][r(3)]
            case 14: did = "undo"; model.undo()
            case 15: did = "edit set"; if before > 0, !model.currentSets.isEmpty { model.editSet(at: r(model.currentSets.count), to: r(4) == 0 ? nil : SetInput(weight: .number(55), reps: 1 + r(20))) }
            case 16: did = "warm-up mode"; model.setWarmupMode(r(2) == 0)
            case 17: did = "delete exercise"; deleted = model.deleteExerciseForUndo(any)
            case 18: did = "undo delete"; if let d = deleted { model.undoDeleteExercise(d) }
            case 19: did = "note"; model.setExerciseNote(any, ["", "warm-up", "felt 3/10", "slow - 2/3 (pause)"][r(4)])
            case 20: did = "workout note"; model.saveNote(["", "12/22", "Good\nday", "Bench-100-5/"][r(4)])
            case 21: did = "rename workout"; if model.today.started { model.rename(names[r(names.count)]) }
            case 22: did = "next"; if r(2) == 0 { model.goNext() } else { model.goPrevious() }
            case 23: did = "ramp"; _ = model.fillRamp()
            case 24: did = "delete warm-up"; if !model.currentWarmups.isEmpty { model.deleteWarmup(r(model.currentWarmups.count)) }
            case 25: did = "superset"; if list.count > 1, r(2) == 0 { model.joinSuperset(any, onto: list[r(list.count)]) } else { model.undoSuperset() }
            case 26: did = "finish"; if r(4) == 0, model.sessionActive { _ = model.finish() }
            case 27: did = "resume"; model.resume()
            case 28: did = "wake"; model.wake()
            default: did = "move"; model.moveStep(any, to: r(6))
            }
            if !older().hasPrefix(base) { problems += 1; say("PROBLEM \(step): \(did) changed an earlier workout"); break }
            // What is on screen is what the text says.
            let read = todayState(parseDoc(model.text), model.settings, model.now)
            if read.setCount != model.today.setCount {
                problems += 1; say("PROBLEM \(step): \(did): \(model.today.setCount) sets on screen, \(read.setCount) in the text")
            }
            if problems > 8 { break }
            if step % 20 == 0 { try? await Task.sleep(for: .milliseconds(60)) }
            if step % 200 == 0 { say("step \(step) sets \(model.today.setCount) state \(UIApplication.shared.applicationState.rawValue)") }
        }
        model.saveNow()
        try? await Task.sleep(for: .seconds(2))
        if let url = model.logURL, let saved = try? String(contentsOf: url, encoding: .utf8), saved != model.persistedText {
            problems += 1; say("PROBLEM: the saved file is not what is on screen")
        }
        say("MONKEY done seed \(seed), \(logs) Watch logs, \(problems) problems")
    }
}
