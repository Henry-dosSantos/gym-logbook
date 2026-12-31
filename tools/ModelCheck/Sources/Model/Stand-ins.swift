import DossierCore
import Foundation
import SwiftUI

// The app's names the model mentions that belong to views or to iOS.

enum Theme { static let quick = Animation(), spring = Animation() }
enum Device { @MainActor static let name = "iPhone" }
enum AppearanceFade { @MainActor static func run(to _: String, _ change: () -> Void) { change() } }
enum Spoken { @MainActor static func say(_: String) {} }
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
    var progressExercise: String?
    var historyDay: DayDate?
    func open(_ url: URL) {}
    func openDay(_ day: DayDate) { historyDay = day; tab = .history }
}
/// What the tutorial's steps (`WalkthroughSteps.swift`) use of the part that draws them.
@MainActor final class Walkthrough {
    static let shared = Walkthrough()
    var signals: Set<CoachSignal> = []
    let coverUp = false
}
@MainActor final class CoachMarkView {
    static var shown: Set<CoachMark> = []
    static func find(_ mark: CoachMark) -> CoachMarkView? { shown.contains(mark) ? CoachMarkView() : nil }
}

extension FileManager {
    func containerURL(forSecurityApplicationGroupIdentifier _: String) -> URL? { nil }
}
