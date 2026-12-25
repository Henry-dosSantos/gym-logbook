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
    public var short: Double { max(0, ((target - loaded) * 1000).rounded() / 1000) }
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

    /// The fewest plates per side, heaviest first, that load `total` (in `unit`) or the closest weight under it.
    /// Unlimited plates of each size. Works in thousandths so 2.5 and 1.25 never drift.
    public static func load(_ total: Double, unit: String, bar: Double? = nil, plates: [Double]? = nil) -> PlateLoad {
        let barWeight = bar ?? Self.bar(unit)
        let sizes = (plates ?? standard(unit)).sorted(by: >)
        guard total.isFinite, total < 1_000_000 else { return PlateLoad(plates: [], loaded: barWeight, target: 0, bar: barWeight) }
        // A hair of tolerance so a weight converted between units (59.9999996 kg) still counts as 60.
        var side = Int((((total - barWeight) / 2) * 1000 + 0.01).rounded(.down))
        var out: [Double] = []
        for size in sizes {
            let step = Int((size * 1000).rounded())
            guard step > 0 else { continue }
            while side >= step {
                out.append(size)
                side -= step
            }
        }
        let loaded = barWeight + 2 * out.reduce(0, +)
        return PlateLoad(plates: out, loaded: loaded, target: total, bar: barWeight)
    }

    /// What to take off and put on each side for `next`, after the weights in `done` (oldest first). The first one is
    /// loaded the way `load` does; every one after it changes as few plates as it can: from 185 lb to 205 lb a 10 goes
    /// on, rather than the 25 off and a 35 on. Weights the plates don't make are passed
    /// over. Nil with nothing to go by, or when the plates don't make `next`.
    public static func change(to next: Double, after done: [Double], unit: String) -> PlateChange? {
        func exact(_ total: Double) -> Bool {
            let load = load(total, unit: unit)
            return load.target > 0 && !load.underBar && load.short == 0
        }
        guard exact(next) else { return nil }
        var side: [Double]?
        for total in done where exact(total) {
            side = side.map { moved($0, to: total, unit: unit) } ?? load(total, unit: unit).plates
        }
        return side.map { PlateChange(from: $0, to: moved($0, to: next, unit: unit)) }
    }

    /// The side for `total` with the fewest plates changed from `side`. Equal: the fewest plates on the bar.
    private static func moved(_ side: [Double], to total: Double, unit: String) -> [Double] {
        let bar = bar(unit), plain = load(total, unit: unit).plates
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
            guard rest > bar - 0.001 else { return }
            let add = load(max(bar, rest), unit: unit)
            guard add.short == 0 else { return }
            let plates = (kept + add.plates).sorted(by: >)
            let moves = side.count - kept.count + add.plates.count
            if (moves, plates.count) < (best.moves, best.plates.count) { best = (plates, moves) }
        }
        leave(0, [])
        return best.plates
    }
}
