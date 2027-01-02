import DossierCore
import SwiftUI

// Settings > Workout colors > Custom: the card a workout opens, with a color wheel and a slider for how bright it is.
// The color is saved as it is chosen, the same in Light and Dark. Words on it, its outline and its edge see to it
// themselves that they can be read on any color (DayMark.swift).

/// The workout whose color is being chosen.
struct ColorToChoose: Identifiable {
    let name: String
    /// What it has now.
    let hex: Int
    var id: String { name }
}

/// Saved by Done.
struct ColorWheelCard: View {
    @CloseCard private var dismiss
    let name: String
    let onSave: (Int) -> Void
    private let start: Int
    @State private var color: WheelColor
    @Environment(\.cardShort) private var short
    @Environment(\.cardScreen) private var screen

    init(_ chosen: ColorToChoose, onSave: @escaping (Int) -> Void) {
        name = chosen.name
        start = chosen.hex
        self.onSave = onSave
        _color = State(initialValue: WheelColor(hex: chosen.hex))
    }

    var body: some View {
        // Above the crease of an iPhone Duo on a table there is half the height: the wheel goes beside the rest.
        let beside = short && screen >= 720
        let wheel = ColorWheel(color: $color)
            .frame(width: beside ? 170 : short ? 200 : 240, height: beside ? 170 : short ? 200 : 240)
        SheetCard(title: "Color", onCancel: { dismiss() }, onConfirm: {
            let hex = color.hex
            dismiss { if hex != start { onSave(hex) } }
        }) {
            if beside {
                HStack(spacing: Theme.inset) {
                    wheel
                    VStack(alignment: .leading, spacing: Theme.group) {
                        title
                        ColorSample(hex: color.hex)
                        BrightnessSlider(color: $color)
                    }
                }
            } else {
                VStack(spacing: Theme.block) {
                    title.frame(maxWidth: .infinity, alignment: .leading)
                    ColorSample(hex: color.hex)
                    wheel
                    BrightnessSlider(color: $color)
                }
            }
        }
    }

    private var title: some View {
        Text(name).font(.headline).fixedSize(horizontal: false, vertical: true)
    }
}

/// The color as the week and History will show it: a done day and a planned one.
private struct ColorSample: View {
    let hex: Int

    var body: some View {
        let color = Color(saved: hex)
        HStack(spacing: Theme.near) {
            day("Done", done: true, color)
            day("Planned", done: false, color)
        }
        .padding(Theme.near)
        .background(Theme.tile, in: RoundedRectangle(cornerRadius: Theme.radiusSmall + 8, style: .continuous))
        .accessibilityHidden(true)
    }

    private func day(_ word: String, done: Bool, _ color: Color) -> some View {
        let line = color.readable(on: Theme.tile)
        return Text(word)
            .font(.subheadline.weight(.semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .foregroundStyle(done ? color.inkOnTop : line)
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: 36)
            .background { DayMark(shape: Capsule(), done: done, fill: color, line: line, behind: Theme.tile) }
    }
}

/// Every hue around it, paler toward the middle. The finger may leave it once it has hold of the color.
private struct ColorWheel: View {
    @Binding var color: WheelColor
    @State private var held = false
    @GestureState private var touching = false

    /// Pure colors a sixth of a turn apart. Between two of them the gradient passes through just what `WheelColor` says.
    private static let hues = [0xFF0000, 0xFFFF00, 0x00FF00, 0x00FFFF, 0x0000FF, 0xFF00FF, 0xFF0000].map { Color(saved: $0) }

    var body: some View {
        GeometryReader { geo in
            let radius = min(geo.size.width, geo.size.height) / 2
            let spot = color.spot
            ZStack {
                Circle().fill(AngularGradient(colors: Self.hues, center: .center))
                Circle().fill(RadialGradient(colors: [.white, .white.opacity(0)], center: .center, startRadius: 0, endRadius: radius))
                // As dark as the slider says, but never so dark that the hues can't be told apart.
                Circle().fill(.black).opacity(min(0.8, 1 - color.brightness))
                Circle().strokeBorder(Theme.edge, lineWidth: 1)
                ColorHandle(hex: color.hex, held: touching)
                    .position(x: radius + spot.x * radius, y: radius + spot.y * radius)
            }
            .contentShape(Circle())
            .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .local)
                .updating($touching) { _, on, _ in on = true }
                .onChanged { finger in
                    guard radius > 0 else { return }
                    // Landed somewhere else, the handle glides there; from then on it is under the finger.
                    withAnimation(held ? nil : Theme.quick) {
                        color.move(toX: (finger.location.x - radius) / radius, y: (finger.location.y - radius) / radius)
                    }
                    held = true
                })
            // Also when the system takes the touch away.
            .onChange(of: touching) { _, on in if !on { held = false } }
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityRepresentation {
            VStack {
                Slider(value: $color.hue, in: 0...1, step: 0.02) { Text("Hue") }
                Slider(value: $color.saturation, in: 0...1, step: 0.05) { Text("Color strength") }
            }
        }
    }
}

/// From black to the color at its brightest.
private struct BrightnessSlider: View {
    @Binding var color: WheelColor
    @State private var held = false
    @GestureState private var touching = false
    private let height: CGFloat = 34

    var body: some View {
        GeometryReader { geo in
            let way = max(1, geo.size.width - height)
            let brightest = WheelColor(hue: color.hue, saturation: color.saturation, brightness: 1).hex
            ZStack {
                Capsule().fill(LinearGradient(colors: [.black, Color(saved: brightest)],
                                              startPoint: UnitPoint(x: height / 2 / max(1, geo.size.width), y: 0.5),
                                              endPoint: UnitPoint(x: 1 - height / 2 / max(1, geo.size.width), y: 0.5)))
                    .overlay { Capsule().strokeBorder(Theme.edge, lineWidth: 1) }
                    .frame(height: height)
                ColorHandle(hex: color.hex, held: touching)
                    .position(x: height / 2 + color.brightness * way, y: geo.size.height / 2)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .local)
                .updating($touching) { _, on, _ in on = true }
                .onChanged { finger in
                    withAnimation(held ? nil : Theme.quick) {
                        color.brightness = min(1, max(0, (finger.location.x - height / 2) / way))
                    }
                    held = true
                })
            .onChange(of: touching) { _, on in if !on { held = false } }
        }
        .frame(height: Theme.tap)
        .accessibilityRepresentation {
            Slider(value: $color.brightness, in: 0...1, step: 0.05) { Text("Brightness") }
        }
    }
}

/// What the finger moves, filled with the color it stands for. Its white ring has a dark edge, so it shows on any color.
private struct ColorHandle: View {
    let hex: Int
    let held: Bool

    var body: some View {
        Circle().fill(Color(saved: hex))
            .overlay { Circle().strokeBorder(.white, lineWidth: 3) }
            .overlay { Circle().strokeBorder(.black.opacity(0.35), lineWidth: 0.5) }
            .frame(width: 30, height: 30)
            .shadow(color: .black.opacity(0.3), radius: 3, y: 1)
            .scaleEffect(held && !Theme.reduceMotion ? 1.25 : 1)
            .animation(Theme.pop, value: held)
    }
}
