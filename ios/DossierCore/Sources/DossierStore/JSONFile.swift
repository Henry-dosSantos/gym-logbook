import Foundation

// Settings, prefs, goals and plans are small JSON files beside the log. A file that is there but does not read or
// decode must never be silently replaced by defaults: the next save would write over it. `loadJSON` keeps a copy of
// such a file under a dated name first, and says so, so the app can tell the user.

/// What `TextStore.loadJSON` found.
public enum StoredJSON<Value> {
    /// Nothing was saved under the key.
    case missing
    case value(Value)
    /// The file is there but could not be read or decoded. `kept` is the copy set aside (nil if copying failed too).
    case unreadable(kept: URL?)

    public var value: Value? {
        if case .value(let v) = self { return v }
        return nil
    }

    public var isUnreadable: Bool {
        if case .unreadable = self { return true }
        return false
    }
}

public extension TextStore {
    /// How many set-aside copies are kept per key.
    static var keptUnreadable: Int { 3 }

    /// Decodes the JSON saved under `key`. A file that does not read or decode is copied to
    /// "<key> unreadable <yyyy-MM-dd HH.mm.ss>.json" in the same folder before `.unreadable` is returned, so a later
    /// save under `key` cannot destroy it. An identical copy is not made twice.
    func loadJSON<Value: Decodable>(_ key: String, as type: Value.Type = Value.self,
                                    now: Date = Date()) -> StoredJSON<Value> {
        let file = url(for: key, ext: "json")
        guard FileManager.default.fileExists(atPath: file.path) else { return .missing }
        if let data = try? Data(contentsOf: file), let value = try? JSONDecoder().decode(type, from: data) {
            return .value(value)
        }
        return .unreadable(kept: setAside(key, now: now))
    }

    /// The file is there but can't be opened right now, as before the iPhone's first unlock after a restart. Unlike a
    /// file that doesn't decode, it will read later, so nothing may be saved over it until then.
    func isLocked(_ key: String, ext: String = "json") -> Bool {
        let file = url(for: key, ext: ext)
        return FileManager.default.fileExists(atPath: file.path) && (try? Data(contentsOf: file)) == nil
    }

    /// Encodes and writes atomically. Throws when either fails, so the caller can report it.
    func saveJSON<Value: Encodable>(_ key: String, _ value: Value) throws {
        try saveData(key, try JSONEncoder().encode(value), ext: "json")
    }

    /// The set-aside copies of `key`, newest first.
    func unreadableCopies(of key: String) -> [URL] {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        let prefix = "\(key) unreadable "
        return files
            .filter { $0.pathExtension == "json" && $0.lastPathComponent.hasPrefix(prefix) }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
    }

    private func setAside(_ key: String, now: Date) -> URL? {
        let fm = FileManager.default
        let file = url(for: key, ext: "json")
        let existing = unreadableCopies(of: key)
        // The same bytes are already kept (the app was opened again before anything was saved).
        if let data = try? Data(contentsOf: file),
           let same = existing.first(where: { (try? Data(contentsOf: $0)) == data }) {
            return same
        }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let base = "\(key) unreadable \(f.string(from: now))"
        var target = directory.appendingPathComponent(base).appendingPathExtension("json")
        var count = 1
        while fm.fileExists(atPath: target.path) {
            count += 1
            target = directory.appendingPathComponent("\(base) (\(count))").appendingPathExtension("json")
        }
        guard (try? fm.copyItem(at: file, to: target)) != nil else { return nil }
        for old in unreadableCopies(of: key).dropFirst(Self.keptUnreadable) { try? fm.removeItem(at: old) }
        return target
    }
}
