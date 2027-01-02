import DossierCore
import SwiftUI
import UIKit

/// Black and white only. Semantic system colours, so the app is white on black in Dark Mode and black on white in
/// Light Mode (Settings > Appearance; Dark by default), like Apple's own apps. No accent colour, gradients or shadows: depth comes from Liquid Glass.
/// The one exception is `reward`.
enum Theme {
    /// The page, and the card a sheet is: black in Dark, Apple's light gray in Light, with white tiles on it (Henry,
    /// 2026-12-30: white glass on a white page hardly showed).
    static let background = Color(uiColor: .systemGroupedBackground)
    static let text = Color.primary
    /// The same color for a filled shape in a split view's list column (Progress beside its chart, an open Duo): there
    /// the system greys out shapes filled with `Color.primary`, though text, symbols and outlines stay bright. The same
    /// for a shape inside glass (the period picked under a chart).
    static let ink = Color(uiColor: .label)
    /// The label on something filled with `text` (a selected chip, the primary button): black in Dark Mode,
    /// white in Light Mode.
    static let onText = Color(uiColor: .systemBackground)
    /// Apple's systemGreen, its darker one in Light Mode: the bright one was hard to see on white. Only a finished
    /// workout and a reached goal. What stands on it is `onText`.
    static let success = Color(light: 0x248A3D, dark: 0x30D158, lightStrong: 0x1A6B2E)
    /// Same green. Older call sites; new ones use `success`.
    static let reward = success
    /// Shared with the rest timer and Live Activity.
    static let accent = Color(light: 0xFF9F0A, dark: 0xFF9F0A, lightStrong: 0xC75400)
    /// "Completed" on Today: the finish summary's orange, darker in Light Mode so it stays readable on a tile.
    static let finished = Color(light: 0xB84E00, dark: 0xFF9F0A, lightStrong: 0x8A3800, darkStrong: 0xFFB340)
    /// The accent as words and symbols. `accent`, `warmup` and `timer` are for fills, lines and dots: on white their orange
    /// is too pale to read (2:1).
    static let accentInk = finished
    /// Words on something filled with the bright orange, in Dark and Light: white on it is too pale.
    static let onAccent = Color.black
    /// The "Rest over" pill: solid, so the time reads over whatever scrolls under it (white Log set too).
    static let restOver = Color(light: 0xA84600, dark: 0xFF9F0A)
    static let restOverFill = Color(light: 0xFFF1E0, dark: 0x2B1C05)
    /// Warm-up mode on the workout screen: its tiles and button.
    static let warmup = accent
    static let timer = accent
    /// A little brighter than `.secondary`, for the line read while logging a set.
    static let mid = Color.primary.opacity(0.72)
    /// Grouped tiles behind the numbers: #1C1C1E in Dark Mode, white in Light.
    static let tile = Color(uiColor: .secondarySystemGroupedBackground)
    /// What stands out of the way in a tile: a step lighter than it in Dark, the page's gray in Light.
    static let well = Color(uiColor: .tertiarySystemGroupedBackground)

    /// The hairline around a card or menu that lies over the page.
    static let edge = line(0.16, strong: 0.6)
    /// The outline of a button or pill with no fill.
    static let outline = line(0.35, strong: 0.7)

    /// A thin or faint thing in the text color, `opacity` strong: more of it under Increase Contrast.
    static func line(_ opacity: Double, strong: Double) -> Color {
        Color(uiColor: UIColor { traits in
            UIColor.label.resolvedColor(with: traits).withAlphaComponent(traits.accessibilityContrast == .high ? strong : opacity)
        })
    }

    /// Corner radii, all continuous (squircles).
    static let radiusLarge: CGFloat = 36
    static let radius: CGFloat = 26
    static let radiusSmall: CGFloat = 18
    /// The step buttons in the weight and reps tiles: the tile's corner less the 10 pt between them, so the two curves run
    /// side by side.
    static let radiusInLarge: CGFloat = radiusLarge - 10
    /// The larger week tiles.
    static let radiusMedium: CGFloat = 22
    /// Every wide action button is a capsule, as Apple's large buttons are: the main one 60 pt, the others 48.
    static let actionHeight: CGFloat = 60
    static let secondHeight: CGFloat = 48
    static let radiusButton: CGFloat = actionHeight / 2
    static let radiusSecond: CGFloat = secondHeight / 2

    static let squircle = RoundedRectangle(cornerRadius: radius, style: .continuous)
    static let squircleLarge = RoundedRectangle(cornerRadius: radiusLarge, style: .continuous)
    static let squircleSmall = RoundedRectangle(cornerRadius: radiusSmall, style: .continuous)

