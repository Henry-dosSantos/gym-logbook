// Temporary test code: what the Mac's UIKit lacks.
import Foundation
#if !canImport(WatchConnectivity)
enum WCSessionActivationState { case notActivated, inactive, activated }
protocol WCSessionDelegate: AnyObject {}
final class WCSession: NSObject, @unchecked Sendable {
    nonisolated(unsafe) static let `default` = WCSession()
    static func isSupported() -> Bool { false }
    weak var delegate: WCSessionDelegate?
    var activationState = WCSessionActivationState.notActivated
    var isPaired = false, isWatchAppInstalled = false, isReachable = false, isComplicationEnabled = false
    var remainingComplicationUserInfoTransfers = 0
    func activate() {}
    func updateApplicationContext(_ c: [String: Any]) throws {}
    func sendMessage(_ m: [String: Any], replyHandler: (([String: Any]) -> Void)?, errorHandler: ((Error) -> Void)?) {}
    func transferCurrentComplicationUserInfo(_ c: [String: Any]) {}
}
#endif
