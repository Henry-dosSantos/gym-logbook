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

        /// Advance to the next change across all four parts. Only a part whose
        /// hold has expired needs new pixels.
        mutating func advance(by milliseconds: Int) -> Bool {
            remaining -= milliseconds
            guard remaining == 0 else { return false }
            index = (index + 1) % (steps.count + 1)
            remaining = index == 0 ? Int.random(in: pause) : steps[index - 1].duration
            return true
        }
    }

    /// Rows 0...5 are dark/light pairs for the settings. The other rows share
    /// one origin and have disjoint ink, even at full inhale with every twitch.
    static func motions() -> [Motion] {
        [
            // Ribcage. A shorter inhale, a longer release, then a pause.
            Motion(rest: 6, pause: 860...860,
                   steps: [(7, 460), (8, 350), (9, 440), (10, 800), (9, 590), (8, 520), (7, 680)],
                   remaining: 860),
            // Ear, tail tip and nose. Stagger the first movements too.
            Motion(rest: 11, pause: 14_000...24_000, steps: [(12, 90), (13, 110), (12, 140)],
                   remaining: .random(in: 7_500...13_000)),
            Motion(rest: 14, pause: 19_000...33_000, steps: [(15, 130), (16, 160), (15, 200)],
                   remaining: .random(in: 11_500...18_000)),
            Motion(rest: 17, pause: 9_000...16_000, steps: [(18, 80), (19, 90), (18, 100)],
                   remaining: .random(in: 4_000...9_000))
        ]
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
