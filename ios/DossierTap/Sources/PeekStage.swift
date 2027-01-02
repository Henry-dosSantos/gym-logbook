import DossierCore
import SwiftUI
import UIKit

/// The visible portion of the home card, in Today's coordinates. The card can be in
/// a different column from the week. Never assume the week is the width of the card.
struct WeekdaySlot: Equatable {
    let frame: CGRect
    let viewport: CGRect?
    let canExtend: Bool

    func visible(above weekTop: CGFloat) -> CGRect? {
        var area = frame
        if canExtend {
            // A short phone plan leaves room before the week. Use it without moving the week.
            let available = weekTop - 12 - area.minY
            guard available > 0 else { return nil }
            // A header and five compact exercise rows, including the bottom inset.
            let preferred: CGFloat = 73 + 5 * 59
            area.size.height = min(max(area.height, preferred), available)
        }
        if let viewport { area = area.intersection(viewport) }
        guard !area.isNull, area.width > 0, area.height >= 120 else { return nil }
        return area
    }
}

private struct WeekdaySlotKey: PreferenceKey {
    static let defaultValue: WeekdaySlot? = nil

    static func reduce(value: inout WeekdaySlot?, nextValue: () -> WeekdaySlot?) {
        // A completed page may be kept behind the current one for Undo.
        if let next = nextValue() { value = next }
    }
}

extension View {
    /// Measure the original card, even while its contents are out of sight. Its
    /// layout and the outer list's scroll position never depend on the chosen day.
    @MainActor func weekdayCard(extend: Bool = false) -> some View {
        modifier(WeekdayCard(extend: extend))
    }

    @MainActor func receivesWeekdaySlot(_ peek: DayPeek) -> some View {
        onPreferenceChange(WeekdaySlotKey.self) { slot in
            MainActor.assumeIsolated { peek.place(in: slot) }
        }
    }
}

private struct WeekdayCard: ViewModifier {
    let extend: Bool
    @Environment(DayPeek.self) private var peek
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let showing = peek.open != nil
        content
            .allowsHitTesting(!showing)
            .opacity(showing ? 0 : 1)
            .scaleEffect(showing && !reduceMotion ? 0.975 : 1, anchor: .bottom)
            .animation(reduceMotion ? Theme.fade : .easeInOut(duration: showing ? 0.17 : 0.22), value: showing)
            .background {
                GeometryReader { geo in
                    let frame = geo.frame(in: .named(DayPeek.space))
                    let viewport = geo.bounds(of: .scrollView)?.offsetBy(dx: frame.minX, dy: frame.minY)
                    Color.clear.preference(key: WeekdaySlotKey.self,
                                           value: WeekdaySlot(frame: frame, viewport: viewport, canExtend: extend))
                }
            }
    }
}

/// A day's rows are laid out during idle time, as before. A tap changes only
/// transforms and opacity. It never resizes the text or reflows a list mid-move.
@MainActor final class PeekCard {
    struct Look: Equatable {
        let day: PeekDay
        let byRow: Bool
        let size: CGSize
        let type: DynamicTypeSize
    }

    private(set) var look: Look?
    private var host: UIHostingController<PeekContent>?
    let view = UIView()

    init() {
        view.alpha = 0
        view.isUserInteractionEnabled = false
        view.accessibilityElementsHidden = true
    }

    func fill(_ new: Look, open: @escaping () -> Void) {
        guard new != look else { return }
        look = new
        let content = PeekContent(look: new, open: open)
        UIView.performWithoutAnimation {
            let controller: UIHostingController<PeekContent>
            if let host {
                controller = host
                controller.rootView = content
            } else {
                controller = UIHostingController(rootView: content)
                controller.safeAreaRegions = []
                controller.view.backgroundColor = .clear
                view.addSubview(controller.view)
                host = controller
            }
            view.bounds = CGRect(origin: .zero, size: new.size)
            view.center = CGPoint(x: new.size.width / 2, y: new.size.height / 2)
            controller.view.frame = view.bounds
            controller.view.layoutIfNeeded()
        }
    }

    func resetScroll() {
        guard let scroll = host?.view.firstScroll, scroll.contentOffset.y != 0 else { return }
        scroll.setContentOffset(.zero, animated: false)
    }
}

private extension UIView {
    var firstScroll: UIScrollView? {
        if let scroll = self as? UIScrollView { return scroll }
        for view in subviews { if let scroll = view.firstScroll { return scroll } }
        return nil
    }
}

private struct PeekContent: View {
    let look: PeekCard.Look
    let open: () -> Void

    var body: some View {
        PeekPage(day: look.day, byRow: look.byRow, open: open)
            .frame(width: look.size.width, height: look.size.height, alignment: .top)
            .environment(\.dynamicTypeSize, look.type)
    }
}

