import DossierCore
import SwiftUI
import UIKit

// MARK: - Orientation

/// A regular iPhone stays in portrait. iPad and a foldable's inner screen turn, except during the first-run setup and
/// the tutorial, which are laid out for portrait only: while one of those is up the app holds portrait.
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
    /// tutorial holds portrait.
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

// MARK: - Tab rail

/// The tab bar turned on its side, for a regular width and height window (an iPad, a foldable open): a glass column
/// of the same tabs in the side margin, so the pages get the whole height. A turned iPhone keeps the bottom bar.
final class TabRail: UIView {
    struct Item: Equatable {
        let tab: AppTab
        let title: String
        let image: UIImage?
        static func == (a: Item, b: Item) -> Bool { a.tab == b.tab && a.title == b.title }
    }

    static let width: CGFloat = 56
    /// Space between the rail and the screen edge, and between the rail and the page.
    static let gap: CGFloat = 8
    /// The side margin the rail needs to itself.
    static var room: CGFloat { width + gap * 2 }

    var onSelect: ((AppTab) -> Void)?

    private let glass: UIVisualEffectView
    private let stack = UIStackView()
    /// The solid pill behind the selected tab. It glides from tab to tab.
    private let indicator = UIView()
    private var items: [Item] = []
    private var buttons: [UIButton] = []
    private(set) var selected: AppTab?

