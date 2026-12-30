import DossierLink
import SwiftUI
import UIKit

// How things come and go. Henry, 2026-12-23: nothing in the app fades in or out. Things move, grow or take each other's
// place in one continuous motion, as Apple's own do. Under Reduce Motion each of these is a short cross-fade instead,
// and nowhere else: tools/UICheck/rules.py fails CI on an opacity transition. Two exceptions (Henry, 2026-12-26): Dark and
// Light fade into each other (`AppearanceFade`), and so do the choices in Settings (`choicesFade`).
//
//   a button, badge or tick              .transition(Theme.grow(.trailing))
//   rows under a title, a row in a list  .transition(Theme.unfold)
//   what comes up as that closes         .transition(Theme.follow(height))
//   a page, a form after a list          .transition(Theme.slide(.trailing)), in something clipped
//   rows that replace other rows         .transition(Theme.swap(.leading)) and (.trailing), in something clipped
//   one drawing over another             .transition(Theme.sweep)
//   words that change                    Text(words).rolls(words)
//   a number that changes                Text(number).contentTransition(.digits(number))
//   a choice that is on or off           label.picked(on, in: Capsule()); a row of them, one on: ChoiceBar
//
// Each needs an animated change (`withAnimation`, `.animation(_, value:)`), like any transition.

extension ContentTransition {
    /// Digits that roll up as the number in `words` grows and down as it shrinks (`rollValue`). `.numericText()` alone
    /// rolls up either way: − moved the same as +.
    static func digits(_ words: String) -> ContentTransition { .numericText(value: rollValue(words)) }
}

extension Theme {
    /// Grows out of a point, and shrinks back into it.
    static func grow(_ anchor: UnitPoint = .center) -> AnyTransition { transition(AnyTransition(Grow(anchor: anchor))) }

    /// Uncovered from its top edge down as the page makes room for it, and covered again from the bottom up as the
    /// room closes. It stands still meanwhile, so it never runs over what is above or below it.
    static var unfold: AnyTransition { transition(AnyTransition(Uncover(arrives: .top, leaves: .top))) }

    /// What takes the place of something above it that closes (`unfold`), `height` tall: it comes up right under that
    /// one's edge as it is uncovered. It goes back down, out of the way of what opens there.
    static func follow(_ height: CGFloat) -> AnyTransition { transition(AnyTransition(Follow(height: height))) }

    /// Uncovered from one edge, and covered again toward the same one.
    static func uncover(_ edge: Edge) -> AnyTransition { transition(AnyTransition(Uncover(arrives: edge, leaves: edge))) }

    /// One drawing takes over from another in the same place: a line runs across, the new one behind it and the old one
    /// ahead of it. They are never on top of each other.
    static var sweep: AnyTransition { transition(AnyTransition(Uncover(arrives: .leading, leaves: .trailing))) }

    /// `sweep` the way a name was swiped (`NameSlide`): the line runs with the finger.
    static func sweep(along way: SwipeWay) -> AnyTransition { transition(AnyTransition(SweepAlong(way: way))) }

    /// Rolls up and out as what replaces it comes up from under it. In something clipped to its own line.
    /// `past`: how much further than its own height, for words that may take a line more or less than the ones before.
    static func roll(past: CGFloat = 0) -> AnyTransition { transition(AnyTransition(Roll(past: past))) }

    /// How much further words roll that may gain or lose a line or two (see `rolls`).
    static let lines: CGFloat = 20

    /// Comes in from a side of what holds it, and leaves by the same side.
    static func slide(_ edge: Edge) -> AnyTransition { transition(AnyTransition(Slide(edge: edge))) }

    /// A button pinned at the bottom of the screen: up from under the edge, past the strip below it, and back down.
    static var rise: AnyTransition { transition(.move(edge: .bottom).combined(with: .offset(y: 60))) }

    /// A whole page whose content gives way to what comes next: it goes up as the next comes up under it.
    static var onward: AnyTransition { transition(AnyTransition(Onward())) }

