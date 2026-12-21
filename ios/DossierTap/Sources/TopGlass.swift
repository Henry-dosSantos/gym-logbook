import SwiftUI

/// The glass at the very top of a scrolling screen (Henry, build 23, after the Claude app): content that scrolls up
/// under the status bar and the screen's top buttons blurs, so the time and battery stay readable, and the blur
/// fades out in a gradient with no line where it ends.
///
/// SwiftUI has no public variable blur, and the system's soft scroll edge effect only sizes itself to real bars
/// (and Xcode 27 turns it hard on `safeAreaBar`), so this stacks four blur layers that each reach a little less far
/// down: the blur is strongest at the top edge and thins out step by step, and each step ends in its own gradient.
/// Under the blur, a wash of the page color, also fading out, keeps the status bar readable over busy content.
///
/// Place it as an overlay or background aligned to the top of anything at or below the status bar; it reaches up to
/// the top of the screen on its own and draws past its own bottom.
/// It never takes touches.
struct TopGlass: View {
    /// How much of it shows: 0 at the top of the page (nothing under the bar yet), 1 once content is under it.
    var amount: Double
    /// Below the status bar, the height that stays fully under glass: the bar's row of buttons.
    var cover: CGFloat
    /// Below that, how far the gradient runs out.
    var fade: CGFloat = 44

    private static let layers = 4

    var body: some View {
        // Measures how far its own top is from the top of the screen and draws from there, so the glass always starts
        // at the screen's top edge, under the status bar. (It used to rely on `ignoresSafeArea`, which does nothing
        // inside a scroll view's overlay on a hosted tab page: the glass then began below the status bar, with a
        // hard top edge.)
        GeometryReader { proxy in
            let above = max(0, proxy.frame(in: .global).minY)
            glass(solid: above / (above + cover + fade))
                .frame(width: proxy.size.width, height: above + cover + fade)
                .offset(y: -above)
        }
        .frame(height: 0, alignment: .top)
        .opacity(amount)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// `solid` is the share of the height, from the top, that is the status bar.
    private func glass(solid: CGFloat) -> some View {
        ZStack(alignment: .top) {
            ForEach(0..<Self.layers, id: \.self) { layer in
                Rectangle()
                    .fill(.ultraThinMaterial)
                    .mask { mask(layer) }
            }
            // The page color over the blur. It starts fully solid, because the page above this point is solid too
            // (tab pages are clipped at the status bar, so nothing scrolls behind it): the glass grows out of the
            // page color with no edge, in Dark and in Light, then thins out to nothing by the end of the fade.
            LinearGradient(
                stops: [.init(color: Theme.background, location: 0),
                        .init(color: Theme.background, location: solid),
                        .init(color: Theme.background.opacity(0.55), location: solid + (1 - solid) * 0.45),
                        .init(color: Theme.background.opacity(0), location: 1)],
                startPoint: .top, endPoint: .bottom)
        }
    }

    /// Layer 0 reaches the end of the fade; each layer after it stops a step higher, so the stack thins out.
    private func mask(_ layer: Int) -> some View {
        let step = fade / CGFloat(Self.layers)
        let lost = step * CGFloat(layer)
        return VStack(spacing: 0) {
            Rectangle()
            LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                .frame(height: fade - lost)
            Color.clear.frame(height: lost)
        }
    }
}