    /// The motion system: three named curves. Each one turns into a short cross-fade timing (no travel, no bounce)
    /// when Reduce Motion is on, so every call site respects it without its own check.
    /// `move`: things that change place or size (cards, rows, pages). The one spring every change rides on.
    static var move: Animation { reduceMotion ? fade : .spring(duration: 0.34, bounce: 0.16) }
    /// `pop`: small state changes (a chip, a toggle, a label swap).
    static var pop: Animation { reduceMotion ? fade : .snappy(duration: 0.24) }
    /// `fade`: what `move` and `pop` become under Reduce Motion, and the choices in Settings (`choicesFade`).
    static let fade = Animation.easeInOut(duration: 0.2)
    /// Older names for `move` and `pop`, kept so existing call sites read the same.
    static var spring: Animation { move }
    static var snappy: Animation { pop }
    /// The weight and reps numbers rolling on − and +: quick enough to keep up with a held button.
    static var quick: Animation { reduceMotion ? fade : .snappy(duration: 0.14) }

    /// Reduce Motion, read live so a change in Settings applies at once (views can also pass their environment value).
    static var reduceMotion: Bool { UIAccessibility.isReduceMotionEnabled }

    /// For a curve that must stay its own (a long chart zoom, a timed fill): the curve, or under Reduce Motion
    /// a fade (`nil` with `instant`, for scroll jumps and other moves that should just happen).
    static func motion(_ animation: Animation, reduce: Bool = Theme.reduceMotion, instant: Bool = false) -> Animation? {
        guard reduce else { return animation }
        return instant ? nil : fade
    }

    /// A transition that travels or scales, or a plain cross-fade under Reduce Motion.
    static func transition(_ transition: AnyTransition) -> AnyTransition {
        reduceMotion ? .opacity : transition
    }

    /// iOS's spring-like curve, cubic-bezier(0.32, 0.72, 0, 1).
    static func ease(_ duration: Double) -> Animation { .timingCurve(0.32, 0.72, 0, 1, duration: duration) }

    /// Only for the giant numbers (weight and reps, timer, 1RM); callers pass a `@ScaledMetric` size.
    static func number(_ size: CGFloat) -> Font { .system(size: size, weight: .bold, design: .rounded) }

    /// Layout grid, as in Apple's own Settings (measured on an iPhone): cards 16 pt from the screen's edge, their words 20
    /// inside them, rows 52. Then 8 between things that belong together, 16 between blocks, 24 before a heading. 44 pt is
    /// the least to touch.
    static let margin: CGFloat = 16
    static let inset: CGFloat = 20
    static let row: CGFloat = 52
    static let near: CGFloat = 8
    static let block: CGFloat = 16
    static let section: CGFloat = 24
    static let group: CGFloat = 12
    static let tap: CGFloat = 44
}

// MARK: - Turning pages

/// Which way a page last turned, and how far a page travels. A class: a page on its way out reads the
/// direction as it leaves. Held as a value it would keep the one it came in with, and leave by the wrong side after a
/// change of direction.
@MainActor final class PageWay {
    var forward = true
    /// More than the widest iPhone until it is measured (`holdsPages`).
    var width: CGFloat = 480
    private var last: Int?
    /// Where the page that came in last is drawn right now, in pages: 0 in its place, 1 one page to the right.
    fileprivate var side: CGFloat = 0
    /// Where the next one sets off: right behind that one, however far it has come. A page to the side of the screen, as
    /// it was, a second quick tap laid the new page over the one still coming in.
    fileprivate var start: CGFloat {
        let way: CGFloat = forward ? 1 : -1
        return way * min(5, max(1, 1 + way * side))
    }

    /// The page numbered by its place (a month's index): the direction follows from where the last one was, however
    /// the change came about.
    func turned(to place: Int) -> Int {
        if let last, last != place { forward = place > last }
        last = place
        return place
    }
}

/// A month in a calendar, turned like a page: the new one comes in from the side it lies on as the old one leaves by
/// the other. Faded in place, two months' numbers were drawn over each other.
private struct PageTurn: Transition {
    let way: PageWay
    var cuts = false

    func body(content: Content, phase: TransitionPhase) -> some View {
        let side: CGFloat = switch phase {
        case .willAppear: way.start
        case .identity: 0
        case .didDisappear: way.forward ? -1 : 1
        }
        content.modifier(TurnStep(side: side, stays: phase.isIdentity, way: way, cuts: cuts))
    }
}

/// `cuts`: a name that gives its place to the next one is cut off at the room the name has, so a long one never crosses
/// the buttons beside it.
private struct TurnStep: ViewModifier, Animatable {
    /// How far off its place: 0 in it, 1 away to the right, -1 to the left.
    var side: CGFloat
    /// On its way in, or in its place.
    let stays: Bool
    let way: PageWay
    let cuts: Bool
    var animatableData: CGFloat {
        get { side }
        set { side = newValue }
    }

    private func note() { if stays { way.side = side } }

    func body(content: Content) -> some View {
        let _ = note()
        if cuts {
            content.offset(x: side * way.width).clipShape(NameRoom(moves: side != 0))
        } else {
            content.offset(x: side * way.width)
        }
    }
}

