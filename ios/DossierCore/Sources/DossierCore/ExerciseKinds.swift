import Foundation

// What an exercise works and what it is done with, worked out from its name, so the Progress list can be sorted
// into sections and filtered. And grouping exercises into one (alias groups). Pure: no UIKit, no SwiftUI.

public enum BodyPart: String, CaseIterable, Hashable, Sendable {
    case chest, back, shoulders, biceps, triceps, forearms, legs, core, fullBody, other

    public var title: String {
        switch self {
        case .chest: return "Chest"
        case .back: return "Back"
        case .shoulders: return "Shoulders"
        case .biceps: return "Biceps"
        case .triceps: return "Triceps"
        case .forearms: return "Forearms"
        case .legs: return "Legs"
        case .core: return "Core"
        case .fullBody: return "Full body"
        case .other: return "Other"
        }
    }

    public var isUpper: Bool { [.chest, .back, .shoulders, .biceps, .triceps, .forearms].contains(self) }
    public var isLower: Bool { self == .legs }
}

public enum Equipment: String, CaseIterable, Hashable, Sendable {
    case barbell, dumbbell, machine, cable, bodyweight

    public var title: String {
        switch self {
        case .barbell: return "Barbell"
        case .dumbbell: return "Dumbbell"
        case .machine: return "Machine"
        case .cable: return "Cable"
        case .bodyweight: return "Bodyweight"
        }
    }
}

/// Words to look for, first match wins, so the more specific phrases come first ("leg curl" before "curl",
/// "close grip bench" before "bench", "calf raise" before "raise").
private let bodyPartWords: [(BodyPart, [String])] = [
    (.legs, ["leg curl", "leg ext", "leg press", "calf", "calves", "hamstring", "glute", "hip thrust", "hip abd",
             "hip add", "abduct", "adduct", "squat", "lunge", "split squat", "step up", "rdl", "romanian",
             "good morning", "nordic", "quad", "sldl", "stiff leg", "leg day", "sled", "pistol", "bulgarian"]),
    (.core, ["leg raise", "knee raise", "sit up", "situp", "crunch", "plank", "ab wheel", "rollout", "russian twist",
             "pallof", "hollow", "toes to bar", "dragon flag", "oblique", "woodchop", "dead bug", " abs", "core",
             "v up", "flutter", "curl ups", "curl up "]),
    (.triceps, ["tricep", "pushdown", "push down", "skull", "close grip bench", "cgbp", "jm press", "kickback",
                "french press", "overhead ext"]),
    (.biceps, ["curl", "bicep"]),
    (.forearms, ["wrist", "forearm", "gripper", "farmer"]),
    (.shoulders, ["shoulder", "overhead press", "ohp", "military", "arnold", "lateral", "lat raise", "side raise",
                  "front raise", "rear delt", "reverse fly", "reverse pec", "face pull", "upright row", "delt",
                  "landmine press"]),
    (.chest, ["bench", "chest", "pec", "fly", "flye", "dip", "push up", "pushup", "press up",
              "incline press", "incline dumbbell press", "incline dumbell press", "incline db press",
              "incline barbell press", "decline"]),
    (.back, ["deadlift", "pull up", "pullup", "chin up", "chinup", "pulldown", "pull down", "row", "lat ", "lats", "back ext",
             "hyperext", "pullover", "rack pull", "muscle up", "t bar", "back",
             // Traps: trained on pull days, so shrugs count as back.
             "shrug"]),
    (.fullBody, ["clean", "snatch", "jerk", "thruster", "burpee", "swing", "carry", "turkish", "box jump"]),
    // Last: in most names it only says how the bar is held ("Close grip pull ups" are back).
    (.forearms, ["grip"]),
]

private func padded(_ name: String) -> String {
    let n = normName(name).replacingOccurrences(of: "-", with: " ").replacingOccurrences(of: "'", with: "")
    return " " + n + " "
}

/// What a name was found to mean. It never changes, and working it out reads the name against every word above: Progress
/// asks it of every exercise each time a menu, a pin or a filter there changes.
final class NameFacts<Fact>: @unchecked Sendable {
    private var known: [String: Fact] = [:]
    private let lock = NSLock()

    func fact(_ name: String, _ find: (String) -> Fact) -> Fact {
        lock.lock()
        defer { lock.unlock() }
        if let hit = known[name] { return hit }
        // Names typed letter by letter land here too.
        if known.count >= 4000 { known.removeAll() }
        let made = find(name)
        known[name] = made
        return made
    }
}

private let knownParts = NameFacts<BodyPart>()
private let knownEquipment = NameFacts<Equipment?>()
private let knownAssisted = NameFacts<Bool>()
private let knownMain = NameFacts<Bool>()

