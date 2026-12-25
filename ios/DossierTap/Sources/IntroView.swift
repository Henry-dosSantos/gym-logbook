import SwiftUI

// Seconds at 1×. The sweep takes 380 ms, the hold 45 ms and the fade 210 ms.
private enum PlateMotion {
    static let sweep = 0.300
    static let sweepStep = 0.040
    static let hold = 0.045
    static let fade = 0.210
    static let initialMarkScale = 0.86
    static let previewSpeed = 0.25

    static let draw = curve(0.26, 0, 0.16, 1)
    static let lift = curve(0.17, 0.52, 0.23, 1)
    static let dissolve = curve(0.26, 0.08, 0.74, 0.92)

    static let drawn = sweep + 2 * sweepStep
    static let release = drawn + hold
    static let finish = release + fade

    static func opacity(at time: Double) -> Double {
        let progress = min(1, max(0, (time - release) / fade))
        return 1 - dissolve.value(at: progress)
    }

    private static func curve(_ x: CGFloat, _ y: CGFloat, _ u: CGFloat, _ v: CGFloat) -> UnitCurve {
        .bezier(startControlPoint: .init(x: x, y: y), endControlPoint: .init(x: u, y: v))
    }
}

/// IntroView(ready: store.isReady) { HomeView() }
struct IntroView<Content: View>: View {
    private enum Phase { case idle, drawing, locked, fading, finished }

    private let ready: Bool
    private let speed: Double
    private let onFinish: () -> Void
    private let content: Content

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scene
    @State private var phase: Phase
    @State private var seconds = 0.0

    init(ready: Bool, enabled: Bool = true, speed: Double = 1,
         onFinish: @escaping () -> Void = {}, @ViewBuilder content: () -> Content) {
        self.ready = ready
        self.speed = max(0.1, speed)
        self.onFinish = onFinish
        self.content = content()
        _phase = State(initialValue: enabled ? .idle : .finished)
    }

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .modifier(PlateCover(seconds: phase == .idle && reduceMotion ? PlateMotion.release : seconds,
                                 finished: phase == .finished))
            .task(id: scene) {
                guard phase == .idle, scene != .background else { return }
                await Task.yield()
                guard !Task.isCancelled, phase == .idle else { return }
                if reduceMotion {
                    seconds = PlateMotion.release
                    phase = .locked
                } else {
                    phase = .drawing
                    withAnimation(.linear(duration: PlateMotion.release / speed), completionCriteria: .removed) {
                        seconds = PlateMotion.release
                    } completion: {
                        if phase == .drawing { phase = .locked }
                    }
                }
            }
            // A late load extends only the static hold. Nothing runs while we wait.
            .onChange(of: phase == .locked && ready && scene != .background) { _, go in
                guard go else { return }
                phase = .fading
                withAnimation(.linear(duration: PlateMotion.fade / speed), completionCriteria: .removed) {
                    seconds = PlateMotion.finish
                } completion: {
                    guard phase == .fading else { return }
                    phase = .finished
                    onFinish()
                }
            }
    }
}

/// The logo and its background dissolve as one surface over the stationary app.
private struct PlateCover: ViewModifier, Animatable {
    var seconds: Double
    let finished: Bool
    @Environment(\.colorScheme) private var scheme

    var animatableData: Double {
        get { seconds }
        set { seconds = newValue }
    }

    func body(content: Content) -> some View {
        let opacity = PlateMotion.opacity(at: seconds)
        let live = finished || opacity <= 0.5
        let dark = scheme == .dark
        let time = min(seconds, PlateMotion.drawn)
        content
            .allowsHitTesting(live)
            .accessibilityHidden(!live)
            .overlay {
                if !finished {
                    Canvas { context, bounds in
                        let side = min(192, 0.54 * min(bounds.width, bounds.height))
                        let rings = PlateMark.path(in: bounds, side: side, time: time)
                        context.fill(Path(CGRect(origin: .zero, size: bounds)), with: .color(dark ? .black : .white))
                        context.fill(rings, with: .color(dark ? .white : .black))
                    }
                    .ignoresSafeArea()
                    .opacity(opacity)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                    .transition(.identity)
                }
            }
    }
}

