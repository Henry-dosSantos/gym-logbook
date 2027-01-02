import DossierLink
import SwiftUI
import UIKit

// How things come and go, as in Apple's own apps (Henry's pick, 2026-12-30, in place of the rule that nothing fades):
//   - Nothing shrinks to a point or is wiped away by a line running over it. What comes or goes does so at almost its
//     full size, blurring or fading as it does.
//   - A number that changes rolls only the digits that change.
//   - Everything goes back the way it came (Log set, Undo, Log set). SwiftUI turns a transition round where it is when
//     what is leaving comes back, at the speed it has, but only one that looks the same before it comes and after it has
//     gone. With one that came from below and left upward, the old and the new words were drawn over each other. So no
//     `.asymmetric` with two movements, and no `Transition` that tells `.willAppear` from `.didDisappear`, but for pages
//     that lie side by side (`PageWay`), which know the way they are turned.
//
//   a button, badge or tick              .transition(Theme.grow(.trailing))
//   words that change                    Text(words).rolls(words)
//   anything else in another's place     .transition(Theme.change)
//   a number that changes                Text(number).contentTransition(.digits(number))
//   rows under a title, a row in a list  .transition(Theme.unfold)
//   choices that close as one is picked  .unfolds(open)
//   a whole page in another's place      .transition(Theme.settle)
//   what comes up as that closes         .transition(Theme.follow(height))
//   a form after a list, a step deeper   .transition(Theme.over).zIndex(1), and Theme.under on the list, clipped
//   something from beyond an edge        .transition(Theme.slide(.bottom)), in something clipped
//   pages in an order                    .turnsPage(number, way), in .holdsPages(way)
//   a choice that is on or off           label.picked(on, in: Capsule()); a row of them, one on: ChoiceBar
//
// `Theme.uncover` is for what really lies under something that moves off it (a swiped row's Delete, a card's number pad).
// Anywhere else an edge running over a thing that stands still is a slide show's wipe (Henry, 2026-12-30).
//
// Each needs an animated change (`withAnimation`, `.animation(_, value:)`), like any transition. Under Reduce Motion each
// is a short cross-fade. tools/UICheck/rules.py fails CI on a transition made anywhere else.

extension ContentTransition {
    /// Digits that roll up as the number in `words` grows and down as it shrinks (`rollValue`). `.numericText()` alone
    /// rolls up either way: − moved the same as +.
    static func digits(_ words: String) -> ContentTransition { .numericText(value: rollValue(words)) }
}

extension Theme {
    /// A button, a badge, a tick: fades in as it grows the last of its size, and goes the same way. From `anchor`, so
    /// something at the end of a line stays at the end of it. No blur: with one, glass loses what lies behind it.
    static func grow(_ anchor: UnitPoint = .center) -> AnyTransition { transition(AnyTransition(Grow(anchor: anchor))) }

    /// One thing takes another's place: the old one blurs away as the new one comes into focus, Apple's own transition
    /// for that.
    static var change: AnyTransition { transition(AnyTransition(BlurReplaceTransition(configuration: .downUp))) }

    /// The page makes room, and it comes up in it whole. It goes the same way: gone first, then the room closes. It never
    /// runs over what is above or below it.
    static var unfold: AnyTransition { transition(AnyTransition(Unfold())) }

    /// A whole page, or a long list, gives way to another in the same place: the old one fades as the new one comes up,
    /// both at almost full size. No blur: these are too large to blur in every frame.
    static var settle: AnyTransition { transition(AnyTransition(Settle())) }

    /// A step deeper, as in Apple's own navigation: the new page comes from the right over the one it came from, which
    /// moves only a third as far and dims away. Back is the same the other way round.
    static var over: AnyTransition { transition(AnyTransition(Over())) }
    static var under: AnyTransition { transition(AnyTransition(Under())) }

