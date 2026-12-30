import DossierCore
import Foundation

/// Which of the six pictures a rest day gets: all six before one comes back.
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
        if bag.isEmpty { bag = order(RestScene.all, after: last?.scene) ?? RestScene.all }
        let scene = bag.removeFirst()
        defaults.set(try? JSONEncoder().encode(Cycle(day: day, scene: scene, bag: bag)), forKey: key)
        return scene
    }

    /// A random order in which two rest days in a row share neither the layout nor the way the dog lies.
    private static func order(_ scenes: [RestScene], after last: RestScene?) -> [RestScene]? {
        if scenes.isEmpty { return [] }
        for next in scenes.shuffled() where next.style != last?.style && next.pose != last?.pose {
            if let rest = order(scenes.filter { $0 != next }, after: next) { return [next] + rest }
        }
        return nil
    }
}