    /// Rows that take each other's place inside a tile: one set lies to the left, the other to the right. A little
    /// further than their own width, past the tile's padding.
    static func swap(_ side: HorizontalEdge) -> AnyTransition {
        transition(.move(edge: side == .leading ? .leading : .trailing)
            .combined(with: .offset(x: side == .leading ? -32 : 32)))
    }
}

extension View {
    /// Words that change in place: the old ones roll up and out as the new ones come up from under them, cut off at
    /// their own line. Set in an animated change, or with an `.animation(_, value:)` after it.
    /// `past`: for words that may take another number of lines than the ones before, or whose button changes its height
    /// with them (`Theme.lines`). They go up by their own height, which left "Log set" standing on "Next: ..." in its
    /// two lines until the movement was over.
    /// `room`: how far past their line they stay in sight, inside a button. With `past` alone the old words were gone
    /// before the new ones showed, and "Log set" stood empty for a moment after Undo.
    func rolls<Words: Hashable>(_ words: Words, alignment: Alignment = .leading, past: CGFloat = 0,
                                room: CGFloat = 0) -> some View {
        ZStack(alignment: alignment) {
            RoomForWords { self }.id(words).transition(Theme.roll(past: past))
        }
        .clipShape(Rectangle().inset(by: -room))
    }
}

/// A stack lays words out a second time in the room they took, rounded to the screen's pixels. A hair less than they
/// need cut them short: "Set 1 · to be…" on an iPhone 16 Pro and a folded iPhone Duo. In here they always get a point
/// more than that. What is in `rolls` is one view with no stack of its own around the words, or it does the same again.
private struct RoomForWords: Layout {
    private func roomy(_ room: ProposedViewSize) -> ProposedViewSize {
        ProposedViewSize(width: room.width.map { $0 + 1 }, height: room.height.map { $0 + 1 })
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        subviews.first?.sizeThatFits(roomy(proposal)) ?? .zero
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: roomy(proposal))
    }

    // The words' own lines, for a row that sets its texts on one line.
    func explicitAlignment(of guide: VerticalAlignment, in bounds: CGRect, proposal: ProposedViewSize,
                           subviews: Subviews, cache: inout ()) -> CGFloat? {
        subviews.first?.dimensions(in: roomy(proposal))[explicit: guide]
    }
}

extension View {
    /// All of it gives way to the same thing drawn anew when `id` changes (pounds to kilograms), as one drawing. Left to
    /// themselves the words of every pill faded into the new ones while the pills moved.
    func swept<ID: Hashable>(_ id: ID) -> some View {
        ZStack(alignment: .topLeading) { self.id(id).transition(Theme.sweep) }
    }

    /// `Theme.unfold` for something that stays in the layout.
    func uncovered(_ on: Bool, from edge: Edge = .top) -> some View {
        clipShape(Uncovered(part: on || Theme.reduceMotion ? 1 : 0, edge: edge))
            .opacity(on || !Theme.reduceMotion ? 1 : 0)
    }

    /// `Theme.grow` for something that stays in the layout: there at full size, or shrunk to nothing.
    func grown(_ on: Bool, _ anchor: UnitPoint = .center) -> some View {
        modifier(GrowStep(size: on || Theme.reduceMotion ? 1 : 0, anchor: anchor))
            .opacity(on || !Theme.reduceMotion ? 1 : 0)
    }
}

extension View {
    /// A choice that is on or off: the fill spreads over it from `start` and draws back into it, and what it covers is
    /// drawn again in `ink`. Changed as colors, a pill and its words were the same gray half way. The view itself sets
    /// no color of its own. `off`: what it stands on when off, plain glass when nil.
    func picked<S: Shape>(_ on: Bool, in shape: S, off: Color? = nil, offInk: Color = Theme.text,
                          fill: Color = Theme.text, ink: Color = Theme.onText,
                          from start: UnitPoint = .center) -> some View {
        modifier(Picked(on: on, shape: shape, off: off, offInk: offInk, fill: fill, ink: ink, start: start))
    }
}

private struct Picked<S: Shape>: ViewModifier {
    let on: Bool
    let shape: S
    let off: Color?
    let offInk: Color
    let fill: Color
    let ink: Color
    let start: UnitPoint
    @Environment(\.choicesFade) private var choicesFade

