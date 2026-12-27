import SwiftUI
import UIKit

// The mini menus: small lists of choices that grow out of the button they belong to and go back into it. Every one of
// them uses this file: the workout names, Place and Effort on Today, Place on the workout page, the actions under a row
// and the filters on Progress, and the options of a warm-up, an exercise or a weekday (`optionsMenu`).
//
// How they move: one number per menu, 0 (inside its button) to 1 (open), on one curve. Everything in the menu takes its
// place from that number, so a menu turned round half way goes back from where it is, and the rows follow each other
// without delays of their own. Nothing fades, except under Reduce Motion, where the menu stands still and only fades, and
// in Filters on Progress (`menuDrawer`), where Henry asked for a fade.

enum MenuMotion {
    static let open = Animation.spring(duration: 0.26, bounce: 0.14)
    /// It has an end: a spring is still a point or two away when it says it is done.
    static let close = Animation.timingCurve(0.3, 0.15, 0.2, 1, duration: 0.18)

    /// For a menu that has far to go: one that comes down with the page (`menuDrawer`), and choices that travel from a
    /// round button (Place, Effort). In 0.26 s with a bounce the page went up to 31 pt from one frame to the next: every
    /// frame came on time and it still looked choppy. One spring for both ways, so turned round half way it slows down
    /// and comes back.
    static let calm = Animation.smooth(duration: 0.4)
    /// By then what goes back on `calm` is out of sight in its button.
    static let calmTime: TimeInterval = 0.42

    /// The fill of a menu's own button (`spreads`). It leaves at full speed: slowing down at the end, the last of it
    /// stood as a dot on the icon.
    /// `calm`: it waits for choices that come back on that curve.
    static func button(_ isOpen: Bool, calm: Bool = false) -> Animation? {
        isOpen ? Theme.snappy : Theme.motion(.timingCurve(0.4, 0, 1, 1, duration: calm ? 0.3 : 0.18))
    }

    /// What is drawn over a page or a tile: one step lighter than the tile.
    static let fill = Color(uiColor: .tertiarySystemBackground)
}

/// Which menu of a page is open, and what a finger on it needs to know. A class of its own, read only by the menu and
/// its button. Held in the page's own state, the name list's place on screen was written there on every frame of its
/// opening, and each time all of Today was worked out and laid out again.
@MainActor @Observable final class MenuState<Key: Hashable> {
    var open: Key?
    /// The row under a held finger.
    var highlighted: Int?
    /// On screen: the list, or for a menu that only needs that, its button.
    @ObservationIgnored var frame: CGRect = .zero
    /// How far the list is scrolled.
    @ObservationIgnored var scrolled: CGFloat = 0
}

/// What was just picked in a menu. Its button and its rows show it at once, and the page takes it on when the menu is back
/// in its button. Done at the tap, working out the page again held the menu still before it moved.
@MainActor @Observable final class MenuPick<Value: Equatable> {
    /// Nil once the page has it. Read only by the menu and its button, as `MenuState` is.
    private(set) var value: Value?
    @ObservationIgnored private var change: (() -> Void)?
    @ObservationIgnored private var turn = 0

    func pick(_ new: Value, _ change: @escaping () -> Void) {
        turn += 1
        let this = turn
        self.change = change
        withAnimation(Theme.spring) { value = new }
        DispatchQueue.main.asyncAfter(deadline: .now() + MenuMotion.calmTime) { if self.turn == this { self.finish() } }
    }

    /// Now, if it still waits: the workout starts or ends, or the app is about to leave the screen.
    func finish() {
        guard let now = change else { return }
        change = nil
        now()
        value = nil
    }
}

extension EnvironmentValues {
    /// Inside a menu: open, or on its way there. False: in its button, or on its way back.
    @Entry var menuGrown = true
}

/// Keeps a menu on the page from the tap that opens it until it is back in its button.
///
/// The menu is built first, still inside its button, and starts to grow once it is there: built and moved in the same
/// step, the first frames were spent laying out its rows.
struct GrowingMenu<Content: View>: View {
    let isOpen: Bool
    /// The page makes room for the menu as it grows. Otherwise it lies over the page.
    var makesRoom = false
    /// Stays built while it is closed, out of sight: for a menu whose rows take longer than a frame to make.
    var kept = false
    /// Moves on `MenuMotion.calm`.
    var calm = false
    var onClosed: () -> Void = {}
    @ViewBuilder let content: () -> Content

