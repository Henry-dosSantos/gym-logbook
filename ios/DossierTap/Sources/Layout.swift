import SwiftUI
import UIKit

/// What kind of window a screen has, from the size classes (never from the device): the same code serves an
/// iPhone in portrait, an iPhone in landscape, the inner screen of a foldable and an iPad in any split.
///
/// Read the two environment values in the view and build one: `ScreenSize(horizontal: hSize, vertical: vSize)`.
struct ScreenSize {
    let horizontal: UserInterfaceSizeClass?
    let vertical: UserInterfaceSizeClass?

    /// Regular width: iPad, a foldable's inner screen, a large iPhone in landscape.
    var wide: Bool { horizontal == .regular }
    /// Compact height: an iPhone in landscape.
    var short: Bool { vertical == .compact }
    /// Wide or short: lay a screen out as two columns instead of one tall stack.
    var columns: Bool { wide || short }
    /// 20 pt on compact width, 32 pt on regular width.
    var margin: CGFloat { wide ? 32 : 20 }
}

extension View {
    /// A single-column form (plan editor, workout editor) on a wide window (iPad, a foldable's open screen): kept to
    /// a comfortable reading width in the middle instead of stretching rows across the screen. No change on a phone.
    func readableColumn() -> some View {
        frame(maxWidth: 680).frame(maxWidth: .infinity)
    }

    /// A scrolling page that ends at a button pinned under it: what scrolls out at the bottom dissolves over the last
    /// `height` points instead of being cut by a hard line just above the button. Leave that much clear space at the
    /// end of the page's content, so nothing is faded while it rests.
    func fadesOutAtBottom(_ height: CGFloat) -> some View {
        mask {
            VStack(spacing: 0) {
                Rectangle()
                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                    .frame(height: height)
            }
            // Open above and to the sides, so nothing else is clipped (a popped-out list, a shadow).
            .padding(.horizontal, -400)
            .padding(.top, -2000)
        }
    }

    /// On a solid bar of buttons pinned under a scrolling list (`safeAreaInset`): the list dissolves just above the bar
    /// instead of being cut by a line through a row. The list ends with 24 pt or more of clear space, so its last row
    /// is never faded.
    func fadesListAbove(_ on: Bool = true) -> some View {
        overlay(alignment: .top) { EdgeFade(edge: .bottom).offset(y: -EdgeFade.height).opacity(on ? 1 : 0) }
    }

    /// A list that scrolls beside something still, or above a button: what runs past its top or bottom edge dissolves
    /// into the page instead of being cut by a line through a row. An edge fades only while there is more behind it,
    /// so nothing is faded at rest. Drawn over the list (not a mask), so the glass buttons in it are left as they are.
    func softEdges(_ on: Bool = true) -> some View { modifier(SoftEdges(on: on)) }

    /// The bottom fade alone, for a list under a page bar: the room kept for the bar throws off the measuring in
    /// `softEdges`. `ended` comes from a `ScrollEnd` that is the last thing in the list.
    func softBottom(_ on: Bool, ended: Bool) -> some View {
        overlay(alignment: .bottom) {
            EdgeFade(edge: .bottom)
                .opacity(on && !ended ? 1 : 0)
                .animation(Theme.fade, value: ended)
        }
    }

    /// Makes this the content of a ScrollView exactly as tall as the space (or `minHeight` if that is more), so
    /// flexible children (`maxHeight: .infinity`, a Spacer) fill a tall screen and the whole thing scrolls on a
    /// short one.
    func fillingScroll(height: CGFloat, minHeight: CGFloat) -> some View {
        ScrollView {
            self.frame(height: max(height, minHeight), alignment: .top)
        }
        .scrollBounceBehavior(.basedOnSize)
    }
}

private struct SoftEdges: ViewModifier {
    let on: Bool
    @State private var more = More()

