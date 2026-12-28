import SwiftUI
import UIKit

// The filters on Progress, coming out from under the search as the page makes room for them.
//
// Henry's recording of build 41 (2026-12-26): the page moved 6.7, 17, 4.7, 11.7 pt from one 1/60 s to the next. SwiftUI
// laid the whole page out again for every step, and the steps that missed the 120 Hz screen came out as a stutter. So
// the page takes its new place at once, in one layout, and what is seen of the way there is an animation of its layers:
// the system draws that by itself, on every frame of the screen, whatever the app is doing.
//
// Every step is added to what already runs, so filters closed half way slow down and turn round.

/// The filter chips, or once closed what they are set to. Takes the room of whichever shows, and nothing when neither.
struct FilterDrawer<Chips: View, Summary: View>: UIViewControllerRepresentable {
    let isOpen: Bool
    /// Something to say while closed.
    let sums: Bool
    /// What the chips and the summary show. Neither is worked out again until it changes.
    let shows: AnyHashable
    @ViewBuilder let chips: Chips
    @ViewBuilder let summary: Summary

    func makeUIViewController(context: Context) -> FilterDrawerController { FilterDrawerController() }

    func updateUIViewController(_ drawer: FilterDrawerController, context: Context) {
        let size = context.environment.dynamicTypeSize
        let key = AnyHashable([shows, AnyHashable(size)])
        if drawer.shows != key {
            drawer.shows = key
            // A chip changes colour in here: a page of its own asks for the full rate itself (FullRate.swift).
            drawer.fill(chips: AnyView(chips.dynamicTypeSize(size).tint(Theme.text).background { KeepsFullRate() }),
                        // Keeps its last words while it goes.
                        summary: sums ? AnyView(summary.dynamicTypeSize(size).tint(Theme.text)) : nil)
        }
        drawer.set(isOpen: isOpen, sums: sums)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiViewController drawer: FilterDrawerController,
                      context: Context) -> CGSize? {
        let width = proposal.width.flatMap { $0.isFinite && $0 > 0 ? $0 : nil } ?? drawer.lastWidth
        return CGSize(width: width, height: drawer.room(width))
    }
}

final class FilterDrawerController: UIViewController {
    var shows: AnyHashable?
    private(set) var lastWidth: CGFloat = 320

    private let chips = UIHostingController(rootView: AnyView(EmptyView()))
    private let summary = UIHostingController(rootView: AnyView(EmptyView()))
    /// Holds both, seen only below the page's top edge.
    private let window = UIView()
    private let edge = CAGradientLayer()

    private var isOpen: Bool?
    private var sums = false
    /// Opened or closed, and the page has not given the new room yet.
    private var turning: (picture: UIView?, top: CGFloat)?
    /// As last laid out.
    private var room: CGFloat = 0
    private var chipsTop: CGFloat = 0
    private var heights: [CGFloat: (chips: CGFloat, summary: CGFloat)] = [:]

    /// The soft edge they come out from under. It lies in the gap above the chips and covers nothing of them.
    private static let soft: CGFloat = 14

    override func loadView() {
        let stage = DrawerStage()
        stage.laidOut = { [weak self] in self?.place() }
        view = stage
        edge.colors = [UIColor.clear.cgColor, UIColor.black.cgColor]
        window.layer.mask = edge
        stage.addSubview(window)
        for host in [summary, chips] {
            addChild(host)
            host.safeAreaRegions = []
            host.view.backgroundColor = .clear
            host.view.layer.opacity = 0
            window.addSubview(host.view)
            host.didMove(toParent: self)
        }
    }

    func fill(chips: AnyView, summary: AnyView?) {
        loadViewIfNeeded()
        self.chips.rootView = chips
        if let summary { self.summary.rootView = summary }
        heights = [:]
    }

    func set(isOpen now: Bool, sums: Bool) {
        let before = isOpen
        isOpen = now
        self.sums = sums
        if let before, before != now {
            turning?.picture?.removeFromSuperview()
            turning = now ? leaving() : (nil, 0)
        }
        view.setNeedsLayout()
    }

    private func measured(_ width: CGFloat) -> (chips: CGFloat, summary: CGFloat) {
        if let known = heights[width] { return known }
        let most = CGSize(width: width, height: .greatestFiniteMagnitude)
        let found = (chips: chips.sizeThatFits(in: most).height.rounded(.up),
                     summary: summary.sizeThatFits(in: most).height.rounded(.up))
        heights[width] = found
        return found
    }

    func room(_ width: CGFloat) -> CGFloat {
        lastWidth = width
        let heights = measured(width)
        return isOpen == true ? heights.chips : sums ? heights.summary : 0
    }

