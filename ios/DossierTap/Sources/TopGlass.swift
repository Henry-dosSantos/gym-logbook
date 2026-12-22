import SwiftUI
import UIKit

/// The blur at the very top of a scrolling screen, after the Claude app (Henry, build 24): content that scrolls up
/// under the status bar and the screen's top buttons blurs and fades into the page color, more the higher it goes,
/// and is sharp again just below the buttons. No line where it ends, and no darker band: the blur has no tint of its
/// own, and the page-color wash never goes fully solid.
///
/// SwiftUI has no public variable blur and its materials always add a gray tint, which is what made the build 23
/// glass read as a dark band. So this stacks four plain blur layers (UIKit blur with its tint views hidden), each
/// reaching a little less far down: strongest at the top edge, thinning out step by step, each step ending in its
/// own gradient.
///
/// Place it as an overlay or background aligned to the top of anything at or below the status bar; it reaches up to
/// the top of the screen on its own and draws past its own bottom.
/// It never takes touches.
struct TopGlass: View {
    /// How much of it shows: 0 at the top of the page (nothing under the bar yet), 1 once content is under it.
    var amount: Double
    /// Below the status bar, the height of the bar's row of buttons: the blur thins out across it.
    var cover: CGFloat
    /// Below that, how far the last of the blur runs out.
    var fade: CGFloat = 28
    /// Placed under a navigation bar instead of under the status bar: how much of the room above it is that bar's
    /// row of buttons.
    var buttonsAbove: CGFloat = 0
    /// False on one half of an open iPhone Duo's page and in a tall card: the page color alone, a little denser. Two
    /// blurs side by side showed an upright seam where the halves meet, and in a card the blur, which is lighter than a
    /// black page, stood as a gray band under the grabber; the page color runs into itself.
    var blurs = true
    /// On a page in a tall card, which is cut where the card's grabber ends: the fade starts there. Measured from the
    /// top of the screen it began half way through, as a line across the rows.
    var inCard = false

    /// Where each blur layer ends, as a share of the whole height. The first reaches the bottom; together they make
    /// the blur strongest under the status bar and lightest just under the buttons.
    private static let reaches: [CGFloat] = [1, 0.78, 0.6, 0.45]

    var body: some View {
        // Measures how far its own top is from the top of the screen and draws from there, so the blur always starts
        // at the screen's top edge, under the status bar. (`ignoresSafeArea` does nothing inside a scroll view's
        // overlay on a hosted tab page.)
        GeometryReader { proxy in
            let above = inCard ? proxy.safeAreaInsets.top : max(0, proxy.frame(in: .global).minY)
            // A card on a closed iPhone Duo gives its title's row to the list once that scrolls: nothing above then.
            let buttons = max(above + cover, inCard ? fade : 0)
            let height = buttons + fade
            // A closed iPhone Duo has its clock at the side and nothing above the buttons: the page color then holds
            // most of the way down them, or the blur shows as a gray block at the edge of the screen.
            let status = above - buttonsAbove
            let bar = status > 15 ? status : buttons * 0.6
            // Under the clock at the side as well: ending where the page does, it drew an upright line there.
            let sides = proxy.safeAreaInsets
            glass(bar: bar / height, buttons: buttons / height)
                .frame(width: proxy.size.width + sides.leading + sides.trailing, height: height)
                .offset(x: -sides.leading, y: -above)
        }
        .frame(height: 0, alignment: .top)
        .opacity(amount)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// `bar` and `buttons` are where the status bar and the row of buttons end, as shares of the height.
    private func glass(bar: CGFloat, buttons: CGFloat) -> some View {
        ZStack(alignment: .top) {
            if blurs {
                ForEach(Self.reaches, id: \.self) { reach in
                    ClearBlur(solidTo: reach * 0.4, reach: reach)
                }
            }
            // The page color over the blur, so the status bar stays readable: content under the clock is mostly
            // faded out, under the buttons about half, and it is back to full strength just below them.
            LinearGradient(
                stops: [.init(color: Theme.background.opacity(blurs ? 0.82 : 1), location: 0),
                        .init(color: Theme.background.opacity(blurs ? 0.62 : 0.9), location: bar),
                        .init(color: Theme.background.opacity(blurs ? 0.35 : 0.65), location: (bar + buttons) / 2),
                        .init(color: Theme.background.opacity(blurs ? 0.12 : 0.3), location: buttons),
                        .init(color: Theme.background.opacity(0), location: 1)],
                startPoint: .top, endPoint: .bottom)
        }
    }
}

/// A plain blur of what is behind it, with no tint, solid down to `solidTo` and fading out by `reach` (both shares
/// of its height).
private struct ClearBlur: UIViewRepresentable {
    var solidTo: CGFloat
    var reach: CGFloat

    func makeUIView(context: Context) -> BlurView { BlurView() }

    func updateUIView(_ view: BlurView, context: Context) {
        view.stops = (solidTo, reach)
    }

    final class BlurView: UIVisualEffectView {
        private let fadeMask = CAGradientLayer()
        var stops: (CGFloat, CGFloat) = (0, 1) { didSet { setNeedsLayout() } }

        init() {
            // Not one of the system materials: they lift dark colors, so a black page showed a gray band at the top.
            super.init(effect: UIBlurEffect(style: .regular))
            isUserInteractionEnabled = false
            fadeMask.colors = [UIColor.black.cgColor, UIColor.black.cgColor, UIColor.clear.cgColor]
            layer.mask = fadeMask
        }

        required init?(coder: NSCoder) { fatalError("not used") }

        override func layoutSubviews() {
            super.layoutSubviews()
            // Only the blur: the material's tint and fill views are what darken (Dark) or gray (Light) it.
            for view in subviews where !String(describing: type(of: view)).contains("Backdrop") {
                view.isHidden = true
            }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            fadeMask.frame = bounds
            fadeMask.locations = [0, NSNumber(value: Double(stops.0)), NSNumber(value: Double(stops.1))]
            CATransaction.commit()
        }

        override func traitCollectionDidChange(_ previous: UITraitCollection?) {
            super.traitCollectionDidChange(previous)
            setNeedsLayout()
        }
    }
}
