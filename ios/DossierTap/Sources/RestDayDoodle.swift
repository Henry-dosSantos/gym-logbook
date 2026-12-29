import DossierCore
import SwiftUI
import UIKit

struct RestDayDoodle: View {
    let day: DayDate
    let covered: Bool
    @Environment(AppRoute.self) private var route
    @Environment(DayPeek.self) private var peek
    @Environment(\.scenePhase) private var phase
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false
    @State private var visible = false

    var body: some View {
        let onScreen = appeared && visible && !covered && route.tab == .today && peek.week == nil
        Picture(day: day, dark: scheme == .dark, still: reduceMotion, playing: onScreen && phase == .active)
            .allowsHitTesting(false)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("A goldendoodle curled up asleep")
            .accessibilityAddTraits(.isImage)
            .onScrollVisibilityChange(threshold: 0.01) { visible = $0 }
            .onAppear { appeared = true }
            .onDisappear { appeared = false }
    }

    private struct Picture: UIViewRepresentable {
        let day: DayDate
        let dark: Bool
        let still: Bool
        let playing: Bool

        func makeUIView(context: Context) -> DoodleView { DoodleView(frame: .zero) }

        func updateUIView(_ view: DoodleView, context: Context) {
            view.show(day, dark: dark, still: still, playing: playing)
        }

        static func dismantleUIView(_ view: DoodleView, coordinator: ()) { view.stop() }
    }
}

/// Layout places every layer on the same grid. The timer only swaps the changed
/// layers' pixels, without a display link or a SwiftUI update.
private final class DoodleView: UIView {
    private static let sheet = UIImage(named: "RestDayDoodle")?.cgImage
    private let backdrop = CALayer()
    private var motions = RestDayScene.motions()
    private lazy var parts = motions.map { _ in CALayer() }
    private var day: DayDate?
    private var dark: Bool?
    private var frames: [CGImage] = []
    private var playing = false
    private var timer: Timer?

    override init(frame: CGRect) {
        super.init(frame: frame)
        for part in [backdrop] + parts {
            part.magnificationFilter = .nearest
            part.minificationFilter = .nearest
            layer.addSublayer(part)
        }
    }

    required init?(coder: NSCoder) { fatalError("Use init(frame:)") }

    override func layoutSubviews() {
        super.layoutSubviews()
        let rect = RestDayScene.placement(in: bounds.size, scale: traitCollection.displayScale)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        backdrop.frame = rect
        for part in parts { part.frame = rect }
        CATransaction.commit()
    }

    func show(_ date: DayDate, dark: Bool, still: Bool, playing: Bool) {
        if day != date || self.dark != dark {
            let scene = RestDayScene.pick(for: date)
            let tile = RestDayScene.tile
            func image(_ row: Int) -> CGImage? {
                Self.sheet?.cropping(to: CGRect(x: CGFloat(scene.pose.rawValue) * tile.width,
                                                y: CGFloat(row) * tile.height, width: tile.width, height: tile.height))
            }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            backdrop.contents = image(2 * scene.setting.rawValue + (dark ? 0 : 1))
            // Recolor the Z without interrupting the current breath.
            frames = RestDayScene.frameRows.compactMap { image(RestDayScene.sheetRow($0, dark: dark)) }
            if day != date { reset() } else { drawAll() }
            CATransaction.commit()
            day = date
            self.dark = dark
        }
        // Reduce Motion may have changed while the picture was paused offscreen.
        if still && motions.contains(where: { $0.row != $0.rest }) { reset() }
        self.playing = playing && !still
        schedule()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        schedule()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func reset() {
        stop()
        motions = RestDayScene.motions()
        drawAll()
    }

    private func drawAll() {
        guard frames.count == RestDayScene.frameRows.count else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for i in motions.indices { parts[i].contents = frames[motions[i].row - RestDayScene.frameRows.lowerBound] }
        CATransaction.commit()
    }

    private func schedule() {
        guard playing, window != nil, frames.count == RestDayScene.frameRows.count else { stop(); return }
        guard timer == nil, let delay = motions.map(\.remaining).min() else { return }
        // Default run-loop mode leaves scrolling alone. No catch-up burst after a pause.
        let seconds = TimeInterval(delay) / 1000
        timer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.timer = nil
                self.advance(by: delay)
                self.schedule()
            }
        }
        timer?.tolerance = seconds * 0.05
    }

    private func advance(by milliseconds: Int) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for i in motions.indices where motions[i].advance(by: milliseconds) {
            parts[i].contents = frames[motions[i].row - RestDayScene.frameRows.lowerBound]
        }
        CATransaction.commit()
    }
}
