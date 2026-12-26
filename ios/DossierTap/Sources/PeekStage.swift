import DossierCore
import SwiftUI
import UIKit

// The day boxes over Today, moved by Core Animation.
//
// SwiftUI worked out the outline, the place of every row and the size of the text anew on the main thread, 120 times a
// second, for two boxes at once when changing days, and before anything moved a tapped day was first laid out and
// waited for. Here each day's box is laid out ahead of the tap, while nobody touches the screen, and a movement is
// worked out once and handed over whole: the main thread has nothing left to do while it runs, so it can't stutter.

/// A spring from where something is to where it goes, as `Animation.spring(duration:bounce:)` would take it there.
struct PeekSpring {
    var from: CGFloat
    var to: CGFloat
    var speed: CGFloat = 0
    var duration: CGFloat
    var bounce: CGFloat = 0

    /// Standing still.
    static func at(_ value: CGFloat) -> PeekSpring { PeekSpring(from: value, to: value, duration: 0.2) }

    func value(_ time: CGFloat) -> CGFloat {
        let wide = from - to
        guard time > 0 else { return from }
        guard wide != 0 || speed != 0 else { return to }
        let rate = 2 * CGFloat.pi / duration, damping = min(1, max(0.05, 1 - bounce))
        let fall = exp(-damping * rate * time)
        if damping > 0.999 { return to + (wide + (speed + rate * wide) * time) * fall }
        let turns = rate * (1 - damping * damping).squareRoot()
        return to + fall * (wide * cos(turns * time) + (speed + damping * rate * wide) / turns * sin(turns * time))
    }

    func speed(_ time: CGFloat) -> CGFloat {
        guard time > 0 else { return speed }
        return (value(time + 0.0005) - value(time - 0.0005)) / 0.001
    }
}

/// One day's box: its outline, and its workout in it, laid out once and only ever moved and scaled.
@MainActor final class PeekCard: UIView {
    /// All that the look of the workout depends on.
    struct Look: Equatable {
        let day: PeekDay
        let byRow: Bool
        let tint: Color?
        let under: CGFloat
        let room: CGFloat
        let width: CGFloat
        let type: DynamicTypeSize
    }

    private(set) var look: Look?
    /// On screen, or on its way in or out.
    private(set) var isOut = false
    private(set) var height: CGFloat = 1
    /// Where it is going: 0 behind its day, 1 all the way out.
    var goal: CGFloat { grown.to }

    private var fit: PeekFit?
    private var grown = PeekSpring.at(0)
    /// 0 in its place, -1 and 1 off the screen to either side.
    private var shift = PeekSpring.at(0)
    private var moving = false
    /// Counts its movements, so only the last one's end counts.
    private var turn = 0
    private var arrived: () -> Void = {}

    private let shape = CAShapeLayer()
    /// Tells how much of the movement has been shown.
    private let clock = CALayer()
    /// Cuts off what would show under the week while the box is as small as its day. A straight cut costs nothing; a
    /// mask in the box's shape had everything in it drawn twice, every frame.
    private let pane = UIView()
    private let carrier = UIView()
    private var host: UIHostingController<PeekContent>?