private enum PlateMark {
    // AppIcon-4B.svg. The inner and outer bands sweep down and the middle sweeps up.
    static let bands: [(inside: Double, outside: Double)] = [(270, 340), (126, 254), (44, 110)]
    static let hubX = 352.0 / 1024

    static func path(in size: CGSize, side: CGFloat, time: Double) -> Path {
        typealias M = PlateMotion
        let lift = M.initialMarkScale + (1 - M.initialMarkScale) * M.lift.value(at: time / M.drawn)
        let unit = Double(side) * lift / 1024
        let hub = CGPoint(x: size.width / 2 + side * (hubX - 0.5), y: size.height / 2)
        var rims = Path()
        for (i, band) in bands.enumerated() {
            let progress = (time - Double(2 - i) * M.sweepStep) / M.sweep
            let draw = M.draw.value(at: min(1, max(0, progress)))
            guard draw > 0 else { continue }
            let start = Double.pi * (i == 1 ? 0.5 - draw : -0.5)
            let end = Double.pi * (i == 1 ? 0.5 : draw - 0.5)
            var ring = Path()
            ring.addArc(center: hub, radius: band.inside * unit, startAngle: .radians(start),
                        endAngle: .radians(end), clockwise: false)
            ring.addArc(center: hub, radius: band.outside * unit, startAngle: .radians(end),
                        endAngle: .radians(start), clockwise: true)
            ring.closeSubpath()
            rims.addPath(ring)
        }
        return rims
    }
}

/// Setup shares the finished mark with the opening animation.
struct DossierPlate: View {
    let size: CGFloat
    static let hub = UnitPoint(x: PlateMark.hubX, y: 0.5)

    var body: some View {
        PlateMark.path(in: CGSize(width: size, height: size), side: size, time: PlateMotion.drawn)
            .fill(.foreground)
            .frame(width: size, height: size)
    }
}

#if DEBUG
#Preview("Dossier • Sweep and fade") {
    PlatePreview()
}

private struct PlatePreview: View {
    @State private var replay = 0
    @State private var light = false
    @State private var slow = false
    @State private var delayed = false
    @State private var ready = true

    var body: some View {
        IntroView(ready: ready, speed: slow ? PlateMotion.previewSpeed : 1) {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text("Push").font(.system(size: 52, weight: .bold, design: .rounded))
                    Spacer()
                    Button {
                        light.toggle()
                    } label: {
                        Image(systemName: light ? "moon.fill" : "sun.max.fill")
                            .frame(width: 44, height: 44)
                            .background(Color(uiColor: .secondarySystemBackground), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(light ? "Use Dark Mode" : "Use Light Mode")
                }
                ViewThatFits(in: .vertical) {
                    plan
                    ScrollView { plan }
                }
                Spacer(minLength: 0)
                Toggle("Quarter speed", isOn: $slow)
                Toggle("Simulate slow loading", isOn: $delayed)
                Button {
                    ready = !delayed
                    replay += 1
                } label: {
                    Label("Replay", systemImage: "arrow.counterclockwise")
                        .font(.headline)
                        .foregroundStyle(Color(uiColor: .systemBackground))
                        .frame(maxWidth: .infinity, minHeight: 56)
                        .background(.primary, in: Capsule())
                }
                .buttonStyle(.plain)
            }
            .padding(20)
            .background(Color(uiColor: .systemBackground).ignoresSafeArea())
        }
        .id(replay)
        .preferredColorScheme(light ? .light : .dark)
        .task(id: replay) {
            guard !ready else { return }
            try? await Task.sleep(for: .seconds(slow ? 3.0 : 1.5))
            if !Task.isCancelled { ready = true }
        }
    }

    private var plan: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Plan").font(.headline)
            ForEach(["Bench", "Incline DB", "DB Lat Raises", "Tricep Pushdowns"], id: \.self) { name in
                Divider()
                HStack {
                    Text(name).fontWeight(.medium)
                    Spacer()
                    Text(name == "Tricep Pushdowns" ? "3 sets" : "2 sets")
                        .font(.subheadline)
                }
            }
        }
        .padding(20)
        .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 26))
    }
}
#endif