    /// On the page; for one that is kept: in sight.
    @State private var built = false
    @State private var grown = false
    /// Counts openings and closings, so that the end of an earlier closing can't take down a menu opened since.
    @State private var turn = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        MenuRoom(share: makesRoom && !grown ? 0 : 1) {
            if built || kept {
                content()
                    .environment(\.menuGrown, grown)
                    .opacity(reduceMotion && !grown ? 0 : 1)
                    // At once, whatever moves meanwhile: closed, it is a dot in its corner.
                    .animation(nil) { $0.opacity(built ? 1 : 0) }
                    .allowsHitTesting(grown)
                    .accessibilityHidden(!grown)
                    .transition(.identity)
                    .onAppear { if isOpen { grow() } }
            }
        }
        .onChange(of: isOpen, initial: true) { _, now in
            if !now {
                shrink()
            } else {
                let there = built || kept
                if !built { build(true) }
                if there { grow() }
            }
        }
    }

    private func build(_ on: Bool) {
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) { built = on }
    }

    private func grow() {
        turn += 1
        withAnimation(reduceMotion ? Theme.fade : calm ? MenuMotion.calm : MenuMotion.open) { grown = true }
    }

    private func shrink() {
        guard built else { return }
        turn += 1
        let this = turn
        // A spring says it is done a point or two early: a calm one waits until it has come to rest.
        withAnimation(reduceMotion ? Theme.fade : calm ? MenuMotion.calm : MenuMotion.close,
                      completionCriteria: calm ? .removed : .logicallyComplete) {
            grown = false
        } completion: {
            guard turn == this else { return }
            build(false)
            onClosed()
        }
    }
}

/// `GrowingMenu` for one of the menus in a `MenuState`: the page itself never reads which one is open.
struct StateMenu<Key: Hashable, Content: View>: View {
    let state: MenuState<Key>
    let key: Key
    var calm = false
    var onClosed: () -> Void = {}
    @ViewBuilder let content: () -> Content

    var body: some View {
        GrowingMenu(isOpen: state.open == key, calm: calm, onClosed: onClosed, content: content)
    }
}

/// A tap anywhere beside an open menu puts it away.
struct MenuBackdrop<Key: Hashable>: View {
    let state: MenuState<Key>
    let close: () -> Void

    var body: some View {
        if state.open != nil {
            Color.clear
                .frame(width: 4000, height: 4000)
                .contentShape(Rectangle())
                .onTapGesture(perform: close)
                .accessibilityHidden(true)
        }
    }
}

/// Gives what is in it `share` of its height, from the top.
private struct MenuRoom: Layout {
    var share: CGFloat
    var animatableData: CGFloat {
        get { share }
        set { share = newValue }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let menu = subviews.first else { return .zero }
        let size = menu.sizeThatFits(proposal)
        return CGSize(width: size.width, height: max(0, size.height * share))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: proposal)
    }
}

// MARK: - The shapes that grow

/// A menu's edge on its way from its button to its full size.
struct MenuShape: InsettableShape {
    enum Start {
        /// A place in the menu's own coordinates; no height or no width for a button with no shape of its own.
        case at(CGRect)
        /// A circle at the end of a capsule, behind a round button as large as the capsule is high. It ends a little
        /// smaller than the button (`tuck`): as large, its line and its fill showed around the button's edge, which
        /// itself gives and bounces under the finger.
        case trailingCircle
        /// Nothing, in its own middle.
        case middle
    }

    private static let tuck: CGFloat = 5