    override init(frame: CGRect) {
        super.init(frame: frame)
        shape.lineWidth = 1
        layer.addSublayer(shape)
        layer.addSublayer(clock)
        pane.clipsToBounds = true
        addSubview(pane)
        carrier.layer.anchorPoint = .zero
        pane.addSubview(carrier)
        registerForTraitChanges([UITraitUserInterfaceStyle.self, UITraitAccessibilityContrast.self]) { (card: PeekCard, _) in
            card.paint()
        }
        paint()
        park()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    private func paint() {
        still {
            shape.fillColor = UIColor.tertiarySystemBackground.resolvedColor(with: traitCollection).cgColor
            shape.strokeColor = UIColor(Color(light: 0xB9B9C0, dark: 0x4A4A4E)).resolvedColor(with: traitCollection).cgColor
        }
    }

    /// Lays the workout out, unless it already stands there just like that.
    func fill(_ new: Look, open: @escaping () -> Void) {
        guard new != look else { return }
        look = new
        let content = PeekContent(look: new, open: open)
        let host = self.host ?? UIHostingController(rootView: content)
        if self.host == nil {
            self.host = host
            // Where it stands on the screen must never change its layout.
            host.safeAreaRegions = []
            host.view.backgroundColor = .clear
            carrier.addSubview(host.view)
        } else {
            host.rootView = content
        }
        UIView.performWithoutAnimation {
            host.view.updateTraitsIfNeeded()
            let size = host.sizeThatFits(in: CGSize(width: new.width, height: new.room))
            height = min(max(60, new.room), max(1, size.height.rounded(.up)))
            carrier.bounds = CGRect(x: 0, y: 0, width: new.width, height: height)
            host.view.frame = carrier.bounds
            host.view.layoutIfNeeded()
        }
    }

    // MARK: Where it is

    /// Now, as shown on screen.
    var now: (grown: CGFloat, shift: CGFloat, speed: CGFloat) {
        guard moving else { return (grown.to, shift.to, 0) }
        let time = clock.presentation()?.zPosition ?? 0
        return (grown.value(time), shift.value(time), shift.speed(time))
    }

    /// The week moved, or the box has another height: it stands, or goes on, where it now belongs.
    func place(_ new: PeekFit) {
        guard new != fit else { return }
        fit = new
        cut()
        guard isOut else { return }
        if moving { move(grown.duration, bounce: grown.bounce, grown: grown.to, shift: shift.to, then: arrived) } else { stand() }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        cut()
    }

    private func cut() {
        guard let fit else { return }
        let frame = CGRect(x: bounds.minX, y: bounds.minY, width: bounds.width, height: max(0, fit.week.maxY - 2 - bounds.minY))
        guard pane.frame != frame else { return }
        still {
            pane.frame = frame
            pane.bounds.origin = frame.origin
        }
    }

    /// Brought on screen, standing still.
    func start(grown: CGFloat, shift: CGFloat, speed: CGFloat = 0) {
        still { stopAll() }
        self.grown = .at(grown)
        self.shift = .at(shift)
        self.shift.speed = speed
        moving = false
        isOut = true
        toTop()
        stand()
        alpha = 1
    }

    /// Off the screen, but still drawn and ready: a hidden view would only be drawn once it shows.
    func park() {
        turn += 1
        still { stopAll() }
        grown = .at(0)
        shift = .at(0)
        moving = false
        isOut = false
        alpha = 0
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
    }

    private func toTop() {
        guard let scroll = host?.view.firstScroll, scroll.contentOffset.y != 0 else { return }
        scroll.setContentOffset(.zero, animated: false)
    }

    private func stopAll() {
        shape.removeAllAnimations()
        carrier.layer.removeAllAnimations()
        clock.removeAllAnimations()
        layer.removeAnimation(forKey: "opacity")
    }

    private func still(_ change: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        change()
        CATransaction.commit()
    }

    /// Drawn where it ends up.
    private func stand() {
        guard let fit else { return }
        let at = fit.at(grown.to, shift.to)
        still {
            shape.path = at.outline
            carrier.layer.position = CGPoint(x: at.left, y: at.top)
            let size = (at.right - at.left) / fit.width
            carrier.layer.transform = CATransform3DMakeScale(size, size, 1)
        }
    }

    // MARK: Moving

    /// Goes there from wherever it is, at the speed it has. `then` runs once it has arrived, unless it was sent
    /// somewhere else on the way.
    func move(_ duration: CGFloat, bounce: CGFloat = 0, grown: CGFloat, shift: CGFloat, then: @escaping () -> Void) {
        turn += 1
        let mine = turn
        arrived = then
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.turn == mine else { return }
                self.moving = false
                self.grown = .at(self.grown.to)
                self.shift = .at(self.shift.to)
                self.still { self.stopAll() }
                then()
            }
        }
        run(duration, bounce, grown: grown, shift: shift)
        CATransaction.commit()
    }

    /// 120 steps a second, worked out here and played by the system.
    private func run(_ duration: CGFloat, _ bounce: CGFloat, grown newGrown: CGFloat, shift newShift: CGFloat) {
        guard let fit else { return }
        let time = moving ? clock.presentation()?.zPosition ?? 0 : 0
        grown = PeekSpring(from: grown.value(time), to: newGrown, speed: grown.speed(time), duration: duration, bounce: bounce)
        shift = PeekSpring(from: shift.value(time), to: newShift, speed: shift.speed(time), duration: duration, bounce: bounce)
        moving = true

        let rate: CGFloat = 120
        // Until less than half a point is left of either way.
        let nearGrown = 0.4 / max(200, fit.height), nearShift = 0.4 / max(200, fit.travel)
        var last = Int(duration * 3 * rate)
        while last > 6, abs(grown.value(CGFloat(last - 1) / rate) - newGrown) < nearGrown,
              abs(shift.value(CGFloat(last - 1) / rate) - newShift) < nearShift { last -= 1 }

        var paths: [CGPath] = [], places: [NSValue] = [], sizes: [NSNumber] = []
        for step in 0...last {
            let t = CGFloat(step) / rate
            let at = step == last ? fit.at(newGrown, newShift) : fit.at(grown.value(t), shift.value(t))
            paths.append(at.outline)
            places.append(NSValue(cgPoint: CGPoint(x: at.left, y: at.top)))
            sizes.append(NSNumber(value: Double((at.right - at.left) / fit.width)))
        }
        stand()

        let length = Double(last) / Double(rate)
        func play(_ key: String, _ values: [Any], on layer: CALayer) {
            let way = CAKeyframeAnimation(keyPath: key)
            way.values = values
            way.calculationMode = .linear
            way.duration = length
            way.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
            // Held at its end until `stopAll`, so that `now` never reads a clock that has gone back to 0.
            way.fillMode = .forwards
            way.isRemovedOnCompletion = false
            layer.add(way, forKey: key)
        }
        play("path", paths, on: shape)
        play("position", places, on: carrier.layer)
        play("transform.scale", sizes, on: carrier.layer)
        play("zPosition", [NSNumber(value: 0), NSNumber(value: length)], on: clock)
    }

    /// Reduce Motion: it comes and goes in its place.
    func show(_ on: Bool, then: @escaping () -> Void = {}) {
        turn += 1
        let mine = turn
        UIView.animate(withDuration: 0.2, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
            self.alpha = on ? 1 : 0
        } completion: { [weak self] _ in
            guard let self, self.turn == mine else { return }
            then()
        }
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard isUserInteractionEnabled, isOut, let host, carrier.frame.contains(point) else { return nil }
        return host.view.hitTest(convert(point, to: host.view), with: event)
    }
}

