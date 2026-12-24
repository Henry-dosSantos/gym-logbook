import SwiftUI
import DossierCore

/// One side of a barbell loaded for the weight being typed, in the Weight card and the set card. The heaviest
/// plates sit next to the collar.
/// A lb / kg switch picks the plates: a weight that kg plates can't hit exactly loads the closest one under it and
/// says how far off it is. Colored plates in the Colored look, white and gray in Plain.
struct BarLoader: View {
    /// The weight typed, in `weightUnit`. Nil (nothing typed, bodyweight, Max) shows the empty bar.
    let weight: Double?
    let weightUnit: String
    /// How much height it may take. The cards it sits in stand on the keypad, and on a short screen (an iPhone Duo
    /// closed, an iPhone SE) the full drawing made the card taller than the room above the keypad: it was squeezed
    /// while it rose, its plates jumped as it landed, and the rest of the card ended up behind the keypad.
    var fit = Fit.full

    typealias Fit = BarbellView.Fit

    @EnvironmentObject private var model: AppModel
    @Environment(\.horizontalSizeClass) private var hSize
    @Environment(\.dynamicTypeSize) private var typeSize
    /// The plates' unit; nil until it starts on the weight's own unit.
    @State private var unit: String?

    private var plateUnit: String { unit ?? weightUnit }

    /// The typed weight in the plates' unit.
    private var target: Double? {
        guard let weight else { return nil }
        return plateUnit == weightUnit ? weight : weight * (plateUnit == "kg" ? 0.45359237 : 1 / 0.45359237)
    }

    private var load: PlateLoad { Plates.load(target ?? Plates.bar(plateUnit), unit: plateUnit) }

    var body: some View {
        Group {
            if fit == .row { row } else { stack }
        }
        .foregroundStyle(Theme.text)
    }

    private var stack: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Each side")
                    .font(.body.weight(.semibold))
                Spacer(minLength: 8)
                UnitSwitch(unit: Binding(get: { plateUnit }, set: { unit = $0 }))
            }
            // The open Duo's card is wide: the sum goes beside the plates, which keeps the card above the keypad. Under
            // the plates in a card on one half of the phone, and for a bar too long to show whole beside it.
            if hSize == .regular && !typeSize.isAccessibilitySize {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 20) {
                        drawing
                        words(centered: false).frame(width: 230, alignment: .leading)
                    }
                    .frame(minWidth: 520)
                    VStack(alignment: .leading, spacing: 10) { drawing; words(centered: true) }
                }
            } else {
                drawing
                words(centered: true)
            }
        }
    }

    private var drawing: some View {
        BarbellView(plates: load.plates, unit: plateUnit, colored: model.prefs.weekColors, fit: fit)
            .accessibilityHidden(fit != .row)
    }

    /// The plates' numbers stand under them, so only an empty bar is named.
    private func words(centered: Bool) -> some View {
        VStack(alignment: centered ? .center : .leading, spacing: 4) {
            if load.plates.isEmpty {
                Text(sum)
                    .font(.title3.weight(.bold))
                    .transition(Theme.unfold)
            }
            Text(status)
                .font(.body.weight(.medium))
                .fixedSize(horizontal: false, vertical: true)
                .rolls(status)
        }
        .multilineTextAlignment(centered ? .center : .leading)
        .frame(maxWidth: centered ? .infinity : nil)
        .fontDesign(.rounded)
        .animation(Theme.quick, value: sum)
        .animation(Theme.quick, value: status)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Each side: \(sum). \(status)")
    }

    /// The plates' numbers under them say the sum; only a load that comes up light gets a word, under the switch.
    private var row: some View {
        HStack(spacing: 10) {
            drawing
                .accessibilityLabel("Each side: \(sum). \(status)")
            VStack(alignment: .trailing, spacing: 2) {
                UnitSwitch(unit: Binding(get: { plateUnit }, set: { unit = $0 }))
                if let light {
                    Text(light)
                        .font(.caption2.weight(.semibold))
                        .fontDesign(.rounded)
                        .foregroundStyle(Theme.mid)
                        .fixedSize()
                        .contentTransition(.numericText())
                        .transition(Theme.grow(.trailing))
                }
            }
            .animation(Theme.quick, value: light)
        }
    }

    /// "2 lb light" when the plates can't make the typed weight, "Under the bar" below the empty bar.
    private var light: String? {
        if load.underBar { return "Under the bar" }
        return load.short > 0 ? "\(Self.short(load.short)) \(plateUnit) light" : nil
    }

    /// "45 + 45 + 10", or "Empty bar".
    private var sum: String {
        load.plates.isEmpty ? "Empty bar" : load.plates.map(jsNumber).joined(separator: " + ")
    }

    /// "245 lb = 111.13 kg", then how far under the typed weight the closest load is ("110 kg = 242.51 lb, 1.1 kg light").
    private var status: String {
        let u = plateUnit
        if load.underBar { return "Lighter than the \(jsNumber(load.bar)) \(u) bar" }
        let other = u == "kg" ? "lb" : "kg"
        let converted = load.loaded * (other == "kg" ? 0.45359237 : 1 / 0.45359237)
        let both = "\(Self.short(load.loaded)) \(u) = \(Self.short(converted)) \(other)"
        guard load.short > 0 else { return both }
        return "\(both), \(Self.short(load.short)) \(u) light"
    }

    private static func short(_ n: Double) -> String { jsNumber((n * 100).rounded() / 100) }
}

/// lb | kg, for the plates only: the weight typed keeps its own unit.
private struct UnitSwitch: View {
    @Binding var unit: String

    var body: some View {
        HStack(spacing: 2) {
            option("lb")
            option("kg")
        }
        .padding(3)
        .background(Theme.text.opacity(0.1), in: Capsule())
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Plates in")
    }

    private func option(_ value: String) -> some View {
        let on = unit == value
        return Button {
            withAnimation(Theme.snappy) { unit = value }
        } label: {
            Text(value)
                .font(.body.weight(.bold))
                .fontDesign(.rounded)
                .frame(minWidth: 48, minHeight: Theme.tap)
                .picked(on, in: Capsule(), off: .clear)
                .contentShape(Capsule())
        }
        .buttonStyle(.press)
        .accessibilityLabel(value == "kg" ? "Kilograms" : "Pounds")
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// A whole barbell seen from the side, for the plates button on the weight tile.
struct BarbellGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 24
        let x0 = rect.midX - 12 * s, y0 = rect.midY - 12 * s
        func r(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ c: CGFloat) -> CGRect {
            CGRect(x: x0 + x * s, y: y0 + y * s, width: w * s, height: h * s)
        }
        var p = Path()
        p.addRoundedRect(in: r(1, 11.1, 22, 1.8, 0), cornerSize: CGSize(width: 0.9 * s, height: 0.9 * s))
        for (x, y, w, h) in [(4.0, 6.0, 2.6, 12.0), (7.2, 8.5, 1.8, 7.0), (17.4, 6.0, 2.6, 12.0), (15.0, 8.5, 1.8, 7.0)] {
            p.addRoundedRect(in: r(x, y, w, h, 0), cornerSize: CGSize(width: 0.9 * s, height: 0.9 * s))
        }
        return p
    }
}

/// Lifts that get the bar loader: barbell lifts, and names that don't say what they're done with.
func loadsPlates(_ name: String?) -> Bool {
    guard let name else { return false }
    let kind = equipment(name)
    return kind == .barbell || kind == nil
}