    var share: CGFloat
    let start: Start
    var radius: CGFloat = Theme.radius
    /// Below 1 the width runs ahead of the height, above 1 it lags behind.
    var bend: CGFloat = 1
    var inset: CGFloat = 0
    var animatableData: CGFloat {
        get { share }
        set { share = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let from: CGRect
        switch start {
        case .at(let place): from = place.offsetBy(dx: rect.minX, dy: rect.minY)
        case .trailingCircle:
            from = CGRect(x: rect.maxX - rect.height, y: rect.minY, width: rect.height, height: rect.height)
                .insetBy(dx: Self.tuck, dy: Self.tuck)
        case .middle: from = CGRect(x: rect.midX, y: rect.midY, width: 0, height: 0)
        }
        let down = max(0, share), across = down < 1 ? pow(down, bend) : down
        func between(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat { a + (b - a) * t }
        let left = between(from.minX, rect.minX, across) + inset, right = between(from.maxX, rect.maxX, across) - inset
        let top = between(from.minY, rect.minY, down) + inset, bottom = between(from.maxY, rect.maxY, down) - inset
        guard right > left, bottom > top else { return Path() }
        let edge = CGRect(x: left, y: top, width: right - left, height: bottom - top)
        return Path(roundedRect: edge, cornerRadius: min(max(0, radius - inset), min(edge.width, edge.height) / 2),
                    style: .continuous)
    }

    func inset(by amount: CGFloat) -> MenuShape {
        var shape = self
        shape.inset += amount
        return shape
    }
}

/// A list on a panel. `start`: where its button is, in the panel's own coordinates.
private struct MenuPanel: ViewModifier {
    let start: (GeometryProxy) -> CGRect
    @Environment(\.menuGrown) private var grown
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private func shape(_ geo: GeometryProxy) -> MenuShape {
        MenuShape(share: grown || reduceMotion ? 1 : 0, start: .at(start(geo)), bend: 0.6)
    }

    func body(content: Content) -> some View {
        content
            .mask { GeometryReader { shape($0) } }
            .background { GeometryReader { shape($0).fill(MenuMotion.fill) } }
            .overlay {
                GeometryReader { shape($0).strokeBorder(Theme.text.opacity(0.14), lineWidth: 1) }
                    .allowsHitTesting(false)
            }
    }
}

/// A row of a list: it comes down into its place from a little above, each one from further than the one before it, so
/// they spread out one after the other. Never so far that two rows' words touch.
private struct MenuRowMove: ViewModifier {
    let index: Int
    @Environment(\.menuGrown) private var grown
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.offset(y: grown || reduceMotion ? 0 : -(12 + CGFloat(min(index, 12)) * 7))
    }
}

/// The words of a menu that grows out of something at its far end come along with its near edge. Standing still, they
/// lay outside the panel while it was small, and it opened and closed as an empty box.
private struct MenuSlide: ViewModifier {
    /// On screen.
    let source: CGRect
    @Environment(\.menuGrown) private var grown
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let there = grown || reduceMotion, source = source
        content.visualEffect { view, panel in
            let place = panel.frame(in: .global)
            return view.offset(x: there ? 0 : max(0, source.midX - place.minX), y: there ? 0 : max(0, source.midY - place.minY))
        }
    }
}

/// One choice on a capsule of its own.
private struct MenuCapsule: ViewModifier {
    let selected: Bool
    let start: MenuShape.Start
    @Environment(\.menuGrown) private var grown
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let shape = MenuShape(share: grown || reduceMotion ? 1 : 0, start: start, radius: 100, bend: 2)
        content
            .spreads(selected, off: MenuMotion.fill)
            .clipShape(shape)
            // Not seen on the chosen one, which is filled with the same color.
            .overlay { shape.strokeBorder(Theme.text.opacity(0.14), lineWidth: 1) }
            .contentShape(Capsule())
    }
}

/// Travels from its button to its place.
private struct MenuTravel: ViewModifier {
    /// The middle of the button.
    let from: CGPoint
    /// The coordinate space `from` is in; nil: the screen.
    let space: String?
    /// Grows from nothing on the way, for things whose own shape can't (glass).
    let grows: Bool
    @Environment(\.menuGrown) private var grown
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let there = grown || reduceMotion, from = from, space = space
        content
            .scaleEffect(there || !grows ? 1 : 0.01)
            .visualEffect { view, geo in
                let place = space.map { geo.frame(in: .named($0)) } ?? geo.frame(in: .global)
                return view.offset(x: there ? 0 : from.x - place.midX, y: there ? 0 : from.y - place.midY)
            }
    }
}

/// Comes down with the page under it, as if fixed to its top edge, and appears softly on the way. Growing out of a corner,
/// its words went from specks to full size in four frames, while the page moved in another direction.
private struct MenuDrawer: ViewModifier {
    @Environment(\.menuGrown) private var grown
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.modifier(DrawerStep(share: grown || reduceMotion ? 1 : 0))
    }
}

