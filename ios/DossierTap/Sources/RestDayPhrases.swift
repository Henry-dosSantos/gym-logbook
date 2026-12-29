import DossierCore
import Foundation

/// The lines under "Rest day" on Today.
enum RestDayPhrases {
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

    /// Drawn once per rest day. The key keeps its first name, so nobody's rotation starts over.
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
}
