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
        XCTAssertTrue(aiImportPrompt.contains("keep names and notes apart"))
        XCTAssertTrue(aiImportPrompt.contains(aiImportExampleOutput))
    }

    /// The chatbot reads, converts, lints its draft, then fixes, before it answers. The lint list mirrors the
    /// parser's own flags so a clean draft imports without review flags.
    func testPromptWalksTheChatbotThroughALintPass() {
        for step in ["Step 1, read.", "Step 2, convert.", "Step 3, lint.", "Step 4, find problems in the original."] {
            XCTAssertTrue(aiImportPrompt.contains(step), step)
        }
        XCTAssertTrue(aiImportPrompt.contains("Dates never go backwards"))
        XCTAssertTrue(aiImportPrompt.contains("The name never ends in a number"))
        XCTAssertTrue(aiImportPrompt.contains("No exercise is named after a workout day"))
        XCTAssertTrue(aiImportPrompt.contains("Count the sets"))
        XCTAssertTrue(aiImportPrompt.contains("reply with the finished log only"))
        let steps = ["Step 1", "Step 2", "Step 3", "Step 4", "Example. This log:"].map { aiImportPrompt.range(of: $0)!.lowerBound }
        XCTAssertEqual(steps, steps.sorted())
    }

    /// Changes to the person's information wait for their answer: reply 1 lists them, "Approve all" accepts them.
    func testPromptAsksBeforeChangingInformation() {
        XCTAssertTrue(aiImportPrompt.contains("Reply 1 is a review"))
        XCTAssertTrue(aiImportPrompt.contains("Reply \"Approve all\" to accept every suggestion"))
        XCTAssertTrue(aiImportPrompt.contains("For anything I did not approve, keep what I wrote"))
        // Each problem shows that whole day as written, then the change as a diff, then a short reason.
        for part in ["That day, as I wrote it:", "<-- here", "```diff", "- Bench-2250-5/225-5/", "+ Bench-225-5/225-5/", "Why: "] {
            XCTAssertTrue(aiImportPrompt.contains(part), part)
        }
        let order = ["Reply 1.", "Reply 2.", "Example. This log:"].map { aiImportPrompt.range(of: $0)!.lowerBound }
        XCTAssertEqual(order, order.sorted())
    }

    /// Read as written, the example input names a workout after a remark. That is the problem the prompt exists for.
    func testExampleInputShowsNotesLandingInNames() {
        let doc = parseDoc(aiImportExampleInput)
        XCTAssertEqual(doc.entries[1].dayRaw, "Got 4 hours of sleep")
        XCTAssertEqual(doc.entries[2].dayRaw, "Legs at home with my brother")
    }

    /// The example the chatbot copies must itself read cleanly: short names, notes where the app reads notes.
    func testExampleOutputReadsCleanly() {
        let doc = parseDoc(aiImportExampleOutput)
        XCTAssertEqual(doc.flags, [])
        XCTAssertEqual(doc.entries.count, 3)
        XCTAssertEqual(doc.entries.map(\.dayRaw), ["Power push", "Legs", "Legs"])
        XCTAssertEqual(doc.entries.map(\.dayKey), ["power push", "legs", "legs"])
        XCTAssertEqual(doc.entries[2].dayLine?.text, "Legs (home)")
        XCTAssertEqual(tagsOf(doc.entries[2]).place, .home)
        XCTAssertEqual(tagsOf(doc.entries[0]).place, .gym)

        let exercises = doc.lines.filter { $0.kind == .exercise }
        XCTAssertEqual(exercises.map(\.name), ["Bench", "Incline DB", "Tricep pushdowns", "RDLs", "Leg extensions", "RDLs", "Leg curls"])
        XCTAssertEqual(exercises.map { $0.sets?.count ?? 0 }, [2, 2, 3, 2, 2, 2, 3])
        XCTAssertEqual(lineNotes(exercises[0].text)?.exercise, ["slow"])
        XCTAssertEqual(lineNotes(exercises[3].text)?.sets, [nil, "grip gave out"])

        // Every session's last line is its note, read as a note and not as a name or an exercise.
        for entry in doc.entries {
            let last = entry.lines.last { $0.kind != .blank }!
            XCTAssertEqual(last.kind, .note)
            XCTAssertTrue(last.text.hasPrefix("Note: "))
        }

        let cardio = doc.lines.first { $0.kind == .cardio }?.cardio
        XCTAssertEqual(cardio?.activity, .walk)
        XCTAssertEqual(cardio?.place, .indoor)
        XCTAssertEqual(cardio?.minutes, 30)
        XCTAssertEqual(cardio?.speed, 3.5)
        XCTAssertEqual(cardio?.incline, 6)
    }
}
