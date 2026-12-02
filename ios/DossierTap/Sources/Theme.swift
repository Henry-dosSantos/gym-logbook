import SwiftUI
import UIKit

/// Black and white only. Semantic system colours, so the app is white on black in Dark Mode and black on white in
/// Light Mode, like Apple's own apps. No accent colour, gradients or shadows: depth comes from Liquid Glass.
/// The one exception is `reward`.
enum Theme {
    static let background = Color(uiColor: .systemBackground)
    static let text = Color.primary
    /// Apple's Dark Mode systemGreen. The deliberate single exception to black and white: it appears only in the
    /// finish reward (ring, check, new-best arrows) and the small check on Home's finished card.
    static let reward = Color(red: 48 / 255, green: 209 / 255, blue: 88 / 255)
    /// Grouped tiles behind the numbers (#1C1C1E in Dark Mode).
    static let tile = Color(uiColor: .secondarySystemBackground)

    /// Corner radii, all continuous (squircles).
    static let radiusLarge: CGFloat = 36
    static let radius: CGFloat = 26
    static let radiusSmall: CGFloat = 18

    static let squircle = RoundedRectangle(cornerRadius: radius, style: .continuous)
    static let squircleLarge = RoundedRectangle(cornerRadius: radiusLarge, style: .continuous)
    static let squircleSmall = RoundedRectangle(cornerRadius: radiusSmall, style: .continuous)

    /// The one spring every change rides on.
    static let spring = Animation.spring(duration: 0.42, bounce: 0.22)
    static let snappy = Animation.snappy(duration: 0.28)

    /// iOS's spring-like curve, cubic-bezier(0.32, 0.72, 0, 1), for the intro fade.
    static func ease(_ duration: Double) -> Animation { .timingCurve(0.32, 0.72, 0, 1, duration: duration) }

    /// Only for the giant numbers (weight and reps, timer, 1RM); callers pass a `@ScaledMetric` size.
    static func number(_ size: CGFloat) -> Font { .system(size: size, weight: .bold, design: .rounded) }

    /// Layout grid: 20 pt screen margins, 24 between sections, 12 within a group, 44 pt minimum tap targets.
    static let margin: CGFloat = 20
    static let section: CGFloat = 24
    static let group: CGFloat = 12
    static let tap: CGFloat = 44
}

// MARK: - Buttons

/// A haptic on touch-down (isPressed going false to true), the way Apple's own buttons tick. Nil means none.
private struct PressHaptic: ViewModifier {
    let feedback: SensoryFeedback?
    let isPressed: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if let feedback {
            content.sensoryFeedback(feedback, trigger: isPressed) { old, new in !old && new }
        } else {
            content
        }
    }
}

/// The main action: interactive Liquid Glass tinted solid in the text colour (white in Dark Mode) with a black
/// label. Being interactive glass, it stretches toward the finger and bounces back natively.
struct PrimaryButtonStyle: ButtonStyle {
    var height: CGFloat = 60
    var haptic: SensoryFeedback? = .impact(weight: .medium)
    /// False for a compact button that sits beside other things.
    var fullWidth = true
    var radius: CGFloat = 22

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        configuration.label
            .font(.title3.weight(.semibold))
            .fontDesign(.rounded)
            .foregroundStyle(Color.black)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, 20)
            .frame(maxWidth: fullWidth ? .infinity : nil, minHeight: height)
            .contentShape(shape)
            .glassEffect(.regular.tint(Theme.text).interactive(), in: shape)
            .modifier(PressHaptic(feedback: haptic, isPressed: configuration.isPressed))
    }
}

/// A secondary control: interactive glass in a squircle (steppers, wide secondary buttons).
struct GlassSquircleStyle: ButtonStyle {
    var height: CGFloat = 60
    var radius: CGFloat = Theme.radius
    var haptic: SensoryFeedback? = .impact(weight: .light)

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        configuration.label
            .font(.headline)
            .fontDesign(.rounded)
            .foregroundStyle(Theme.text)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, minHeight: height)
            .contentShape(shape)
            .glassEffect(.regular.interactive(), in: shape)
            .modifier(PressHaptic(feedback: haptic, isPressed: configuration.isPressed))
    }
}

/// A small secondary action: a glass capsule hugging its label, 44 pt tall.
struct GlassCapsuleStyle: ButtonStyle {
    var height: CGFloat = Theme.tap
    var fullWidth = false
    var haptic: SensoryFeedback? = .impact(weight: .light)

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .fontDesign(.rounded)
            .foregroundStyle(Theme.text)
            .lineLimit(1)
            .padding(.horizontal, 16)
            .frame(maxWidth: fullWidth ? .infinity : nil, minHeight: height)
            .contentShape(Capsule())
            .glassEffect(.regular.interactive(), in: Capsule())
            .modifier(PressHaptic(feedback: haptic, isPressed: configuration.isPressed))
    }
}

/// A round glass button for an icon.
struct GlassCircleStyle: ButtonStyle {
    var size: CGFloat = Theme.tap
    var haptic: SensoryFeedback? = .impact(weight: .light)

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .foregroundStyle(Theme.text)
            .frame(width: size, height: size)
            .contentShape(Circle())
            .glassEffect(.regular.interactive(), in: Circle())
            .modifier(PressHaptic(feedback: haptic, isPressed: configuration.isPressed))
    }
}

extension ButtonStyle where Self == PrimaryButtonStyle {
    static var primary: PrimaryButtonStyle { PrimaryButtonStyle() }
}

extension ButtonStyle where Self == GlassSquircleStyle {
    static var glassSquircle: GlassSquircleStyle { GlassSquircleStyle() }
}

extension ButtonStyle where Self == GlassCapsuleStyle {
    static var glassCapsule: GlassCapsuleStyle { GlassCapsuleStyle() }
}

// MARK: - Fluid drag

/// For tappable things that are not glass: the view follows the finger like a liquid, rubber-banded (it moves a
/// little, then resists), stretches along the drag, and springs back with a bounce on release, even for a tap.
/// The gesture is simultaneous, so the button's own tap still fires. Reduce Motion: no offset, no stretch.
struct FluidDrag: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drag: CGSize = .zero

    /// Rubber band: d = c * (1 - 1 / (|x| / c + 1)), sign kept.
    private static let reach: CGFloat = 14

    static func band(_ x: CGFloat) -> CGFloat {
        let c = reach
        let d = c * (1 - 1 / (abs(x) / c + 1))
        return x < 0 ? -d : d
    }

    func body(content: Content) -> some View {
        let horizontal = abs(drag.width) >= abs(drag.height)
        let stretch = min(max(abs(drag.width), abs(drag.height)), 60) / 600
        let along = 1 + stretch
        let across = 1 - stretch / 2
        content
            .scaleEffect(x: horizontal ? along : across, y: horizontal ? across : along)
            .offset(x: Self.band(drag.width), y: Self.band(drag.height))
            .simultaneousGesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        if !reduceMotion { drag = value.translation }
                    }
                    .onEnded { _ in
                        withAnimation(.spring(response: 0.38, dampingFraction: 0.55)) { drag = .zero }
                    }
            )
    }
}

extension View {
    /// Fluid, stretchy drag for tappable non-glass views. Never on views that already have interactive glass.
    func fluid() -> some View { modifier(FluidDrag()) }
}
