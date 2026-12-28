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

/// One fixed grid. Layout only places the two layers. A tick replaces the dog's pixels
/// without redrawing its surroundings, running a display link or invalidating SwiftUI.
private final class DoodleView: UIView {
    private static let sheet = UIImage(named: "RestDayDoodle")?.cgImage
    private let backdrop = CALayer()
    private let dog = CALayer()
    private var day: DayDate?
    private var dark: Bool?
    private var frames: [CGImage] = []
    private var playing = false
    private var timer: Timer?
    private var step = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        for part in [backdrop, dog] {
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
        dog.frame = rect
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
            // Rows 0...5 are dark/light pairs, rows 6...13 the transparent dog frames.
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            backdrop.contents = image(2 * scene.setting.rawValue + (dark ? 0 : 1))
            if day != date {
                stop()
                step = 0
                frames = (6...13).compactMap(image)
                dog.contents = frames.first
            }
            CATransaction.commit()
            day = date
            self.dark = dark
        }
        self.playing = playing && !still
        if still && step != 0 {
            step = 0
            drawStep()
        }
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

    private func schedule() {
        guard playing, window != nil, frames.count == 8 else { stop(); return }
        guard timer == nil else { return }
        let delay = RestDayScene.loop[step].seconds
        // Default run-loop mode leaves scrolling alone. No catch-up burst after a pause.
        timer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.timer = nil
                self.step = (self.step + 1) % RestDayScene.loop.count
                self.drawStep()
                self.schedule()
            }
        }
        timer?.tolerance = delay * 0.05
    }

    private func drawStep() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        dog.contents = frames[RestDayScene.loop[step].frame]
        CATransaction.commit()
    }
}
