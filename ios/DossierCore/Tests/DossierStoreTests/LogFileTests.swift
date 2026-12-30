import XCTest
import DossierStore

// A log that fails to load must never be taken for an empty one. Synthetic data only.

final class LogFileTests: XCTestCase {
    private var root: URL!
    private var store: TextStore!
    private var legacy: TextStore!
    private let sample = "12/1\nPush\nBench-200-5/200-5/\nDips-0-12/\n"
    private let utc: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()
    private var now: Date { utc.date(from: DateComponents(year: 2026, month: 12, day: 18, hour: 17, minute: 56, second: 5))! }

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("dossier-log-\(UUID().uuidString)")
        store = TextStore(directory: root.appendingPathComponent("Documents"))
        legacy = TextStore(directory: root.appendingPathComponent("Support"))
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private var logURL: URL { store.url(for: logFileName) }

    /// A folder where the file should be: it exists, and reading it fails (also for root, unlike permissions).
    private func makeUnreadable(_ url: URL) throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    private func writeDamaged() throws -> Data {
        var bytes = Data("12/1\nPush\nBench-200-5/".utf8)
        bytes.append(contentsOf: [0xFF, 0xFE, 0xC3])
        bytes.append(Data("\nDips-0-12/\n".utf8))
        try FileManager.default.createDirectory(at: store.directory, withIntermediateDirectories: true)
        try bytes.write(to: logURL)
        return bytes
    }

    // MARK: Fresh install against a failed read

    func testMissingFileIsAFreshInstall() throws {
        XCTAssertEqual(LogFile.read(logURL), .missing)
        var log = LogFile(store: store, legacy: legacy)
        XCTAssertEqual(log.load(), "")
        XCTAssertNil(log.problem)
        XCTAssertTrue(log.writable)
        try log.save(sample)
        XCTAssertEqual(try store.load(logFileName), sample)
    }

    func testLoadsTheLogByteForByte() throws {
        let text = "\u{FEFF}12/1\r\nPush \u{1F600}\r\nBench-200-5/\nno newline"
        try store.save(logFileName, text)
        var log = LogFile(store: store, legacy: legacy)
        let loaded = log.load()
        XCTAssertEqual(Array(loaded.utf8), Array(text.utf8))
        XCTAssertNil(log.problem)
    }

    func testEmptyFileIsAnEmptyLogNotAProblem() throws {
        try store.save(logFileName, "")
        var log = LogFile(store: store)
        XCTAssertEqual(log.load(), "")
        XCTAssertNil(log.problem)
    }

    func testUnreadableFileIsAProblemNotAnEmptyLog() throws {
        try makeUnreadable(logURL)
        if case .unreadable = LogFile.read(logURL) {} else { XCTFail("expected unreadable, got \(LogFile.read(logURL))") }
        var log = LogFile(store: store, legacy: legacy)
        XCTAssertEqual(log.load(), "")
        XCTAssertEqual(log.problem, .unreadable)
        XCTAssertEqual(log.problemURL, logURL)
        XCTAssertNotNil(log.problemReason)
        XCTAssertFalse(log.writable)
    }

    func testUnreadableFileDoesNotFallBackToTheOldLocation() throws {
        try legacy.save("text", "old copy")
        try makeUnreadable(logURL)
        var log = LogFile(store: store, legacy: legacy)
        XCTAssertEqual(log.load(), "", "an older copy must not quietly stand in for the real log")
        XCTAssertEqual(log.problem, .unreadable)
    }

    func testFileThatIsNotTextIsDamaged() throws {
        let bytes = try writeDamaged()
        var log = LogFile(store: store)
        XCTAssertEqual(log.load(), "")
        XCTAssertEqual(log.problem, .damaged)
        XCTAssertEqual(try Data(contentsOf: logURL), bytes, "loading never changes the file")
    }

    // MARK: Never write over a log that failed to load

    func testSaveIsRefusedWhileTheLogHasNotLoaded() throws {
        let bytes = try writeDamaged()
        var log = LogFile(store: store)
        _ = log.load()
        XCTAssertThrowsError(try log.save("12/18\nPush\nBench-45-10/\n")) {
            XCTAssertEqual($0 as? LogFileError, .notLoaded)
        }
        XCTAssertEqual(try Data(contentsOf: logURL), bytes)
    }

    func testSaveIsRefusedForAnUnreadableFile() throws {
        try makeUnreadable(logURL)
        var log = LogFile(store: store)
        _ = log.load()
        XCTAssertThrowsError(try log.save(sample))
        var isDir: ObjCBool = false
        XCTAssertTrue(FileManager.default.fileExists(atPath: logURL.path, isDirectory: &isDir) && isDir.boolValue)
    }

