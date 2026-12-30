import Foundation

/// The plates for one side of a barbell, for the bar loader in the Weight and set cards.
public struct PlateLoad: Equatable, Sendable {
    /// One side, heaviest first (the plate nearest the collar first).
    public let plates: [Double]
    /// What the bar weighs with these plates on both sides.
    public let loaded: Double
    /// What was asked for, in the same unit.
    public let target: Double
    public let bar: Double

    /// How far the loaded bar is under what was asked for (0 when it loads exactly). Never negative: the loader
    /// rounds down rather than loading more than was typed.
    /// Under a hundredth or so is a weight rounded on its way between pounds and kilograms.
    public var short: Double {
        let gap = ((target - loaded) * 1000).rounded() / 1000
        return gap > 0.012 ? gap : 0
    }
    /// The weight asked for is lighter than the empty bar.
    public var underBar: Bool { target < bar - 0.001 }
}

/// What changes on one side of the bar from one set to the next.
public struct PlateChange: Equatable, Sendable {
    public enum Mark: Equatable, Sendable { case stays, off, on }
    public struct Step: Equatable, Sendable {
        public let size: Double
        public let mark: Mark
        public init(size: Double, mark: Mark) {
            self.size = size
            self.mark = mark
        }
    }

    /// Every plate on the bar before or after, heaviest first; of one size, the ones that stay come first.
    public let steps: [Step]

    public var off: [Double] { steps.filter { $0.mark == .off }.map(\.size) }
    public var on: [Double] { steps.filter { $0.mark == .on }.map(\.size) }
    /// The side once it is done.
    public var after: [Double] { steps.filter { $0.mark != .off }.map(\.size) }
    public var changes: Bool { steps.contains { $0.mark != .stays } }

    init(from: [Double], to: [Double]) {
        var steps: [Step] = []
        for size in Set(from + to).sorted(by: >) {
            let had = from.filter { $0 == size }.count, has = to.filter { $0 == size }.count
            steps += Array(repeating: Step(size: size, mark: .stays), count: min(had, has))
            steps += Array(repeating: Step(size: size, mark: .off), count: max(0, had - has))
            steps += Array(repeating: Step(size: size, mark: .on), count: max(0, has - had))
        }
        self.steps = steps
    }
}

public enum Plates {
    /// The usual gym plates in each unit, heaviest first.
    public static let lb: [Double] = [45, 35, 25, 10, 5, 2.5]
    public static let kg: [Double] = [25, 20, 15, 10, 5, 2.5, 1.25]

    public static func standard(_ unit: String) -> [Double] { unit == "kg" ? kg : lb }
    /// A men's Olympic bar: 45 lb or 20 kg.
    public static func bar(_ unit: String) -> Double { unit == "kg" ? 20 : 45 }

    /// The bars offered, heaviest first: the men's and women's Olympic bars, then the usual EZ and T bars.
    public static func bars(_ unit: String) -> [Double] { unit == "kg" ? [20, 15, 10, 7.5] : [45, 35, 25, 15] }

    /// The fewest plates per side, heaviest first, that load `total` (in `unit`) or the closest weight under it.
    /// Unlimited plates of each size. Works in thousandths so 2.5 and 1.25 never drift.
    public static func load(_ total: Double, unit: String, bar: Double? = nil, plates: [Double]? = nil) -> PlateLoad {
        let barWeight = bar.flatMap { (0..<1_000_000).contains($0) ? $0 : nil } ?? Self.bar(unit)
        let sizes = plates?.filter { (0.001..<1_000_000).contains($0) }.sorted(by: >) ?? standard(unit)
        guard (0..<1_000_000).contains(total) else { return PlateLoad(plates: [], loaded: barWeight, target: 0, bar: barWeight) }
        // A hair of tolerance: a weight kept to two decimals in the other unit (110 kg as 242.51 lb) is up to 0.011 off.
        var side = Int((((total - barWeight) / 2) * 1000 + 6).rounded(.down))
        var out: [Double] = []
        for size in sizes {
            let step = Int((size * 1000).rounded())
            guard step > 0 else { continue }
            var count = side / step
            guard count > 0 else { continue }
            // On a standard pound rack, 60 per side takes a 35 and a 25.
            // Taking the last 45 would leave a 10 and a 5 (and possibly a 2.5).
            if size == 45, sizes == lb, (15_000..<20_000).contains(side % step) { count -= 1 }
            out.append(contentsOf: repeatElement(size, count: count))
            side -= count * step
        }
        let loaded = barWeight + 2 * out.reduce(0, +)
        return PlateLoad(plates: out, loaded: loaded, target: total, bar: barWeight)
    }

    public static func converted(_ weight: Double, from: String, to: String) -> Double {
        from == to ? weight : weight * (to == "kg" ? 0.45359237 : 1 / 0.45359237)
    }

