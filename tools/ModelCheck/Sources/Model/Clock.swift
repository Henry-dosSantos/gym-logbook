import Foundation

/// The time the check says it is (prepare.py puts it where the app asks for the time): now, or as many seconds later as
/// AHEAD says.
enum Clock {
    nonisolated(unsafe) static var ahead = TimeInterval(ProcessInfo.processInfo.environment["AHEAD"] ?? "") ?? 0
    static var now: Date { Date().addingTimeInterval(ahead) }
}
