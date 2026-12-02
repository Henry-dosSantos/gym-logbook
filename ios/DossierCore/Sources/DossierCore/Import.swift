import Foundation

// Bringing a plain-text log in from elsewhere (the web app, a notes file): turning the bytes or the pasted text
// into the log's own text, and a short summary to show before it replaces anything. No UIKit.

/// What a log text holds, for the preview before importing.
public struct LogSummary: Equatable, Sendable {
    public let workouts: Int
    /// The oldest and newest workout dates; nil without workouts.
    public let first: Date?
    public let last: Date?
    /// Distinct exercises with at least one usable session.
    public let exercises: Int
    /// The names of the three most-done exercises, most first.
    public let top: [String]

    public init(workouts: Int, first: Date?, last: Date?, exercises: Int, top: [String]) {
        self.workouts = workouts
        self.first = first
        self.last = last
        self.exercises = exercises
        self.top = top
    }
}

/// Counts, date range and most-done exercises of `text`. The log has no years, so they are worked out from `now`
/// (see `entryDates`).
public func summarize(_ text: String, _ now: Date, calendar: Calendar = .current) -> LogSummary {
    let doc = parseDoc(text)
    let dates = entryDates(doc, now, calendar: calendar)
    let list = exerciseList(doc, defaultSettings.aliases)
    return LogSummary(workouts: doc.entries.count, first: dates.min(), last: dates.max(), exercises: list.count,
                      top: list.prefix(3).map(\.name))
}

/// Line endings as "\n", and no byte order mark at the start.
public func normalizeImportedText(_ text: String) -> String {
    var s = text
    if s.unicodeScalars.first == "\u{FEFF}" { s.unicodeScalars.removeFirst() }
    return s.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
}

/// The text of a file's bytes: UTF-8, else UTF-16 (with a byte order mark, or when the zero bytes of ASCII text in
/// UTF-16 give it away), else ISO Latin 1, which accepts any bytes. A byte order mark is dropped and "\r\n" and
/// "\r" become "\n". Nil only when the bytes claim to be UTF-16 and are not.
public func cleanImportedText(_ data: Data) -> String? {
    if data.isEmpty { return "" }
    let b = [UInt8](data.prefix(4))
    let decoded: String?
    if b.starts(with: [0xFF, 0xFE]) || b.starts(with: [0xFE, 0xFF]) {
        decoded = String(data: data, encoding: .utf16)
    } else if let guess = utf16Guess(data) {
        // Checked before UTF-8: the zero bytes of UTF-16 text are valid UTF-8.
        decoded = String(data: data, encoding: guess)
    } else if let utf8 = String(data: data, encoding: .utf8) {
        decoded = utf8
    } else {
        decoded = String(data: data, encoding: .isoLatin1)
    }
    return decoded.map(normalizeImportedText)
}

/// UTF-16 without a byte order mark: mostly ASCII text has a zero in every other byte.
private func utf16Guess(_ data: Data) -> String.Encoding? {
    let bytes = [UInt8](data.prefix(512))
    guard bytes.count >= 4 else { return nil }
    var even = 0
    var odd = 0
    for (i, byte) in bytes.enumerated() where byte == 0 { if i % 2 == 0 { even += 1 } else { odd += 1 } }
    let pairs = bytes.count / 2
    if odd * 4 >= pairs, even == 0 { return .utf16LittleEndian }
    if even * 4 >= pairs, odd == 0 { return .utf16BigEndian }
    return nil
}
