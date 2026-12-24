import SwiftUI

// Seconds. With content ready, 380 ms to draw + 55 ms locked + 540 ms to open.
private enum PlateMotion {
    static let sweep = 0.300
    static let sweepStep = 0.040
    static let hold = 0.055
    static let opening = 0.540
    static let releaseStep = 0.043       // outer, middle, inner
    static let turnFraction = 0.46       // fraction of each door's travel spent turning
    static let hingeDuration = 0.160
    static let settleDelay = 0.068
    static let settleDuration = 0.225
    static let initialScale = 0.96
    static let initialMarkScale = 0.86
    static let reducedFade = Animation.easeOut(duration: 0.16)

    static let draw = curve(0.26, 0, 0.16, 1)
    static let lift = curve(0.17, 0.52, 0.23, 1)
    static let turn = curve(0.30, 0.21, 0.34, 1)
    static let travel = curve(0.65, 0.025, 0.77, 1)
    static let hinge = curve(0.48, 0, 0.41, 1)
    static let settle = curve(0.35, 0.05, 0.22, 1)

    static let drawn = sweep + 2 * sweepStep
    static let release = drawn + hold
    static let finish = release + opening
    static let doorDuration = opening - 2 * releaseStep

    private static func curve(_ x: CGFloat, _ y: CGFloat, _ u: CGFloat, _ v: CGFloat) -> UnitCurve {
        .bezier(startControlPoint: .init(x: x, y: y), endControlPoint: .init(x: u, y: v))
    }
}

enum PlateEnding: String, CaseIterable {
    case counterturn = "Counterturn"
    case fan = "Fan"
    case pinwheel = "Pinwheel"

    // Angles in screen coordinates, then the fraction of the corner distance travelled by the hub.
    fileprivate var doors: [(degrees: Double, offset: Double)] {
        switch self {
        case .counterturn: [(112, 0.32), (-112, 0.32), (24, 0.36)]
        case .fan:        [(165, 0.34), (-75, 0.33), (46, 0.34)]
        case .pinwheel:   [(239, 0.35), (119, 0.35), (15, 0.32)]
        }
    }
}

/// Use at the window root. The content keeps its identity during launch and after the doors leave.
/// IntroView(ready: store.isReady, ending: .counterturn) { HomeView() }
struct IntroView<Content: View>: View {
    private enum Phase { case idle, drawing, locked, opening, finished }

    private let ready: Bool
    private let ending: PlateEnding
    private let onFinish: () -> Void
    private let content: Content

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scene
    @State private var phase: Phase
    @State private var seconds = 0.0
    @State private var faded = false
    @State private var simpleLaunch = false

    init(ready: Bool, ending: PlateEnding = .counterturn, enabled: Bool = true,
         onFinish: @escaping () -> Void = {}, @ViewBuilder content: () -> Content) {
        self.ready = ready
        self.ending = ending
        self.onFinish = onFinish
        self.content = content()
        _phase = State(initialValue: enabled ? .idle : .finished)
    }

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .modifier(PlateDoors(seconds: seconds, ending: ending,
                                 reduced: phase == .idle ? reduceMotion : simpleLaunch,
                                 finished: phase == .finished, faded: faded))
            .task(id: scene) {
                guard phase == .idle, scene != .background else { return }
                await Task.yield()
                guard !Task.isCancelled, phase == .idle else { return }
                simpleLaunch = reduceMotion
                if reduceMotion {
                    phase = .locked
                } else {
                    phase = .drawing
                    withAnimation(.linear(duration: PlateMotion.release), completionCriteria: .removed) {
                        seconds = PlateMotion.release
                    } completion: {
                        if phase == .drawing { phase = .locked }
                    }
                }
            }
            // Re-evaluate the live flag, even if it changed while the sweep was playing.
            // Nothing ticks while locked. A late load starts the very same outward stroke.
            .onChange(of: phase == .locked && ready && scene != .background) { _, go in
                guard go else { return }
                phase = .opening
                if simpleLaunch {
                    withAnimation(PlateMotion.reducedFade, completionCriteria: .removed) {
                        faded = true
                    } completion: { finish() }
                } else {
                    withAnimation(.linear(duration: PlateMotion.opening), completionCriteria: .removed) {
                        seconds = PlateMotion.finish
                    } completion: { finish() }
                }
            }
    }

    private func finish() {
        guard phase == .opening else { return }
        phase = .finished
        onFinish()
    }
}

/// Only the vector drawing and the transform of the existing content depend on the presentation time.
private struct PlateDoors: ViewModifier, Animatable {
    var seconds: Double
    let ending: PlateEnding
    let reduced: Bool
    let finished: Bool
    let faded: Bool
    @Environment(\.colorScheme) private var scheme
    @State private var size: CGSize = .zero

    var animatableData: Double {
        get { seconds }
        set { seconds = newValue }
    }

    func body(content: Content) -> some View {
        let time = reduced ? PlateMotion.drawn : seconds
        let frame = PlateFrame(size: finished ? .zero : size, time: time, ending: ending)
        let live = finished || frame.centerIsOpen
        let dark = scheme == .dark
        content
            .scaleEffect(finished || reduced ? 1 : frame.appScale)
            .allowsHitTesting(live)
            .accessibilityHidden(!live)
            .overlay {
                if !finished {
                    Canvas { context, bounds in
                        // Clip the background and all three rims together. Nonzero winding
                        // keeps overlapping cutouts open, including where all three meet.
                        if !frame.openings.isEmpty {
                            context.clip(to: frame.openings, options: .inverse)
                        }
                        context.fill(Path(CGRect(origin: .zero, size: bounds)), with: .color(dark ? .black : .white))
                        context.fill(frame.rims, with: .color(dark ? .white : .black))
                    }
                    .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
                    .ignoresSafeArea()
                    .opacity(faded ? 0 : 1)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                    .transition(.identity)
                }
            }
    }
}

