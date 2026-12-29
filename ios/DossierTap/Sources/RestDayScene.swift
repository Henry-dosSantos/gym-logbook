import DossierCore
import Foundation

/// The order of the columns and pairs of background rows in RestDayDoodle.png.
struct RestDayScene: Codable, Hashable {
    enum Pose: Int, Codable, CaseIterable { case side, paws, curled }
    enum Setting: Int, Codable, CaseIterable { case blanket, bed, window }
    let pose: Pose
    let setting: Setting

    static let tile = CGSize(width: 56, height: 36)

    static func placement(in size: CGSize, scale: CGFloat) -> CGRect {
        guard scale > 0 else { return .zero }
        // An integer number of display pixels per square, even on a folded or short screen.
        let pitch = floor(min(17.0 / 3, size.width / tile.width, size.height / tile.height) * scale)
        let width = pitch * tile.width, height = pitch * tile.height
        return CGRect(x: round((size.width * scale - width) / 2) / scale,
                      y: round((size.height * scale - height) / 2) / scale,
                      width: width / scale, height: height / scale)
    }

    /// Each moving part has its own clock. Integer milliseconds let one timer serve
    /// simultaneous changes without accumulating rounding errors between the parts.
    struct Motion {
        let rest: Int
        let pause: ClosedRange<Int>
        let steps: [(row: Int, duration: Int)]
        var remaining: Int
        var index = 0

        var row: Int { index == 0 ? rest : steps[index - 1].row }

        /// Advance to the next change across all moving parts. Only a part whose
        /// hold has expired needs new pixels.
        mutating func advance(by milliseconds: Int) -> Bool {
            remaining -= milliseconds
            guard remaining == 0 else { return false }
            index = (index + 1) % (steps.count + 1)
            remaining = index == 0 ? Int.random(in: pause) : steps[index - 1].duration
            return true
        }
    }

    // Rows 0...5 hold the settings, 6...17 the dog, and 18 is clear. The Z has
    // two sets of nine frames so it stays legible in both appearances.
    static let frameRows = 6...27
    static func sheetRow(_ row: Int, dark: Bool) -> Int {
        !dark && row >= 19 ? row + 9 : row
    }

    static func motions() -> [Motion] {
        [
            // One shallow breath every 4.7 seconds. The pause straddles the loop boundary.
            Motion(rest: 6, pause: 2_000...2_000,
                   steps: [(7, 790), (8, 800), (7, 1_110)], remaining: 1_320),
            // Ear, tail tip and nose. Stagger the first movements too.
            Motion(rest: 9, pause: 14_000...24_000, steps: [(10, 90), (11, 110), (10, 140)],
                   remaining: .random(in: 7_500...13_000)),
            Motion(rest: 12, pause: 19_000...33_000, steps: [(13, 130), (14, 160), (13, 200)],
                   remaining: .random(in: 11_500...18_000)),
            Motion(rest: 15, pause: 9_000...16_000, steps: [(16, 80), (17, 90), (16, 100)],
                   remaining: .random(in: 4_000...9_000)),
            // One Z grows, rises and shrinks on alternate exhales. Two seconds
            // visible plus 7.4 seconds clear keeps it in phase with the ribs.
            Motion(rest: 18, pause: 7_400...7_400,
                   steps: (19...27).map { ($0, $0 == 27 ? 80 : 240) }, remaining: 2_700)
        ]
    }

    static let phrases = [
        "take it easy.",
        "no rush today.",
        "put your feet up.",
        "take a breather.",
        "enjoy the quiet.",
        "easy does it.",
        "take your time.",
        "a little slower today.",
        "nothing to prove.",
        "recovery counts.",
        "give yourself a day.",
        "the weights can wait.",
        "rest is part of it.",
        "a well-earned break.",
        "let your body catch up.",
        "save it for tomorrow.",
        "strength takes time.",
        "good day for a nap.",
        "the gym will be there.",
        "no sets. no reps.",
        "maybe a long walk.",
        "off the clock.",
        "doing nothing counts today."
    ]

    private struct PhraseRotation: Codable {
        let day: DayDate
        let phrase: String
        let remaining: [String]
    }

    /// Draw once per rest day, independently of the shorter artwork cycle.
    static func phrase(for day: DayDate, defaults: UserDefaults = .standard) -> String {
        let key = "restDayDoodle.phrases"
        let last = defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(PhraseRotation.self, from: $0) }
        if let last, last.day == day { return last.phrase }
        var remaining = last?.remaining ?? []
        if remaining.isEmpty {
            remaining = phrases.shuffled()
            if remaining.last == last?.phrase { remaining.swapAt(0, remaining.count - 1) }
        }
        let phrase = remaining.removeLast()
        let rotation = PhraseRotation(day: day, phrase: phrase, remaining: remaining)
        if let data = try? JSONEncoder().encode(rotation) { defaults.set(data, forKey: key) }
        return phrase
    }

    private struct Rotation: Codable {
        let day: DayDate
        let scene: RestDayScene
        let remaining: [RestDayScene]
    }

    /// Only unstarted rest days draw from the queue. Keep the current draw across relaunches,
    /// changes of plan and folds. No entry in the log or in synced workout preferences.
    static func pick(for day: DayDate, defaults: UserDefaults = .standard) -> Self {
        let key = "restDayDoodle.rotation"
        let last = defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(Rotation.self, from: $0) }
        if let last, last.day == day { return last.scene }

        var remaining = last?.remaining ?? []
        if remaining.isEmpty { remaining = shuffled(after: last?.scene) }
        let scene = remaining.removeFirst()
        let rotation = Rotation(day: day, scene: scene, remaining: remaining)
        if let data = try? JSONEncoder().encode(rotation) { defaults.set(data, forKey: key) }
        return scene
    }

    /// Shift the settings one place each round to cover all nine pairs. Every three draws
    /// include each pose and setting once, with neither repeated across a round boundary.
    private static func shuffled(after previous: Self?) -> [Self] {
        let poses = Pose.allCases.shuffled()
        let settings = Setting.allCases.shuffled()
        var result: [Self] = []
        for offset in settings.indices {
            var round = poses.indices.map {
                Self(pose: poses[$0], setting: settings[($0 + offset) % settings.count])
            }.shuffled()
            if let last = result.last ?? previous,
               let first = round.firstIndex(where: { $0.pose != last.pose && $0.setting != last.setting }) {
                round.swapAt(0, first)
            }
            result += round
        }
        return result
    }
}
