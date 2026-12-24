import Foundation

extension Notification.Name {
    /// Posted when `StorageProblem` has a new message waiting.
    static let dossierStorageProblem = Notification.Name("dossierStorageProblem")
}

/// Where a failed save or an unreadable settings file is reported, instead of being dropped by a `try?`.
/// The stores are created before any view exists (and before `AppModel.shared` is safe to touch), so messages wait
/// here until the root view shows them in the same banner as a failed log save.
@MainActor
enum StorageProblem {
    private static var waiting: [String] = []
    /// The messages already handed to the banner, so a save that fails on every tap says so once.
    private static var shown: Set<String> = []

    static func report(_ message: String) {
        guard !shown.contains(message), !waiting.contains(message) else { return }
        waiting.append(message)
        NotificationCenter.default.post(name: .dossierStorageProblem, object: nil)
    }

    /// A file that was there but did not decode: defaults are in use and the old file was set aside.
    static func unreadable(_ what: String, kept: Bool) {
        report(kept
            ? "\(what) couldn’t be read, so defaults are in use. The old file was kept."
            : "\(what) couldn’t be read, so defaults are in use.")
    }

    static func saveFailed(_ what: String, _ error: Error) {
        report("Could not save \(what): " + (isFull(error) ? "\(Device.name) storage is full." : error.localizedDescription))
    }

    /// No room left on the phone, however the system words it.
    static func isFull(_ error: Error) -> Bool {
        let error = error as NSError
        if error.domain == NSCocoaErrorDomain, error.code == NSFileWriteOutOfSpaceError { return true }
        if error.domain == NSPOSIXErrorDomain, [Int(ENOSPC), Int(EDQUOT)].contains(error.code) { return true }
        return (error.userInfo[NSUnderlyingErrorKey] as? Error).map(isFull) ?? false
    }

    /// The next message to show, oldest first.
    static func next() -> String? {
        guard !waiting.isEmpty else { return nil }
        let message = waiting.removeFirst()
        shown.insert(message)
        return message
    }

    /// A save of this kind worked again, so a later failure is worth reporting again.
    static func recovered(_ what: String) {
        shown = shown.filter { !$0.hasPrefix("Could not save \(what):") }
        waiting.removeAll { $0.hasPrefix("Could not save \(what):") }
    }
}
