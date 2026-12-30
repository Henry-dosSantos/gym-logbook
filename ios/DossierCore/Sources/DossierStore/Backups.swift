import Foundation

// Where the log lives and how it is kept safe. Foundation only, so it is tested on Linux; the iCloud half lives in
// the app (it needs Darwin-only file coordination).
//
// Layer 1, local: the log is a plain file in the app's Documents folder, which the Files app shows under
// On My iPhone > Dossier and the device's iCloud backup includes. Snapshots go to Documents/Backups.
// Layer 2, iCloud Drive: the app mirrors the same file into its iCloud container when one is available.

/// The file name the user sees in the Files app.
public let logFileName = "Dossier log"

public enum LogLocation {
    /// The app's Documents folder (shown in the Files app when the app sets UIFileSharingEnabled).
    public static func documents() throws -> TextStore {
        let base = try FileManager.default.url(
            for: .documentDirectory, in: .userDomainMask, appropriateFor: nil, create: true
        )
        return TextStore(directory: base)
    }

    /// Moves the log from where earlier builds kept it (Application Support, key "text") to Documents, once.
    /// Copies rather than moves, and never overwrites: if both exist, the Documents file wins and the old one is
    /// left alone, so a failed or repeated migration cannot lose anything. Returns true when it copied.
    @discardableResult
    public static func migrate(from old: TextStore, oldKey: String = "text", to new: TextStore,
                               newKey: String = logFileName) throws -> Bool {
        let fm = FileManager.default
        let source = old.url(for: oldKey)
        let target = new.url(for: newKey)
        guard fm.fileExists(atPath: source.path), !fm.fileExists(atPath: target.path) else { return false }
        guard let data = try old.loadData(oldKey, ext: "txt"), !data.isEmpty else { return false }
        try new.saveData(newKey, data, ext: "txt")
        return true
    }
}

public struct Snapshot: Equatable, Sendable {
    public enum Kind: String, Sendable {
        /// The log as it stood before the first change of a day.
        case daily
        /// Taken just before something replaced the whole log (import, restore, an iCloud copy winning).
        case before
    }

    public let url: URL
    public let date: Date
    public let kind: Kind
    /// For `.before`: what was about to happen ("import", "restore", "icloud").
    public let reason: String?
    /// The plans, goals and settings saved with it. Nil for a copy of the log alone (made by an earlier version).
    public let setup: URL?
}

/// Dated copies of the log in Documents/Backups. File names carry the date, so the folder reads well in the Files
/// app: "Dossier log 2026-12-02.txt", "Dossier log 2026-12-02 18.04.11 before import.txt". The plans, goals and
/// settings of that moment are beside each: "Dossier setup 2026-12-02.json".
public struct BackupStore: Sendable {
    public let directory: URL
    public let keepDaily: Int
    public let keepBefore: Int

    public init(directory: URL, keepDaily: Int = 30, keepBefore: Int = 10) {
        self.directory = directory
        self.keepDaily = keepDaily
        self.keepBefore = keepBefore
    }

    /// Documents/Backups.
    public static func documents() throws -> BackupStore {
        BackupStore(directory: try LogLocation.documents().directory.appendingPathComponent("Backups", isDirectory: true))
    }

    private static func formatter(_ format: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.dateFormat = format
        return f
    }

    private func dayString(_ date: Date, _ calendar: Calendar) -> String {
        let f = Self.formatter("yyyy-MM-dd")
        f.timeZone = calendar.timeZone
        return f.string(from: date)
    }

    private func write(_ text: String, _ setup: Data?, name: String) throws -> URL {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent(name).appendingPathExtension("txt")
        // First, so a listed copy never lacks the setup it was made with.
        try setup?.write(to: setupURL(besideLog: url), options: .atomic)
        try Data(text.utf8).write(to: url, options: .atomic)
        return url
    }

    /// Call with the log as it stands BEFORE a change. Writes today's daily snapshot the first time it is called on
    /// a given day, so each day keeps the state the day started with; later calls that day do nothing. Empty logs
    /// are not snapshotted. Returns the file when it wrote one.
    @discardableResult
    public func snapshotBeforeFirstChangeToday(_ previous: String, setup: @autoclosure () -> Data? = nil, _ now: Date,
                                               calendar: Calendar = .current) throws -> URL? {
        guard !previous.isEmpty else { return nil }
        let name = "\(logFileName) \(dayString(now, calendar))"
        let url = directory.appendingPathComponent(name).appendingPathExtension("txt")
        if FileManager.default.fileExists(atPath: url.path) { return nil }
        let written = try write(previous, setup(), name: name)
        try prune(now, calendar: calendar)
        return written
    }

