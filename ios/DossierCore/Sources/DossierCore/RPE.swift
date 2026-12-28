import Foundation

// RPE (rate of perceived exertion) for a set. It is written in the set's bracketed note, "290-3 (@8)/", which the
// parser already ignores, so a log with RPE reads the same in every build, and a log without any reads as before.
// A set with both an RPE and a note is written "290-3 (@8; paused)/".

public enum RPE {
    /// The values offered for a tap: 6 to 10 in halves.
    public static let scale: [Double] = Array(stride(from: 6.0, through: 10.0, by: 0.5))

    /// The RPE in one piece of a note: "@8", "@ 8.5", "rpe 9", "RPE9". Nil for anything else, or a value outside 1 to 10.
    public static func read(_ piece: String) -> Double? {
        var s = piece.trimmingCharacters(in: .whitespaces).lowercased()
        if s.hasPrefix("@") {
            s.removeFirst()
        } else if s.hasPrefix("rpe") {
            s.removeFirst(3)
        } else {
            return nil
        }
        s = s.trimmingCharacters(in: .whitespaces)
        guard !s.isEmpty, s.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == ".") }), let value = Double(s),
              (1...10).contains(value) else { return nil }
        return value
    }

    /// A set's note split into its RPE and the rest of the note. The first RPE found wins; the other pieces stay
    /// the note, in order. `nil` note gives `(nil, nil)`.
    public static func split(_ note: String?) -> (rpe: Double?, note: String?) {
        guard let note else { return (nil, nil) }
        var rpe: Double?
        var rest: [String] = []
        for piece in note.components(separatedBy: ";") {
            let trimmed = piece.trimmingCharacters(in: .whitespaces)
            if rpe == nil, let value = read(trimmed) {
                rpe = value
            } else if !trimmed.isEmpty {
                rest.append(trimmed)
            }
        }
        return (rpe, rest.isEmpty ? nil : rest.joined(separator: "; "))
    }

    /// The note to write for a set: "@8", "@8; paused", "paused", or nil for neither.
    public static func join(_ rpe: Double?, _ note: String?) -> String? {
        let text = note?.trimmingCharacters(in: .whitespaces)
        var parts: [String] = []
        if let rpe { parts.append("@" + label(rpe)) }
        if let text, !text.isEmpty { parts.append(text) }
        return parts.isEmpty ? nil : parts.joined(separator: "; ")
    }

    /// "8", "8.5".
    public static func label(_ rpe: Double) -> String { jsNumber((rpe * 2).rounded() / 2) }
}

// MARK: - Edits

/// Sets the RPE on set `index` (0-based, in that workout's order for `name`); nil removes it. The set's own note
/// and drops stay. Returns the text unchanged when the set cannot be rewritten (see `editSet`).
public func setSetRPE(_ text: String, entry entryIndex: Int, _ name: String, _ index: Int, _ rpe: Double?,
                      _ settings: Settings) -> String {
    rewriteSetNote(text, entry: entryIndex, name, index, settings) { old in
        var words = SetWords(old)
        words.rpe = rpe
        return words.written
    }
}