private struct DrawerStep: ViewModifier, Animatable {
    var share: CGFloat
    var animatableData: CGFloat {
        get { share }
        set { share = newValue }
    }

    /// The soft edge it comes out from under. Open, it lies in the gap above the menu and covers nothing.
    private static let edge: CGFloat = 14

    func body(content: Content) -> some View {
        let share = share, part = min(1, max(0, share))
        content
            .opacity(min(1, max(0, (share - 0.1) / 0.75)))
            .mask {
                GeometryReader { geo in
                    VStack(spacing: 0) {
                        LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
                            .frame(height: Self.edge)
                        Color.black
                    }
                    .padding(.top, geo.size.height * (1 - part) - Self.edge * part)
                    .padding(.bottom, -20)
                    // Rows that scroll sideways go on to the edge of the screen.
                    .padding(.horizontal, -60)
                }
            }
            // The same number that makes the room (`MenuRoom`): the menu and the page never part.
            .visualEffect { view, geo in view.offset(y: -geo.size.height * (1 - share)) }
    }
}

/// One of two labels in the same place: the one that leaves is nearly gone before the other shows, so their words are
/// never read through each other.
private struct TakesTurn: ViewModifier, Animatable {
    var share: CGFloat
    var animatableData: CGFloat {
        get { share }
        set { share = newValue }
    }

    func body(content: Content) -> some View {
        content.opacity(min(1, max(0, (share - 0.4) / 0.6)))
    }
}

/// A line that comes into an open menu is uncovered from its top edge as the lines under it make room, and covered
/// again as they come back up. It stands still and keeps its height: squeezed flat, its words were a smear.
private struct MenuLine: Transition {
    func body(content: Content, phase: TransitionPhase) -> some View {
        content.clipShape(TopPart(share: phase.isIdentity ? 1 : 0))
    }
}

private struct TopPart: Shape {
    var share: CGFloat
    var animatableData: CGFloat {
        get { share }
        set { share = newValue }
    }

    func path(in rect: CGRect) -> Path {
        Path(CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height * min(1, max(0, share))))
    }
}

/// The old words roll up and out as the new ones come up from under them. Belongs in something clipped.
private struct MenuWords: Transition {
    func body(content: Content, phase: TransitionPhase) -> some View {
        content.modifier(RollStep(part: phase.value))
    }
}

/// On and off without a fade: the fill spreads from the middle, and what it covers is drawn again in the other color.
/// Faded, a button and its icon were the same gray half way.
private struct Spreads: ViewModifier {
    let on: Bool
    let off: Color
    let fill: Color
    let ink: Color
    let edge: Color?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .foregroundStyle(Theme.text)
            .background(off, in: Capsule())
            .overlay {
                content
                    .foregroundStyle(ink)
                    .background(fill, in: Capsule())
                    .overlay { if let edge { Capsule().strokeBorder(edge, lineWidth: 1.5) } }
                    .mask { Spot(share: on || reduceMotion ? 1 : 0) }
                    .opacity(on || !reduceMotion ? 1 : 0)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
    }
}

/// A circle in the middle that covers all of its room at 1.
private struct Spot: Shape {
    var share: CGFloat
    var animatableData: CGFloat {
        get { share }
        set { share = newValue }
    }

    func path(in rect: CGRect) -> Path {
        guard share > 0 else { return Path() }
        let radius = hypot(rect.width, rect.height) / 2 * share
        return Path(ellipseIn: CGRect(x: rect.midX - radius, y: rect.midY - radius, width: 2 * radius, height: 2 * radius))
    }
}

extension AnyTransition {
    @MainActor static var menuLine: AnyTransition { AnyTransition(MenuLine()) }
    /// The checkmark of the row just picked.
    static var menuMark: AnyTransition { .scale(scale: 0.01) }
    /// Words that take each other's place on a button.
    @MainActor static var menuWords: AnyTransition { AnyTransition(MenuWords()) }
}

extension View {
    /// The panel of a list, growing from `start` (in the panel's own coordinates).
    func menuPanel(from start: CGRect) -> some View { modifier(MenuPanel { _ in start }) }

    func menuRow(_ index: Int) -> some View { modifier(MenuRowMove(index: index)) }

    func menuCapsule(selected: Bool, from start: MenuShape.Start) -> some View {
        modifier(MenuCapsule(selected: selected, start: start))
    }

