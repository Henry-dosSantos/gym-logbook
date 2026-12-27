import DossierCore
import Foundation
import SwiftUI

// The app's names the model mentions that belong to views or to iOS.

enum Theme { static let quick = Animation() }
enum Device { @MainActor static let name = "iPhone" }
enum AppearanceFade { @MainActor static func run(to _: String, _ change: () -> Void) { change() } }
enum ShakeCapture { static var enabled = true }
enum RestSpeech {
    static let enabledKey = "speakWhenRestEnds", phraseKey = "restSpeechPhrase", voiceKey = "restSpeechVoice"
    static let opening = "Time's up."
}
@MainActor final class RestSpeaker {
    static let shared = RestSpeaker()
    func beginRest() {}
    func cancel() {}
    func finish(late: TimeInterval, _ line: @autoclosure () -> String) {}
}
@MainActor final class WidgetPublisher {
    static let shared = WidgetPublisher()
    var comingDays: [String: String]?
}
enum AppTab: String { case today, workout, history, progress, settings }

@MainActor final class AppRoute {
    static let shared = AppRoute()
    weak var sample: AppModel?
    var tab: AppTab = .today
    func open(_ url: URL) {}
}

extension FileManager {
    func containerURL(forSecurityApplicationGroupIdentifier _: String) -> URL? { nil }
}
