import DossierCore
import Foundation

enum RestDayRotation {
    private struct Cycle: Codable {
        let day: DayDate
        let style: RestStyle
        let bag: [RestStyle]
    }

    private static let key = "restDay.illustration.v1"
    private static let seen = key + ".played"

    static func style(on day: DayDate, defaults: UserDefaults = .standard) -> RestStyle {
        let last = defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(Cycle.self, from: $0) }
        if let last, last.day == day { return last.style }
        var bag = last?.bag ?? []
        if bag.isEmpty {
            bag = RestStyle.allCases.shuffled()
            if bag.last == last?.style { bag.swapAt(0, bag.count - 1) }
        }
        let style = bag.removeLast()
        defaults.set(try? JSONEncoder().encode(Cycle(day: day, style: style, bag: bag)), forKey: key)
        return style
    }

    /// Claim only from the visible stage. A still counts as a visit too.
    static func enter(on day: DayDate, reduced: Bool, defaults: UserDefaults = .standard) -> Bool {
        let last = defaults.data(forKey: seen).flatMap { try? JSONDecoder().decode(DayDate.self, from: $0) }
        guard day != last else { return false }
        defaults.set(try? JSONEncoder().encode(day), forKey: seen)
        return !reduced
    }
}
