import DossierCore
import SwiftUI

/// The Dossier launch intro over black, then a fade. The motion comes from DossierCore's `introAt` (the approved
/// numbers in design/dossier-mark); this view only draws it. Under Reduce Motion the finished mark shows for
/// 0.4 s and goes, as on the web.
struct IntroView: View {
    let onFinish: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var clock = IntroClock()
    @State private var opacity = 1.0

    private static let size: CGFloat = 160
    private static let fade = 0.24
    private static let still = 0.4

    var body: some View {
        TimelineView(.animation(paused: opacity < 1)) { context in
            let t = reduceMotion ? Double.infinity : clock.elapsed(at: context.date)
            DossierMarkFrame(frame: introAt(t))
                .frame(width: Self.size, height: Self.size)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background)
        .opacity(opacity)
        .accessibilityHidden(true)
        .task {
            if reduceMotion {
                try? await Task.sleep(for: .seconds(Self.still))
                finish()
                return
            }
            // introAt reports done (landed within a quarter pixel) at 0.78 s after the first frame drawn.
            while !introAt(clock.elapsed(at: Date())).done {
                try? await Task.sleep(for: .milliseconds(16))
            }
            withAnimation(Theme.ease(Self.fade)) { opacity = 0 }
            try? await Task.sleep(for: .seconds(Self.fade))
            finish()
        }
    }

    private func finish() {
        onFinish()
        LaunchGate.open()
    }
}

/// The intro's clock starts at the first frame actually drawn, not when the view was made. Building the app under
/// the intro (Home, the tab pages) can take a few hundred ms before that first frame; timing from the view's
/// creation used to skip most of the glide, then restart it when `.task` reset the start.
/// A class so reading it in the timeline neither invalidates the view nor needs a state write during body.
final class IntroClock {
    private var start: Date?

    func elapsed(at date: Date) -> Double {
        guard let start else {
            // Whichever asks first (the timeline's first frame, or `.task` right after it) starts the clock.
            start = date
            return 0
        }
        return date.timeIntervalSince(start)
    }
}

/// Work that can wait until the launch intro has finished, so nothing heavy runs on the main thread while the
/// mark is moving (a blocked frame there shows as a jump). Runs at once if the intro is already over.
@MainActor
enum LaunchGate {
    private static var isOpen = false
    private static var waiting: [() -> Void] = []

    static func afterIntro(_ work: @escaping () -> Void) {
        if isOpen { work() } else { waiting.append(work) }
    }

    static func open() {
        guard !isOpen else { return }
        isOpen = true
        let queued = waiting
        waiting = []
        queued.forEach { $0() }
    }
}

/// One frame of the intro: the D clipped above and below its middle, each half shifted sideways.
struct DossierMarkFrame: View {
    let frame: IntroFrame

    /// The D in its 100-unit box: a bar from x 25 to 37.5 and the right half of a disc centred at (37.5, 50).
    /// Built from shapes rather than the SVG arc so the result does not depend on arc direction conventions.
    static let mark: Path = {
        let bar = Path(CGRect(x: 25, y: 12.5, width: 12.5, height: 75))
        let disc = Path(ellipseIn: CGRect(x: 0, y: 12.5, width: 75, height: 75))
            .intersection(Path(CGRect(x: 37.5, y: 0, width: 62.5, height: 100)))
        return bar.union(disc)
    }()

    static let top = mark.intersection(Path(CGRect(x: -100, y: 0, width: 300, height: 50)))
    static let bottom = mark.intersection(Path(CGRect(x: -100, y: 50, width: 300, height: 50)))

    var body: some View {
        Canvas { context, size in
            context.scaleBy(x: size.width / 100, y: size.height / 100)
            let ink = GraphicsContext.Shading.color(Theme.text.opacity(frame.opacity))
            context.fill(Self.top.offsetBy(dx: frame.topX, dy: 0), with: ink)
            context.fill(Self.bottom.offsetBy(dx: frame.bottomX, dy: 0), with: ink)
        }
    }
}
