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

    // Six drawings from exhale to inhale, then back down more slowly. The last
    // breath has a small ear flick during the pause, back at rest before the loop.
    static let loop: [(frame: Int, seconds: TimeInterval)] = {
        let breath = [(0, 0.65), (1, 0.42), (2, 0.34), (3, 0.31), (4, 0.38),
                      (5, 0.67), (4, 0.45), (3, 0.42), (2, 0.48), (1, 0.58)]
        return Array(repeating: breath, count: 4).flatMap { $0 } + [(0, 0.3), (6, 0.1), (7, 0.12), (6, 0.14)]
    }()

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