    /// Travels from the point `from`: on the screen, or in the space named `space`.
    func menuTravels(from: CGPoint, in space: String? = nil, grows: Bool = false) -> some View {
        modifier(MenuTravel(from: from, space: space, grows: grows))
    }

    /// For a `GrowingMenu` that makes room and is `calm`.
    func menuDrawer() -> some View { modifier(MenuDrawer()) }

    /// One of two labels in the same place, seen while `on`.
    func takesTurn(_ on: Bool) -> some View {
        modifier(TakesTurn(share: on ? 1 : 0)).accessibilityHidden(!on)
    }

    /// A round button or a capsule that is on or off. Set in an animated change.
    func spreads(_ on: Bool, off: Color, fill: Color = Theme.text, ink: Color = Theme.onText,
                 edge: Color? = nil) -> some View {
        modifier(Spreads(on: on, off: off, fill: fill, ink: ink, edge: edge))
    }
}

// MARK: - Actions under a row

/// A row whose actions open under it: they come out of the button on it, at `button` points from its trailing edge, as
/// the rows below make room.
struct ActionsRow<Head: View, Actions: View>: View {
    let isOpen: Bool
    /// From the row's trailing edge to the middle of the button. Nil: the middle of the row.
    var button: CGFloat?
    @ViewBuilder let head: () -> Head
    /// Given where the button is, in the space named `ActionsRowSpace.name`.
    @ViewBuilder let actions: (CGPoint) -> Actions
    @State private var size: CGSize = .zero
    @State private var view = RowInView()

    var body: some View {
        VStack(spacing: 0) {
            // In front, so the actions come out from under the button and never take a second tap meant for it.
            head().onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
                .background { RowMark(view: view).accessibilityHidden(true) }
                .zIndex(1)
            GrowingMenu(isOpen: isOpen, makesRoom: true) {
                actions(CGPoint(x: button.map { size.width - $0 } ?? size.width / 2, y: size.height / 2))
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { view.room($0, opening: isOpen) }
        }
        .coordinateSpace(name: ActionsRowSpace.name)
    }
}

enum ActionsRowSpace { static let name = "actionsRow" }

/// Keeps what opens under a row in view: near the bottom of the screen the page moves up with it as it opens, and back
/// down as it closes. Without it the actions of a row there opened behind the tab bar.
@MainActor private final class RowInView {
    weak var head: UIView?
    /// The room under the row, as of the last frame.
    private var height: CGFloat = 0
    /// How far the page was moved up for this row, and where that left it.
    private var moved: CGFloat = 0
    private var left: CGFloat = 0
    /// How much of the row itself was out of view as its actions began to open.
    private var behind: CGFloat = 0

    /// Called on every frame on which that room grows or shrinks.
    func room(_ now: CGFloat, opening: Bool) {
        let before = height
        height = now
        guard let head, let page = page(of: head) else { return }
        // Scrolled by hand since: the page stays where the finger left it.
        if page.isDragging || page.isDecelerating || abs(page.contentOffset.y - left) > 1 { moved = 0 }
        if opening {
            let hidden = head.convert(head.bounds, to: nil).maxY - lowest(page)
            if before <= 0 { behind = max(0, hidden) }
            // The row's own hidden part comes up over the first 44 points, not all in the first frame.
            let over = hidden + now - behind * (1 - min(1, now / 44))
            guard over > 0, !page.isDragging, !page.isDecelerating else { return }
            page.contentOffset.y += over
            moved += over
        } else if moved > 0, now < before {
            let back = min(moved, before - now)
            page.contentOffset.y -= back
            moved -= back
        }
        if now <= 0 { moved = 0 }
        left = page.contentOffset.y
    }

    private func page(of view: UIView) -> UIScrollView? {
        var next = view.superview
        while let current = next {
            if let page = current as? UIScrollView, page.isScrollEnabled { return page }
            next = current.superview
        }
        return nil
    }

    /// On screen: the top of the tab bar, or the page's own end where the tabs stand at the side.
    private func lowest(_ page: UIScrollView) -> CGFloat {
        let end = page.convert(page.bounds, to: nil).maxY - page.safeAreaInsets.bottom
        var next: UIResponder? = page
        while let current = next {
            if let bar = (current as? UITabBarController)?.tabBar, let window = bar.window {
                let top = bar.convert(bar.bounds, to: nil).minY
                return top > window.bounds.midY ? min(end, top) : end
            }
            next = current.next
        }
        return end
    }
}

private struct RowMark: UIViewRepresentable {
    let view: RowInView