    private var fades: Bool { choicesFade || Theme.reduceMotion }

    func body(content: Content) -> some View {
        content
            .foregroundStyle(offInk)
            .modifier(PickedBase(shape: shape, color: off))
            .overlay {
                content
                    .foregroundStyle(ink)
                    .background(fill, in: shape)
                    .clipShape(Spread(part: on || fades ? 1 : 0, start: start))
                    .opacity(on || !fades ? 1 : 0)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
    }
}

private struct PickedBase<S: Shape>: ViewModifier {
    let shape: S
    let color: Color?

    func body(content: Content) -> some View {
        if let color {
            content.background(color, in: shape)
        } else {
            content.glassEffect(.regular, in: shape).glassEffectTransition(.identity)
        }
    }
}

/// A circle around a point of its room that covers all of it at 1.
private struct Spread: Shape {
    var part: CGFloat
    let start: UnitPoint
    var animatableData: CGFloat {
        get { part }
        set { part = newValue }
    }

    func path(in rect: CGRect) -> Path {
        guard part > 0 else { return Path() }
        let x = rect.width * start.x, y = rect.height * start.y
        let radius = hypot(max(x, rect.width - x), max(y, rect.height - y)) * part
        return Path(ellipseIn: CGRect(x: rect.minX + x - radius, y: rect.minY + y - radius,
                                      width: 2 * radius, height: 2 * radius))
    }
}

/// The part of a row of choices that the one picked takes up, as it travels to the next one.
struct PickedWindow: Shape {
    var place: CGRect
    var animatableData: CGRect.AnimatableData {
        get { place.animatableData }
        set { place.animatableData = newValue }
    }

    // Kept inside the row: where the spring runs past its end, the pill was cut off straight.
    func path(in rect: CGRect) -> Path {
        let at = CGRect(x: min(max(place.minX, rect.minX), rect.maxX - place.width), y: place.minY,
                        width: place.width, height: place.height)
        return Capsule().path(in: at)
    }
}

// MARK: - The moves

/// Not `.scale`: a spring that bounces takes that one past nothing, and the view showed again, mirrored, as it left.
private struct Grow: Transition {
    let anchor: UnitPoint

    func body(content: Content, phase: TransitionPhase) -> some View {
        content.modifier(GrowStep(size: phase.isIdentity ? 1 : 0, anchor: anchor))
    }
}

private struct GrowStep: ViewModifier, Animatable {
    var size: CGFloat
    let anchor: UnitPoint
    var animatableData: CGFloat {
        get { size }
        set { size = newValue }
    }

    func body(content: Content) -> some View { content.scaleEffect(max(0.001, size), anchor: anchor) }
}

private struct Uncover: Transition {
    /// The edge it is uncovered from, and the one it is covered toward.
    let arrives: Edge
    let leaves: Edge

    func body(content: Content, phase: TransitionPhase) -> some View {
        content.clipShape(Uncovered(part: phase.isIdentity ? 1 : 0, edge: phase == .didDisappear ? leaves : arrives))
    }
}

private struct Follow: Transition {
    let height: CGFloat

    func body(content: Content, phase: TransitionPhase) -> some View {
        content
            .clipShape(Uncovered(part: phase == .willAppear ? 0 : 1, edge: .top))
            // What opens there has not been measured yet: at least a screen.
            .offset(y: phase == .willAppear ? height : phase == .didDisappear ? max(height, 900) : 0)
    }
}

private struct SweepAlong: Transition {
    let way: SwipeWay

    func body(content: Content, phase: TransitionPhase) -> some View {
        let new: Edge = way.forward ? .trailing : .leading, old: Edge = way.forward ? .leading : .trailing
        content.clipShape(Uncovered(part: phase.isIdentity ? 1 : 0, edge: phase == .didDisappear ? old : new))
    }
}

/// The part of a view next to one edge. All of it once it is uncovered, and what is drawn outside it (a shadow, a badge
/// over a corner) too.
private struct Uncovered: Shape {
    var part: CGFloat
    let edge: Edge
    var animatableData: CGFloat {
        get { part }
        set { part = newValue }
    }

