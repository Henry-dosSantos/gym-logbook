import Foundation

/// Pages that lie side by side on one strip: a day's workout in History, with the one picked after it beside it. The strip
/// moves as one piece, so there is never a gap between two pages, and a pick during a slide goes on from where the strip is.
public struct PageStrip<Key: Hashable>: Equatable {
    public struct Page: Identifiable, Equatable {
        public let id: Int
        public let key: Key
        /// Its place on the strip: one higher is one page further right.
        public let place: Int
    }

    public private(set) var pages: [Page] = []
    /// The place of the page picked last.
    public private(set) var place = 0
    private var made = 0

    public init() {}

    /// The page picked last.
    public var current: Page? { pages.first { $0.place == place } }

    /// Picks a page while the strip is drawn at `drawn` (a place, and the part of the way to the next). One in sight is
    /// gone back to. Any other goes right behind the last one in sight, on its side: picked fast one after another, days
    /// in between that never came into sight are left out, and the strip never has two whole pages to go.
    /// `edge`: how much of a page at its side is empty. False when it is the page picked already.
    public mutating func turn(to key: Key, forward: Bool, drawn: Double, edge: Double = 0.03) -> Bool {
        guard current?.key != key else { return false }
        let seen = pages.filter { abs(Double($0.place) - drawn) < 1 - edge }
        guard !seen.isEmpty else {
            replace(with: key)
            return true
        }
        pages = seen
        if let back = seen.first(where: { $0.key == key }) {
            place = back.place
        } else {
            let places = seen.map(\.place)
            place = forward ? places.max()! + 1 : places.min()! - 1
            add(key)
        }
        return true
    }

    /// Only this page, with no way to it. `elsewhere`: at a new place, so that a strip on its way does not run on with it.
    public mutating func replace(with key: Key, elsewhere: Bool = false) {
        pages = []
        if elsewhere { place += 1 }
        add(key)
    }

    /// The strip stands still: only the page picked last stays.
    public mutating func settle() { pages.removeAll { $0.place != place } }

    private mutating func add(_ key: Key) {
        made += 1
        pages.append(Page(id: made, key: key, place: place))
    }
}