    func testAFileThatWasOnlyLockedLoadsOnALaterTry() throws {
        try makeUnreadable(logURL)
        var log = LogFile(store: store)
        _ = log.load()
        XCTAssertEqual(log.problem, .unreadable)
        // The lock lifts: the real file is readable again.
        try FileManager.default.removeItem(at: logURL)
        try store.save(logFileName, sample)
        XCTAssertEqual(log.load(), sample)
        XCTAssertNil(log.problem)
        try log.save(sample + "Rows-100-8/\n")
        XCTAssertEqual(try store.load(logFileName), sample + "Rows-100-8/\n")
    }

    // MARK: Old location

    func testFallsBackToTheOldLocationWhenThereIsNoLog() throws {
        try legacy.save("text", sample)
        var log = LogFile(store: store, legacy: legacy)
        XCTAssertEqual(log.load(), sample)
        XCTAssertNil(log.problem)
    }

    func testUnreadableOldLogIsAProblemToo() throws {
        try makeUnreadable(legacy.url(for: "text"))
        var log = LogFile(store: store, legacy: legacy)
        XCTAssertEqual(log.load(), "")
        XCTAssertEqual(log.problem, .unreadable)
        XCTAssertEqual(log.problemURL, legacy.url(for: "text"))
        XCTAssertThrowsError(try log.save(sample))
        XCTAssertFalse(FileManager.default.fileExists(atPath: logURL.path))
    }

    // MARK: Setting the file aside

    func testSetAsideKeepsTheDamagedFileUntouchedAndCarriesOnWithWhatReads() throws {
        let bytes = try writeDamaged()
        var log = LogFile(store: store)
        _ = log.load()
        let result = try log.setAside(now: now, calendar: utc)
        XCTAssertEqual(result.url.lastPathComponent, "Dossier log set aside 2026-12-18 17.56.05.txt")
        XCTAssertEqual(try Data(contentsOf: result.url), bytes, "the original, byte for byte")
        XCTAssertTrue(result.text.hasPrefix("12/1\nPush\nBench-200-5/"))
        XCTAssertTrue(result.text.hasSuffix("\nDips-0-12/\n"))
        XCTAssertEqual(try store.load(logFileName), result.text, "what could be read is the new log")
        XCTAssertNil(log.problem)
        try log.save(result.text + "Rows-100-8/\n")
        XCTAssertEqual(try Data(contentsOf: result.url), bytes)
    }

    func testSetAsideAnUnreadableFileStartsEmptyAndKeepsIt() throws {
        try makeUnreadable(logURL)
        var log = LogFile(store: store)
        _ = log.load()
        let result = try log.setAside(now: now, calendar: utc)
        XCTAssertEqual(result.text, "")
        XCTAssertTrue(FileManager.default.fileExists(atPath: result.url.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: logURL.path))
        XCTAssertTrue(log.writable)
        try log.save(sample)
        XCTAssertEqual(try store.load(logFileName), sample)
    }

    func testSetAsideNeverReplacesAnEarlierSetAsideFile() throws {
        _ = try writeDamaged()
        var log = LogFile(store: store)
        _ = log.load()
        let first = try log.setAside(now: now, calendar: utc)
        let firstBytes = try Data(contentsOf: first.url)
        try FileManager.default.removeItem(at: logURL)
        let second = try writeDamaged()
        _ = log.load()
        let again = try log.setAside(now: now, calendar: utc)
        XCTAssertEqual(again.url.lastPathComponent, "Dossier log set aside 2026-12-18 17.56.05 (2).txt")
        XCTAssertEqual(try Data(contentsOf: first.url), firstBytes)
        XCTAssertEqual(try Data(contentsOf: again.url), second)
    }

    func testSetAsideMovesAnOldLocationFileNextToTheLog() throws {
        try makeUnreadable(legacy.url(for: "text"))
        var log = LogFile(store: store, legacy: legacy)
        _ = log.load()
        let result = try log.setAside(now: now, calendar: utc)
        XCTAssertEqual(result.url.deletingLastPathComponent().path, store.directory.path)
        XCTAssertFalse(FileManager.default.fileExists(atPath: legacy.url(for: "text").path))
        XCTAssertEqual(log.load(), "")
        XCTAssertNil(log.problem)
    }

