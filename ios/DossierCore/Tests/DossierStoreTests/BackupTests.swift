import XCTest
import DossierStore

final class BackupTests: XCTestCase {
    private var root: URL!
    private let utc: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("dossier-backup-\(UUID().uuidString)")
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func day(_ d: Int, _ h: Int = 9) -> Date {
        utc.date(from: DateComponents(year: 2026, month: 12, day: d, hour: h))!
    }

    func testDailySnapshotKeepsTheStateTheDayStartedWith() throws {
        let b = BackupStore(directory: root)
        XCTAssertNotNil(try b.snapshotBeforeFirstChangeToday("morning", day(2, 8), calendar: utc))
        XCTAssertNil(try b.snapshotBeforeFirstChangeToday("later", day(2, 18), calendar: utc), "one per day")
        let list = b.list(calendar: utc)
        XCTAssertEqual(list.count, 1)
        XCTAssertEqual(list[0].kind, .daily)
        XCTAssertEqual(try b.read(list[0]), "morning")
        XCTAssertEqual(list[0].url.lastPathComponent, "Dossier log 2026-12-02.txt")
    }

    func testEmptyLogIsNotSnapshotted() throws {
        let b = BackupStore(directory: root)
        XCTAssertNil(try b.snapshotBeforeFirstChangeToday("", day(2), calendar: utc))
        XCTAssertNil(try b.snapshotBefore("import", "", day(2), calendar: utc))
        XCTAssertTrue(b.list(calendar: utc).isEmpty)
    }

    func testLabelledSnapshotsAndNewestFirst() throws {
        let b = BackupStore(directory: root)
        try b.snapshotBeforeFirstChangeToday("d1", day(1), calendar: utc)
        try b.snapshotBefore("import", "pre-import", day(2, 10), calendar: utc)
        try b.snapshotBeforeFirstChangeToday("d3", day(3), calendar: utc)
        let list = b.list(calendar: utc)
        XCTAssertEqual(list.map(\.kind), [.daily, .before, .daily])
        XCTAssertEqual(list[1].reason, "import")
        XCTAssertEqual(try b.read(list[1]), "pre-import")
        XCTAssertEqual(list[1].url.lastPathComponent, "Dossier log 2026-12-02 10.00.00 before import.txt")
    }

    func testPruneKeepsTheNewest() throws {
        let b = BackupStore(directory: root, keepDaily: 3, keepBefore: 1)
        for d in 1...6 { try b.snapshotBeforeFirstChangeToday("d\(d)", day(d), calendar: utc) }
        try b.snapshotBefore("a", "x", day(4, 10), calendar: utc)
        try b.snapshotBefore("b", "y", day(5, 10), calendar: utc)
        let list = b.list(calendar: utc)
        XCTAssertEqual(list.filter { $0.kind == .daily }.map { try! b.read($0) }, ["d6", "d5", "d4"])
        XCTAssertEqual(list.filter { $0.kind == .before }.map(\.reason), ["b"])
    }

    func testImportPreservesBothTheOpenLogAndAnExternalEdit() throws {
        let store = TextStore(directory: root)
        let backups = BackupStore(directory: root.appendingPathComponent("Backups"))
        try store.save(logFileName, "open")
        var file = LogFile(store: store)
        let current = file.load()
        try store.save(logFileName, "outside")
        try BackupStore.replaceLog(in: file, backups: backups, current: current, replacement: "new", reason: "import", now: day(1))
        XCTAssertEqual(try store.load(logFileName), "new")
        XCTAssertEqual(try backups.list().map { try backups.read($0) }.sorted(), ["open", "outside"])
        try file.save("next")
        XCTAssertEqual(try store.load(logFileName), "next")
    }