    /// Seen from one edge on, as what lies over it moves off.
    static func uncover(_ edge: Edge) -> AnyTransition { transition(AnyTransition(Uncover(edge: edge))) }

    /// What takes the place of something above it that closes (`unfold`), `height` tall: it comes up right under that
    /// one's edge, and goes back down.
    static func follow(_ height: CGFloat) -> AnyTransition { transition(AnyTransition(Follow(height: height))) }

    /// Comes in from a side of what holds it, and leaves by the same side.
    static func slide(_ edge: Edge) -> AnyTransition { transition(AnyTransition(Slide(edge: edge))) }

    /// A button pinned at the bottom of the screen: up from under the edge, past the strip below it, and back down.
    static var rise: AnyTransition { transition(.move(edge: .bottom).combined(with: .offset(y: 60))) }

}

extension View {
    /// Words that change in place (`Theme.change`). Where only a number in them is another one, its digits roll and the
    /// words stand still. Set in an animated change, or with an `.animation(_, value:)` after it.
    func rolls(_ words: String, alignment: Alignment = .leading) -> some View {
        contentTransition(.digits(words)).replaced(wordsAround(words), alignment: alignment)
    }

    /// The same by something else than the words themselves.
    func rolls<Words: Hashable>(_ words: Words, alignment: Alignment = .leading) -> some View {
        replaced(words, alignment: alignment)
    }

    private func replaced<ID: Hashable>(_ id: ID, alignment: Alignment) -> some View {
        ZStack(alignment: alignment) { RoomForWords { self }.id(id).transition(Theme.change) }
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
    /// themselves the words of every pill changed while the pills moved.
    func changes<ID: Hashable>(with id: ID) -> some View {
        ZStack(alignment: .topLeading) { self.id(id).transition(Theme.change) }
    }

    /// `Theme.grow` for something that stays in the layout.
    func grown(_ on: Bool, _ anchor: UnitPoint = .center) -> some View {
        modifier(GrowStep(size: on || Theme.reduceMotion ? 1 : 0, anchor: anchor))
            .opacity(on || !Theme.reduceMotion ? 1 : 0)
    }
}

extension View {
    /// A choice that is on or off: the fill comes and goes over all of it at once, with what it covers drawn again in
    /// `ink`. The view itself sets no color of its own. `off`: what it stands on when off, plain glass when nil.
    func picked<S: Shape>(_ on: Bool, in shape: S, off: Color? = nil, offInk: Color = Theme.text,
                          fill: Color = Theme.text, ink: Color = Theme.onText) -> some View {
        modifier(Picked(on: on, shape: shape, off: off, offInk: offInk, fill: fill, ink: ink))
    }
}

private struct Picked<S: Shape>: ViewModifier {
    let on: Bool
    let shape: S
    let off: Color?
    let offInk: Color
    let fill: Color
    let ink: Color

