import XCTest
import DossierStore

final class FileWriterTests: XCTestCase {
    /// What was written, in order, from the writer's thread.
    private final class Seen: @unchecked Sendable {
        private let lock = NSLock()
        private var all: [String] = []
        func add(_ s: String) { lock.lock(); all.append(s); lock.unlock() }
        var list: [String] { lock.lock(); defer { lock.unlock() }; return all }
    }

    private struct Full: Error {}

    /// Holds the writer until `open`, so what waits behind it is known.
    private func held(_ writer: FileWriter) -> DispatchSemaphore {
        let gate = DispatchSemaphore(value: 0)
        writer.write("gate") { gate.wait() }
        return gate
    }

    func testTheCallerNeverWaitsForTheDisk() {
        let writer = FileWriter(), seen = Seen()
        let gate = held(writer)
        writer.write("log") { seen.add("log") }
        XCTAssertEqual(seen.list, [], "handed over while the disk is busy")
        gate.signal()
        writer.finish()
        XCTAssertEqual(seen.list, ["log"])
    }

    func testKeepsTheOrderAndDoesOnlyTheNewestOfAFile() {
        let writer = FileWriter(), seen = Seen(), told = Seen()
        let gate = held(writer)
        writer.write("copy of the day") { seen.add("copy") }
        writer.write("log", { seen.add("log 1") }, done: { _ in told.add("log 1") })
        writer.write("prefs") { seen.add("prefs") }
        writer.write("log", { seen.add("log 2") }, done: { _ in told.add("log 2") })
        gate.signal()
        writer.finish()
        XCTAssertEqual(seen.list, ["copy", "prefs", "log 2"])
        XCTAssertEqual(told.list, ["log 2"])
    }

    func testWriteNowComesAfterWhatWaitsAndInPlaceOfItsOwnOlderWrites() throws {
        let writer = FileWriter(), seen = Seen()
        for _ in 0..<50 { writer.write("prefs") { usleep(100); seen.add("prefs") } }
        writer.write("log") { seen.add("old log") }
        try writer.writeNow("log") { seen.add("new log") }
        XCTAssertEqual(seen.list.last, "new log")
        XCTAssertEqual(seen.list.dropLast().last, "prefs")
        XCTAssertFalse(seen.list.contains("old log"))
        XCTAssertThrowsError(try writer.writeNow("log") { throw Full() })
    }

    func testAFailureIsToldAndTheNextWriteStillHappens() {
        let writer = FileWriter(), told = Seen()
        writer.write("log", { throw Full() }, done: { told.add($0 == nil ? "ok" : "failed") })
        writer.finish()
        writer.write("log", {}, done: { told.add($0 == nil ? "ok" : "failed") })
        writer.finish()
        XCTAssertEqual(told.list, ["failed", "ok"])
    }

    /// However fast the changes come, the file ends as the last one, and at any moment holds one of them whole.
    func testTheFileIsAlwaysOneWholeVersionAndEndsAsTheNewest() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("dossier-writer-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = TextStore(directory: dir), writer = FileWriter()
        func version(_ n: Int) -> String { String(repeating: "\(n)\n", count: 4000) }
        var last = 0
        for n in 1...400 {
            writer.write("log") { try store.save("log", version(n)) }
            guard n % 7 == 0, let now = try store.load("log") else { continue }
            let first = Int(now.prefix { $0 != "\n" }) ?? -1
            XCTAssertEqual(now, version(first))
            XCTAssertGreaterThanOrEqual(first, last, "an older version never lands on a newer one")
            last = first
        }
        writer.finish()
        XCTAssertEqual(try store.load("log"), version(400))
    }
}
