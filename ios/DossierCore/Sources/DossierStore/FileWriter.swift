import Foundation

/// Writes files one after the other, away from the thread that asks, so a tap never waits for the disk.
///
/// - Writes happen in the order they were handed over: what a write replaces was safely copied by the one before it.
/// - Of several writes to one file still waiting, only the newest is done. It keeps its own place, the last one.
/// - `writeNow` and `finish` return once everything handed over earlier is written too, for the moments when the file
///   must be there before going on: the app leaving the screen, or a set confirmed to the watch.
public final class FileWriter: @unchecked Sendable {
    private let queue = DispatchQueue(label: "dossier.files", qos: .userInitiated)
    private let lock = NSLock()
    private var count = 0
    /// The newest write of each file.
    private var newest: [String: Int] = [:]

    public init() {}

    /// Hands over a write of the file `key`. `done` is called on the writer's own thread with the error, if any; not
    /// at all for a write a newer one took the place of.
    public func write(_ key: String, _ work: @escaping @Sendable () throws -> Void,
                      done: @escaping @Sendable (Error?) -> Void = { _ in }) {
        let id = take(key)
        queue.async { [self] in
            guard isNewest(id, key) else { return }
            do {
                try work()
                done(nil)
            } catch {
                done(error)
            }
        }
    }

    /// Writes the file `key` before returning, after everything handed over earlier. An older write of it still
    /// waiting is left out.
    public func writeNow(_ key: String, _ work: () throws -> Void) throws {
        _ = take(key)
        try queue.sync(execute: work)
    }

    /// Returns once everything handed over so far is written.
    public func finish() { queue.sync {} }

    private func take(_ key: String) -> Int {
        lock.lock()
        defer { lock.unlock() }
        count += 1
        newest[key] = count
        return count
    }

    private func isNewest(_ id: Int, _ key: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return newest[key] == id
    }
}
