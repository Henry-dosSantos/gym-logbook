import Foundation

// Port of src/core/settings.ts. Settings is a value type, so none of these functions can change their input.

public let defaultSettings = Settings(
    aliases: [
        ["Incline DB", "Incline DB press", "Incline dumbbell press"],
        ["Tricep pushdowns", "Tricep pauhdowns"],
        ["Db lat raises", "Db lat raise"],
        ["Cable lat raises", "Cable lat raise"],
        ["Leg curls", "Leg curl"],
        ["Leg extensions", "Leg extension"],
        ["Weighted sit ups", "Weighed sit ups"],
        ["Horizontal rows", "Horitonstal rows"],
        ["Bench", "Flat bench"],
    ],
    exercises: [:]
)

public enum RuleField: Sendable {
    case target, increment
}

public struct Rule: Equatable, Sendable {
    public let target: Double
    public let increment: Double

    public init(target: Double, increment: Double) {
        self.target = target
        self.increment = increment
    }

    subscript(field: RuleField) -> Double { field == .target ? target : increment }
}

public struct ExerciseRule: Equatable, Sendable {
    public let target: Double
    public let increment: Double
    public let custom: Bool

    public init(target: Double, increment: Double, custom: Bool) {
        self.target = target
        self.increment = increment
        self.custom = custom
    }
}

public let builtinRule = Rule(target: 4, increment: 5)

/// The weight to add when no setting says otherwise: 2.5 in "kg", 5 in lb (the built-in rule).
public func defaultIncrement(units: String = "lb") -> Double {
    units == "kg" ? 2.5 : builtinRule.increment
}

/// The rule with no setting given, for `units`.
public func builtinRule(units: String) -> Rule {
    Rule(target: builtinRule.target, increment: defaultIncrement(units: units))
}

/// The settings' global rule; where it sets no increment, the default for `units`.
public func globalRule(_ s: Settings, units: String = "lb") -> Rule {
    Rule(
        target: s.defaults?.target ?? builtinRule.target,
        increment: s.defaults?.increment ?? defaultIncrement(units: units)
    )
}

public func exerciseRule(_ s: Settings, _ key: String, units: String = "lb") -> ExerciseRule {
    let own = s.exercises[key]
    let base = globalRule(s, units: units)
    return ExerciseRule(
        target: own?.target ?? base.target,
        increment: own?.increment ?? base.increment,
        custom: own != nil && (own?.target != nil || own?.increment != nil)
    )
}

public func setGlobal(_ s: Settings, _ field: RuleField, _ value: Double, units: String = "lb") -> Settings {
    var defaults = s.defaults ?? ExerciseSetting()
    defaults[field] = value == builtinRule(units: units)[field] ? nil : value
    var out = s
    out.defaults = defaults.isEmpty ? nil : defaults
    return out
}

public func setExerciseRule(_ s: Settings, _ key: String, _ field: RuleField, _ value: Double,
                            units: String = "lb") -> Settings {
    var entry = s.exercises[key] ?? ExerciseSetting()
    entry[field] = value == globalRule(s, units: units)[field] ? nil : value
    var out = s
    out.exercises[key] = entry.isEmpty ? nil : entry
    return out
}

public func clearExerciseRule(_ s: Settings, _ key: String) -> Settings {
    var out = s
    out.exercises[key] = nil
    return out
}

public func setAliasGroups(_ s: Settings, _ groups: [[String]]) -> Settings {
    var out = s
    out.aliases = groups
        .map { g in g.map { $0.jsTrim() }.filter { !$0.isEmpty } }
        .filter { $0.count >= 2 }
    return out
}

public func clearAllExerciseRules(_ s: Settings) -> Settings {
    var out = s
    out.exercises = [:]
    return out
}