    /// Always writes a snapshot of `text`, labelled with what is about to replace it.
    @discardableResult
    public func snapshotBefore(_ reason: String, _ text: String, setup: Data? = nil, _ now: Date,
                               calendar: Calendar = .current) throws -> URL? {
        guard !text.isEmpty else { return nil }
        let f = Self.formatter("yyyy-MM-dd HH.mm.ss")
        f.timeZone = calendar.timeZone
        let name = "\(logFileName) \(f.string(from: now)) before \(reason)"
        var candidate = name
        var count = 1
        while FileManager.default.fileExists(atPath: directory.appendingPathComponent(candidate + ".txt").path) {
            count += 1
            candidate = "\(name) (\(count))"
        }
        let written = try write(text, setup, name: candidate)
        try prune(now, calendar: calendar)
        // Check the actual file after retention, before the caller replaces the live log.
        guard try Data(contentsOf: written) == Data(text.utf8) else { throw CocoaError(.fileReadCorruptFile) }
        if let setup, try Data(contentsOf: setupURL(besideLog: written)) != setup {
            throw CocoaError(.fileReadCorruptFile)
        }
        return written
    }

    /// Leave the live log untouched if its recovery copy cannot be written and read back.
    public static func replaceLog(in store: TextStore, backups: BackupStore?, current: String, setup: Data? = nil,
                                  replacement: String, reason: String, now: Date) throws {
        var file = LogFile(store: store)
        let loaded = file.load()
        guard file.writable, loaded.isEmpty || loaded.utf8.elementsEqual(current.utf8) else {
            throw LogFileError.notLoaded
        }
        try replaceLog(in: file, backups: backups, current: current, setup: setup, replacement: replacement,
                       reason: reason, now: now)
    }

    /// Use the same file the app opened. An edit made in Files while previewing an import
    /// or choosing a restore must be kept before the replacement is published.
    public static func replaceLog(in file: LogFile, backups: BackupStore?, current: String, setup: Data? = nil,
                                  replacement: String, reason: String, now: Date) throws {
        if !current.isEmpty {
            guard let backups else { throw CocoaError(.fileWriteUnknown) }
            try backups.snapshotBefore(reason, current, setup: setup, now)
        }
        try file.save(replacement) { outside in
            guard let backups else { throw CocoaError(.fileWriteUnknown) }
            try backups.snapshotBefore("files", outside, now)
        }
    }

    /// Every snapshot, newest first.
    public func list(calendar: Calendar = .current) -> [Snapshot] {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        let day = Self.formatter("yyyy-MM-dd")
        let stamp = Self.formatter("yyyy-MM-dd HH.mm.ss")
        day.timeZone = calendar.timeZone
        stamp.timeZone = calendar.timeZone
        let prefix = logFileName + " "
        let setups = Set(files.filter { $0.pathExtension == "json" }.map(\.lastPathComponent))
        var out: [Snapshot] = []
        for url in files where url.pathExtension == "txt" {
            let base = url.deletingPathExtension().lastPathComponent
            guard base.hasPrefix(prefix) else { continue }
            let rest = String(base.dropFirst(prefix.count))
            let beside = setupURL(besideLog: url)
            let setup = setups.contains(beside.lastPathComponent) ? beside : nil
            if let range = rest.range(of: " before ") {
                guard let date = stamp.date(from: String(rest[..<range.lowerBound])) else { continue }
                // The counter for two copies in one second belongs to the file name, not the reason.
                let reason = String(rest[range.upperBound...]).replacingOccurrences(
                    of: #" \([0-9]+\)$"#, with: "", options: .regularExpression)
                out.append(Snapshot(url: url, date: date, kind: .before, reason: reason, setup: setup))
            } else if let date = day.date(from: rest) {
                out.append(Snapshot(url: url, date: date, kind: .daily, reason: nil, setup: setup))
            }
        }
        return out.sorted { $0.date > $1.date }
    }

    /// The snapshot's text, exactly as saved.
    public func read(_ snapshot: Snapshot) throws -> String {
        String(decoding: try Data(contentsOf: snapshot.url), as: UTF8.self)
    }

    /// The plans, goals and settings saved with it; nil when it is a copy of the log alone.
    public func readSetup(_ snapshot: Snapshot) throws -> Data? {
        try snapshot.setup.map { try Data(contentsOf: $0) }
    }

    /// Keeps the newest `keepDaily` daily and `keepBefore` labelled snapshots. Ones dated after `now` (the clock
    /// was ahead once) go first: they used to push out the one just written, and every import failed.
    public func prune(_ now: Date, calendar: Calendar = .current) throws {
        let snapshots = list(calendar: calendar)
        let limit = now.addingTimeInterval(24 * 60 * 60)
        let all = snapshots.filter { $0.date <= limit } + snapshots.filter { $0.date > limit }
        let extra = all.filter { $0.kind == .daily }.dropFirst(keepDaily)
            + all.filter { $0.kind == .before }.dropFirst(keepBefore)
        for s in extra {
            try? FileManager.default.removeItem(at: s.url)
            if let setup = s.setup { try? FileManager.default.removeItem(at: setup) }
        }
    }
}
