import Foundation

/// A number being typed on the app's own number pad. It opens showing `start`, as if selected: the first key replaces
/// it, Delete clears it. A value, changed key by key as the taps come, so two quick taps are never one.
public struct NumberEntry: Equatable, Sendable {
    public enum Key: Equatable, Sendable {
        case digit(Int), point, colon, delete
    }

    /// What it opened with. Left empty it is what stays, so a field shows it dimmed.
    public let start: String
    public private(set) var text: String
    /// The next key replaces the number.
    public private(set) var fresh = true

    public init(_ start: String = "") {
        self.start = start
        text = start
    }

    /// Typed before, and still being typed: the next key goes on from there.
    public init(_ start: String, typed: String) {
        self.start = start
        text = typed
        fresh = false
    }

    /// No weight, distance or count is longer.
    static let mostDigits = 5
    static let mostDecimals = 2

    public mutating func press(_ key: Key) {
        // "Max" is a word: whatever comes after it starts over.
        let old = fresh || text.contains(where: \.isLetter) ? "" : text
        fresh = false
        switch key {
        case .digit(let n):
            guard (0...9).contains(n) else { return }
            text = Self.fits(old) ? (old == "0" ? "" : old) + String(n) : old
        case .point:
            text = old.isEmpty ? "0." : old.contains(".") || old.contains(":") ? old : old + "."
        case .colon:
            text = old.isEmpty || old.contains(":") || old.contains(".") ? old : old + ":"
        case .delete:
            text = String(old.dropLast())
        }
    }

    /// Whether one more digit goes on the end.
    private static func fits(_ text: String) -> Bool {
        if let point = text.firstIndex(of: ".") { return text.distance(from: point, to: text.endIndex) <= mostDecimals }
        if let colon = text.firstIndex(of: ":") { return text.distance(from: colon, to: text.endIndex) <= 2 }
        return text.count < mostDigits
    }

    /// A number put in by a button. The next key replaces it like the first one.
    public mutating func put(_ text: String) {
        self.text = text
        fresh = true
    }

    /// The field is typed in again: its number is replaced by the next key.
    public mutating func select() { fresh = true }
}