/// What a name on its way may cover: from past the screen's left edge to its own right end, where the buttons begin, a
/// place the offset doesn't move. In its place nothing is cut. Not animated: an inset that grew with the slide let the
/// leaving name run over the buttons and cut the first letters of the one coming back.
private struct NameRoom: Shape {
    let moves: Bool
    func path(in rect: CGRect) -> Path {
        guard moves else { return Path(rect.insetBy(dx: -400, dy: -400)) }
        return Path(CGRect(x: rect.minX - 60, y: rect.minY, width: rect.width + 60, height: rect.height))
    }
}

extension AnyTransition {
    /// Without the page's bounce: past its place, the new name's first letters were cut off at the edge for a moment.
    @MainActor static func push(_ way: PageWay) -> AnyTransition {
        AnyTransition(PageTurn(way: way, cuts: true)).animation(.smooth(duration: 0.3))
    }
    @MainActor static func turn(_ way: PageWay) -> AnyTransition { AnyTransition(PageTurn(way: way)) }
}

extension View {
    /// This view is page number `page`: a new number, set with an animation, turns to it.
    func turnsPage(_ page: Int, _ way: PageWay) -> some View {
        id(page).transition(Theme.transition(.turn(way)))
    }

    /// A card in a list that opens and closes: what unfolds is cut off at its edge and travels with it. When one card
    /// opened as another closed above it, the new rows stood in their final place at once and the card's own title
    /// slid through them.
    func unfolds(in shape: RoundedRectangle) -> some View {
        clipShape(shape).geometryGroup()
    }

    /// Around the pages: cuts them off at its own edges, `margin` further out at the sides.
    func holdsPages(_ way: PageWay, margin: CGFloat = 0) -> some View {
        padding(.horizontal, margin)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { way.width = $0 }
            .clipped()
            .padding(.horizontal, -margin)
    }
}

// MARK: - Glass

extension Glass {
    /// A choice in a row of choices (day capsules, chart ranges, weekdays): plain glass, or tinted solid in the text
    /// colour when it is the selected one. One definition, so every chooser looks and reacts the same. Not
    /// `.interactive()`: see `GlassPress`. Its button gives under the finger with `.glassPress`.
    static func choice(selected: Bool) -> Glass {
        selected ? .regular.tint(Theme.text) : .regular
    }
}

/// How a glass control inside scrolling content answers a touch: it swells a little and springs back, driven by the
/// button's press state.
///
/// Not `.interactive()` glass: that reacts the instant a finger lands, before the page knows the touch is a scroll.
/// Starting a scroll on one made it bulge, stretch after the finger and melt into the glass beside it, then snap
/// back when the page took the touch (build 24: Settings' Rest between sets and Units tiles "bounce, then glitch
/// back" when scrolling up to the top; reproduced in the CI tour's "glass drag settings" strip). A button's press
/// state waits while the scroll view decides and is cancelled by a scroll, so this only ever shows on a real tap.
/// Only the buttons of the top bars keep `.interactive()`; tools/UICheck/rules.py fails CI on any other use.
/// A main button (Start, Log set) answers from the moment the finger lands: `atOnce`.
///
/// A scrolling page holds a button's press state back for 0.15 s, and most taps are over by then: they showed nothing. So
/// the finger is watched too (`TouchDown`), and a press shows once it has rested for a moment, or as it lifts, for 0.1 s at
/// least. A finger that sets off to scroll is gone from its spot before that.
struct GlassPress: ViewModifier {
    let isPressed: Bool
    /// The main button: from the moment the finger lands.
    var atOnce = false
    @State private var touched = false
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let down = isPressed || touched && enabled
        content
            .modifier(PressScale(isPressed: down && !reduceMotion, grows: true))
            .brightness(down ? 0.06 : 0)
            .animation(down ? .spring(duration: 0.16, bounce: 0) : PressScale.back, value: down)
            .gesture(TouchDown(wait: atOnce ? 0 : 0.06) { touched = $0 })
    }
}

/// The shortest a press shows, however quick the tap.
private let shortestPress: TimeInterval = 0.1

/// Every button moves by about the same few points under the finger, whatever its size (Henry's pick, 2026-12-30). By
/// one share of its width, Log set grew by 14 points and a round button by not quite 2.
struct PressScale: ViewModifier {
    let isPressed: Bool
    /// Glass swells, everything else gives.
    let grows: Bool
    var anchor: UnitPoint = .center
    /// How long the longer side is. Only read as a finger lands: nothing is drawn again for it.
    @State private var side = Side()

    final class Side { var length: CGFloat = 0 }

    /// Back up with one soft swing, not a wobble.
    static let back = Animation.spring(response: 0.34, dampingFraction: 0.72)

    /// What a press adds to or takes from a side of `length`, as a share of it: 6 points, and never more than 6%.
    nonisolated static func depth(_ length: CGFloat) -> CGFloat { length > 0 ? min(0.06, 6 / length) : 0.035 }

