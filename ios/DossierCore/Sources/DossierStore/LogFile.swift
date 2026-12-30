import Foundation

// Opening the log without ever mistaking "could not read it" for "there is nothing there".
//
// A missing file is a fresh install. A file that is there but cannot be read (locked before the first unlock, a
// permissions or disk error) or whose bytes are not text that survives a round trip is a problem: the log stays
// closed for writing until the file reads cleanly or the user sets it aside, so nothing is ever saved over it.

/// What reading the log file found.
public enum LogRead: Equatable, Sendable {
    /// No file: nothing was ever saved here.
    case missing
    /// The whole file, byte for byte.
    case text(String)
    /// The file is there but reading it failed. `reason` is the system's description, for a bug report.
    case unreadable(reason: String)
    /// The file was read but is not valid UTF-8, so saving it back would change it. `recoverable` is what can
    /// still be read (bad bytes replaced).
    case damaged(recoverable: String)
}

public enum LogFileError: Error, Equatable {
    /// The log did not load, so nothing may be written over it.
    case notLoaded
    /// Setting the file aside did not leave a copy to keep.
    case notSetAside
}

/// The log's file as the app last read or wrote it. Asked at each save, so it goes by the file's date and size first.
private final class KnownFile: @unchecked Sendable {
    private struct Stamp: Equatable {
        let date: Date?
        let size: Int?
        let fileNumber: UInt64?

        init?(_ url: URL) {
            guard let of = try? FileManager.default.attributesOfItem(atPath: url.path) else { return nil }
            (date, size) = (of[.modificationDate] as? Date, (of[.size] as? NSNumber)?.intValue)
            fileNumber = (of[.systemFileNumber] as? NSNumber)?.uint64Value
        }
    }

    private let lock = NSLock()
    private var asked = false
    /// Nil while there is no file.
    private var stamp: Stamp?
    private var text = ""

    func set(_ text: String, _ url: URL) {
        let stamp = Stamp(url)
        lock.lock()
        (self.asked, self.stamp, self.text) = (true, stamp, text)
        lock.unlock()
    }

    /// What is in the file, when that isn't what the app left there.
    func changed(_ url: URL) throws -> String? {
        lock.lock()
        let (asked, stamp, text) = (self.asked, self.stamp, self.text)
        lock.unlock()
        guard asked else { throw LogFileError.notLoaded }
        if let now = Stamp(url), now == stamp { return nil }
        // The Files app can replace a log while Dossier is open. A damaged or
        // locked replacement cannot be preserved faithfully as a text snapshot.
        switch LogFile.read(url) {
        case .missing: return nil
        case .unreadable: throw CocoaError(.fileReadUnknown)
        case .damaged: throw CocoaError(.fileReadCorruptFile)
        case .text(let there): return there.isEmpty || there.utf8.elementsEqual(text.utf8) ? nil : there
        }
    }
}

public struct LogFile: Sendable {
    public enum Problem: Equatable, Sendable {
        /// The file could not be read at all.
        case unreadable
        /// The file was read, but part of it is not text.
        case damaged
    }

    public let store: TextStore
    /// Where earlier builds kept the log (Application Support, key "text"); read only when `store` has no log.
    public let legacy: TextStore?
    public let key: String
    public let legacyKey: String

    /// Nil when the log loaded (or there was none) and saving is allowed.
    public private(set) var problem: Problem?
    /// The file that failed to load.
    public private(set) var problemURL: URL?
    /// The system's description of a failed read.
    public private(set) var problemReason: String?
    /// Remains available for retry if writing the recovered text fails after the move.
    public private(set) var recoverable: String?
    private let known = KnownFile()

    public init(store: TextStore, legacy: TextStore? = nil, key: String = logFileName, legacyKey: String = "text") {
        self.store = store
        self.legacy = legacy
        self.key = key
        self.legacyKey = legacyKey
    }

    public var writable: Bool { problem == nil }

