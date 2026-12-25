import UIKit

/// The Workout tab while another tab is on screen: the ring and the time left of a rest, then how long it has been over.
/// Back on the Workout tab, or with no rest, it is the figure and "Workout" again.
///
/// A tab bar item can't animate a change of its image, so the figure shrinks and the ring grows picture by picture.
/// Only while nothing else in the bar moves: a new image laid the bar out again in the middle of its own selection.
@MainActor
final class RestTab {
    struct Rest: Equatable {
        var ends: Date?
        var total: TimeInterval = 0
        var overSince: Date?
    }

    static let symbol = "figure.strengthtraining.traditional"
    static let title = "Workout"

    /// The bar's selection or its pages are on their way.
    var busy: () -> Bool = { false }
    private weak var item: UITabBarItem?
    private weak var bar: UITabBar?
    private var rest: Rest?
    /// 0: the figure. 1: the ring.
    private var part: CGFloat = 0
    private var link: CADisplayLink?
    private var next: DispatchWorkItem?
    /// The ring as last drawn, for the way back once the rest is gone.
    private var fraction: CGFloat = 1

    /// `rest`: nil while the Workout tab is on screen or nothing is counted.
    func show(_ rest: Rest?, on item: UITabBarItem, in bar: UITabBar) {
        if self.item !== item {
            stop()
            part = 0
            self.item = item
        }
        self.bar = bar
        guard rest != self.rest else { return }
        self.rest = rest
        let end: CGFloat = rest == nil ? 0 : 1
        if part == end {
            if rest != nil { tick() } else { next?.cancel() }
        } else if UIAccessibility.isReduceMotionEnabled {
            part = end
            draw()
            tick()
        } else if link == nil {
            let link = CADisplayLink(target: Step(self), selector: #selector(Step.step(_:)))
            link.add(to: .main, forMode: .common)
            self.link = link
        }
    }

    private func stop() {
        link?.invalidate()
        link = nil
        next?.cancel()
        rest = nil
    }

    fileprivate func step(_ link: CADisplayLink) {
        guard !busy() else { return }
        let end: CGFloat = rest == nil ? 0 : 1
        // A quarter of a second from one to the other. After a held-up frame it goes on from where it was.
        let move = CGFloat(min(link.targetTimestamp - link.timestamp, 1 / 30) / 0.25)
        part = end > part ? min(end, part + move) : max(end, part - move)
        draw()
        if part == end {
            link.invalidate()
            self.link = nil
            tick()
        }
    }

    /// Draws the second, and comes back for the next one.
    private func tick() {
        next?.cancel()
        guard let rest else { return }
        if link == nil { draw() }
        let wait: TimeInterval
        if let end = rest.ends {
            let left = end.timeIntervalSinceNow
            // The model says so within a quarter of a second.
            guard left > 0 else { return }
            wait = left - left.rounded(.up) + 1
        } else if let since = rest.overSince {
            let past = Date().timeIntervalSince(since)
            wait = 1 - (past - past.rounded(.down))
        } else { return }
        let work = DispatchWorkItem { [weak self] in self?.tick() }
        next = work
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0.02, wait + 0.01), execute: work)
    }

    private func draw() {
        guard let item else { return }
        let over = rest?.ends == nil && rest?.overSince != nil
        var words = Self.title, spoken: String?
        if let end = rest?.ends {
            let left = max(0, end.timeIntervalSinceNow)
            words = RestFormat.clock(Int(left.rounded(.up)))
            spoken = "Rest, \(RestFormat.spoken(Int(left.rounded(.up)))) left"
            fraction = min(1, left / max(rest?.total ?? 1, 1))
        } else if let since = rest?.overSince {
            let past = max(0, Int(Date().timeIntervalSince(since)))
            words = "+" + RestFormat.clock(past)
            spoken = "Rest over, \(RestFormat.spoken(past)) ago"
            fraction = 1
        }
        let counts = part > 0.5 && rest != nil
        UIView.performWithoutAnimation {
            item.image = part == 0 ? UIImage(systemName: Self.symbol) : part < 0.5 ? figure(1 - part * 2) : ring(part * 2 - 1)
            item.title = counts ? words : Self.title
            item.setTitleTextAttributes(counts && over ? [.foregroundColor: UIColor(Theme.restOver)] : nil, for: .normal)
            item.accessibilityLabel = Self.title
            item.accessibilityValue = counts ? spoken : nil
            bar?.layoutIfNeeded()
        }
    }

    // MARK: Pictures

    /// The size the bar draws the symbol at, so nothing in it moves as one takes the other's place.
    private static let config = UIImage.SymbolConfiguration(pointSize: 18, weight: .medium, scale: .large)
    private static let whole = UIImage(systemName: symbol, withConfiguration: config) ?? UIImage()

    /// The figure, shrunk to `size`: in the bar's own color.
    private func figure(_ size: CGFloat) -> UIImage {
        let room = Self.whole.size
        return UIGraphicsImageRenderer(size: room).image { _ in
            Self.whole.draw(in: CGRect(origin: .zero, size: room)
                .insetBy(dx: room.width * (1 - size) / 2, dy: room.height * (1 - size) / 2))
        }.withRenderingMode(.alwaysTemplate)
    }

    private func ring(_ size: CGFloat) -> UIImage {
        let room = Self.whole.size
        return UIGraphicsImageRenderer(size: room).image { _ in
            let line = 3.5 * size
            let center = CGPoint(x: room.width / 2, y: room.height / 2)
            let radius = (min(room.width, room.height, 24) * size - line) / 2
            guard radius > 0 else { return }
            let orange = UIColor(Theme.timer)
            let track = UIBezierPath(arcCenter: center, radius: radius, startAngle: 0, endAngle: .pi * 2, clockwise: true)
            track.lineWidth = line
            orange.withAlphaComponent(0.28).setStroke()
            track.stroke()
            guard fraction > 0 else { return }
            let left = UIBezierPath(arcCenter: center, radius: radius, startAngle: -.pi / 2,
                                    endAngle: -.pi / 2 + .pi * 2 * fraction, clockwise: true)
            left.lineWidth = line
            left.lineCapStyle = .round
            orange.setStroke()
            left.stroke()
        }.withRenderingMode(.alwaysOriginal)
    }
}

/// A display link keeps its target: this one lets go of the tab.
@MainActor
private final class Step: NSObject {
    private weak var tab: RestTab?
    init(_ tab: RestTab) { self.tab = tab }

    @objc func step(_ link: CADisplayLink) {
        if let tab { tab.step(link) } else { link.invalidate() }
    }
}