    func body(content: Content) -> some View {
        let depth = Self.depth(side.length)
        content
            .onGeometryChange(for: CGFloat.self) { max($0.size.width, $0.size.height) } action: { side.length = $0 }
            .scaleEffect(isPressed ? grows ? 1 + depth : 1 - depth : 1, anchor: anchor)
    }
}

/// For a button that draws its own glass (a choice capsule): only the press, see `GlassPress`.
struct GlassPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.modifier(GlassPress(isPressed: configuration.isPressed))
    }
}

extension ButtonStyle where Self == GlassPressStyle {
    static var glassPress: GlassPressStyle { GlassPressStyle() }
}

// MARK: - Buttons

/// A hairline around glass controls: in Light, where white glass on a white tile has hardly an edge of its own, and a
/// strong one under Increase Contrast.
struct ContrastEdge<S: InsettableShape>: ViewModifier {
    let shape: S
    /// False for a solid key: it shows without one.
    var glass = true
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        content.overlay {
            if contrast == .increased {
                shape.strokeBorder(Theme.text.opacity(0.6), lineWidth: 1).allowsHitTesting(false)
            } else if glass, scheme == .light {
                shape.strokeBorder(Theme.text.opacity(0.08), lineWidth: 1).allowsHitTesting(false)
            }
        }
    }
}

extension EnvironmentValues {
    @Entry fileprivate var pressFelt = false
}

extension View {
    /// The press of this glass button is felt: for one that changes something and has no haptic of its own for it. A button
    /// that only opens or closes something is not felt (Henry's pick, 2026-12-30, from Apple's "avoid overusing haptics").
    func felt() -> some View { environment(\.pressFelt, true) }
}

/// A haptic on touch-down (isPressed going false to true), on a button marked `felt()`. Nil means none.
private struct PressHaptic: ViewModifier {
    let feedback: SensoryFeedback?
    let isPressed: Bool
    /// Felt without `felt()`.
    var always = false
    @Environment(\.pressFelt) private var felt

    /// One view either way: with an `if`, a button whose haptic comes and goes with its action (Log set, Log warm-up)
    /// was replaced by another one, and its glass shrank and blurred from the one to the other.
    func body(content: Content) -> some View {
        content.sensoryFeedback(trigger: isPressed) { old, new in !old && new && (always || felt) ? feedback : nil }
    }
}

/// Glass that comes or goes blurs and fades by itself; `.glassEffectTransition(.identity)` leaves that to the button's
/// own `.transition` (Moves.swift).
///
/// The main action: Liquid Glass tinted solid in the text colour (white in Dark Mode) with a black label. Plain glass
/// with a press, like every other button: Log set stands where a thumb starts a scroll (see `GlassPress`).
struct PrimaryButtonStyle: ButtonStyle {
    var height: CGFloat = Theme.actionHeight
    var haptic: SensoryFeedback? = .impact(weight: .medium)
    /// False for a compact button that sits beside other things.
    var fullWidth = true
    var radius: CGFloat = Theme.radiusButton
    /// The glass tint (the text colour unless a mode asks for another, like warm-up).
    var tint: Color = Theme.text
    /// Its words, which have to read on the tint.
    var ink: Color = Theme.onText

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        configuration.label
            .primaryWords(ink)
            .padding(.horizontal, 20)
            .padding(.vertical, 8)
            .frame(maxWidth: fullWidth ? .infinity : nil, minHeight: height)
            .contentShape(shape)
            .glassEffect(.regular.tint(tint), in: shape)
            .glassEffectTransition(.identity)
            .modifier(GlassPress(isPressed: configuration.isPressed, atOnce: true))
            .modifier(PressHaptic(feedback: haptic, isPressed: configuration.isPressed))
    }
}

/// Tells when a finger is on a view and still. It never takes the touch: taps, holds and scrolls go on as without it.
struct TouchDown: UIGestureRecognizerRepresentable {
    /// How long the finger rests before it is told, 0 for at once. One that lifts sooner is told as it lifts.
    var wait: TimeInterval = 0
    let changed: (Bool) -> Void

