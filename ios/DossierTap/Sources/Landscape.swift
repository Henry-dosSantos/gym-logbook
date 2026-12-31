import DossierCore
import SwiftUI
import UIKit

// MARK: - Orientation

/// A regular iPhone stays in portrait. iPad and a foldable's inner screen turn, except during the first-run setup and
/// the walkthrough, which are laid out for portrait only: while one of those is up the app holds portrait.
@MainActor
enum OrientationLock {
    private(set) static var portraitOnly = false

    static func set(portraitOnly lock: Bool) {
        guard lock != portraitOnly else { return }
        portraitOnly = lock
        for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
            for window in scene.windows {
                window.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
            }
            if lock, scene.effectiveGeometry.interfaceOrientation.isLandscape {
                scene.requestGeometryUpdate(.iOS(interfaceOrientations: .portrait)) { _ in }
            }
        }
    }

    /// iPad: every way. A regular iPhone: portrait only (Henry, 2026-12-21: landscape on a 400 pt tall screen was
    /// cramped everywhere). A big iPhone screen (the iPhone Duo opened) turns like an iPad, unless setup or the
    /// walkthrough holds portrait.
    static func mask(for window: UIWindow?) -> UIInterfaceOrientationMask {
        if UIDevice.current.userInterfaceIdiom == .pad { return .all }
        if portraitOnly { return .portrait }
        return bigScreen(window) ? .allButUpsideDown : .portrait
    }

    /// The window's screen is at least 500 pt across its short side: a foldable's inner screen, never a phone's.
    private static func bigScreen(_ window: UIWindow?) -> Bool {
        guard let screen = window?.windowScene?.screen ?? (UIApplication.shared.connectedScenes.first as? UIWindowScene)?.screen
        else { return false }
        return min(screen.bounds.width, screen.bounds.height) >= 500
    }

    /// Asks UIKit for the mask again and turns back to portrait if the window may no longer be sideways (an iPhone
    /// Duo folded shut while it was turned).
    static func refresh(_ window: UIWindow?) {
        guard let window, let scene = window.windowScene else { return }
        window.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
        if mask(for: window) == .portrait, scene.effectiveGeometry.interfaceOrientation.isLandscape {
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: .portrait)) { _ in }
        }
    }
}

// MARK: - Progress chart

/// How an exercise's chart is laid out.
enum ChartLayout {
    /// Portrait: a fixed height, with the strip and the periods under it.
    case regular
    /// A turned iPhone: the chart fills the left of the page beside a panel of the goal and sessions, with the
    /// periods as a row of pills under it.
    case side
    /// Full screen: only the chart, the periods beside the readout.
    case full
}

/// The periods as a row of pills. The selected pill glides to the one tapped.
struct PeriodPills: View {
    let stops: [PeriodStop]
    /// Nil while the chart shows a stretch of its own.
    let selected: ProgressPeriod?
    /// As wide as there is room, every period with the same share.
    var fills = false
    let onPick: (ProgressPeriod) -> Void

    @Namespace private var pill
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 0) {
            ForEach(stops, id: \.period) { stop in
                let on = stop.period == selected
                Button { withAnimation(reduceMotion ? nil : .smooth(duration: 0.33)) { onPick(stop.period) } } label: {
                    Text(stop.period.title)
                        .font(.footnote.weight(.bold))
                        .fontDesign(.rounded)
                        .foregroundStyle(on ? Theme.onText : Theme.text)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .fixedSize(horizontal: !fills, vertical: true)
                        .padding(.horizontal, fills ? 1 : 9)
                        .frame(minWidth: fills ? nil : 34, maxWidth: fills ? .infinity : nil, minHeight: 38)
                        .background {
                            if on {
                                // `text` came out dark gray on glass, with black letters on it.
                                Capsule().fill(Theme.ink).matchedGeometryEffect(id: "selected", in: pill)
                            }
                        }
                        // With the capsule's edge around it, 44.
                        .touchable(Capsule(), short: 6, .vertical)
                }
                .buttonStyle(.press)
                .accessibilityLabel(stop.period.spoken)
                .accessibilityInputLabels([stop.period.title, stop.period.spoken])
                .accessibilityIdentifier(stop.period.title)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(3)
        .glassEffect(.regular, in: Capsule())
        .animation(reduceMotion ? nil : Theme.snappy, value: selected)
        .sensoryFeedback(.selection, trigger: selected)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Period")
    }
}

private extension ProgressPeriod {
    /// "3M" as VoiceOver says it: "3 months".
    var spoken: String {
        guard let count = Int(title.dropLast()), let unit = ["W": "week", "M": "month", "Y": "year"][title.suffix(1)] else {
            return self == .ytd ? "This year" : title
        }
        return "\(count) \(unit)\(count == 1 ? "" : "s")"
    }
}
