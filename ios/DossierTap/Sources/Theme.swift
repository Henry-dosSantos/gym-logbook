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
    /// The rest timer's orange (the Clock app's), the second exception: only on the rest ring and its Live Activity.
    static let timer = LivePalette.timer
    /// Grouped tiles behind the numbers (#1C1C1E in Dark Mode).
    static let tile = Color(uiColor: .secondarySystemBackground)

    /// Corner radii, all continuous (squircles).
    static let radiusLarge: CGFloat = 36
    static let radius: CGFloat = 26
    static let radiusSmall: CGFloat = 18
    /// Every 60 pt action button (primary and wide secondary) shares this radius, so they morph into each other.
    static let radiusButton: CGFloat = 22
    static let actionHeight: CGFloat = 60

    static let squircle = RoundedRectangle(cornerRadius: radius, style: .continuous)
    static let squircleLarge = RoundedRectangle(cornerRadius: radiusLarge, style: .continuous)
    static let squircleSmall = RoundedRectangle(cornerRadius: radiusSmall, style: .continuous)

    /// The one spring every change rides on.
    static let spring = Animation.spring(duration: 0.42, bounce: 0.22)
    static let snappy = Animation.snappy(duration: 0.28)
    /// The weight and reps numbers rolling on − and +: quick enough to keep up with a held button.
    static let quick = Animation.snappy(duration: 0.14)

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

// MARK: - Glass

extension Glass {
    /// A choice in a row of choices (day capsules, chart ranges, weekdays): plain interactive glass, or tinted solid
    /// in the text colour when it is the selected one. One definition, so every chooser looks and reacts the same.
    static func choice(selected: Bool) -> Glass {
        selected ? .regular.tint(Theme.text).interactive() : .regular.interactive()
    }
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
    var height: CGFloat = Theme.actionHeight
    var haptic: SensoryFeedback? = .impact(weight: .medium)
    /// False for a compact button that sits beside other things.
    var fullWidth = true
    var radius: CGFloat = Theme.radiusButton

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
    var height: CGFloat = Theme.actionHeight
    var radius: CGFloat = Theme.radiusButton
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

// MARK: - Fluid press

/// Fluid press for tappable content that is not glass (rows, cards, the big numbers): it gives under the finger
/// and springs back past its size before settling, like Apple's own controls. It is driven by the button's press
/// state, not a drag gesture, so it never steals a scroll from the ScrollView it sits in. Glass buttons get the
/// stretch toward the finger natively from `.interactive()`.
struct FluidButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.965 : 1)
            .animation(configuration.isPressed ? .spring(duration: 0.18, bounce: 0)
                                               : .spring(response: 0.38, dampingFraction: 0.5),
                       value: configuration.isPressed)
            .modifier(PressHaptic(feedback: .impact(weight: .light), isPressed: configuration.isPressed))
    }
}

extension ButtonStyle where Self == FluidButtonStyle {
    static var fluid: FluidButtonStyle { FluidButtonStyle() }
}

// MARK: - Switch

/// The app's own switch, in place of the system one (which, tinted with the text colour, turned into a white pill
/// with a white knob in Dark Mode). On: a solid track in the text colour with a knob in the background colour, so
/// the knob always shows. Off: a grey track with a white knob. The whole row toggles, and the knob springs across.
struct DossierToggleStyle: ToggleStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        Button {
            withAnimation(reduceMotion ? nil : .spring(duration: 0.3, bounce: 0.25)) { configuration.isOn.toggle() }
        } label: {
            HStack {
                configuration.label
                    .foregroundStyle(Theme.text)
                Spacer(minLength: 12)
                ZStack(alignment: configuration.isOn ? .trailing : .leading) {
                    Capsule()
                        .fill(configuration.isOn ? Theme.text : Color(uiColor: .systemGray4))
                    Circle()
                        .fill(configuration.isOn ? Theme.background : Color.white)
                        .padding(3)
                }
                .frame(width: 52, height: 32)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: configuration.isOn)
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) { configuration.label }
        }
    }
}

extension ToggleStyle where Self == DossierToggleStyle {
    static var dossier: DossierToggleStyle { DossierToggleStyle() }
}