    final class Watcher: UIGestureRecognizer {
        var wait: TimeInterval = 0
        var changed: (Bool) -> Void = { _ in }
        private var start: CGPoint?
        private var shown = false
        private var since: TimeInterval = 0
        /// Counts what is still to come, so that the end of one tap can't end the next one's press.
        private var turn = 0

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            guard start == nil, let touch = touches.first else { return }
            // This finger stops a page that is still running: that is no press.
            guard !Self.stopsScroll(touch.view) else { return state = .failed }
            start = touch.location(in: nil)
            turn += 1
            guard wait > 0 else { return show() }
            after(wait) { if $0.start != nil { $0.show() } }
        }

        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
            guard let start, let now = touches.first?.location(in: nil),
                  hypot(now.x - start.x, now.y - start.y) > (shown ? 8 : 4) else { return }
            over()
        }

        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
            if start != nil { show() }
            over()
        }
        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { over() }
        override func reset() {
            super.reset()
            letGo()
        }

        private func over() {
            letGo()
            state = .failed
        }

        private func show() {
            guard !shown else { return }
            shown = true
            since = ProcessInfo.processInfo.systemUptime
            changed(true)
        }

        private func letGo() {
            guard start != nil else { return }
            start = nil
            turn += 1
            guard shown else { return }
            after(shortestPress - (ProcessInfo.processInfo.systemUptime - since)) {
                $0.shown = false
                $0.changed(false)
            }
        }

        /// Unless another touch or its end comes first.
        private func after(_ seconds: TimeInterval, _ then: @escaping (Watcher) -> Void) {
            guard seconds > 0 else { return then(self) }
            let this = turn
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
                if let self, self.turn == this { then(self) }
            }
        }

        private static func stopsScroll(_ view: UIView?) -> Bool {
            var next = view
            while let now = next {
                if let scroll = now as? UIScrollView, scroll.isDecelerating { return true }
                next = now.superview
            }
            return false
        }

        override func canPrevent(_ other: UIGestureRecognizer) -> Bool { false }
        override func canBePrevented(by other: UIGestureRecognizer) -> Bool { false }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> Watcher {
        let watcher = Watcher()
        watcher.cancelsTouchesInView = false
        watcher.delaysTouchesEnded = false
        watcher.delegate = context.coordinator
        watcher.wait = wait
        watcher.changed = changed
        return watcher
    }

    func updateUIGestureRecognizer(_ watcher: Watcher, context: Context) { watcher.changed = changed }
}

extension View {
    /// How the main button sets its words.
    func primaryWords(_ ink: Color = Theme.onText) -> some View {
        font(.title3.weight(.semibold))
            .fontDesign(.rounded)
            .foregroundStyle(ink)
            // Two lines before shrinking, so "Next: Romanian Deadlift" stays readable at large text sizes. A very long
            // workout name shrinks further: at 0.85 it ended in dots.
            .lineLimit(2)
            .multilineTextAlignment(.center)
            .minimumScaleFactor(0.5)
    }
}

/// A secondary control: glass in a squircle (steppers, wide secondary buttons) that swells when pressed.
struct GlassSquircleStyle: ButtonStyle {
    var height: CGFloat = Theme.actionHeight
    var radius: CGFloat = Theme.radiusButton
    /// The least room beside the label.
    var inset: CGFloat = 16
    var haptic: SensoryFeedback? = .impact(weight: .light)

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        configuration.label
            .font(.headline)
            .fontDesign(.rounded)
            .foregroundStyle(Theme.text)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, inset)
            .frame(maxWidth: .infinity, minHeight: height)
            .contentShape(shape)
            .glassEffect(.regular, in: shape)
            .glassEffectTransition(.identity)
            .modifier(ContrastEdge(shape: shape))
            .modifier(GlassPress(isPressed: configuration.isPressed))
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
            .minimumScaleFactor(0.8)
            .padding(.horizontal, 16)
            .frame(maxWidth: fullWidth ? .infinity : nil, minHeight: height)
            .touchable(Capsule(), short: Theme.tap - height, .vertical)
            .glassEffect(.regular, in: Capsule())
            .glassEffectTransition(.identity)
            .modifier(ContrastEdge(shape: Capsule()))
            .modifier(GlassPress(isPressed: configuration.isPressed))
            .modifier(PressHaptic(feedback: haptic, isPressed: configuration.isPressed))
    }
}

/// A round glass button for an icon.
struct GlassCircleStyle: ButtonStyle {
    var size: CGFloat = Theme.tap
    /// Red, for a Delete.
    var deletes = false
    var haptic: SensoryFeedback? = .impact(weight: .light)

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            // The circle keeps its size, so its icon stops growing where it still fits.
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .foregroundStyle(deletes ? .white : Theme.text)
            .frame(width: size, height: size)
            .touchable(Circle(), short: Theme.tap - size)
            .glassEffect(deletes ? .regular.tint(.red) : .regular, in: Circle())
            .glassEffectTransition(.identity)
            .modifier(ContrastEdge(shape: Circle()))
            .modifier(GlassPress(isPressed: configuration.isPressed))
            .modifier(PressHaptic(feedback: haptic, isPressed: configuration.isPressed))
    }
}

extension ButtonStyle where Self == PrimaryButtonStyle {
    static var primary: PrimaryButtonStyle { PrimaryButtonStyle() }
}

extension ButtonStyle where Self == GlassSquircleStyle {
    static var glassSquircle: GlassSquircleStyle { GlassSquircleStyle() }
    /// A wide action that is not the page's main one: 48 pt.
    static var second: GlassSquircleStyle { GlassSquircleStyle(height: Theme.secondHeight, radius: Theme.radiusSecond) }
}

extension ButtonStyle where Self == GlassCapsuleStyle {
    static var glassCapsule: GlassCapsuleStyle { GlassCapsuleStyle() }
}