    func path(in rect: CGRect) -> Path {
        guard part < 0.999 else { return Path(rect.insetBy(dx: -400, dy: -400)) }
        let part = max(0, part)
        var shown = rect
        switch edge {
        case .top: shown.size.height *= part
        case .bottom:
            shown.origin.y += rect.height * (1 - part)
            shown.size.height *= part
        case .leading: shown.size.width *= part
        case .trailing:
            shown.origin.x += rect.width * (1 - part)
            shown.size.width *= part
        }
        return Path(shown)
    }
}

/// Moved as one group: the button that was tapped is still coming back from its press, with that spring for all it does,
/// and lagged behind the rest of its page. In History's months it slid over the month under it.
private struct Slide: Transition {
    let edge: Edge

    func body(content: Content, phase: TransitionPhase) -> some View {
        MoveTransition(edge: edge).apply(content: content.geometryGroup(), phase: phase)
    }
}

/// Its own height is not far enough: the end of the page stopped behind the clock and was cut away there, and the next
/// one began behind the tab bar.
private struct Onward: Transition {
    func body(content: Content, phase: TransitionPhase) -> some View {
        content.visualEffect { view, place in
            switch phase {
            case .willAppear: view.offset(y: place.size.height + 120)
            case .identity: view.offset(y: 0)
            case .didDisappear: view.offset(y: -place.frame(in: .global).maxY - 20)
            }
        }
    }
}

private struct Roll: Transition {
    let past: CGFloat

    func body(content: Content, phase: TransitionPhase) -> some View {
        content.modifier(RollStep(part: phase.value, past: past))
    }
}

/// Moved by a share of its own height: -1 is a line below its place, 1 a line above. Not `visualEffect`: where the page
/// changed its height at the same time, that one drew the old and the new words in place, on top of each other.
struct RollStep: GeometryEffect {
    var part: CGFloat
    var past: CGFloat = 0
    var animatableData: CGFloat {
        get { part }
        set { part = newValue }
    }

    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(translationX: 0, y: -part * (size.height + past)))
    }
}

// MARK: - A picture of the screen that gives way

/// A picture of the screen as it was (`ScreenPicture.take`) leaves to show the new one under it. Core Animation runs
/// these, so they go on while the app is busy building what they show.
enum GiveWay {
    /// A hole opens in `view` at `point` and grows until all of it is gone. The view is left hidden behind an empty
    /// mask: take it away, or call `restore`.
    @MainActor static func open(_ view: UIView, from point: CGPoint, duration: TimeInterval,
                                then: @escaping @MainActor () -> Void = {}) {
        let page = view.bounds
        let reach = [CGPoint(x: page.minX, y: page.minY), CGPoint(x: page.maxX, y: page.minY),
                     CGPoint(x: page.minX, y: page.maxY), CGPoint(x: page.maxX, y: page.maxY)]
            .map { hypot($0.x - point.x, $0.y - point.y) }.max() ?? page.height
        func hole(_ radius: CGFloat) -> CGPath {
            let path = CGMutablePath()
            path.addRect(page.insetBy(dx: -2 * reach, dy: -2 * reach))
            path.addEllipse(in: CGRect(x: point.x - radius, y: point.y - radius, width: 2 * radius, height: 2 * radius))
            return path
        }
        let mask = CAShapeLayer()
        mask.frame = page
        mask.fillRule = .evenOdd
        mask.path = hole(reach + 2)
        view.layer.mask = mask
        CATransaction.begin()
        CATransaction.setCompletionBlock { MainActor.assumeIsolated { then() } }
        let grow = CABasicAnimation(keyPath: "path")
        grow.fromValue = hole(1)
        grow.toValue = mask.path
        grow.duration = duration
        grow.timingFunction = CAMediaTimingFunction(controlPoints: 0.45, 0, 0.2, 1)
        mask.add(grow, forKey: "open")
        CATransaction.commit()
    }

    @MainActor static func restore(_ view: UIView) { view.layer.mask = nil }
}
