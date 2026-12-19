import XCTest
import DossierStore

final class JSONFileTests: XCTestCase {
    private var root: URL!
    private var store: TextStore { TextStore(directory: root) }

    private struct Thing: Codable, Equatable {
        var name: String
        var count: Int
    }

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("dossier-json-\(UUID().uuidString)")
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func at(_ second: Int) -> Date { Date(timeIntervalSince1970: 1_800_000_000 + Double(second)) }

    func testNothingSavedIsMissingNotUnreadable() {
        let loaded = store.loadJSON("prefs", as: Thing.self)
        XCTAssertNil(loaded.value)
        XCTAssertFalse(loaded.isUnreadable)
        XCTAssertTrue(store.unreadableCopies(of: "prefs").isEmpty)
    }

    func testSaveThenLoadRoundTrips() throws {
        try store.saveJSON("prefs", Thing(name: "a", count: 2))
        XCTAssertEqual(store.loadJSON("prefs", as: Thing.self).value, Thing(name: "a", count: 2))
        XCTAssertTrue(store.unreadableCopies(of: "prefs").isEmpty)
    }

    func testAFileThatDoesNotDecodeIsKeptBeforeDefaultsCanReplaceIt() throws {
        let bad = Data("{\"name\": 4".utf8)
        try store.saveData("prefs", bad)
        let loaded = store.loadJSON("prefs", as: Thing.self, now: at(0))
        XCTAssertTrue(loaded.isUnreadable)
        XCTAssertNil(loaded.value)
        guard case .unreadable(let kept) = loaded, let kept else { return XCTFail("no copy kept") }
        XCTAssertEqual(try Data(contentsOf: kept), bad)

        // The app carries on with defaults and saves them: the old bytes are still there.
        try store.saveJSON("prefs", Thing(name: "default", count: 0))
        XCTAssertEqual(try Data(contentsOf: kept), bad)
        XCTAssertEqual(store.loadJSON("prefs", as: Thing.self).value, Thing(name: "default", count: 0))
    }

    func testTheSameBadFileIsNotCopiedTwice() throws {
        try store.saveData("goals", Data("nope".utf8))
        _ = store.loadJSON("goals", as: Thing.self, now: at(0))
        _ = store.loadJSON("goals", as: Thing.self, now: at(5))
        XCTAssertEqual(store.unreadableCopies(of: "goals").count, 1)
    }

    func testOnlyTheNewestCopiesAreKeptAndOtherKeysAreLeftAlone() throws {
        try store.saveData("plans", Data("other".utf8))
        _ = store.loadJSON("plans", as: Thing.self, now: at(0))
        for i in 1...5 {
            try store.saveData("prefs", Data("bad \(i)".utf8))
            _ = store.loadJSON("prefs", as: Thing.self, now: at(i * 10))
        }
        let copies = store.unreadableCopies(of: "prefs")
        XCTAssertEqual(copies.count, TextStore.keptUnreadable)
        XCTAssertEqual(try Data(contentsOf: copies[0]), Data("bad 5".utf8), "newest first")
        XCTAssertEqual(store.unreadableCopies(of: "plans").count, 1)
    }

    func testCopiesMadeInTheSameSecondDoNotCollide() throws {
        try store.saveData("prefs", Data("one".utf8))
        _ = store.loadJSON("prefs", as: Thing.self, now: at(0))
        try store.saveData("prefs", Data("two".utf8))
        _ = store.loadJSON("prefs", as: Thing.self, now: at(0))
        XCTAssertEqual(store.unreadableCopies(of: "prefs").count, 2)
    }
}
