import DossierCore
import Foundation

/// All six dogs and one cat before a picture comes back.
enum RestDayRotation {
    private struct Cycle: Codable {
        let day: DayDate
        let scene: RestScene
        let bag: [RestScene]
    }

    private static let key = "restDay.scene.v3"

    static func scene(on day: DayDate, defaults: UserDefaults = .standard) -> RestScene {
        let last = defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(Cycle.self, from: $0) }
        if let last, last.day == day { return last.scene }
        var bag = last?.bag ?? []
        if bag.isEmpty {
            // The six dogs face three each way. The seventh picture supplies the extra
            // left or right needed to alternate directions across the cycle boundary.
            let pose: RestPose = last.map { $0.scene.pose == .left ? .right : .left } ?? (Bool.random() ? .left : .right)
            let pictures = RestScene.dogs + [.cat(pose)]
            bag = order(pictures, after: last?.scene) ?? pictures
        }
        let scene = bag.removeFirst()
        defaults.set(try? JSONEncoder().encode(Cycle(day: day, scene: scene, bag: bag)), forKey: key)
        return scene
    }

    /// A random order in which two rest days in a row share neither the layout nor the direction the pet faces.
    private static func order(_ scenes: [RestScene], after last: RestScene?) -> [RestScene]? {
        if scenes.isEmpty { return [] }
        for next in scenes.shuffled() where next.style != last?.style && next.pose != last?.pose {
            if let rest = order(scenes.filter { $0 != next }, after: next) { return [next] + rest }
        }
        return nil
    }
}
