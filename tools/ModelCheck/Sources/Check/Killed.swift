@testable import DossierCore
import DossierStore
import Foundation
@testable import Model

/// Logs sets one after the other. Says after each how many there are and when, and now and then saves as on leaving the
/// app, which it also says.
@MainActor func logWithoutPause() {
    let m = opened()
    Disk.waits = false
    if !m.sessionActive { m.today.started ? m.startSession("Push") : m.start("Push") }
    func say(_ what: String) {
        let line = "\(what) \(sets(m.persistedText)) \(Date().timeIntervalSince1970)\n"
        FileHandle.standardOutput.write(Data(line.utf8))
    }
    for n in 1... {
        m.draft = SetInput(weight: .number(Double(n % 50) * 5 + 5), reps: 5)
        m.logDraft()
        say("logged")
        if n % 9 == 0, m.saveNow() { say("saved") }
        if n % 5 == 0, let step = m.workoutSteps.dropFirst(n % 4).first { m.select(step.name) }
    }
}

@MainActor func killed(times: Int) {
    let files = try! LogLocation.documents()
    var latest = 0.0
    for time in 1...times {
        let start = ((try? files.load(logFileName)) ?? nil) ?? "", had = sets(start)
        let (p, out) = launch(["log"], home: home)
        Thread.sleep(forTimeInterval: 0.35 + Double.random(in: 0...0.5))
        kill(p.processIdentifier, SIGKILL)
        let death = Date().timeIntervalSince1970
        let said = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            .split(separator: "\n").map { $0.split(separator: " ") }.filter { $0.count == 3 }
        p.waitUntilExit()
        guard case .text(let log) = LogFile.read(files.url(for: logFileName)) else { fail("kill \(time): the log is damaged") }
        let has = sets(log)
        let saved = said.last { $0[0] == "saved" }.flatMap { Int($0[1]) } ?? had
        guard has >= saved else { fail("kill \(time): \(has) sets in the file, \(saved) said to be saved") }
        // The first set said to be logged that isn't there: how long ago was that?
        if let lost = said.first(where: { Int($0[1])! > has }) { latest = max(latest, death - Double(lost[2])!) }
        guard latest < 0.1 else { fail("kill \(time): a set logged \(latest) s before is missing") }
        // Nothing else of the log changed.
        guard sets(log) >= had, log.hasPrefix(String(start.prefix(start.count / 2))) else { fail("kill \(time): the log lost what it had") }
    }
    print(String(format: "ok: killed %d times, nothing older than %.0f ms missing", times, latest * 1000))
}
