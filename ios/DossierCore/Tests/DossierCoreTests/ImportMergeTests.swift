import XCTest
@testable import DossierCore

final class ImportMergeTests: XCTestCase {
    private let now = local(2026, 11, 23, 10)

    func testMergeSkipsADateAlreadyInTheLog() {
        let existing = "11/21/26\nPush\nBench-225-5/\n"
        let incoming = """
        11/21/26
        Push
        Bench-135-10/

        11/22/26
        Pull
        Row-135-8/135-6/
        Chin ups (warm-up)-0-5/
        """
        let merged = mergeLogs(existing, incoming, now)
        let doc = parseDoc(merged)
        XCTAssertEqual(doc.entries.map(\.day), [21, 22])
        XCTAssertTrue(doc.entries[0].lines.contains { $0.text.contains("225") })
        XCTAssertFalse(doc.entries[0].lines.contains { $0.text.contains("135-10") })
        let counts = importCounts(existing, incoming, now)
        XCTAssertEqual(counts.sessions, 2)
        XCTAssertEqual(counts.newSessions, 1)
        XCTAssertEqual(counts.sets, 3)
        XCTAssertGreaterThanOrEqual(counts.exercises, 2)
    }

    func testMergeKeepsASecondSessionOnADayAlreadyLogged() {
        let existing = "11/21/26\nPull\nRow-100-8/\n"
        let incoming = """
        11/21/26
        Pull
        Row-50-8/

        11/21/26 #2
        Abs
        Raise-20-10/
        """
        let merged = mergeLogs(existing, incoming, now)
        let doc = parseDoc(merged)
        XCTAssertEqual(doc.entries.map(\.session), [1, 2])
        XCTAssertEqual(doc.entries.map(\.dayKey), ["pull", "abs"])
        XCTAssertTrue(doc.entries[0].lines.contains { $0.text.contains("100-8") })
        XCTAssertFalse(doc.entries[0].lines.contains { $0.text.contains("50-8") })
    }

    func testMergeOfAnEmptyLogIsTheIncomingLog() {
        let incoming = "11/22/26\nPull\nRow-100-8/\n"
        let merged = mergeLogs("", incoming, now)
        XCTAssertEqual(parseDoc(merged).entries.count, 1)
    }

    func testPromptStatesTheSchemaAndNothingElse() {
        XCTAssertTrue(aiImportPrompt.contains("11/21/26"))
        XCTAssertTrue(aiImportPrompt.contains("(warm-up)"))
        XCTAssertTrue(aiImportPrompt.contains("#2"))
        XCTAssertTrue(aiImportPrompt.contains("Output only the result"))
        XCTAssertTrue(aiImportPrompt.contains("60s"))
        XCTAssertTrue(aiImportPrompt.contains("max"))
    }
}
