import Foundation

/// Where a workout was done. Each place has its own equipment (a home bar weighs differently, the apartment gym
/// lacks machines), so its weights say little about another place's and the other way round. The gym is the
/// usual place and is never written on the day line.
///
/// Gym, Apartment and Home come with the app; any other place is the user's own and goes by its name. Case and extra
/// spaces don't make another place. In files it is its name (the three as "gym", "apartment", "home").
public struct Place: Hashable, Codable, Identifiable, Sendable {
    public let title: String
    public let key: String
    public var id: String { key }

    public static let gym = Place(key: "gym", title: "Gym")
    public static let apartment = Place(key: "apartment", title: "Apartment")
    public static let home = Place(key: "home", title: "Home")
    /// The places that come with the app.
    public static let builtIn: [Place] = [.gym, .apartment, .home]
    /// The longest name that can be typed, so it fits on its button. A longer one in a log is kept whole.
    public static let longestName = 30

    private init(key: String, title: String) {
        self.key = key
        self.title = title
    }

    /// The place called `name`; nil when nothing is left of the name once it is cleaned.
    public init?(_ name: String) {
        let title = cleanPlaceName(name)
        guard !title.isEmpty else { return nil }
        let key = title.lowercased()
        self = Place.builtIn.first { $0.key == key } ?? (key == "apt" ? .apartment : Place(key: key, title: title))
    }

    public var isBuiltIn: Bool { Place.builtIn.contains(self) }

    public static func == (a: Place, b: Place) -> Bool { a.key == b.key }
    public func hash(into hasher: inout Hasher) { hasher.combine(key) }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        guard let place = Place(try container.decode(String.self)) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "A place needs a name.")
        }
        self = place
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(isBuiltIn ? key : title)
    }

    /// What stands for it in the tag group of a day line: "home", "place: Iron Temple". The mark in front tells the
    /// user's own place from a note such as "(at 11 pm)", whatever Settings lists.
    var tag: String { isBuiltIn ? key : Place.mark + " " + title }
    static let mark = "place:"
}

/// A place's name as it can stand on a day line: without the brackets and commas that end a tag there.
public func cleanPlaceName(_ typed: String) -> String {
    let kept = typed.map { "()[]{},".contains($0) || $0.isNewline ? " " : $0 }
    return String(kept).split(whereSeparator: \.isWhitespace).joined(separator: " ")
}

/// A place name typed by hand: the place you already have, or a new one with its words capitalized.
public func typedPlace(_ typed: String, known: [Place], renaming old: Place? = nil) -> Place? {
    guard let place = Place(typed), !place.isBuiltIn, place.title != old?.title else { return Place(typed) }
    if place != old, let same = known.first(where: { $0 == place }) { return same }
    return Place(properName(place.title))
}

/// The places offered beside the gym, which is always there. Taking one off never touches the log: its workouts keep
/// it and it can be put back.
public struct PlaceList: Codable, Equatable, Sendable {
    public private(set) var places: [Place] = [.apartment, .home]
    /// Taken off by the user, so a place in the log doesn't come back by itself.
    public private(set) var removed: [Place] = []
    /// The icons the user picked, by `Place.key`. Optional: lists saved before there was a choice don't have it.
    private var icons: [String: String]?

    public init() {}

    /// What can be picked, in order: the gym, the list, then places only the log knows (an imported log).
    /// `logged`: see `customPlaces`.
    public func offered(logged: [Place]) -> [Place] {
        [.gym] + places + logged.filter { $0 != .gym && !places.contains($0) && !removed.contains($0) }
    }

    /// What can be put back: a place that comes with the app, or one the log still has.
    public func removable(logged: [Place]) -> [Place] {
        removed.filter { $0.isBuiltIn || logged.contains($0) }
    }

    public mutating func add(_ place: Place) {
        removed.removeAll { $0 == place }
        if place != .gym, !places.contains(place) { places.append(place) }
    }

    public mutating func remove(_ place: Place) {
        guard place != .gym else { return }
        places.removeAll { $0 == place }
        if !removed.contains(place) { removed.append(place) }
    }

    /// The SF Symbol of a place, the same everywhere it shows. One taken off the list keeps its own.
    public func icon(of place: Place) -> String {
        if let picked = icons?[place.key], PlaceIcon.has(picked) { return picked }
        return PlaceList.usualIcon(of: place)
    }

    public mutating func setIcon(_ symbol: String, of place: Place) {
        var all = icons ?? [:]
        all[place.key] = symbol == PlaceList.usualIcon(of: place) ? nil : symbol
        icons = all.isEmpty ? nil : all
    }

    private static func usualIcon(of place: Place) -> String {
        switch place {
        case .gym: return "dumbbell"
        case .apartment: return "building.2"
        case .home: return "house"
        default: return "mappin"
        }
    }

    public mutating func rename(_ old: Place, to new: Place) {
        guard old != .gym, new != .gym else { return }
        // It keeps the icon it was seen with, also Home's house.
        if old != new {
            setIcon(icon(of: old), of: new)
            icons?[old.key] = nil
        }
        removed.removeAll { $0 == old || $0 == new }
        if old != new { places.removeAll { $0 == new } }
        if let i = places.firstIndex(of: old) { places[i] = new } else { places.append(new) }
    }
}

/// The user's own places in the log, in the order they first appear.
public func customPlaces(_ doc: Doc) -> [Place] {
    func add(_ entry: Entry, to places: inout [Place]) {
        let place = entry.tags.place
        if !place.isBuiltIn, !places.contains(place) { places.append(place) }
    }
    guard let last = doc.entries.last else { return [] }
    var places = doc.cache.earlier(last.index, .ownPlaces) { doc.entries.dropLast().reduce(into: [Place]()) { add($1, to: &$0) } }
    add(last, to: &places)
    return places
}

/// Where the last workout was: a new day starts there. A class or a run says nothing about the place. The gym for an
/// empty log.
public func lastPlace(_ doc: Doc) -> Place {
    doc.entries.last { !countingLines($0).isEmpty }.map { tagsOf($0).place } ?? .gym
}

/// How many workouts were done at `place`.
public func workoutCount(_ doc: Doc, at place: Place) -> Int {
    doc.entries.reduce(0) { $0 + (tagsOf($1).place == place ? 1 : 0) }
}

/// Gives every workout done at `old` the place `new`. Only the word in its tag changes; the workout's name, notes and
/// sets stay as they are. The gym has no tag, so it can't be renamed.
public func renamePlace(_ text: String, from old: Place, to new: Place) -> String {
    guard old != .gym, new != .gym else { return text }
    var out = text
    // Bottom up, so earlier offsets stay right.
    for entry in parseDoc(text).entries.reversed() {
        guard let line = entry.dayLine, tagsOf(entry).place == old else { continue }
        out = out.jsSlice(0, line.from) + replacingPlace(line.text, old, new) + out.jsSlice(line.to)
    }
    return out
}
