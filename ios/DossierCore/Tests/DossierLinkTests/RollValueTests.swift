import XCTest
@testable import DossierLink

final class RollValueTests: XCTestCase {
    func testReadsOneNumber() {
        for (words, value) in [("185", 185), ("132.5 lb", 132.5), ("132,5", 132.5), ("1,250 lb", 1250), ("12,250", 12250),
                               ("0:45", 45), ("2:15", 135), ("1:02:03", 3723), ("+15", 15), ("-5 lb", -5), ("\u{2212}5", -5),
                               ("F", 0), ("", 0), ("Set 3", 3), ("Max", 0), ("5.", 5), ("1:", 1), ("1:5", 1)] as [(String, Double)] {
            XCTAssertEqual(rollValue(words), value, accuracy: words == "1:5" ? 0.001 : 1e-9, words)
        }
    }

    /// Each pair in the order it grows.
    func testGrows() {
        for (less, more) in [("9", "10"), ("0:59", "1:00"), ("10", "0:11"), ("185 \u{00D7} 8", "185 \u{00D7} 9"),
                             ("185 \u{00D7} 12", "190 \u{00D7} 5"), ("8\u{2013}10 reps", "8\u{2013}12 reps"), ("8-10", "9-10"),
                             ("2 of 5 sets", "3 of 5 sets"), ("132.5", "135"), ("995", "1,000"), ("22.25", "22.5")] {
            XCTAssertLessThan(rollValue(less), rollValue(more), "\(less), \(more)")
        }
    }
}