    func makeUIView(context: Context) -> UIView {
        let mark = UIView()
        mark.isUserInteractionEnabled = false
        view.head = mark
        return mark
    }

    func updateUIView(_ mark: UIView, context: Context) { view.head = mark }
}

extension View {
    /// `top` above this, with no gap of its own between them: what opens there brings the gap with it. Among the rows of
    /// a spaced stack, a closed menu would still leave that stack's gap.
    func under<Top: View>(@ViewBuilder _ top: () -> Top) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            top()
            self
        }
    }
}

// MARK: - Options beside the thing they belong to

/// One row of an options menu. The current choice carries a checkmark, a destructive action is red.
struct MenuOption: Identifiable {
    let title: String
    var systemImage: String? = nil
    var selected = false
    var destructive = false
    /// Runs once the menu is gone, so it can change the page or open a card.
    let action: () -> Void
    var id: String { title }
}

struct OptionsMenu {
    let title: String
    var message: String? = nil
    let options: [MenuOption]
}

/// Where the things that open a menu are on screen. Asked only as a menu opens, so nothing is worked out while they
/// scroll.
@MainActor final class MenuSources {
    private struct Source { weak var view: UIView? }
    private var sources: [AnyHashable: Source] = [:]

    func add(_ view: UIView, for id: AnyHashable) { sources[id] = Source(view: view) }

    func frame(_ id: AnyHashable) -> CGRect? {
        guard let view = sources[id]?.view, view.window != nil else { return nil }
        return view.convert(view.bounds, to: nil)
    }
}

private struct MenuSourceView: UIViewRepresentable {
    let id: AnyHashable
    let sources: MenuSources

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: UIView, context: Context) { sources.add(view, for: id) }
}

extension View {
    /// An options menu for `id` grows out of this view.
    func menuSource(_ id: AnyHashable, in sources: MenuSources) -> some View {
        background { MenuSourceView(id: id, sources: sources).accessibilityHidden(true) }
    }

    /// A short list of choices or actions beside the thing it belongs to (its `menuSource` has the item's id), over
    /// everything else on screen.
    func optionsMenu<Item: Identifiable>(item: Binding<Item?>, sources: MenuSources,
                                         menu: @escaping (Item) -> OptionsMenu) -> some View {
        modifier(OptionsMenuModifier(item: item.wrappedValue, id: item.wrappedValue.map { AnyHashable($0.id) },
                                     sources: sources, clear: { item.wrappedValue = nil }, menu: menu))
    }
}

/// Presents the menu and owns its closing. The cover comes and goes without the system's animation; the menu's own
/// growing is what is seen. The cover stays until the menu is back in its source, and the picked action runs after that.
private struct OptionsMenuModifier<Item>: ViewModifier {
    let item: Item?
    let id: AnyHashable?
    let sources: MenuSources
    let clear: () -> Void
    let menu: (Item) -> OptionsMenu

    /// Kept while the menu closes, when the owner's state is already cleared.
    @State private var shown: Item?
    @State private var source: CGRect = .zero
    @State private var presented = false
    @State private var open = false
    @State private var change: CardChange?
    @State private var closings = 0

    func body(content: Content) -> some View {
        content
            .fullScreenCover(isPresented: $presented) {
                if let value = item ?? shown {
                    OptionsStage(menu: menu(value), source: source, isOpen: open, pick: pick, close: close, onClosed: gone)
                }
            }
            .transaction(value: presented) { $0.disablesAnimations = true }
            .onChange(of: id, initial: true) { _, new in
                guard new != nil, let item, let id else { return shut() }
                shown = item
                source = sources.frame(id) ?? .zero
                change = nil
                open = true
                presented = true
            }
            // Leaving the app right after a pick: done now, not when the menu is gone.
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in
                change?.run()
            }
    }

    private func pick(_ option: MenuOption) {
        guard open else { return }
        change = CardChange(option.action)
        close()
    }

    private func close() {
        shut()
        clear()
    }

    private func shut() {
        guard open else { return }
        open = false
        closings += 1
        let this = closings
        // Whatever becomes of the movement, the cover never stays up over the page.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { if closings == this { gone() } }
    }

    private func gone() {
        guard presented, !open else { return }
        presented = false
        if let change { CalmFrame.run { change.run() } }
    }
}