    /// One side for `weight`, given in `weightUnit`: the way it was built by hand while it still makes that weight, else
    /// the fewest plates. No weight is the empty bar.
    public static func load(_ weight: Double?, in weightUnit: String, unit: String, bar: Double, built: BuiltSide?) -> PlateLoad {
        if let built, built.unit == unit, let weight, abs(weight - built.weight) < 0.005 {
            let loaded = bar + 2 * built.plates.reduce(0, +)
            // The digits alone can stay the same across a change of bar or input unit.
            if abs(converted(loaded, from: unit, to: weightUnit) - weight) <= 0.005 {
                return PlateLoad(plates: built.plates, loaded: loaded, target: loaded, bar: bar)
            }
        }
        return load(weight.map { converted($0, from: weightUnit, to: unit) } ?? bar, unit: unit, bar: bar)
    }

    /// What to take off and put on each side for `next`, after the weights in `done` (oldest first). The first one is
    /// loaded the way `load` does; every one after it changes as few plates as it can: from 185 lb to 205 lb a 10 goes
    /// on, rather than the 25 off and a 35 on. Weights the plates don't make are passed
    /// over. Nil with nothing to go by, or when the plates don't make `next`.
    public static func change(to next: Double, after done: [Double], unit: String, bar: Double? = nil) -> PlateChange? {
        func exact(_ total: Double) -> Bool {
            let load = load(total, unit: unit, bar: bar)
            return load.target > 0 && !load.underBar && load.short == 0
        }
        guard exact(next) else { return nil }
        var side: [Double]?
        for total in done where exact(total) {
            side = side.map { moved($0, to: total, unit: unit, bar: bar) } ?? load(total, unit: unit, bar: bar).plates
        }
        return side.map { PlateChange(from: $0, to: moved($0, to: next, unit: unit, bar: bar)) }
    }

    /// The side for `total` with the fewest plates changed from `side`. Equal: the fewest plates on the bar.
    private static func moved(_ side: [Double], to total: Double, unit: String, bar own: Double?) -> [Double] {
        let bar = own ?? bar(unit), plain = load(total, unit: unit, bar: bar).plates
        // Nobody loads this many: no need to try every way of taking some off.
        guard side.count <= 16, plain.count <= 16 else { return plain }
        var best = (plates: plain, moves: Int.max)
        let sizes = Set(side).sorted(by: >)
        func leave(_ index: Int, _ kept: [Double]) {
            if index < sizes.count {
                for count in 0...side.filter({ $0 == sizes[index] }).count {
                    leave(index + 1, kept + Array(repeating: sizes[index], count: count))
                }
                return
            }
            let rest = total - 2 * kept.reduce(0, +)
            guard rest >= bar - 0.012 else { return }
            let add = load(max(bar, rest), unit: unit, bar: bar)
            guard add.short == 0 else { return }
            let plates = (kept + add.plates).sorted(by: >)
            let moves = side.count - kept.count + add.plates.count
            if (moves, plates.count) < (best.moves, best.plates.count) { best = (plates, moves) }
        }
        leave(0, [])
        return best.plates
    }
}

/// One side as it was put on by hand, plate after plate. Two 10s and a 5 stay that, though a 25 is fewer plates.
public struct BuiltSide: Equatable, Sendable {
    /// Nearest the collar first.
    public let plates: [Double]
    public let unit: String
    /// What the whole bar weighs, in the unit the weight is typed in, to two decimals.
    public let weight: Double
    /// The plate put on last, by its place.
    public var newest: Int?

    public init(plates: [Double], unit: String, bar: Double, weightUnit: String, newest: Int? = nil) {
        self.plates = plates
        self.unit = unit
        self.newest = newest
        let total = Plates.converted(bar + 2 * plates.reduce(0, +), from: unit, to: weightUnit)
        weight = (total * 100).rounded() / 100
    }
}

/// The bar picked for an exercise, in the unit it was picked in.
public struct BarWeight: Codable, Equatable, Hashable, Sendable {
    public var weight: Double
    public var unit: String

    public init(weight: Double, unit: String) {
        self.weight = weight
        self.unit = unit
    }

    /// What it weighs in `other`. The Olympic bars are made in both: a 45 lb bar is a 20 kg one.
    public func weight(in other: String) -> Double {
        guard other != unit else { return weight }
        for (lb, kg) in [(45.0, 20.0), (35.0, 15.0)] where weight == (unit == "kg" ? kg : lb) {
            return unit == "kg" ? lb : kg
        }
        return ((unit == "kg" ? weight / 0.45359237 : weight * 0.45359237) * 100).rounded() / 100
    }
}

/// What the bar of `name` weighs in `unit`: the one picked for it, else an Olympic bar.
public func barWeight(_ settings: Settings, _ name: String, unit: String) -> Double {
    settings.exercises[exerciseKey(name, settings.aliases)]?.bar?.weight(in: unit) ?? Plates.bar(unit)
}

/// `settings` with a bar picked for `name`. The Olympic bar is the usual one: nothing is kept for it.
public func settingBar(_ settings: Settings, _ name: String, _ weight: Double, unit: String) -> Settings {
    var out = settings
    let key = exerciseKey(name, settings.aliases)
    var rule = out.exercises[key] ?? ExerciseSetting()
    rule.bar = weight == Plates.bar(unit) ? nil : BarWeight(weight: weight, unit: unit)
    out.exercises[key] = rule.isEmpty ? nil : rule
    return out
}