/// What the exercise mainly works, from its name ("WP weighted pull ups" is back, "Leg curl" legs).
public func bodyPart(_ name: String) -> BodyPart { knownParts.fact(name, findBodyPart) }

private func findBodyPart(_ name: String) -> BodyPart {
    let n = padded(name)
    // The short log name means a press. Longer names such as “Incline DB row” use the movement.
    if n == " incline db " || n == " close grip incline db " { return .chest }
    // Lying on the pad is how a row is done, not what it works.
    if n.contains(" row"), n.contains(" chest supported ") || n.contains(" chest support ") { return .back }
    for (part, words) in bodyPartWords where words.contains(where: { n.contains($0.hasPrefix(" ") ? $0 : " " + $0) }) {
        return part
    }
    return .other
}

/// What the exercise is done with, from its name: an explicit word ("DB", "cable", "machine", "smith", "barbell")
/// first, then bodyweight movements, then the usual barbell lifts. Nil when the name does not say.
public func equipment(_ name: String) -> Equipment? { knownEquipment.fact(name, findEquipment) }

private func findEquipment(_ name: String) -> Equipment? {
    let n = padded(name)
    func has(_ words: [String]) -> Bool { words.contains { n.contains(" " + $0) } }
    if has(["db ", "dumbbell", "dumbell", "db's"]) { return .dumbbell }
    if has(["cable", "rope", "pushdown", "push down", "pulldown", "pull down", "face pull", "crossover", "pallof"]) {
        return .cable
    }
    if has(["machine", "smith", "hack", "leg press", "leg ext", "leg curl", "pec deck", "seated calf",
            "chest press", "hip abd", "hip add", "assisted", "sled", "lying leg", "seated leg"]) { return .machine }
    if has(["bb ", "barbell", "ez ", "t bar", "trap bar", "landmine"]) { return .barbell }
    if has(["pull up", "pullup", "chin up", "chinup", "dip", "push up", "pushup", "press up", "muscle up", "plank",
            "sit up", "situp", "crunch", "leg raise", "knee raise", "back ext", "hyperext", "nordic", "pistol",
            "burpee", "box jump", "inverted row", "toes to bar", "ab wheel"]) { return .bodyweight }
    if has(["bench", "squat", "deadlift", "ohp", "overhead press", "military", "barbell row", "bent over row",
            "pendlay", "rdl", "romanian", "good morning", "hip thrust", "clean", "snatch", "skull", "shrug",
            "close grip"]) { return .barbell }
    return nil
}

/// Whether it is done with a barbell or dumbbells, which weigh the same at every gym. A machine or a cable stack does
/// not, and a name that doesn't say what it is done with counts as one, but for the few always done with dumbbells.
public func isFreeWeight(_ name: String) -> Bool {
    switch equipment(name) {
    case .barbell, .dumbbell: return true
    case .machine, .cable, .bodyweight: return false
    case nil: return ["hammer curl", "concentration curl", "arnold", "goblet"].contains { padded(name).contains(" " + $0) }
    }
}

/// "Max" (the whole stack) only makes sense where there is a stack: machines and cables. Barbell, dumbbell and
/// bodyweight exercises never offer it. A name that does not say what it is done with still does, since it may
/// be a machine ("Shoulder press").
public func offersMax(_ name: String) -> Bool {
    switch equipment(name) {
    case .machine, .cable, nil: return true
    case .barbell, .dumbbell, .bodyweight: return false
    }
}

/// A main lift works several joints at once (a squat, a press, a row, a pull-up) and takes more out of you than a curl, a
/// raise or a machine for one muscle. Judged by the name; one that says neither counts as a smaller lift.
public func isMainLift(_ name: String) -> Bool { knownMain.fact(name, findMainLift) }

private func findMainLift(_ name: String) -> Bool {
    let n = padded(name)
    func has(_ words: [String]) -> Bool { words.contains { n.contains(" " + $0) } }
    if n == " incline db " || n == " close grip incline db " { return true }
    // A squat held for time is no heavy set.
    if namesTime(name) { return false }
    // First what a smaller lift is called, since many share a word with a main one: "Bench curl", "French press".
    if has(["curl", "raise", "fly", "flies", "ext ", "extension", "kickback", "pushdown", "push down", "pressdown", "press down",
            "french press", "skull", "pullover", "straight arm", "stiff arm", "face pull", "rear delt", "shrug", "calf",
            "calves", "toe press", "wrist", "abduct", "adduct", "crunch", "sit up", "situp", "pallof", "svend", "plank",
            "rotation", "twist", "jump"]) { return false }
    if has(["tricep"]) { return has(["dip", "bench"]) }
    return has(["squat", "deadlift", "rdl", "sldl", "romanian", "good morning", "lunge", "step up", "hip thrust", "glute bridge",
                "bench", "press ", "presses", "ohp", "military", "push up", "pushup", "dip ", "dips", "row ", "rows ",
                "pull up", "pullup", "chin up", "chinup", "chins ", "pulldown", "pull down", "muscle up", "rack pull",
                "block pull", "high pull", "clean", "snatch", "jerk", "thruster"])
}

