import Foundation

// What a backup holds besides the log: plans, goals, exercise rules and names, units and the other settings. One JSON
// file beside each copy of the log. Pure: the app says which of its settings go in, and puts them back.

/// Any JSON value, so the app's own settings can be carried without this package knowing them.
public enum JSONValue: Codable, Equatable, Sendable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let v = try? c.decode(Bool.self) { self = .bool(v) }
        else if let v = try? c.decode(Double.self) { self = .number(v) }
        else if let v = try? c.decode(String.self) { self = .string(v) }
        else if let v = try? c.decode([JSONValue].self) { self = .array(v) }
        else { self = .object(try c.decode([String: JSONValue].self)) }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .null: try c.encodeNil()
        case .bool(let v): try c.encode(v)
        case .number(let v): try c.encode(v)
        case .string(let v): try c.encode(v)
        case .array(let v): try c.encode(v)
        case .object(let v): try c.encode(v)
        }
    }

    /// `value` as JSON; nil when it can't be written as JSON.
    public init?<T: Encodable>(encoding value: T) {
        guard let data = try? JSONEncoder().encode(value),
              let json = try? JSONDecoder().decode(JSONValue.self, from: data) else { return nil }
        self = json
    }

    public func decoded<T: Decodable>(_ type: T.Type = T.self) -> T? {
        guard let data = try? JSONEncoder().encode(self) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
}

/// Everything but the log. A part that is missing or can't be read is nil, and what the phone has of it then stays.
///
/// Data read from Apple Health must never be in here (App Review Guideline 5.1.3(ii) keeps it out of iCloud): only
/// keys listed by the app get in, never a whole file.
public struct SetupBackup: Codable, Equatable, Sendable {
    public var version = 1
    /// Exercise names that count as one, and each exercise's rules.
    public var settings: Settings?
    public var goals: [String: Goal]?
    public var celebrated: [String: Bool]?
    public var plans: [PlannedWorkout]?
    /// The app's preferences (units, schedule, split...), by key. `null` is a setting that had nothing picked; a key
    /// that is not here was not known to the version that made the backup.
    public var prefs: [String: JSONValue]
    /// The few choices the app keeps outside its files (the spoken rest cue, class types...), the same way.
    public var choices: [String: JSONValue]

    public init(settings: Settings?, goals: [String: Goal]?, celebrated: [String: Bool]?, plans: [PlannedWorkout]?,
                prefs: [String: JSONValue], choices: [String: JSONValue]) {
        self.settings = settings
        self.goals = goals
        self.celebrated = celebrated
        self.plans = plans
        self.prefs = prefs
        self.choices = choices
    }

    /// Reads whatever it can: one goal or plan a later version wrote differently doesn't cost the others.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func json(_ key: CodingKeys) -> JSONValue? { try? c.decodeIfPresent(JSONValue.self, forKey: key) }
        func entries(_ key: CodingKeys) -> [String: JSONValue]? {
            guard case .object(let all)? = json(key) else { return nil }
            return all
        }
        version = json(.version)?.decoded() ?? 1
        settings = json(.settings)?.decoded()
        goals = entries(.goals)?.compactMapValues { $0.decoded() }
        celebrated = entries(.celebrated)?.compactMapValues { $0.decoded() }
        if case .array(let all)? = json(.plans) { plans = all.compactMap { $0.decoded() } }
        prefs = entries(.prefs) ?? [:]
        choices = entries(.choices) ?? [:]
    }

    /// The same bytes for the same contents, so an unchanged backup is recognized.
    public func data() -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try? encoder.encode(self)
    }

    public init?(data: Data) {
        guard let read = try? JSONDecoder().decode(SetupBackup.self, from: data) else { return nil }
        self = read
    }

    /// The values of `keys` in `value`, and nothing else of it.
    public static func picking<T: Encodable>(_ keys: Set<String>, from value: T) -> [String: JSONValue] {
        guard case .object(let all)? = JSONValue(encoding: value) else { return [:] }
        return Dictionary(uniqueKeysWithValues: keys.map { ($0, all[$0] ?? .null) })
    }

    /// `current` with the saved values of `keys` in it. Everything else in `current` stays, and so does a value the
    /// backup lacks or has in a form this version can't read.
    public static func putting<T: Codable>(_ saved: [String: JSONValue], into current: T, keys: Set<String>) -> T {
        guard case .object(let start)? = JSONValue(encoding: current) else { return current }
        let changes = saved.filter { keys.contains($0.key) }
        func with(_ changes: [String: JSONValue], in object: [String: JSONValue]) -> [String: JSONValue] {
            object.merging(changes) { _, new in new }.filter { $0.value != .null }
        }
        if let all: T = JSONValue.object(with(changes, in: start)).decoded() { return all }
        var object = start
        var out = current
        for (key, value) in changes.sorted(by: { $0.key < $1.key }) {
            let next = with([key: value], in: object)
            guard let read: T = JSONValue.object(next).decoded() else { continue }
            object = next
            out = read
        }
        return out
    }
}
