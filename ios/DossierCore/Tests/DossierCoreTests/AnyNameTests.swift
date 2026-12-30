@testable import DossierCore
import XCTest

/// Any name a person can type: nothing that asks about it stops the app, and what is logged under it is there again.
/// ANY_NAME=20000 for more of them.
final class AnyNameTests: XCTestCase {
    private let words = [
        "A", "a", "An", "AN", "The", "the", "I", "B", "E", "Of", "with", "To", "Up", "Day", "Push", "Pull", "Legs", "Rest", "Cardio", "Core", "Pilates",
        "Bench", "press", "Squat", "Curls", "Rows", "Dips", "DB", "db", "RDL", "SLDL", "Seated", "Leg", "Calf Raises", "Band", "Banded", "Red band", "IT",
        "Assisted", "Pull Ups", "Plank", "Hold", "Walk", "Treadmill", "Outdoor Run", "Bike", "Warm-up", "warm up", "(warm-up)", "Drop", "Superset", "Superset:",
        "Note", "Note:", "Not done", "Not done:", "Max", "max", "Failure", "each", "(each)", "(Heavy)", "(", ")", "((", "[x]", "Place:", "place:", "at home", "Light", "Max effort",
        "1", "2", "5x5", "3x8", "100", "100-5", "100-5/", "45lb", "20kg", "60s", "1/2", "12/1", "12/1/26", "2nd", "90/90", "#1", "#2", "21s", "1.5", "8,5", "½", "٣", "@8",
        "-", "--", "–", "—", "/", "//", "\\", "+", "&", ",", ";", ":", ".", "...", "!", "?", "'", "’", "\"", "_", "*", "%", "=", "<b>", "|", "~", "^", "\t", "  ", "\u{A0}", "\u{200B}", "\u{200D}",
        "é", "e\u{301}", "É", "Élévation", "Übung", "ß", "ẞ", "İ", "ı", "ﬁ", "引体向上", "懸垂", "تمرين", "עליות", "🏋️‍♀️", "💪", "👨‍👩‍👧", "🇺🇸", "Z\u{35F}\u{342}", "\u{202E}abc",
    ]

    private struct SplitMix: RandomNumberGenerator {
        var seed: UInt64
        mutating func next() -> UInt64 {
            seed &+= 0x9E37_79B9_7F4A_7C15
            var z = seed
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    private let gymLog = "12/1/26\nPush\nBench-235-8/235-7/\nA Frame Push Up-0-12/\n\n12/2/26\nPull\nPull Ups-0-9/\n"

    private func names(_ g: inout SplitMix) -> String {
        var name = ""
        for i in 0..<Int.random(in: 1...4, using: &g) {
            if i > 0 { name += [" ", " ", " ", "", "-"].randomElement(using: &g)! }
            name += words.randomElement(using: &g)!
        }
        return name
    }

    private var seeds: Int { ProcessInfo.processInfo.environment["ANY_NAME"].flatMap(Int.init) ?? 600 }

    func testANameWithACapitalAInFront() {
        XCTAssertEqual(properName("Upper A"), "Upper A")
        XCTAssertEqual(properName("A"), "A")
        XCTAssertEqual(typedDayName("A day", known: []), "A Day")
        XCTAssertEqual(parseDoc("12/1/26\nA Push\nA Frame Push Up-0-12/\n").entries.first?.dayKey, "a push")
    }

    func testEveryQuestion() {
        var g = SplitMix(seed: 7)
        let doc = parseDoc(gymLog)
        let known = allExercises(doc, defaultSettings) as [String]
        for _ in 0..<seeds {
            for name in [names(&g), names(&g)].flatMap({ [$0, cleanExerciseName($0), cleanDayName($0)] }) {
                _ = properName(name); _ = typedDayName(name, known: ["Push", "A Day"]); _ = normalizeDay(name); _ = normName(name)
                _ = exerciseKey(name, defaultSettings.aliases); _ = findExercise(name); _ = closeMatch(name, among: known)
                _ = bodyPart(name); _ = equipment(name); _ = isFreeWeight(name); _ = offersMax(name); _ = isMainLift(name); _ = isAssisted(name)
                _ = namesBand(name); _ = namesTime(name); _ = supportsEach(name); _ = defaultEach(name, doc: doc, defaultSettings, lastPair: nil)
                _ = cardioSpec(name); _ = isSport(name); _ = classActivity(name); _ = isRestDay(name); _ = isCardioDay(name)
                _ = cleanPlaceName(name); _ = typedPlace(name, known: [] as [Place]); _ = cleanNote(name); _ = lineNotes(name); _ = searchHits(name, in: gymLog)
                _ = related(name, "Bench Press"); _ = fitsWorkoutDay(name, dayKey: "push")
            }
        }
    }

    /// Typed, logged, read again.
    func testLoggedUnderAnyName() {
        var g = SplitMix(seed: 11)
        let now = local(2026, 12, 18)
        for _ in 0..<seeds {
            let typed = names(&g), name = cleanExerciseName(typed), typedDay = names(&g), day = cleanDayName(typedDay)
            guard !name.isEmpty, cardioSpec(name) == nil else { continue }
            let sets = [SetInput(weight: .number(135), reps: 8), SetInput(weight: .number(145.5), reps: 6), SetInput(weight: nil, reps: 12)]
            var log = startDay("12/1/26\nPush\nBench-100-5/\n", day.isEmpty ? "Push" : day, now)
            let read = parseDoc(log).entries
            XCTAssertEqual(read.count, 2, "\(typedDay.debugDescription) as a day: \(log.debugDescription)")
            if !day.isEmpty, !isRestDay(day) { XCTAssertEqual(read.last?.dayKey, normalizeDay(day).key, "\(typedDay.debugDescription) as a day: \(log.debugDescription)") }
            for set in sets { log = logSet(log, name, set, defaultSettings, now) }
            let k = exerciseKey(name, defaultSettings.aliases)
            let found = exercisesOf(parseDoc(log).entries.last!, defaultSettings)
            XCTAssertEqual(found.map(\.key), [k], "\(typed.debugDescription) on \(typedDay.debugDescription): \(log.debugDescription)")
            XCTAssertEqual(found.first?.sets.map(\.plain), sets, "\(typed.debugDescription) on \(typedDay.debugDescription): \(log.debugDescription)")
            // Another name for it, and one set taken back.
            let next = cleanExerciseName(names(&g))
            guard !next.isEmpty, cardioSpec(next) == nil else { continue }
            let renamed = parseDoc(renameExercise(log, from: name, to: next, defaultSettings))
            XCTAssertEqual(exercisesOf(renamed.entries.last!, defaultSettings).first?.sets.count, 3, "\(name.debugDescription) to \(next.debugDescription): \(renamed.lines.map(\.text))")
        }
    }
}