/// Assisted pull-ups, dips and the like: the weight is the help the machine (or band) gives, so less of it is
/// progress and none at all (a bodyweight set) is best. Judged by the name, or for a group by the name it goes by.
public func isAssisted(_ name: String) -> Bool { knownAssisted.fact(name, findAssisted) }

private func findAssisted(_ name: String) -> Bool {
    let words = padded(name).split { !$0.isLetter && !$0.isNumber }
    guard let i = words.firstIndex(where: { ["assisted", "assist", "gravitron"].contains($0) }) else { return false }
    return i == 0 || !["non", "not", "no", "un"].contains(words[i - 1])
}

/// How much an assisted set helps: its weight, 0 without one. Nil for Max.
func assistance(_ weight: Weight?) -> Double? {
    guard let weight else { return 0 }
    return weight.value
}

/// Ranks the sets of an assisted exercise: less help first, then more reps. Higher is better. Nil for Max or a set
/// without a count.
func assistedScore(_ weight: Weight?, _ reps: Double) -> Double? {
    guard reps >= 1, let help = assistance(weight) else { return nil }
    return min(reps, 999) - help * 1000
}

// MARK: - Grouping

/// Makes `others` the same exercise as `primary`: one alias group, the primary first, so its key is the one the
/// group goes by. Any group one of them already belonged to is folded in, so grouping twice never splits history.
public func groupExercises(_ s: Settings, primary: String, others: [String]) -> Settings {
    let index = aliasIndex(s.aliases)
    let keys = Set(([primary] + others).map { index.key($0) })
    var members = [primary]
    var rest: [[String]] = []
    for group in s.aliases {
        if group.contains(where: { keys.contains(index.key($0)) }) {
            members += group
        } else {
            rest.append(group)
        }
    }
    members += others
    var seen = Set<String>()
    let merged = members.filter { seen.insert(normName($0)).inserted }
    return setAliasGroups(s, rest + [merged])
}

/// The names grouped with `name` (itself excluded), as written in the group. Empty when it is in no group.
public func groupMembers(_ s: Settings, _ name: String) -> [String] {
    let key = exerciseKey(name, s.aliases)
    guard let group = s.aliases.first(where: { normName($0.first ?? "") == key }) else { return [] }
    return group.filter { normName($0) != key }
}

/// Takes `member` back out of its group, so it is its own exercise again. The rest of the group stays together.
public func ungroupExercise(_ s: Settings, _ member: String) -> Settings {
    let n = normName(member)
    let groups = s.aliases.map { group in group.filter { normName($0) != n } }
    return setAliasGroups(s, groups)
}

/// Progress preferences are keyed by the canonical exercise key. Group changes never edit the log.
public struct ProgressOrganization: Equatable, Codable, Sendable {
    /// The app's own groups.
    public static let groups = ["Chest", "Back", "Shoulders", "Arms", "Legs", "Core", "Full body", "Other"]
    /// The most characters the name of a group takes.
    public static let nameLimit = 30
    public private(set) var pins: [String] = []
    private var overrides: [String: Set<String>] = [:]
    /// Groups the user made, in the order they were made. One is there for as long as an exercise is in it.
    public private(set) var custom: [String] = []

    public init() {}

    private enum CodingKeys: String, CodingKey { case pins, overrides, custom }

