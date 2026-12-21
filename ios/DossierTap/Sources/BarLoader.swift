import SwiftUI
import UIKit
import DossierCore

/// One side of a barbell loaded for the weight being typed, in the Weight card and the set card. The plates go on
/// heaviest first next to the collar and slide on one after another; the bar ends a short way past the last plate.
/// A lb / kg switch picks the plates: a weight that kg plates can't hit exactly loads the closest one under it and
/// says how far off it is. Colored plates in the Colored look, white and gray in Plain.
struct BarLoader: View {
    /// The weight typed, in `weightUnit`. Nil (nothing typed, bodyweight, Max) shows the empty bar.
    let weight: Double?
    let weightUnit: String

    @EnvironmentObject private var model: AppModel
    /// The plates' unit; nil until it starts on the weight's own unit.
    @State private var unit: String?
    @State private var shown: [ShownPlate] = []
    @State private var loading: Task<Void, Never>?

    private var plateUnit: String { unit ?? weightUnit }

    /// The typed weight in the plates' unit.
    private var target: Double? {
        guard let weight else { return nil }
        return plateUnit == weightUnit ? weight : weight * (plateUnit == "kg" ? 0.45359237 : 1 / 0.45359237)
    }

    private var load: PlateLoad { Plates.load(target ?? Plates.bar(plateUnit), unit: plateUnit) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Each side")
                    .font(.body.weight(.semibold))
                Spacer(minLength: 8)
                UnitSwitch(unit: Binding(get: { plateUnit }, set: { unit = $0 }))
            }
            ScrollView(.horizontal, showsIndicators: false) {
                BarDrawing(plates: shown, colored: model.prefs.weekColors)
                    .padding(.vertical, 2)
            }
            .scrollBounceBehavior(.basedOnSize)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(sum)
                    .font(.title3.weight(.bold))
                    .contentTransition(.interpolate)
                Text(status)
                    .font(.body.weight(.medium))
                    .contentTransition(.interpolate)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .fontDesign(.rounded)
            .accessibilityElement(children: .combine)
        }
        .foregroundStyle(Theme.text)
        .onAppear { place(animated: false) }
        .onChange(of: load.plates) { place(animated: true) }
        .onChange(of: plateUnit) { place(animated: true) }
        .onDisappear { loading?.cancel() }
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

    /// Takes off the plates that changed, then puts the new ones on one at a time.
    private func place(animated: Bool) {
        loading?.cancel()
        let want = load.plates.map { PlateSpec(size: $0, unit: plateUnit) }
        var keep = 0
        while keep < shown.count, keep < want.count, shown[keep].spec == want[keep] { keep += 1 }
        // Reduce Motion: the plates change in place, with no slide.
        guard animated, !UIAccessibility.isReduceMotionEnabled else {
            if animated, shown.map(\.spec) != want { Haptics.lightTap() }
            shown = want.map { ShownPlate(spec: $0) }
            return
        }
        let removing = keep < shown.count
        if removing {
            withAnimation(Theme.motion(Self.slide)) { shown.removeSubrange(keep...) }
        }
        let adding = want[keep...]
        // One tap for the whole change, not one per plate: typing or holding + would buzz in bursts.
        if removing || !adding.isEmpty { Haptics.lightTap() }
        guard !adding.isEmpty else { return }
        loading = Task { @MainActor in
            for (i, spec) in adding.enumerated() {
                if i > 0 || removing { try? await Task.sleep(for: .milliseconds(60)) }
                if Task.isCancelled { return }
                withAnimation(Theme.motion(Self.slide)) { shown.append(ShownPlate(spec: spec)) }
            }
        }
    }

    /// Its own curve: a heavier spring reads as a plate sliding on. A fade under Reduce Motion (`Theme.motion`).
    static let slide = Animation.spring(duration: 0.45, bounce: 0.24)
}

private struct PlateSpec: Equatable {
    let size: Double
    let unit: String
}

private struct ShownPlate: Identifiable, Equatable {
    let id = UUID()
    let spec: PlateSpec
}

/// The bar, collar and plates. Every plate sits in a column with its number under it, so the numbers are always
/// on one line, and each column is at least as wide as its number.
private struct BarDrawing: View {
    let plates: [ShownPlate]
    let colored: Bool

