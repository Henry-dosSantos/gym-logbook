import Foundation

// Resistance bands. A band has no weight to count with, so a set done with one is logged by the band's color and
// thickness in the weight's place: "Banded Pull-red thick band-12/". Either one can be left out ("red band-12").

public enum BandColor: String, CaseIterable, Hashable, Sendable {
    case yellow, orange, red, pink, purple, blue, green, gray, black, white

    public var title: String { rawValue.capitalized }
}

/// From the thinnest to the thickest.
public enum BandThickness: String, CaseIterable, Hashable, Sendable {
    case extraThin = "extra thin", thin, medium, thick, extraThick = "extra thick"

    /// "Extra thin".
    public var title: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }
}

public struct Band: Equatable, Hashable, Sendable {
    public let color: BandColor?
    public let thickness: BandThickness?

    /// Nil without a color or a thickness: that says nothing about the band.
    public init?(color: BandColor?, thickness: BandThickness?) {
        guard color != nil || thickness != nil else { return nil }
        self.color = color
        self.thickness = thickness
    }

    /// "red thick band", "blue band" or "extra thin band", in any case. Nil for anything else, "band" alone too.
    public init?(logText: String) {
        var words = logText.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        guard words.count >= 2, words.removeLast() == "band" else { return nil }
        let color = BandColor(rawValue: words[0] == "grey" ? "gray" : words[0])
        if color != nil { words.removeFirst() }
        let thickness = BandThickness(rawValue: words.joined(separator: " "))
        guard words.isEmpty || thickness != nil else { return nil }
        self.init(color: color, thickness: thickness)
    }

    /// In the weight slot of a log line: "red thick band".
    public var logText: String { ([color?.rawValue, thickness?.rawValue].compactMap { $0 } + ["band"]).joined(separator: " ") }

    /// Where the weight stands on screen: "Red thick", "Red", "Extra thin".
    public var title: String {
        let words = [color?.rawValue, thickness?.rawValue].compactMap { $0 }.joined(separator: " ")
        return words.prefix(1).uppercased() + words.dropFirst()
    }

    /// In a sentence: "Red thick band".
    public var phrase: String { title + " band" }

    /// The next thickness up or down, the color kept. A band without a thickness starts at medium.
    public func stepped(_ steps: Int) -> Band {
        let all = BandThickness.allCases
        guard steps != 0 else { return self }
        guard let thickness, let i = all.firstIndex(of: thickness) else {
            return Band(color: color, thickness: .medium) ?? self
        }
        return Band(color: color, thickness: all[min(all.count - 1, max(0, i + steps))]) ?? self
    }
}

// MARK: - Which exercises

private let knownBand = NameFacts<Bool>()
private let knownBandOnly = NameFacts<Bool>()

/// The name says a band is used: "Banded Pull", "Band pull-apart". Not the IT band, which is part of the leg.
public func namesBand(_ name: String) -> Bool {
    knownBand.fact(name) { name in
        let words = name.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        return words.indices.contains { i in
            ["band", "bands", "banded"].contains(words[i]) && !(i > 0 && ["it", "iliotibial"].contains(words[i - 1]))
        }
    }
}

/// The band is all there is. "Banded bench press" and "Banded leg press" have a weight, and the band on top of it.
private func bandAlone(_ name: String) -> Bool {
    knownBandOnly.fact(name) { name in
        guard namesBand(name) else { return false }
        let words = Set(name.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init))
        if !words.isDisjoint(with: ["machine", "smith", "cable", "hack", "sled", "kettlebell", "kb"]) { return false }
        if words.isSuperset(of: ["leg", "press"]) { return false }
        switch equipment(name) {
        case .barbell, .dumbbell: return false
        case .machine, .cable, .bodyweight, nil: return true
        }
    }
}

/// Whether a set of `name` is logged with a band in place of a weight: what was last picked for it, else its name.
public func usesBand(_ settings: Settings, _ name: String) -> Bool {
    settings.exercises[exerciseKey(name, settings.aliases)]?.band ?? bandAlone(name)
}

/// Whether to offer the choice between a band and a weight at all.
public func offersBand(_ settings: Settings, _ name: String) -> Bool {
    namesBand(name) || settings.exercises[exerciseKey(name, settings.aliases)]?.band != nil
}

/// Settings with the band or weight choice for an exercise remembered.
public func settingBand(_ settings: Settings, _ name: String, _ band: Bool) -> Settings {
    var out = settings
    let key = exerciseKey(name, settings.aliases)
    var rule = out.exercises[key] ?? ExerciseSetting()
    rule.band = band
    out.exercises[key] = rule
    return out
}

/// `set` as `name` is logged now. A weight from before the exercise was logged with a band gives way to the last band
/// used (none yet: nothing picked), and a band to the last weight once it is logged with a weight again.
public func bandFitted(_ set: SetInput, _ doc: Doc, _ settings: Settings, _ name: String) -> SetInput {
    let band = usesBand(settings, name)
    if case .band? = set.weight {
        guard !band else { return set }
    } else if !band {
        return set
    }
    var out = set
    out.pair = false
    let key = exerciseKey(name, settings.aliases)
    let past = sessionsOf(doc, key, doc.entries.count, settings.aliases, true).reversed().lazy
        .flatMap { $0.sets.reversed() }
    let last = past.first { entry in
        if case .band? = entry.weight { return band }
        return !band && entry.weight?.value != nil
    }
    out.weight = last?.weight
    if !band { out.pair = last?.pair ?? false }
    return out
}

/// A session with a band in it has no weight to chart: such an exercise goes by its reps.
func hasBands(_ sessions: [Session]) -> Bool {
    sessions.contains { $0.sets.contains { if case .band? = $0.weight { return true } else { return false } } }
}