    /// `custom` is missing in files from before it. A group nobody knows would hide its exercises: it is left out.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        pins = try c.decodeIfPresent([String].self, forKey: .pins) ?? []
        for name in try c.decodeIfPresent([String].self, forKey: .custom) ?? [] where existing(name) == nil {
            custom.append(name)
        }
        let known = Set(allGroups)
        overrides = (try c.decodeIfPresent([String: Set<String>].self, forKey: .overrides) ?? [:])
            .mapValues { $0.intersection(known) }.filter { !$0.value.isEmpty }
        dropEmpty()
    }

    /// The app's groups, then the user's own.
    public var allGroups: [String] { Self.groups + custom }

    public func isCustom(_ group: String) -> Bool { custom.contains(group) }

    public static func original(_ item: ExerciseProgress) -> String {
        switch bodyPart(item.name) {
        case .biceps, .triceps, .forearms: return "Arms"
        case let part: return part.title
        }
    }

    public func groups(for item: ExerciseProgress) -> Set<String> {
        overrides[item.key] ?? [Self.original(item)]
    }

    /// What it works. An exercise only in groups the user made still works what its name says.
    public func muscles(for item: ExerciseProgress) -> Set<String> {
        let own = groups(for: item).subtracting(custom)
        return own.isEmpty ? [Self.original(item)] : own
    }

    /// The group that goes by this name, however it is typed.
    public func existing(_ typed: String) -> String? {
        allGroups.first { normName($0) == normName(typed) }
    }

    private static func clean(_ typed: String) -> String {
        let words = typed.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return String(words.prefix(nameLimit)).trimmingCharacters(in: .whitespaces)
    }

    /// The groups an exercise is in once it is taken from `source` to `group`. The others it is in stay. Without a
    /// source (a search's results) it leaves the one group it is in, or is added to the several.
    private func moved(_ item: ExerciseProgress, from source: String?, to group: String) -> Set<String> {
        var now = groups(for: item)
        if let source { now.remove(source) } else if now.count == 1 { now = [] }
        return now.union([group])
    }

    /// Whether a move there would change anything.
    public func canMove(_ item: ExerciseProgress, from source: String?, to group: String) -> Bool {
        moved(item, from: source, to: group) != groups(for: item)
    }

    /// Takes an exercise from one group to another, a new one when none goes by that name. The name of the group it went
    /// to; nil when nothing was typed.
    @discardableResult
    public mutating func move(_ item: ExerciseProgress, from source: String?, to typed: String) -> String? {
        let name = existing(typed) ?? Self.clean(typed)
        guard !name.isEmpty else { return nil }
        if existing(name) == nil { custom.append(name) }
        assign(moved(item, from: source, to: name), to: item)
        return name
    }

    /// Another name for a group the user made. The name of a group there already makes the two one. The name it now goes
    /// by; nil when nothing changed.
    @discardableResult
    public mutating func renameGroup(_ group: String, to typed: String) -> String? {
        guard let i = custom.firstIndex(of: group) else { return nil }
        let clean = Self.clean(typed)
        let same = existing(clean)
        let name = same == group ? clean : same ?? clean
        guard !name.isEmpty, name != group else { return nil }
        if same == nil || same == group { custom[i] = name } else { custom.remove(at: i) }
        overrides = overrides.mapValues { $0.contains(group) ? $0.subtracting([group]).union([name]) : $0 }
        return name
    }

    /// Takes away a group the user made. An exercise in no other goes back to the group of what it works.
    public mutating func deleteGroup(_ group: String) {
        guard isCustom(group) else { return }
        overrides = overrides.mapValues { $0.subtracting([group]) }.filter { !$0.value.isEmpty }
        dropEmpty()
    }

    /// The groups as they were in `other`. The pins stay.
    public mutating func restoreGroups(of other: ProgressOrganization) {
        custom = other.custom
        overrides = other.overrides
    }

    private mutating func dropEmpty() {
        guard !custom.isEmpty else { return }
        let used = overrides.values.reduce(into: Set<String>()) { $0.formUnion($1) }
        custom.removeAll { !used.contains($0) }
    }

    public mutating func togglePin(_ key: String) {
        if pins.contains(key) { pins.removeAll { $0 == key } }
        else { pins.insert(key, at: 0) }
    }

    /// Moves a pinned exercise to where `target` is (dragging it over another pin). Unpinned keys do nothing.
    public mutating func movePin(_ key: String, to target: String) {
        guard key != target, let from = pins.firstIndex(of: key), let to = pins.firstIndex(of: target) else { return }
        pins.remove(at: from)
        pins.insert(key, at: to)
    }

    /// An exercise renamed: its pin (in place) and its own groups follow. One already under the new name keeps its own.
    public mutating func move(from old: String, to new: String) {
        guard old != new else { return }
        if pins.contains(new) { pins.removeAll { $0 == old } } else { pins = pins.map { $0 == old ? new : $0 } }
        if let groups = overrides.removeValue(forKey: old), overrides[new] == nil { overrides[new] = groups }
        dropEmpty()
    }

    public mutating func assign(_ groups: Set<String>, to item: ExerciseProgress) {
        let selected = groups.intersection(allGroups)
        overrides[item.key] = selected.isEmpty || selected == [Self.original(item)] ? nil : selected
        dropEmpty()
    }

    public mutating func reset(_ group: String?, in items: [ExerciseProgress]) {
        guard let group else { overrides.removeAll(); custom.removeAll(); return }
        for item in items where overrides[item.key] != nil {
            var selected = groups(for: item)
            if Self.original(item) == group { selected.insert(group) }
            else { selected.remove(group) }
            assign(selected, to: item)
        }
    }
}