    /// The tallest plate's height; the others are a share of it.
    @ScaledMetric(relativeTo: .body) private var fullHeight: CGFloat = 116
    /// Shorter plates on a short screen (iPhone SE): the Weight card with its plates and the keypad under it must
    /// fit the screen. Too tall, the card was squeezed while it rose on the keypad and its plates jumped as it
    /// landed, with its top ending under the status bar.
    private var tallest: CGFloat {
        let screen = (UIApplication.shared.connectedScenes.first as? UIWindowScene)?.screen.bounds
        return (screen.map { min($0.width, $0.height) < 400 && max($0.width, $0.height) < 700 } ?? false)
            ? fullHeight * 0.66 : fullHeight
    }
    private let gap: CGFloat = 2

    var body: some View {
        HStack(alignment: .top, spacing: gap) {
            // A short stub of bar, then the collar.
            Color.clear.frame(width: 10, height: tallest)
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(Color(light: 0x8E8E93, dark: 0x8E8E93))
                .frame(width: 10, height: 30)
                .frame(height: tallest)
            ForEach(plates) { plate in
                column(plate.spec)
                    .transition(Theme.transition(.asymmetric(insertion: .offset(x: 44).combined(with: .opacity),
                                            removal: .offset(x: 56).combined(with: .opacity))))
            }
            // The sleeve ends just past the last plate.
            Color.clear.frame(width: 12, height: tallest)
        }
        .background(alignment: .topLeading) {
            Capsule()
                .fill(Color(light: 0x8E8E93, dark: 0x636366))
                .frame(height: 10)
                .padding(.top, tallest / 2 - 5)
        }
    }

    private func column(_ spec: PlateSpec) -> some View {
        let look = PlateLook(spec)
        let height = tallest * look.height
        let fill = colored ? look.color : look.plain
        return VStack(spacing: 6) {
            RoundedRectangle(cornerRadius: min(look.thickness, height) * 0.24, style: .continuous)
                .fill(fill)
                .overlay {
                    RoundedRectangle(cornerRadius: min(look.thickness, height) * 0.24, style: .continuous)
                        .strokeBorder(Theme.text.opacity(0.16), lineWidth: 1)
                }
                .frame(width: look.thickness, height: height)
                .frame(height: tallest)
            Text(jsNumber(spec.size))
                .font(.system(size: 15, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(Theme.text)
                .fixedSize()
        }
        .frame(minWidth: look.thickness)
    }
}

/// How a plate is drawn: the "easy to read" sizes Henry picked. Real order and proportions for the big plates; the
/// small ones are kept big enough to see and to fit their number.
private struct PlateLook {
    let height: CGFloat
    let thickness: CGFloat
    let color: Color
    let plain: Color

    private static let blue = Color(hex: 0x2F6BFF), yellow = Color(hex: 0xFFCC00), green = Color(hex: 0x30D158),
                       red = Color(hex: 0xFF453A), white = Color(hex: 0xF2F2F7), silver = Color(hex: 0xAEAEB2)
    /// Plain: the big plates near white (a light gray in Light mode), the change plates a mid gray.
    private static let plainBig = Color(light: 0xC7C7CC, dark: 0xE5E5EA)
    private static let plainSmall = Color(light: 0x8E8E93, dark: 0x8E8E93)

    init(_ spec: PlateSpec) {
        let lb = spec.unit != "kg"
        // Competition colors for kg; lb plates have no standard, so the closest lb plate takes the kg color.
        switch (lb, spec.size) {
        case (true, 45):   (height, thickness, color) = (1, 44, Self.blue)
        case (true, 35):   (height, thickness, color) = (0.88, 40, Self.yellow)
        case (true, 25):   (height, thickness, color) = (0.76, 36, Self.green)
        case (true, 10):   (height, thickness, color) = (0.62, 30, Self.white)
        case (true, 5):    (height, thickness, color) = (0.5, 26, Self.red)
        case (true, _):    (height, thickness, color) = (0.4, 28, Self.silver)
        case (false, 25):  (height, thickness, color) = (1, 44, Self.red)
        case (false, 20):  (height, thickness, color) = (0.94, 42, Self.blue)
        case (false, 15):  (height, thickness, color) = (0.86, 38, Self.yellow)
        case (false, 10):  (height, thickness, color) = (0.74, 34, Self.green)
        case (false, 5):   (height, thickness, color) = (0.58, 28, Self.white)
        case (false, 2.5): (height, thickness, color) = (0.46, 28, Self.red)
        default:           (height, thickness, color) = (0.4, 36, Self.silver)
        }
        plain = spec.size >= 10 ? Self.plainBig : Self.plainSmall
    }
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
                .foregroundStyle(on ? Theme.onText : Theme.text)
                .frame(minWidth: 48, minHeight: Theme.tap)
                .background { if on { Capsule().fill(Theme.text) } }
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
