import Foundation

// The decisions behind the iCloud backup, apart from the files themselves (CloudSync in the app), so they are tested
// on Linux.

/// The file beside each copy of the log with everything else: plans, goals and settings (`SetupBackup`).
public let setupFileName = "Dossier setup"

/// "Dossier log 2026-12-19.txt" goes with "Dossier setup 2026-12-19.json", in the same folder.
public func setupURL(besideLog url: URL) -> URL {
    let name = url.deletingPathExtension().lastPathComponent
    let rest = name.hasPrefix(logFileName) ? String(name.dropFirst(logFileName.count)) : " \(name)"
    return url.deletingLastPathComponent().appendingPathComponent(setupFileName + rest).appendingPathExtension("json")
}

/// A short stand-in for a log, the same on every launch, to tell later whether the log is still that one.
public func logFingerprint(_ text: String) -> String {
    var hash: UInt64 = 0xcbf2_9ce4_8422_2325
    for byte in text.utf8 { hash = (hash ^ UInt64(byte)) &* 0x100_0000_01b3 }
    return "\(text.utf8.count)-\(String(hash, radix: 16))"
}

/// What to do on opening the app, given this phone's log and what is in iCloud.
public enum CloudStep: Equatable, Sendable {
    /// Back this phone up. Nothing there is worth keeping apart.
    case backUp
    /// This phone's log is empty and iCloud has one (a new phone): put the backup back.
    case restore
    /// The log came back earlier and its plans, goals and settings have reached this phone since: put them back too.
    case restoreSetup
    /// The log came back without them. They may still be on their way, so nothing is written over them.
    case wait
    /// This phone sees iCloud's log for the first time and has workouts of its own already: add them to that log.
    case combine
    /// Another phone wrote a newer backup: keep it as an earlier version, then back this phone up.
    case keepOther
}

/// - Parameters:
///   - local: this phone's log, as it would be backed up.
///   - cloud: the log in iCloud; nil when there is none, or it can't be read now.
///   - restoredWithoutSetup: `local` is still the log iCloud gave back when only the log was there. The first change
///     to the log ends the wait, so a backup from before plans were in it never keeps this phone from being backed up.
///   - emptiedHere: what is in iCloud is this phone's own last copy, and its only workouts were deleted here since. Put
///     back, they would be in the log again after every look at another app.
///   - first: this phone sees what iCloud holds for the first time, and it is no copy of its own.
///   - cloudHasSetup: the plans, goals and settings in iCloud can be read.
public func cloudStep(local: String, cloud: String?, cloudIsNewer: Bool, restoredWithoutSetup: Bool,
                      emptiedHere: Bool = false, first: Bool = false, cloudHasSetup: Bool) -> CloudStep {
    guard let cloud, !cloud.isEmpty else { return restoredWithoutSetup && !local.isEmpty ? .wait : .backUp }
    if local.isEmpty { return emptiedHere ? .backUp : .restore }
    if restoredWithoutSetup, cloud == local { return cloudHasSetup ? .restoreSetup : .wait }
    if first, cloud != local { return .combine }
    return cloud != local && cloudIsNewer ? .keepOther : .backUp
}

/// Whether iCloud has answered, so that no log in its folder means there is none. On a new phone the folder is empty until
/// iCloud has listed it, and Apple's search can finish with nothing before that. So a small file of this phone's has to
/// have been uploaded too, which takes a connection to the account, and the list gets ten seconds more after it. The
/// search is known not to finish on some devices: a minute after the upload it is no longer waited for.
public func cloudAnswered(searched: Bool, sinceUpload: TimeInterval?) -> Bool {
    guard let sinceUpload else { return false }
    return sinceUpload >= (searched ? 10 : 60)
}