private struct OptionsStage: View {
    let menu: OptionsMenu
    /// On screen.
    let source: CGRect
    let isOpen: Bool
    let pick: (MenuOption) -> Void
    let close: () -> Void
    let onClosed: () -> Void

    var body: some View {
        GeometryReader { geo in
            let page = geo.frame(in: .global)
            ZStack(alignment: .topLeading) {
                Color.clear
                    .contentShape(Rectangle())
                    .ignoresSafeArea()
                    .onTapGesture(perform: close)
                    .accessibilityLabel("Close")
                    .accessibilityAddTraits(.isButton)
                GrowingMenu(isOpen: isOpen, onClosed: onClosed) {
                    MenuBeside(source: source.offsetBy(dx: -page.minX, dy: -page.minY)) {
                        OptionsList(menu: menu, pick: pick)
                            .modifier(MenuSlide(source: source))
                            .modifier(MenuPanel { panel in
                                let frame = panel.frame(in: .global)
                                return CGRect(x: source.midX - frame.minX, y: source.midY - frame.minY, width: 0, height: 0)
                            })
                    }
                }
            }
        }
        .presentationBackground(.clear)
        .accessibilityAction(.escape, close)
    }
}

/// Puts a menu under its source, or over it where there is no room below, on the source's side of the screen.
private struct MenuBeside: Layout {
    let source: CGRect

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let menu = subviews.first else { return }
        let gap: CGFloat = 6, edge: CGFloat = 8
        let width = min(272, bounds.width - 2 * edge)
        let height = min(menu.sizeThatFits(ProposedViewSize(width: width, height: bounds.height - 2 * edge)).height,
                         bounds.height - 2 * edge)
        let x = source.midX > bounds.width / 2 ? source.maxX - width : source.minX
        let lowest = bounds.height - edge - height
        let y = source.maxY + gap <= lowest ? source.maxY + gap
            : source.minY - gap - height >= edge ? source.minY - gap - height : lowest
        menu.place(at: CGPoint(x: bounds.minX + min(max(edge, x), bounds.width - edge - width),
                               y: bounds.minY + max(edge, y)),
                   proposal: ProposedViewSize(width: width, height: height))
    }
}

private struct OptionsList: View {
    let menu: OptionsMenu
    let pick: (MenuOption) -> Void
    /// The row just tapped: the checkmark goes to it as the menu closes.
    @State private var picked: String?

    /// One of them is the current choice, rather than a list of things to do.
    private var chooses: Bool { menu.options.contains(where: \.selected) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                Text(menu.title)
                    .font(.subheadline.weight(.bold))
                    .accessibilityAddTraits(.isHeader)
                if let message = menu.message, !message.isEmpty { Text(message).font(.subheadline) }
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 18)
            .padding(.top, 10)
            .padding(.bottom, 6)
            .menuRow(0)
            ViewThatFits(in: .vertical) {
                rows
                ScrollView { rows }
                    .scrollBounceBehavior(.basedOnSize)
            }
        }
        .foregroundStyle(Theme.text)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
    }

    private var rows: some View {
        VStack(spacing: 0) {
            ForEach(Array(menu.options.enumerated()), id: \.element.id) { index, option in
                let marked = chooses && (picked.map { $0 == option.id } ?? option.selected)
                Button {
                    withAnimation(Theme.quick) { picked = option.id }
                    pick(option)
                } label: {
                    HStack(spacing: 12) {
                        Text(option.title)
                            .font(.body.weight(.semibold))
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 8)
                        if let symbol = option.systemImage { Image(systemName: symbol).font(.body.weight(.semibold)) }
                        if marked {
                            Image(systemName: "checkmark").font(.body.weight(.semibold))
                                .transition(Theme.transition(.menuMark))
                        }
                    }
                    .foregroundStyle(option.destructive ? Color.red : Theme.text)
                    .padding(.horizontal, 18)
                    .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.fluid)
                .accessibilityAddTraits(marked ? .isSelected : [])
                .menuRow(index + 1)
            }
        }
    }
}