/// One continuous surface in the original card's place. Opening lifts it gently
/// from the tapped side. Changing days moves just the words on that surface.
@MainActor final class PeekStage: UIView {
    private let plate = UIView()
    private var front: PeekCard?
    private var generation = 0
    private var origin = CGAffineTransform.identity
    var type = DynamicTypeSize.large
    var changed: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        plate.layer.cornerRadius = Theme.radius
        plate.layer.cornerCurve = .continuous
        plate.clipsToBounds = true
        plate.backgroundColor = UIColor(Color(light: 0xFFFFFF, dark: 0x171719))
        plate.alpha = 0
        addSubview(plate)
        updateEdge()
        registerForTraitChanges([UITraitUserInterfaceStyle.self, UITraitAccessibilityContrast.self]) { (stage: PeekStage, _) in
            stage.updateEdge()
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    private func updateEdge() {
        plate.layer.borderWidth = traitCollection.accessibilityContrast == .high ? 1 : 0.67
        plate.layer.borderColor = UIColor(Theme.line(0.13, strong: 0.54)).resolvedColor(with: traitCollection).cgColor
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { changed?() }
    }

    func add(_ card: PeekCard) { plate.addSubview(card.view) }

    private static let options: UIView.AnimationOptions = [.allowUserInteraction, .beginFromCurrentState]

    func show(_ card: PeekCard, in area: CGRect, fraction: CGFloat, direction: CGFloat) {
        generation &+= 1
        let old = front
        front = card
        let reduced = Theme.reduceMotion
        origin = CGAffineTransform(translationX: (fraction - 0.5) * 16, y: 12).scaledBy(x: 0.955, y: 0.955)
        plate.bounds = CGRect(origin: .zero, size: area.size)
        plate.center = CGPoint(x: area.midX, y: area.midY)
        plate.bringSubviewToFront(card.view)
        old?.view.isUserInteractionEnabled = false
        old?.view.accessibilityElementsHidden = true
        card.view.isUserInteractionEnabled = true
        card.view.accessibilityElementsHidden = false

        if old == nil {
            plate.transform = reduced ? .identity : origin
            card.view.transform = .identity
            card.view.alpha = 1
        } else if old !== card && card.view.layer.animation(forKey: "opacity") == nil {
            card.view.transform = reduced ? .identity : CGAffineTransform(translationX: direction * 14, y: 0)
            card.view.alpha = 0
        }
        if old !== card { card.resetScroll() }

        // Retarget from the presentation layer, including a tap while closing.
        if plate.alpha != 1 {
            UIView.animate(withDuration: reduced ? 0.18 : 0.30, delay: 0, usingSpringWithDamping: 1,
                           initialSpringVelocity: 0, options: Self.options) {
                self.plate.alpha = 1
                self.plate.transform = .identity
            }
        }
        if let old, old !== card {
            UIView.animate(withDuration: reduced ? 0.16 : 0.18, delay: 0, options: Self.options) {
                old.view.alpha = 0
                old.view.transform = reduced ? .identity : CGAffineTransform(translationX: -direction * 10, y: 0)
            }
        }
        // At once, and quickest at the start: after the old words had gone, the card was nearly empty for a moment, which
        // looked like a skipped step at every day (Henry, 2027-01-02: "switching days in today screen is also stuttery").
        UIView.animate(withDuration: reduced ? 0.18 : 0.24, delay: 0, options: [Self.options, .curveEaseOut]) {
            card.view.transform = .identity
            card.view.alpha = 1
        }
    }

    func close(then: @escaping () -> Void) {
        generation &+= 1
        let closing = generation
        let reduced = Theme.reduceMotion
        front?.view.isUserInteractionEnabled = false
        front?.view.accessibilityElementsHidden = true
        UIView.animate(withDuration: reduced ? 0.18 : 0.22, delay: 0, options: Self.options) {
            self.plate.alpha = 0
            self.plate.transform = reduced ? .identity : self.origin
        } completion: { [weak self] _ in
            guard let self, closing == self.generation else { return }
            self.clear()
            then()
        }
    }

    func clear() {
        generation &+= 1
        front = nil
        plate.layer.removeAllAnimations()
        plate.alpha = 0
        plate.transform = .identity
        for view in plate.subviews {
            view.layer.removeAllAnimations()
            view.alpha = 0
            view.transform = .identity
            view.isUserInteractionEnabled = false
            view.accessibilityElementsHidden = true
        }
    }

    // Let the outside tap reach the dismiss target and the week keep its buttons.
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        guard let front, front.view.isUserInteractionEnabled else { return false }
        let local = convert(point, to: plate)
        return plate.bounds.contains(local)
    }
}

struct PeekStageView: UIViewRepresentable {
    let peek: DayPeek
    let openHistory: (DayDate) -> Void

    func makeUIView(context: Context) -> PeekStage {
        let stage = PeekStage()
        stage.type = context.environment.dynamicTypeSize
        peek.take(stage)
        return stage
    }

    func updateUIView(_ stage: PeekStage, context: Context) {
        peek.openHistory = openHistory
        let type = context.environment.dynamicTypeSize
        if stage.type != type {
            stage.type = type
            // An offscreen host may have been measured at the old text size.
            Task { @MainActor in
                peek.clear()
                peek.getReady()
            }
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: PeekStage, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions()
    }
}
