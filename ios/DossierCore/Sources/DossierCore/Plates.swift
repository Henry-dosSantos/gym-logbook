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
}