    func testFailedSafetyCopyBlocksReplacement() throws {
        let store = TextStore(directory: root)
        try store.save(logFileName, "original")
        let blocked = BackupStore(directory: store.url(for: logFileName))
        let pruned = BackupStore(directory: root.appendingPathComponent("Backups"), keepBefore: 0)
        for backups in [nil, blocked, pruned] {
            XCTAssertThrowsError(try BackupStore.replaceLog(in: store, backups: backups, current: "original",
                                                           replacement: "new", reason: "restore", now: day(1)))
            XCTAssertEqual(try store.load(logFileName), "original")
        }
    }

    func testBackupsDatedInTheFutureDoNotBlockAnImport() throws {
        let store = TextStore(directory: root)
        let backups = BackupStore(directory: root.appendingPathComponent("Backups"), keepDaily: 2, keepBefore: 2)
        for d in 20...24 {
            try backups.snapshotBefore("import", "later \(d)", day(d), calendar: utc)
            try backups.snapshotBeforeFirstChangeToday("later \(d)", day(d), calendar: utc)
        }
        try BackupStore.replaceLog(in: store, backups: backups, current: "old", replacement: "new", reason: "import", now: day(1))
        XCTAssertEqual(try store.load(logFileName), "new")
        XCTAssertNotNil(try backups.snapshotBeforeFirstChangeToday("old", day(1), calendar: utc))
        XCTAssertEqual(try backups.list(calendar: utc).filter { $0.date <= day(2) }.map { try backups.read($0) }, ["old", "old"])
    }

    func testAFileThatCannotBeOpenedIsLockedAndAMissingOneIsNot() throws {
        let store = TextStore(directory: root)
        XCTAssertFalse(store.isLocked("prefs"))
        try store.saveJSON("prefs", ["a": 1])
        XCTAssertFalse(store.isLocked("prefs"))
        // A folder in its place exists and can't be read as a file.
        try FileManager.default.createDirectory(at: store.url(for: "goals", ext: "json"), withIntermediateDirectories: true)
        XCTAssertTrue(store.isLocked("goals"))
    }

    func testTwoReplacementsInOneSecondKeepBothVersions() throws {
        let store = TextStore(directory: root)
        let backups = BackupStore(directory: root.appendingPathComponent("Backups"))
        for (old, new) in [("a", "b"), ("b", "c")] {
            try BackupStore.replaceLog(in: store, backups: backups, current: old, replacement: new,
                                       reason: "import", now: day(1))
        }
        XCTAssertEqual(try store.load(logFileName), "c")
        let copies = backups.list()
        XCTAssertEqual(copies.map(\.reason), ["import", "import"])
        XCTAssertEqual(try copies.map { try backups.read($0) }.sorted(), ["a", "b"])
    }

    func testIgnoresOtherFiles() throws {
        let b = BackupStore(directory: root)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: root.appendingPathComponent("notes.txt"))
        try Data("x".utf8).write(to: root.appendingPathComponent("Dossier log garbage.txt"))
        XCTAssertTrue(b.list(calendar: utc).isEmpty)
    }

    func testMigrationCopiesOnceAndNeverOverwrites() throws {
        let old = TextStore(directory: root.appendingPathComponent("support"))
        let new = TextStore(directory: root.appendingPathComponent("docs"))
        try old.save("text", "12/1\nPush\n")
        XCTAssertTrue(try LogLocation.migrate(from: old, to: new))
        XCTAssertEqual(try new.load(logFileName), "12/1\nPush\n")
        XCTAssertEqual(try old.load("text"), "12/1\nPush\n", "the old file stays")
        try new.save(logFileName, "newer")
        XCTAssertFalse(try LogLocation.migrate(from: old, to: new), "never overwrites")
        XCTAssertEqual(try new.load(logFileName), "newer")
    }

    func testMigrationWithNothingToMove() throws {
        let old = TextStore(directory: root.appendingPathComponent("support"))
        let new = TextStore(directory: root.appendingPathComponent("docs"))
        XCTAssertFalse(try LogLocation.migrate(from: old, to: new))
        try old.save("text", "")
        XCTAssertFalse(try LogLocation.migrate(from: old, to: new), "an empty old log is not copied")
    }
}