private struct PlateFrame {
    // AppIcon-4B.svg, outer to inner. The 16-unit gaps and the 44-unit bore are empty.
    static let bands: [(inside: Double, outside: Double)] = [(270, 340), (126, 254), (44, 110)]
    static let hubX = 352.0 / 1024
    private typealias M = PlateMotion

    var rims = Path()
    var openings = Path()
    var appScale: CGFloat = 1
    var centerIsOpen = false

    init(size: CGSize, time: Double, ending: PlateEnding, iconSize: Double? = nil) {
        guard size.width > 0, size.height > 0 else { return }
        let side = iconSize ?? min(192, 0.54 * Double(min(size.width, size.height)))
        let unit = side / 1024
        let mid = CGPoint(x: size.width / 2, y: size.height / 2)
        let hub = CGPoint(x: mid.x + side * (Self.hubX - 0.5), y: mid.y)
        let reach = Double(hypot(size.width - hub.x, mid.y)) + 3
        let lift = M.initialMarkScale + (1 - M.initialMarkScale) * M.lift.value(at: time / M.drawn)
        let elapsed = time - M.release
        let hinge = M.hinge.value(at: (elapsed - 2 * M.releaseStep) / M.hingeDuration)
        let doors = ending.doors

        for (i, band) in Self.bands.enumerated() {
            let drawn = M.draw.value(at: (time - Double(2 - i) * M.sweepStep) / M.sweep)
            guard drawn > 0 else { continue }
            let progress = (elapsed - Double(i) * M.releaseStep) / M.doorDuration
            let growth = M.travel.value(at: progress)
            let angle = doors[i].degrees * .pi / 180 * M.turn.value(at: progress / M.turnFraction)
            let offset = doors[i].offset * growth * reach
            let startRadius = band.inside * unit
            let radius = startRadius * lift + growth * (reach - startRadius) * (1.26 - doors[i].offset)
            let width = (band.outside - band.inside) * unit * lift * (1 + 2.3 * growth)
            let dx = cos(angle), dy = sin(angle)
            let center = CGPoint(x: hub.x + dx * offset, y: hub.y + dy * offset)
            // Reversing the middle sweep changes its starting cap, never its winding.
            let start = angle + (i == 1 ? 0.5 - drawn : -0.5) * .pi
            let end = angle + (i == 1 ? 0.5 : drawn - 0.5) * .pi
            let inside = Path { p in
                p.addArc(center: center, radius: radius, startAngle: .radians(start),
                         endAngle: .radians(end), clockwise: false)
            }
            var rim = inside
            rim.addArc(center: center, radius: radius + width, startAngle: .radians(end),
                       endAngle: .radians(start), clockwise: true)
            rim.closeSubpath()
            rims.addPath(rim)
            guard progress > 0 else { continue }

            // The inner edge is the moving front. Close it between its two caps with a half ellipse.
            // At lock both curves coincide. As the last ring moves the back edge rolls past the hub.
            let back = startRadius * (1 - hinge) - offset * (1 + 0.16 * hinge)
            var cut = inside
            let k = 0.5522847498307936
            func local(_ x: Double, _ y: Double) -> CGPoint {
                CGPoint(x: center.x + x * dx - y * dy,
                        y: center.y + x * dy + y * dx)
            }
            cut.addCurve(to: local(back, 0), control1: local(k * back, radius), control2: local(back, k * radius))
            cut.addCurve(to: local(0, -radius), control1: local(back, -k * radius), control2: local(k * back, -radius))
            cut.closeSubpath()
            openings.addPath(cut)
        }

        let settled = M.settle.value(at: (elapsed - M.settleDelay) / M.settleDuration)
        appScale = M.initialScale + (1 - M.initialScale) * settled
        guard !openings.isEmpty else { return }
        // Finish the transform before an exposed edge could show beyond a full-bleed photo or map.
        if appScale < 1 {
            let box = openings.boundingRect
            let x = max(mid.x - box.minX, box.maxX - mid.x) / mid.x
            let y = max(mid.y - box.minY, box.maxY - mid.y) / mid.y
            appScale = min(1, max(appScale, x, y))
        }
        // Test the actual cutouts across a central touch target. No guessed timer for tap-through.
        let pad: CGFloat = 22
        centerIsOpen = openings.contains(mid)
            && openings.contains(CGPoint(x: mid.x - pad, y: mid.y))
            && openings.contains(CGPoint(x: mid.x + pad, y: mid.y))
            && openings.contains(CGPoint(x: mid.x, y: mid.y - pad))
            && openings.contains(CGPoint(x: mid.x, y: mid.y + pad))
    }
}

/// Setup uses the same final vector geometry as the animation.
struct DossierPlate: View {
    let size: CGFloat
    static let hub = UnitPoint(x: PlateFrame.hubX, y: 0.5)

    var body: some View {
        PlateFrame(size: CGSize(width: size, height: size), time: PlateMotion.drawn,
                   ending: .counterturn, iconSize: size).rims
            .fill(.foreground)
            .frame(width: size, height: size)
    }
}

#if DEBUG
#Preview("Dossier • Opening") {
    @Previewable @State var ending = PlateEnding.counterturn
    @Previewable @State var replay = 0
    @Previewable @State var light = false
    @Previewable @State var delayed = false
    @Previewable @State var ready = true

    IntroView(ready: ready, ending: ending) {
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
            Spacer(minLength: 0)
            Picker("Opening", selection: $ending) {
                ForEach(PlateEnding.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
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
        try? await Task.sleep(for: .seconds(1.5))
        if !Task.isCancelled { ready = true }
    }
}
#endif
