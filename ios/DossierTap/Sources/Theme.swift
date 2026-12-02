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

    static func number(_ size: CGFloat) -> Font { .system(size: size, weight: .bold, design: .rounded) }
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

/// The main action: a solid squircle in the text colour (white in Dark Mode) with the label knocked out.
struct PrimaryButtonStyle: ButtonStyle {
    var height: CGFloat = 76
    var haptic: SensoryFeedback? = .impact(weight: .medium)
    /// False for a compact button that sits beside other things.
    var fullWidth = true
    var fontSize: CGFloat = 21

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: fontSize, weight: .semibold, design: .rounded))
            .foregroundStyle(Theme.background)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, 20)
            .frame(maxWidth: fullWidth ? .infinity : nil, minHeight: height)
            .background(Theme.text, in: Theme.squircle)
            .contentShape(Theme.squircle)
            .scaleEffect(configuration.isPressed ? 0.965 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.spring(duration: 0.25, bounce: 0.35), value: configuration.isPressed)
            .modifier(PressHaptic(feedback: haptic, isPressed: configuration.isPressed))
    }
}

/// Everything else: Liquid Glass in a squircle that lights up and squishes under the finger.
struct GlassSquircleStyle: ButtonStyle {
    var height: CGFloat = 60
    var radius: CGFloat = Theme.radius
    var haptic: SensoryFeedback? = .impact(weight: .light)

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        configuration.label
            .font(.system(size: 17, weight: .semibold, design: .rounded))
            .foregroundStyle(Theme.text)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, minHeight: height)
            .contentShape(shape)
            .glassEffect(.regular.interactive(), in: shape)
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.spring(duration: 0.25, bounce: 0.35), value: configuration.isPressed)
            .modifier(PressHaptic(feedback: haptic, isPressed: configuration.isPressed))
    }
}

/// A round glass button for an icon.
struct GlassCircleStyle: ButtonStyle {
    var size: CGFloat = 44
    var haptic: SensoryFeedback? = .impact(weight: .light)

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: size * 0.4, weight: .semibold))
            .foregroundStyle(Theme.text)
            .frame(width: size, height: size)
            .contentShape(Circle())
            .glassEffect(.regular.interactive(), in: Circle())
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .animation(.spring(duration: 0.25, bounce: 0.4), value: configuration.isPressed)
            .modifier(PressHaptic(feedback: haptic, isPressed: configuration.isPressed))
    }
}

extension ButtonStyle where Self == PrimaryButtonStyle {
    static var primary: PrimaryButtonStyle { PrimaryButtonStyle() }
}

extension ButtonStyle where Self == GlassSquircleStyle {
    static var glassSquircle: GlassSquircleStyle { GlassSquircleStyle() }
}