    private struct More: Equatable { var above = 0.0, below = 0.0 }

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: More.self) { page in
                /// Full strength 20 pt in; in steps, so a scroll redraws the fades a few times and no more.
                func amount(_ hidden: CGFloat) -> Double { (Double(min(20, max(0, hidden))) / 2).rounded() / 10 }
                let above = page.contentOffset.y + page.contentInsets.top
                let below = page.contentSize.height + page.contentInsets.bottom - page.contentOffset.y - page.containerSize.height
                return More(above: amount(above), below: amount(below))
            } action: { _, now in more = now }
            .overlay(alignment: .top) { EdgeFade(edge: .top).opacity(on ? more.above : 0) }
            .overlay(alignment: .bottom) { EdgeFade(edge: .bottom).opacity(on ? more.below : 0) }
    }
}

private struct EdgeFade: View {
    static let height: CGFloat = 26
    let edge: UnitPoint

    var body: some View {
        LinearGradient(colors: [Theme.background, Theme.background.opacity(0)], startPoint: edge,
                       endPoint: edge == .top ? .bottom : .top)
            .frame(height: Self.height)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// The last thing in a scrolling list: says when the end of the list is on screen (see `softBottom`).
struct ScrollEnd: View {
    @Binding var shown: Bool

    var body: some View {
        Color.clear
            .frame(height: 1)
            .onScrollVisibilityChange { shown = $0 }
            .accessibilityHidden(true)
    }
}

/// Content that fills the height it is given when it fits, and scrolls at its natural size when it does not.
/// `content(true)` is the filling version (flexible pieces may grow), `content(false)` the natural one.
struct FillOrScroll<Content: View>: View {
    var alignment: Alignment = .top
    @ViewBuilder let content: (_ fill: Bool) -> Content

    var body: some View {
        ViewThatFits(in: .vertical) {
            content(true)
                .frame(maxHeight: .infinity, alignment: alignment)
            ScrollView {
                content(false)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }
}

/// The device's name in sentences ("on this iPad"), so an iPad never reads "iPhone".
enum Device {
    @MainActor static var name: String { UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone" }
}

/// A row of buttons that fill the width. They are equal widths when every label fits that way. When one doesn't,
/// the stretching ones share the width in proportion to what each needs, so their labels shrink by about the same
/// amount instead of one staying full size beside a smaller one. Items that don't stretch (a round icon button)
/// keep their own width.
struct SharedRow: Layout {
    var spacing: CGFloat = 10

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let ideal = subviews.map { $0.sizeThatFits(.unspecified) }
        let gaps = spacing * CGFloat(max(0, subviews.count - 1))
        let width = proposal.width ?? ideal.reduce(gaps) { $0 + $1.width }
        return CGSize(width: width, height: ideal.map(\.height).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        for (view, width) in zip(subviews, widths(subviews, in: bounds.width)) {
            view.place(at: CGPoint(x: x, y: bounds.midY), anchor: .leading,
                       proposal: ProposedViewSize(width: width, height: bounds.height))
            x += width + spacing
        }
    }

    private func widths(_ subviews: Subviews, in total: CGFloat) -> [CGFloat] {
        let ideal = subviews.map { $0.sizeThatFits(.unspecified).width }
        // Stretching: takes more than it needs when offered more.
        let stretches = zip(subviews, ideal).map { view, needs in
            view.sizeThatFits(ProposedViewSize(width: needs + 200, height: nil)).width > needs + 1
        }
        let gaps = spacing * CGFloat(max(0, subviews.count - 1))
        let fixed = zip(ideal, stretches).reduce(CGFloat(0)) { $0 + ($1.1 ? 0 : $1.0) }
        let count = CGFloat(stretches.filter { $0 }.count)
        let room = max(0, total - gaps - fixed)
        let needed = zip(ideal, stretches).reduce(CGFloat(0)) { $0 + ($1.1 ? $1.0 : 0) }
        guard count > 0, needed > 0 else { return ideal }
        let equal = room / count
        let fitsEqual = zip(ideal, stretches).allSatisfy { !$0.1 || $0.0 <= equal }
        return zip(ideal, stretches).map { needs, stretch in
            guard stretch else { return needs }
            return fitsEqual ? equal : room * needs / needed
        }
    }
}

/// Two related parts of a page. Keep navigation outside so it can adapt independently.
/// Half open, each part has the usable area on its side of the crease: side by side as a book, one over the other
/// stood on a table. In a flat window `share` leaves enough width for the secondary controls.
/// The app's own layout, where the system's `ArrangementView` was used first: made while the phone was being opened
/// (a workout started closed, or closed and opened again), that one stayed empty until the app was restarted.
struct PairedPanes<Primary: View, Secondary: View>: View {
    var share: CGFloat = 0.5
    @ViewBuilder let primary: () -> Primary
    @ViewBuilder let secondary: () -> Secondary
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            let fold = Fold.of(geo)
            // One layout that turns, so a pane keeps its scroll position and what is typed in it.
            let layout = fold.above == nil ? AnyLayout(HStackLayout(spacing: fold.crease?.width ?? 0))
                : AnyLayout(VStackLayout(spacing: fold.gap))
            layout {
                primary()
                    .frame(width: fold.above == nil ? max(0, fold.crease?.minX ?? geo.size.width * share) : nil,
                           height: fold.above.map { max(0, $0) })
                secondary()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
            .animation(reduceMotion ? nil : Theme.snappy, value: fold)
        }
    }
}

extension ScreenSize {
    /// Room for two phone-sized panes, including margins. A horizontal fold
    /// gives them a usable region each even in a tall window.
    func pairs(in page: GeometryProxy) -> Bool {
        guard wide && !short else { return false }
        return Fold.of(page).isActive || (page.size.width >= 740 && page.size.width > page.size.height)
    }

    /// A page with room to spare both ways, held either way up: a full-screen iPad. Never an open iPhone Duo (under
    /// 670 pt on its short side), which keeps the closer layout made for it.
    func roomy(in page: GeometryProxy) -> Bool {
        wide && !short && !Fold.of(page).isActive && min(page.size.width, page.size.height) >= 690
    }
}

/// A column whose stretching rows (`stretches`) share the height left over, each up to its own limit. A row is never
/// given less than it needs, so a long list keeps its size and scrolls; a VStack squeezed such rows into each other.
struct StretchColumn: Layout {
    static var layoutProperties: LayoutProperties {
        var properties = LayoutProperties()
        properties.stackOrientation = .vertical
        return properties
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? subviews.map { $0.sizeThatFits(.unspecified).width }.max() ?? 0
        return CGSize(width: width, height: heights(subviews, width: width, room: proposal.height).reduce(0, +))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for (view, height) in zip(subviews, heights(subviews, width: bounds.width, room: bounds.height)) {
            view.place(at: CGPoint(x: bounds.minX, y: y), anchor: .topLeading,
                       proposal: ProposedViewSize(width: bounds.width, height: height))
            y += height
        }
    }

    private func heights(_ subviews: Subviews, width: CGFloat, room: CGFloat?) -> [CGFloat] {
        var heights = subviews.map { $0.sizeThatFits(ProposedViewSize(width: width, height: nil)).height }
        let limits = subviews.map { $0[StretchLimit.self] }
        guard let room else { return heights }
        // Asked how tall it could be (a stack does, to share out its height).
        guard room.isFinite else { return zip(heights, limits).map(max) }
        var spare = room - heights.reduce(0, +)
        // The shortest rows grow first, until they are all as tall as each other or at their limit.
        while spare > 0.5 {
            let open = heights.indices.filter { heights[$0] < limits[$0] - 0.5 }
            guard let least = open.map({ heights[$0] }).min() else { break }
            let growing = open.filter { heights[$0] < least + 0.5 }
            let next = open.map { heights[$0] }.filter { $0 >= least + 0.5 }.min() ?? .infinity
            let limit = growing.map { limits[$0] }.min() ?? least
            let step = min(spare / CGFloat(growing.count), min(next, limit) - least)
            guard step > 0 else { break }
            for i in growing { heights[i] += step }
            spare -= step * CGFloat(growing.count)
        }
        return heights
    }
}

private struct StretchLimit: LayoutValueKey {
    static let defaultValue: CGFloat = 0
}

extension View {
    /// In a `StretchColumn`: may grow to `limit` points when there is height to spare. Nil: keeps its own height.
    func stretches(to limit: CGFloat?) -> some View { layoutValue(key: StretchLimit.self, value: limit ?? 0) }
}

extension View {
    /// Give both panes a 20 pt gutter and keep scrollable content within its pane.
    func paneInset() -> some View {
        frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .clipped()
            .padding(10)
    }
}