/// A name offered under a list ("+ Calf raises"): outlined, as a planned set is, so it doesn't pass for one of the list's
/// own cards. A long name shrinks to fit its line.
struct ExtraPillStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .fontDesign(.rounded)
            .foregroundStyle(Theme.text)
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .padding(.horizontal, 14)
            .frame(minHeight: Theme.tap)
            .overlay(Capsule().strokeBorder(Theme.outline, lineWidth: 1))
            .contentShape(Capsule())
            .modifier(GlassPress(isPressed: configuration.isPressed))
            .modifier(PressHaptic(feedback: .impact(weight: .light), isPressed: configuration.isPressed))
    }
}

extension ButtonStyle where Self == ExtraPillStyle {
    static var extra: ExtraPillStyle { ExtraPillStyle() }
}

/// A button that shows nothing while pressed: no dimming, no haptic. For rows that are also held to reorder.
struct StillButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label }
}

// MARK: - Fluid press

/// Fluid press for tappable content that is not glass (rows, cards, the big numbers): it gives under the finger
/// and springs back past its size before settling, like Apple's own controls. It is driven by the button's press
/// state, not a drag gesture, so it never steals a scroll from the ScrollView it sits in. Glass buttons swell instead
/// (`GlassPress`).
struct FluidButtonStyle: ButtonStyle {
    /// False where the button's action already gives its own haptic (or none is wanted): the press still gives.
    var haptic = true
    /// True for a bare word in a bar: see `wordReach`.
    var word = false
    /// The part that stays in its place under the finger.
    var anchor: UnitPoint = .center
    /// False: comes back up without swinging past its size.
    var bounces = true
    var light = PressLight.none

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .wordReach(word)
            .modifier(FlatPress(isPressed: configuration.isPressed, anchor: anchor, bounces: bounces, light: light))
            .modifier(PressHaptic(feedback: haptic ? .impact(weight: .light) : nil, isPressed: configuration.isPressed,
                                  always: true))
    }
}

/// The press of something that is not glass. A row waits to see whether the finger scrolls, as Apple's lists do, so on a
/// quick tap the press comes as the finger lifts: it stays for a moment then, or nothing was seen of it.
private struct FlatPress: ViewModifier {
    let isPressed: Bool
    let anchor: UnitPoint
    let bounces: Bool
    var light = PressLight.none
    @State private var stays = false
    @State private var tap = Tap()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    final class Tap {
        var began: TimeInterval = 0
        var turn = 0
    }

    func body(content: Content) -> some View {
        let down = isPressed || stays
        content
            .overlay { if case let .tile(shape) = light { PressGray(shape: shape, on: down) } }
            .modifier(PressScale(isPressed: down && !reduceMotion, grows: false, anchor: anchor))
            .animation(down || !bounces ? .spring(duration: 0.18, bounce: 0) : PressScale.back, value: down)
            .overlay { if case let .over(shape, out) = light { PressGray(shape: shape, on: down).padding(.horizontal, -out) } }
            .modifier(TellsCard(on: light.isCard, pressed: down))
            .onChange(of: isPressed) { _, now in if bounces { pressed(now) } }
    }

    private func pressed(_ now: Bool) {
        tap.turn += 1
        let this = tap.turn, time = ProcessInfo.processInfo.systemUptime
        if now {
            tap.began = time
            stays = true
            return
        }
        let left = shortestPress - (time - tap.began)
        guard left > 0 else { return stays = false }
        DispatchQueue.main.asyncAfter(deadline: .now() + left) { if tap.turn == this { stays = false } }
    }
}

// MARK: - Pressed rows turn gray

/// Where a pressed row turns gray, as in Apple's lists (Henry's pick, 2026-12-30). It comes at once and goes over 0.3 s, and
/// the row still gives as it did.
enum PressLight {
    case none
    /// The card the row stands on shows it, from edge to edge: the card has `lightsRows(in:)`.
    case card
    /// Over the row and `out` past its sides, standing still. For a row with a fill of its own behind it.
    case over(AnyShape, out: CGFloat = 0)
    /// The row is a tile of its own, and gives with its gray.
    case tile(AnyShape)

    fileprivate var isCard: Bool { if case .card = self { true } else { false } }
}

private struct PressGray: View {
    let shape: AnyShape
    let on: Bool