    /// Everything to its place in the room the page gives now, and if this is the first layout since the tap, the way
    /// there from where it was.
    private func place() {
        let width = view.bounds.width, now = view.bounds.height
        guard width > 0 else { return }
        let heights = measured(width), open = isOpen == true
        // Just tapped, and laid out before the page gave the new room: that comes next.
        if turning != nil, abs(now - room(width)) >= 1 { return }
        let turn = turning, top = open ? 0 : -heights.chips
        // How far the page and the chips on it stood from where they are now.
        let page = self.room - now, own = chipsTop - top - page
        let still = UIAccessibility.isReduceMotionEnabled

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        window.frame = CGRect(x: 0, y: 0, width: width, height: now)
        chips.view.frame = CGRect(x: 0, y: top, width: width, height: heights.chips)
        summary.view.frame = CGRect(x: 0, y: now - heights.summary, width: width, height: heights.summary)
        // Past the sides and the bottom, so a chip that swells under a finger is not cut.
        let height = max(heights.chips, heights.summary) + Self.soft + 40
        edge.frame = CGRect(x: -20, y: -Self.soft, width: width + 40, height: height)
        edge.locations = [0, NSNumber(value: Double(Self.soft / height))]
        if turn != nil, !still {
            for layer in moving() { DrawerSpring.add(layer, "position.y", from: page) }
            // The edge stands still on the screen while the page moves under it.
            DrawerSpring.add(edge, "position.y", from: -page)
            if own != 0 { DrawerSpring.add(chips.view.layer, "position.y", from: own) }
        }
        show(chips.view, open)
        // It waits for the chips to be nearly gone: their words were read through each other.
        show(summary.view, !open && sums, after: turn != nil && !open ? 0.14 : 0)
        CATransaction.commit()

        if let turn {
            turning = nil
            if let picture = turn.picture, !still {
                picture.frame.origin.y = now + turn.top
                view.insertSubview(picture, at: 0)
                DispatchQueue.main.asyncAfter(deadline: .now() + DrawerSpring.time) { picture.removeFromSuperview() }
            }
        }
        self.room = now
        chipsTop = top
    }

    private func show(_ pane: UIView, _ on: Bool, after: TimeInterval = 0) {
        pane.isUserInteractionEnabled = on
        pane.accessibilityElementsHidden = !on
        let new: Float = on ? 1 : 0, old = pane.layer.opacity
        guard old != new else { return }
        pane.layer.opacity = new
        guard view.window != nil else { return }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = old - new
        fade.toValue = 0
        fade.isAdditive = true
        fade.duration = 0.2
        fade.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        fade.beginTime = pane.layer.convertTime(CACurrentMediaTime(), from: nil) + after
        fade.fillMode = .backwards
        fade.preferredFrameRateRange = DrawerSpring.rate
        pane.layer.add(fade, forKey: nil)
    }

    private var page: UIScrollView? {
        var next = view.superview
        while let current = next {
            if let page = current as? UIScrollView { return page }
            next = current.superview
        }
        return nil
    }

    /// All that scrolls with the page. Not what the system keeps in place over it (the scroll bars, the soft edge under
    /// the tab bar).
    private func moving() -> [CALayer] {
        (page?.layer.sublayers ?? []).filter { layer in
            guard layer !== page?.layer.mask else { return false }
            guard let part = layer.delegate as? UIView else { return true }
            let kind = String(describing: type(of: part))
            return !["Indicator", "Pocket", "EdgeEffect"].contains { kind.contains($0) }
        }
    }

    /// A picture of the end of the page that the chips push off the screen. Rows out of sight are taken down at once, and
    /// a hole stood there while they should still be on their way out. `top`: where it is, from the end of the drawer.
    private func leaving() -> (picture: UIView?, top: CGFloat) {
        guard let page, view.window != nil, !UIAccessibility.isReduceMotionEnabled else { return (nil, 0) }
        let gone = min(page.bounds.height, max(0, measured(lastWidth).chips - room))
        let strip = CGRect(x: page.bounds.minX, y: page.bounds.maxY - gone, width: page.bounds.width, height: gone)
        guard gone > 0, let picture = page.resizableSnapshotView(from: strip, afterScreenUpdates: false,
                                                                 withCapInsets: .zero) else { return (nil, 0) }
        picture.isUserInteractionEnabled = false
        picture.frame = view.convert(strip, from: page)
        return (picture, picture.frame.minY - view.bounds.height)
    }
}

/// Tells its controller each time the page gave it its room, in the same step that moves the page itself.
private final class DrawerStage: UIView {
    var laidOut: () -> Void = {}

    override func layoutSubviews() {
        super.layoutSubviews()
        laidOut()
    }
}

/// From where something was to where it already stands, on top of whatever moves it already.
@MainActor private enum DrawerSpring {
    static let rate = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
    /// By then it has come to rest.
    static let time: TimeInterval = 0.7

    static func add(_ layer: CALayer, _ key: String, from distance: CGFloat) {
        guard distance != 0 else { return }
        let spring = CASpringAnimation(perceptualDuration: 0.4, bounce: 0)
        spring.keyPath = key
        spring.fromValue = distance
        spring.toValue = 0
        spring.isAdditive = true
        spring.duration = time
        spring.preferredFrameRateRange = rate
        layer.add(spring, forKey: nil)
    }
}
