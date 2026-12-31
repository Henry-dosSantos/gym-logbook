import XCTest
import DossierStore

final class CloudBackupTests: XCTestCase {
    private var root: URL!
    private let utc: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("dossier-cloud-\(UUID().uuidString)")
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func day(_ d: Int, _ h: Int = 9) -> Date {
        utc.date(from: DateComponents(year: 2026, month: 12, day: d, hour: h))!
    }

    private func step(_ local: String, _ cloud: String?, newer: Bool = true, bare: Bool = false, setup: Bool = true) -> CloudStep {
        cloudStep(local: local, cloud: cloud, cloudIsNewer: newer, restoredWithoutSetup: bare, cloudHasSetup: setup)
    }

    func testANewPhoneGetsTheBackup() {
        XCTAssertEqual(step("", "log"), .restore)
        XCTAssertEqual(step("", "log", setup: false), .restore, "an older backup with only the log")
        XCTAssertEqual(step("", nil), .backUp)
        XCTAssertEqual(step("", ""), .backUp)
    }

    func testDeletedWorkoutsStayDeleted() {
        XCTAssertEqual(cloudStep(local: "", cloud: "log", cloudIsNewer: true, restoredWithoutSetup: false, emptiedHere: true,
                                 cloudHasSetup: true), .backUp)
    }

    func testAPhoneWithWorkoutsIsNeverReplaced() {
        for cloud in [nil, "", "log", "other"] as [String?] {
            for newer in [true, false] {
                for setup in [true, false] {
                    let step = step("log", cloud, newer: newer, setup: setup)
                    XCTAssertTrue([.backUp, .keepOther].contains(step))
                    XCTAssertEqual(step == .keepOther, cloud == "other" && newer)
                }
            }
        }
    }

    func testWorkoutsLoggedBeforeTheOldLogCameAreAddedToIt() {
        func first(_ local: String, _ cloud: String?) -> CloudStep {
            cloudStep(local: local, cloud: cloud, cloudIsNewer: false, restoredWithoutSetup: false, first: true, cloudHasSetup: true)
        }
        XCTAssertEqual(first("new", "old"), .combine)
        XCTAssertEqual(first("", "old"), .restore)
        XCTAssertEqual(first("old", "old"), .backUp)
        XCTAssertEqual(first("new", nil), .backUp)
    }

    func testAnEmptyFolderIsNoAnswerYet() {
        XCTAssertFalse(cloudAnswered(searched: false, sinceUpload: nil))
        XCTAssertFalse(cloudAnswered(searched: true, sinceUpload: nil), "offline, the search finishes with nothing")
        XCTAssertFalse(cloudAnswered(searched: true, sinceUpload: 5))
        XCTAssertTrue(cloudAnswered(searched: true, sinceUpload: 10))
        XCTAssertFalse(cloudAnswered(searched: false, sinceUpload: 30))
        XCTAssertTrue(cloudAnswered(searched: false, sinceUpload: 60))
    }

    func testPlansAndGoalsThatArriveAfterTheLogAreStillPutBack() {
        XCTAssertEqual(step("log", "log", bare: true, setup: false), .wait)
        XCTAssertEqual(step("log", nil, bare: true, setup: false), .wait)
        XCTAssertEqual(step("log", "log", bare: true), .restoreSetup)
        XCTAssertEqual(step("log", "log plus a set", bare: true), .keepOther, "that setup goes with a later log")
    }

    func testAChangedLogEndsTheWait() {
        let given = logFingerprint("log")
        XCTAssertEqual(logFingerprint("log"), given)
        XCTAssertNotEqual(logFingerprint("log\nBench-290-4/"), given)
        XCTAssertNotEqual(logFingerprint("lgo"), given)
    }

    func testTheSetupIsNamedAfterItsLog() {
        func name(_ s: String) -> String { setupURL(besideLog: root.appendingPathComponent(s)).lastPathComponent }
        XCTAssertEqual(name("Dossier log.txt"), "Dossier setup.json")
        XCTAssertEqual(name("Dossier log 2026-12-19.txt"), "Dossier setup 2026-12-19.json")
        XCTAssertEqual(name("Dossier log 2026-12-02 18.04.11 before import.txt"),
                       "Dossier setup 2026-12-02 18.04.11 before import.json")
    }

    // MARK: Earlier versions

    func testAnEarlierVersionKeepsItsSetup() throws {
        let b = BackupStore(directory: root)
        try b.snapshotBeforeFirstChangeToday("d1", setup: Data("s1".utf8), day(1), calendar: utc)
        try b.snapshotBefore("restore", "d2", setup: Data("s2".utf8), day(2), calendar: utc)
        try b.snapshotBefore("import", "d3", day(3), calendar: utc)
        let list = b.list(calendar: utc)
        XCTAssertEqual(list.map { try! b.read($0) }, ["d3", "d2", "d1"])
        XCTAssertEqual(try list.map { try b.readSetup($0) }, [nil, Data("s2".utf8), Data("s1".utf8)])
    }

    func testAVersionOfTheLogAloneSaysSo() throws {
        let b = BackupStore(directory: root)
        try b.snapshotBeforeFirstChangeToday("old build", day(1), calendar: utc)
        XCTAssertNil(b.list(calendar: utc)[0].setup)
    }

    func testPruningTakesTheSetupToo() throws {
        let b = BackupStore(directory: root, keepDaily: 2, keepBefore: 1)
        for d in 1...5 { try b.snapshotBeforeFirstChangeToday("d\(d)", setup: Data("s\(d)".utf8), day(d), calendar: utc) }
        let files = try FileManager.default.contentsOfDirectory(atPath: root.path).sorted()
        XCTAssertEqual(files, ["Dossier log 2026-12-04.txt", "Dossier log 2026-12-05.txt",
                               "Dossier setup 2026-12-04.json", "Dossier setup 2026-12-05.json"])
    }

    func testARestoreKeepsWhatItReplaces() throws {
        let store = TextStore(directory: root)
        try store.save(logFileName, "now")
        let backups = BackupStore(directory: root.appendingPathComponent("Backups"))
        try BackupStore.replaceLog(in: store, backups: backups, current: "now", setup: Data("plans now".utf8),
                                   replacement: "then", reason: "restore", now: day(1))
        XCTAssertEqual(try store.load(logFileName), "then")
        let kept = try XCTUnwrap(backups.list().first)
        XCTAssertEqual(try backups.read(kept), "now")
        XCTAssertEqual(try backups.readSetup(kept), Data("plans now".utf8))
    }
}