    var body: some View {
        shape.fill(Theme.ink.opacity(on ? 0.12 : 0))
            .animation(on ? nil : .easeOut(duration: PressedRow.fades), value: on)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// A row that is pressed, or was a moment ago, for its card.
private struct PressedRow: PreferenceKey {
    static let fades: TimeInterval = 0.3

    struct Row: Identifiable {
        let id: UUID
        let on: Bool
        let place: Anchor<CGRect>
    }

    static let defaultValue: [Row] = []
    static func reduce(value: inout [Row], nextValue: () -> [Row]) { value += nextValue() }
}

private struct TellsCard: ViewModifier {
    let on: Bool
    let pressed: Bool
    @State private var id = UUID()
    /// Told until its gray has gone.
    @State private var told = false

    func body(content: Content) -> some View {
        content
            .anchorPreference(key: PressedRow.self, value: .bounds) { place in
                on && (pressed || told) ? [PressedRow.Row(id: id, on: pressed, place: place)] : []
            }
            .task(id: pressed) {
                guard on, pressed != told else { return }
                if !pressed {
                    try? await Task.sleep(for: .seconds(PressedRow.fades + 0.05))
                    if Task.isCancelled { return }
                }
                told = pressed
            }
    }
}

extension View {
    /// On a card, just before its fill: a pressed `.row` turns gray from edge to edge, cut off at the card's corners. The
    /// first and the last row reach over the card's padding above and below them.
    func lightsRows<S: Shape>(in shape: S) -> some View {
        backgroundPreferenceValue(PressedRow.self) { rows in
            GeometryReader { card in
                ForEach(rows) { row in
                    let place = card[row.place], end = card.size.height
                    let top = place.minY < 20 ? 0 : place.minY, bottom = place.maxY > end - 20 ? end : place.maxY
                    PressGray(shape: AnyShape(Rectangle()), on: row.on)
                        .frame(width: card.size.width, height: max(0, bottom - top))
                        .offset(y: top)
                }
            }
            .clipShape(shape)
        }
        // A card on another card: only the inner one lights up.
        .transformPreference(PressedRow.self) { $0 = [] }
    }
}

extension ButtonStyle where Self == FluidButtonStyle {
    /// A row of a card that has `lightsRows(in:)`. `felt`: its tap changes something, and nothing else says so.
    static var row: FluidButtonStyle { FluidButtonStyle(haptic: false, light: .card) }
    static func row(felt: Bool) -> FluidButtonStyle { FluidButtonStyle(haptic: felt, light: .card) }
    /// A row with a fill of its own behind it, as wide as `shape`.
    static func row<S: Shape>(in shape: S, out: CGFloat = 0, felt: Bool = false) -> FluidButtonStyle {
        FluidButtonStyle(haptic: felt, light: .over(AnyShape(shape), out: out))
    }
    /// A row that is a tile of its own.
    static func tile<S: Shape>(_ shape: S, felt: Bool = false) -> FluidButtonStyle {
        FluidButtonStyle(haptic: felt, light: .tile(AnyShape(shape)))
    }
    /// Felt: for what changes something. What only opens or closes something is `.press`.
    static var fluid: FluidButtonStyle { FluidButtonStyle() }
    /// The fluid press without a haptic: used in place of `.plain`, so every text, row and icon button visibly
    /// gives under the finger. Also for a choice, which ticks as it changes: with `.fluid` one tap was felt twice.
    static var press: FluidButtonStyle { FluidButtonStyle(haptic: false) }
    /// A choice that goes back behind the round button at its trailing end. Pressed around its own middle, with a
    /// bounce, that end was still swinging as it arrived there, and showed past the button's edge.
    static var menuChoice: FluidButtonStyle { FluidButtonStyle(anchor: .trailing, bounces: false) }
}

extension View {
    /// Answers a touch in `shape`. A control drawn `short` of 44 points takes the rest from the space around it, which
    /// it leaves empty: a frame outside the button gives its picture room and its touch none.
    func touchable<S: Shape>(_ shape: S, short: CGFloat = 0, _ edges: Edge.Set = .all) -> some View {
        let more = max(0, short) / 2
        return padding(edges, more).contentShape(shape).padding(edges, -more)
    }

    /// A button that is only a word in a bar ("Pull") answers a full 44-point touch around it, not just its letters.
    /// It takes no more room across: the reach goes over the gaps beside it.
    @ViewBuilder func wordReach(_ on: Bool = true) -> some View {
        if on {
            frame(minHeight: Theme.tap)
                .padding(.horizontal, 12)
                .contentShape(Rectangle())
                .padding(.horizontal, -12)
        } else {
            self
        }
    }
}

// MARK: - Appearance change

/// Dark, Light and System fade into each other, as Apple's own Settings does (Henry, 2026-12-26: a plain fade): a picture
/// of the screen as it was sits on top while the new look is applied underneath, then fades out. Touches pass through it.
enum AppearanceFade {
    /// The picture still fading. The next one shows the screen with it in, so it takes over from there.
    @MainActor private static weak var last: UIView?

    /// `appearance`: the one `change` sets ("dark", "light" or "system").
    @MainActor static func run(to appearance: String, _ change: () -> Void) {
        guard let window = ScreenPicture.window else { return change() }
        let old = look(of: window)
        let new = style(appearance, in: window)
        // Auto to Dark on a dark phone: only the choice changes, in its own animation. Under a picture that waited for a
        // look that never came, nothing moved for 0.2 s after the tap.
        guard new != old, let picture = ScreenPicture.take() else { return change() }
        picture.isUserInteractionEnabled = false
        window.addSubview(picture)
        last?.removeFromSuperview()
        last = picture
        // Picked at once under the picture: animated there, the choice showed a colour of neither look.
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) { change() }
        afterLook(old, in: window) { giveWay(picture, toLight: new == .light) }
    }

    /// The same for the walkthrough's window, which has a look of its own.
    @MainActor static func run(to appearance: String, over window: UIWindow) {
        let new = style(appearance, in: window)
        guard new != look(of: window) else { return }
        guard let picture = window.snapshotView(afterScreenUpdates: false) else {
            window.overrideUserInterfaceStyle = new
            return
        }
        picture.isUserInteractionEnabled = false
        window.addSubview(picture)
        window.overrideUserInterfaceStyle = new
        CalmFrame.run { giveWay(picture, toLight: new == .light) }
    }

    @MainActor private static func style(_ appearance: String, in window: UIWindow) -> UIUserInterfaceStyle {
        switch appearance {
        case "light": return .light
        case "system": return window.windowScene?.traitCollection.userInterfaceStyle ?? .unspecified
        default: return .dark
        }
    }

    /// Apple's own fade, measured from a recording of iOS Settings: over 0.52 s, the light look's share of the screen is
    /// the square of the time gone by on its way in, and of the time left on its way out. Core Animation runs it, so it
    /// goes on while the app is busy.
    @MainActor private static func giveWay(_ picture: UIView, toLight: Bool) {
        let steps = 32
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = (0...steps).map { step in
            let gone = Double(step) / Double(steps)
            return toLight ? 1 - gone * gone : (1 - gone) * (1 - gone)
        }
        fade.calculationMode = .linear
        fade.duration = 0.52
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock { MainActor.assumeIsolated { picture.removeFromSuperview() } }
        picture.layer.opacity = 0
        picture.layer.add(fade, forKey: "fade")
        CATransaction.commit()
    }

    /// The same for a new screen: it is built under the picture, standing still, and shows as the picture slides off to
    /// the left, the way setup's pages turn. Moved by SwiftUI, Today came in one step after setup: building it held up
    /// the frames of its own slide.
    @MainActor static func toNewScreen(_ change: () -> Void, then: @escaping @MainActor () -> Void) {
        var still = Transaction()
        still.disablesAnimations = true
        guard let window = ScreenPicture.window, let picture = ScreenPicture.take() else {
            withTransaction(still) { change() }
            then()
            return
        }
        picture.isUserInteractionEnabled = false
        window.addSubview(picture)
        withTransaction(still) { change() }
        CalmFrame.run {
            if Theme.reduceMotion { fade(picture, 0.35, then: then) } else { slideOff(picture, then: then) }
        }
    }

    /// `picture` leaves by the left side of the screen.
    @MainActor static func slideOff(_ picture: UIView, delay: TimeInterval = 0,
                                    then: @escaping @MainActor () -> Void = {}) {
        UIView.animate(withDuration: 0.45, delay: delay, usingSpringWithDamping: 1, initialSpringVelocity: 0,
                       options: [.allowUserInteraction]) {
            picture.transform = CGAffineTransform(translationX: -picture.bounds.width, y: 0)
        } completion: { _ in
            picture.removeFromSuperview()
            then()
        }
    }

    /// Reduce Motion only.
    @MainActor static func fade(_ picture: UIView, _ duration: TimeInterval, delay: TimeInterval = 0,
                                then: @escaping @MainActor () -> Void = {}) {
        UIView.animate(withDuration: duration, delay: delay, options: [.curveEaseInOut, .allowUserInteraction]) {
            picture.alpha = 0
        } completion: { _ in
            picture.removeFromSuperview()
            then()
        }
    }

    @MainActor private static func look(of window: UIWindow) -> UIUserInterfaceStyle {
        (window.rootViewController?.view ?? window).traitCollection.userInterfaceStyle
    }

    /// SwiftUI hands the new look to the window a moment after the change, and drawing the whole app again takes
    /// longer still. Fading at once, the old picture was gone before the new look arrived, which then cut in. Waits
    /// for it, 0.2 s at most.
    @MainActor private static func afterLook(_ old: UIUserInterfaceStyle, in window: UIWindow, tries: Int = 12,
                                             _ fade: @escaping @MainActor () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.016) {
            if tries > 1 && look(of: window) == old {
                afterLook(old, in: window, tries: tries - 1, fade)
            } else {
                DispatchQueue.main.async { fade() }
            }
        }
    }
}

/// The screen as it was at one moment, to keep in view while something changes underneath.
struct ScreenPicture: UIViewRepresentable {
    let picture: UIView

    @MainActor static var window: UIWindow? {
        UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first
    }
    @MainActor static func take() -> UIView? { window?.snapshotView(afterScreenUpdates: false) }

    func makeUIView(context: Context) -> UIView { picture }
    func updateUIView(_ view: UIView, context: Context) {}
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UIView, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions(by: uiView.bounds.size)
    }
}