    /// Reads one file, telling a missing file apart from one that failed to read.
    public static func read(_ url: URL) -> LogRead {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            if isMissing(error) && !FileManager.default.fileExists(atPath: url.path) { return .missing }
            return .unreadable(reason: error.localizedDescription)
        }
        let text = String(decoding: data, as: UTF8.self)
        // Valid UTF-8 decodes and encodes back to the same bytes; anything else would be changed by a save.
        guard text.utf8.elementsEqual(data) else { return .damaged(recoverable: text) }
        return .text(text)
    }

    private static func isMissing(_ error: Error) -> Bool {
        let e = error as NSError
        if e.domain == NSCocoaErrorDomain && e.code == CocoaError.fileReadNoSuchFile.rawValue { return true }
        if e.domain == NSPOSIXErrorDomain && e.code == Int(ENOENT) { return true }
        if let under = e.userInfo[NSUnderlyingErrorKey] as? NSError {
            return under.domain == NSPOSIXErrorDomain && under.code == Int(ENOENT)
        }
        return false
    }

    /// Loads the log. Returns its text, or "" when there is no log yet or it failed to load; check `problem` to
    /// tell those apart. Safe to call again: a file that was only locked loads on a later try.
    public mutating func load() -> String {
        problem = nil
        problemURL = nil
        problemReason = nil
        recoverable = nil
        let main = store.url(for: key)
        switch Self.read(main) {
        case .text(let text):
            known.set(text, main)
            return text
        case .unreadable(let reason): return fail(.unreadable, main, reason: reason)
        case .damaged(let text): return fail(.damaged, main, recoverable: text)
        case .missing: known.set("", main)
        }
        guard let legacy else { return "" }
        let old = legacy.url(for: legacyKey)
        switch Self.read(old) {
        case .text(let text): return text
        case .unreadable(let reason): return fail(.unreadable, old, reason: reason)
        case .damaged(let text): return fail(.damaged, old, recoverable: text)
        case .missing: return ""
        }
    }

    private mutating func fail(_ kind: Problem, _ url: URL, reason: String? = nil, recoverable: String? = nil) -> String {
        problem = kind
        problemURL = url
        problemReason = reason
        self.recoverable = recoverable
        return ""
    }

    /// Saves the log. Refuses while the log has not loaded, so a failed read can never be written over. `changed` gets what
    /// is in the file first when someone else wrote it since the app last read or saved it: it was edited in the Files app.
    /// Edited into something that isn't all text, it is moved next to the log as it is, and `aside` gets where: refusing
    /// to save would lose the sets logged since.
    public func save(_ text: String, changed: (String) throws -> Void = { _ in throw CocoaError(.fileWriteUnknown) },
                     aside: (URL) -> Void = { _ in }) throws {
        guard writable else { throw LogFileError.notLoaded }
        let url = store.url(for: key)
        let other: String?
        do { other = try known.changed(url) } catch let error as CocoaError where error.code == .fileReadCorruptFile {
            let target = asideURL(now: Date(), calendar: .current)
            try FileManager.default.moveItem(at: url, to: target)
            do { try store.save(key, text) } catch {
                try? FileManager.default.moveItem(at: target, to: url)
                throw error
            }
            known.set(text, url)
            return aside(target)
        }
        if let other, !other.utf8.elementsEqual(text.utf8) {
            try changed(other)
            // Making and verifying the backup can take time. A second edit needs its own backup.
            guard case .text(let current) = Self.read(url), current.utf8.elementsEqual(other.utf8) else {
                throw CocoaError(.fileWriteUnknown)
            }
        }
        try store.save(key, text)
        known.set(text, url)
    }

    /// The log was written past `save` (`BackupStore.replaceLog`).
    public func wrote(_ text: String) { known.set(text, store.url(for: key)) }

    /// The user's choice to carry on without the file that failed: moves it, untouched, next to the log as
    /// "Dossier log set aside 2026-12-18 17.56.05.txt" (never replacing anything), then opens the log for writing.
    /// Returns where the file went and the text to carry on with: what could be read of a damaged file, which is
    /// also saved as the new log, or "" for a file that could not be read at all.
    public mutating func setAside(now: Date, calendar: Calendar = .current) throws -> (url: URL, text: String) {
        guard problem != nil, let source = problemURL else { throw LogFileError.notSetAside }
        let fm = FileManager.default
        try fm.createDirectory(at: store.directory, withIntermediateDirectories: true)
        let target = asideURL(now: now, calendar: calendar)
        try fm.moveItem(at: source, to: target)
        guard fm.fileExists(atPath: target.path), !fm.fileExists(atPath: source.path) else {
            throw LogFileError.notSetAside
        }
        let text = recoverable ?? ""
        problem = nil
        problemURL = nil
        problemReason = nil
        if source == store.url(for: key) { known.set("", source) }
        // An explicit empty log keeps migration from reviving an old copy at launch.
        if !text.isEmpty || (source == store.url(for: key) && legacy != nil) { try save(text) }
        recoverable = nil
        return (target, text)
    }

    /// A free name next to the log for a file set aside.
    private func asideURL(now: Date, calendar: Calendar) -> URL {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = calendar.timeZone
        f.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let name = "\(key) set aside \(f.string(from: now))"
        var target = store.url(for: name)
        var count = 1
        while FileManager.default.fileExists(atPath: target.path) {
            count += 1
            target = store.url(for: "\(name) (\(count))")
        }
        return target
    }
}