    override init(frame: CGRect) {
        let effect = UIGlassEffect(style: .regular)
        effect.isInteractive = true
        glass = UIVisualEffectView(effect: effect)
        super.init(frame: frame)
        accessibilityIdentifier = "tab.rail"
        glass.layer.cornerCurve = .continuous
        glass.clipsToBounds = true
        addSubview(glass)
        indicator.backgroundColor = .label
        indicator.layer.cornerCurve = .continuous
        indicator.isUserInteractionEnabled = false
        // The pill and the tabs sit over the glass, not in its content view: glass recolours what is inside it for
        // legibility against the page behind, which drew the selected tab's icon in the pill's own colour (a blank
        // pill).
        addSubview(indicator)
        stack.axis = .vertical
        stack.spacing = 4
        stack.alignment = .fill
        stack.distribution = .fillEqually
        addSubview(stack)
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.25
        layer.shadowRadius = 12
        layer.shadowOffset = CGSize(width: 0, height: 4)
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (rail: TabRail, _: UITraitCollection) in
            rail.refresh(animated: false)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    private static let rowHeight: CGFloat = 56

    /// The height the rail wants for its items.
    var preferredHeight: CGFloat {
        CGFloat(items.count) * Self.rowHeight + CGFloat(max(0, items.count - 1)) * stack.spacing + 12
    }

    func setItems(_ next: [Item], animated: Bool) {
        guard next != items else { return }
        items = next
        for button in buttons { button.removeFromSuperview() }
        buttons = next.map(makeButton)
        for button in buttons { stack.addArrangedSubview(button) }
        if let superview {
            let change = { superview.setNeedsLayout(); superview.layoutIfNeeded() }
            if animated && !UIAccessibility.isReduceMotionEnabled {
                UIView.animate(springDuration: 0.42, bounce: 0.22, animations: change)
            } else {
                change()
            }
        }
        refresh(animated: false)
    }

    func select(_ tab: AppTab?, animated: Bool) {
        guard tab != selected else { return }
        selected = tab
        refresh(animated: animated)
    }

    private func makeButton(_ item: Item) -> UIButton {
        var config = UIButton.Configuration.plain()
        config.imagePlacement = .top
        config.imagePadding = 3
        config.contentInsets = .zero
        config.titleLineBreakMode = .byClipping
        let button = UIButton(configuration: config)
        button.titleLabel?.adjustsFontSizeToFitWidth = true
        button.titleLabel?.minimumScaleFactor = 0.7
        button.accessibilityLabel = item.title
        button.accessibilityIdentifier = "tab.\(item.tab.rawValue)"
        button.addAction(UIAction { [weak self] _ in
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            self?.onSelect?(item.tab)
        }, for: .touchUpInside)
        return button
    }

    /// The icon and label of a tab in one colour, spelled out on both (not left to the tint), so the selected tab
    /// always reads against its pill.
    private func paint(_ button: UIButton, _ item: Item, ink: UIColor) {
        var config = button.configuration ?? .plain()
        config.baseForegroundColor = ink
        config.image = item.image?
            .withConfiguration(UIImage.SymbolConfiguration(pointSize: 17, weight: .semibold))
            .withTintColor(ink, renderingMode: .alwaysOriginal)
        config.attributedTitle = AttributedString(item.title, attributes: AttributeContainer([
            .font: UIFontMetrics(forTextStyle: .caption2)
                .scaledFont(for: UIFont.systemFont(ofSize: 10, weight: .semibold).rounded, maximumPointSize: 13),
            .foregroundColor: ink
        ]))
        button.configuration = config
        button.tintColor = ink
    }

    private func refresh(animated: Bool) {
        let index = items.firstIndex { $0.tab == selected }
        for (i, button) in buttons.enumerated() where items.indices.contains(i) {
            let on = i == index
            paint(button, items[i], ink: (on ? UIColor.systemBackground : UIColor.label).resolvedColor(with: traitCollection))
            button.accessibilityTraits = on ? [.button, .selected] : .button
        }
        let place = {
            if let index, self.buttons.indices.contains(index) {
                self.layoutIfNeeded()
                self.indicator.frame = self.buttons[index].frame.offsetBy(dx: self.stack.frame.minX, dy: self.stack.frame.minY)
                self.indicator.layer.cornerRadius = min(22, self.indicator.bounds.width / 2)
                self.indicator.alpha = 1
            } else {
                self.indicator.alpha = 0
            }
        }
        if animated && !UIAccessibility.isReduceMotionEnabled {
            UIView.animate(springDuration: 0.42, bounce: 0.22, initialSpringVelocity: 0,
                           options: [.allowUserInteraction, .beginFromCurrentState], animations: place)
        } else {
            place()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        glass.frame = bounds
        glass.layer.cornerRadius = bounds.width / 2
        layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: bounds.width / 2).cgPath
        stack.frame = bounds.insetBy(dx: 4, dy: 6)
        if let index = items.firstIndex(where: { $0.tab == selected }), buttons.indices.contains(index) {
            stack.layoutIfNeeded()
            indicator.frame = buttons[index].frame.offsetBy(dx: stack.frame.minX, dy: stack.frame.minY)
            indicator.layer.cornerRadius = min(22, indicator.bounds.width / 2)
        }
    }
}

private extension UIFont {
    var rounded: UIFont {
        guard let descriptor = fontDescriptor.withDesign(.rounded) else { return self }
        return UIFont(descriptor: descriptor, size: pointSize)
    }
}

// MARK: - Progress chart

/// How an exercise's chart is laid out.
enum ChartLayout {
    /// Portrait: a fixed height, with the period slider under it.
    case regular
    /// A turned iPhone: the chart fills the left of the page beside a panel of the goal and sessions, with the
    /// periods as a row of pills under it.
    case side
    /// Full screen: only the chart, the periods beside the readout.
    case full
}

/// The periods as a row of pills, for a turned iPhone where the slider would take too much of the height. The
/// selected pill glides to the one tapped.
struct PeriodPills: View {
    let stops: [PeriodStop]
    let selected: ProgressPeriod
    let onPick: (ProgressPeriod) -> Void

    @Namespace private var pill
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 0) {
            ForEach(stops, id: \.period) { stop in
                let on = stop.period == selected
                Button { onPick(stop.period) } label: {
                    Text(stop.period.title)
                        .font(.footnote.weight(.bold))
                        .fontDesign(.rounded)
                        .foregroundStyle(on ? Theme.onText : Theme.text)
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 9)
                        .frame(minWidth: 34, minHeight: 38)
                        .background {
                            if on {
                                Capsule().fill(Theme.text).matchedGeometryEffect(id: "selected", in: pill)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.press)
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
