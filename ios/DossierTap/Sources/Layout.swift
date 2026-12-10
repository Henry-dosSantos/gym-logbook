import SwiftUI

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
