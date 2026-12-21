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