    func testSetAsideWithNoProblemDoesNothing() throws {
        try store.save(logFileName, sample)
        var log = LogFile(store: store)
        _ = log.load()
        XCTAssertThrowsError(try log.setAside(now: now, calendar: utc))
        XCTAssertEqual(try store.load(logFileName), sample)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: store.directory.path).count, 1)
    }

    func testEditWhileBackingUpIsNotOverwritten() throws {
        var file = LogFile(store: store)
        _ = file.load()
        try store.save(logFileName, "outside")
        XCTAssertThrowsError(try file.save(sample) { first in
            XCTAssertEqual(first, "outside")
            try self.store.save(logFileName, "revised")
        })
        XCTAssertEqual(try store.load(logFileName), "revised")
        try file.save(sample) { XCTAssertEqual($0, "revised") }
        XCTAssertEqual(try store.load(logFileName), sample)
    }

    func testFailedSnapshotKeepsExternalEditUntilRetry() throws {
        var log = LogFile(store: store)
        try store.save(logFileName, sample)
        XCTAssertThrowsError(try log.save("before load"))
        _ = log.load()
        let outside = sample + "Rows-120-8/"
        try store.save(logFileName, outside)
        XCTAssertThrowsError(try log.save("new") { _ in throw CocoaError(.fileWriteOutOfSpace) })
        XCTAssertEqual(try store.load(logFileName), outside)
        var saved: String?
        try log.save("retry") { saved = $0 }
        XCTAssertEqual(saved, outside)
        XCTAssertEqual(try store.load(logFileName), "retry")
    }

    func testDamagedReplacementIsSetAsideAsItIs() throws {
        var log = LogFile(store: store)
        _ = log.load()
        let bytes = try writeDamaged()
        var aside: URL?
        try log.save(sample, changed: { _ in XCTFail("lossy snapshot") }, aside: { aside = $0 })
        XCTAssertEqual(try Data(contentsOf: XCTUnwrap(aside)), bytes)
        XCTAssertEqual(try store.load(logFileName), sample)
        try log.save("next", aside: { _ in XCTFail("set aside twice") })
        XCTAssertEqual(try store.load(logFileName), "next")
    }

    func testSetAsideDoesNotBringBackAnOlderLogOnRelaunch() throws {
        try legacy.save("text", sample)
        try makeUnreadable(logURL)
        var log = LogFile(store: store, legacy: legacy)
        _ = log.load()
        _ = try log.setAside(now: now)
        XCTAssertFalse(try LogLocation.migrate(from: legacy, to: store))
        var reopened = LogFile(store: store, legacy: legacy)
        XCTAssertEqual(reopened.load(), "")
        XCTAssertEqual(try legacy.load("text"), sample)
    }

    func testNewLogAppearingDuringLegacyRecoveryIsNeverLost() throws {
        let bytes = Data([65, 255, 66])
        try legacy.saveData("text", bytes, ext: "txt")
        var file = LogFile(store: store, legacy: legacy)
        _ = file.load()
        try store.save(logFileName, sample)
        XCTAssertThrowsError(try file.setAside(now: now))
        XCTAssertEqual(try store.load(logFileName), sample)
        let recovered = try XCTUnwrap(file.recoverable)
        XCTAssertEqual(recovered, String(decoding: bytes, as: UTF8.self))
        try file.save(recovered) { XCTAssertEqual($0, self.sample) }
        XCTAssertEqual(try store.load(logFileName), recovered)
    }

    func testEditsAfterRecoveryAreDetected() throws {
        _ = try writeDamaged()
        var log = LogFile(store: store)
        _ = log.load()
        _ = try log.setAside(now: now)
        try store.save(logFileName, sample)
        var outside: String?
        try log.save("new") { outside = $0 }
        XCTAssertEqual(outside, sample)
    }

    /// Edited in the Files app while the app is open: the app's own next save must not be the end of that version.
    func testAnEditOutsideIsHandedOver() throws {
        var file = LogFile(store: store)
        XCTAssertEqual(file.load(), "")
        var outside: [String] = []
        func save(_ text: String) throws { try file.save(text) { outside.append($0) } }
        // Put there before anything was logged here.
        try store.save(logFileName, sample)
        try save("")
        XCTAssertEqual(outside, [sample])
        for text in ["a", "ab", "abc"] { try save(text) }
        XCTAssertEqual(outside, [sample])
        try store.save(logFileName, "abc edited")
        try save("abcd")
        try save("abcde")
        XCTAssertEqual(outside, [sample, "abc edited"])
        // Written by the app itself on another way.
        try store.save(logFileName, "imported")
        file.wrote("imported")
        try save("imported more")
        XCTAssertEqual(outside.count, 2)
        XCTAssertEqual(try store.load(logFileName), "imported more")
        // The same words written again are no other version.
        try store.save(logFileName, "imported more")
        try save("imported more still")
        XCTAssertEqual(outside.count, 2)
    }
}