    func body(content: Content) -> some View {
        content
            .foregroundStyle(offInk)
            .modifier(PickedBase(shape: shape, color: off))
            .overlay {
                content
                    .foregroundStyle(ink)
                    .background(fill, in: shape)
                    .opacity(on ? 1 : 0)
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

private struct Grow: Transition {
    let anchor: UnitPoint

    func body(content: Content, phase: TransitionPhase) -> some View {
        content.modifier(GrowStep(size: phase.isIdentity ? 1 : 0, anchor: anchor))
    }
}

/// One number for the size and the fade, so a turn half way takes both back together. The fade is over before the size
/// is: what leaves is gone before anything else has taken its room.
private struct GrowStep: ViewModifier, Animatable {
    var size: CGFloat
    let anchor: UnitPoint
    var animatableData: CGFloat {
        get { size }
        set { size = newValue }
    }

    func body(content: Content) -> some View {
        content
            // Gone for good at the end: some glass is drawn by what holds it, which may not go by the opacity.
            .scaleEffect(size < 0.01 ? 0.001 : 0.8 + 0.2 * size, anchor: anchor)
            .opacity(min(1, max(0, 1.5 * size - 0.4)))
    }
}

private struct Unfold: Transition {
    func body(content: Content, phase: TransitionPhase) -> some View {
        content.modifier(UnfoldStep(room: phase.isIdentity ? 1 : 0))
    }
}

/// One number for the room and the fade, so a turn half way takes both back together. Nothing shows until most of the
/// room is there: faded evenly all the way, the edge was seen running down over it.
private struct UnfoldStep: ViewModifier, Animatable {
    var room: CGFloat
    var animatableData: CGFloat {
        get { room }
        set { room = newValue }
    }

    func body(content: Content) -> some View {
        content
            .clipShape(Uncovered(part: room, edge: .top))
            .opacity(shown(room, from: 0.55))
    }
}

extension View {
    /// `Theme.unfold` for choices that close as one of them is picked: they stay on the page, folded away. Taken off it, they
    /// kept the look they left with for a moment, and opened again quickly the old choice was still filled and faded over
    /// to the new one (Henry, 2027-01-02).
    func unfolds(_ open: Bool) -> some View {
        Folded(share: open ? 1 : 0) { modifier(UnfoldStep(room: open ? 1 : 0)) }
            .allowsHitTesting(open)
            .accessibilityHidden(!open)
    }
}

/// Gives what is in it `share` of its height, from the top.
private struct Folded: Layout {
    var share: CGFloat
    var animatableData: CGFloat {
        get { share }
        set { share = newValue }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        // Its own height, whatever room is offered: folded it is offered none.
        guard let size = subviews.first?.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil)) else { return .zero }
        return CGSize(width: size.width, height: max(0, size.height * share))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(width: bounds.width, height: nil))
    }
}

private struct Settle: Transition {
    func body(content: Content, phase: TransitionPhase) -> some View {
        content.modifier(SettleStep(place: phase.isIdentity ? 1 : 0))
    }
}

/// Half way each shows only faintly: with more of both, the one was read through the other.
private struct SettleStep: ViewModifier, Animatable {
    var place: CGFloat
    var animatableData: CGFloat {
        get { place }
        set { place = newValue }
    }

    func body(content: Content) -> some View {
        content
            // From the top: a long list grown from its middle would slide by its first rows.
            .scaleEffect(0.97 + 0.03 * place, anchor: .top)
            .opacity(shown(place, from: 0.35))
    }
}

/// How much of something is seen when `part` of its way is done: nothing up to `from`, all of it just before the end.
private func shown(_ part: CGFloat, from: CGFloat) -> CGFloat {
    let x = min(1, max(0, (part - from) / (0.97 - from)))
    return x * x * (3 - 2 * x)
}

/// Solid, for it lies on the page it came from. Moved as one group, like `Slide`.
private struct Over: Transition {
    func body(content: Content, phase: TransitionPhase) -> some View {
        MoveTransition(edge: .trailing).apply(content: content.background(Theme.background).geometryGroup(), phase: phase)
    }
}

private struct Under: Transition {
    func body(content: Content, phase: TransitionPhase) -> some View {
        let stands = phase.isIdentity
        content
            .geometryGroup()
            .visualEffect { view, place in view.offset(x: stands ? 0 : -0.3 * place.size.width) }
            .opacity(stands ? 1 : 0)
    }
}

private struct Uncover: Transition {
    let edge: Edge

    func body(content: Content, phase: TransitionPhase) -> some View {
        content.clipShape(Uncovered(part: phase.isIdentity ? 1 : 0, edge: edge)).opacity(phase.isIdentity ? 1 : 0)
    }
}

private struct Follow: Transition {
    let height: CGFloat

    func body(content: Content, phase: TransitionPhase) -> some View {
        content
            .modifier(UnfoldStep(room: phase.isIdentity ? 1 : 0))
            .offset(y: phase.isIdentity ? 0 : height)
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