private extension UIView {
    var firstScroll: UIScrollView? {
        if let scroll = self as? UIScrollView { return scroll }
        for view in subviews { if let scroll = view.firstScroll { return scroll } }
        return nil
    }
}

/// What a card holds.
struct PeekContent: View {
    let look: PeekCard.Look
    let open: () -> Void

    var body: some View {
        PeekPage(day: look.day, byRow: look.byRow, tint: look.tint, under: look.under, open: open)
            .frame(width: look.width)
            .environment(\.dynamicTypeSize, look.type)
    }
}

/// Where the cards stand, in the page's own measure. It never takes a touch beside an open box.
@MainActor final class PeekStage: UIView {
    /// Room over the page, for a box that swings past its place.
    static let over: CGFloat = 300
    private let board = UIView()
    var type = DynamicTypeSize.large
    /// Where the page ends above the button pinned under it: nothing of a box may show below, where the week over it
    /// dissolves.
    var floor: CGFloat? { didSet { if floor != oldValue { setNeedsLayout() } } }
    /// The page got another size, or came on screen.
    var changed: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
        board.clipsToBounds = true
        addSubview(board)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func add(_ card: PeekCard) {
        board.addSubview(card)
        card.frame = board.bounds
        card.bounds = board.bounds
    }

    func front(_ card: PeekCard) { board.bringSubviewToFront(card) }

    override func layoutSubviews() {
        super.layoutSubviews()
        let tall = floor.map { min(bounds.height, max(0, $0 - 14) + Self.over) } ?? bounds.height
        board.frame = CGRect(x: 0, y: 0, width: bounds.width, height: tall)
        board.bounds = CGRect(x: 0, y: -Self.over, width: bounds.width, height: tall)
        for card in board.subviews {
            card.frame = board.bounds
            card.bounds = board.bounds
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { changed?() }
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        for card in board.subviews.reversed() {
            if let hit = card.hitTest(convert(point, to: card), with: event) { return hit }
        }
        return nil
    }

    /// Beside an open box a touch goes to what lies under this view.
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool { hitTest(point, with: event) != nil }
}

struct PeekStageView: UIViewRepresentable {
    let peek: DayPeek
    /// How wide the screen is, from the page's left edge.
    let page: CGFloat
    let floor: CGFloat?
    let openHistory: (DayDate) -> Void

    func makeUIView(context: Context) -> PeekStage {
        let stage = PeekStage()
        stage.type = context.environment.dynamicTypeSize
        peek.take(stage)
        return stage
    }

    func updateUIView(_ stage: PeekStage, context: Context) {
        stage.floor = floor
        peek.page = page
        peek.openHistory = openHistory
        let type = context.environment.dynamicTypeSize
        if stage.type != type {
            stage.type = type
            peek.getReady()
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: PeekStage, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions()
    }
}
