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

/// Two columns of cards on a page that scrolls: the first card starts the left column and the second the right one;
/// the rest, in order, go to whichever side makes the two columns end closest. Every card keeps its own height.
struct CardColumns: Layout {
    var spacing: CGFloat = 16

    private func frames(_ subviews: Subviews, width: CGFloat) -> (frames: [CGRect], height: CGFloat) {
        let column = max(0, (width - spacing) / 2)
        let heights = subviews.map { $0.sizeThatFits(ProposedViewSize(width: column, height: nil)).height }
        // Which of the free cards (from the third on) go right, as bits: every split is tried (a page has four at
        // most), and the most even one wins; of equals, the one with more on the left.
        let free = min(max(0, heights.count - 2), 10)
        func ends(_ split: Int) -> (left: CGFloat, right: CGFloat) {
            var left: CGFloat = 0, right: CGFloat = 0
            for (index, height) in heights.enumerated() {
                let onRight = index == 1 || (index >= 2 && index - 2 < free && split & (1 << (index - 2)) != 0)
                if onRight { right += height + spacing } else { left += height + spacing }
            }
            return (left, right)
        }
        var best = 0
        var gap = CGFloat.infinity
        for split in 0..<(1 << free) {
            let (left, right) = ends(split)
            if abs(left - right) < gap - 0.5 { gap = abs(left - right); best = split }
        }
        var left: CGFloat = 0, right: CGFloat = 0
        var result: [CGRect] = []
        for (index, height) in heights.enumerated() {
            let onRight = index == 1 || (index >= 2 && index - 2 < free && best & (1 << (index - 2)) != 0)
            result.append(CGRect(x: onRight ? column + spacing : 0, y: onRight ? right : left, width: column, height: height))
            if onRight { right += height + spacing } else { left += height + spacing }
        }
        return (result, max(0, max(left, right) - spacing))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        // Asked for its ideal size (no width given): a page's worth.
        let width = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? 700
        return CGSize(width: width, height: frames(subviews, width: width).height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, frame) in zip(subviews, frames(subviews, width: bounds.width).frames) {
            view.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                       proposal: ProposedViewSize(width: frame.width, height: frame.height))
        }
    }
}
