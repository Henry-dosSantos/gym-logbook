import SwiftUI

// Seconds at 1×. Sweep 380 ms, hold 45 ms, open 565 ms. A late load extends only the hold.
private enum PlateMotion {
    static let sweep = 0.300
    static let sweepStep = 0.040
    static let hold = 0.045
    static let opening = 0.565
    static let releaseStep = 0.038       // outer, middle, inner
    static let settleDelay = 0.036
    static let settleDuration = 0.188
    static let initialScale = 0.96
    static let initialMarkScale = 0.86
    static let reducedFade = Animation.easeOut(duration: 0.16)
    static let previewSpeed = 0.25

    static let draw = curve(0.26, 0, 0.16, 1)
    static let lift = curve(0.17, 0.52, 0.23, 1)
    static let stretch = curve(0.36, 0.07, 0.43, 1)
    static let travel = curve(0.46, 0.075, 0.50, 1)
    static let flex = curve(0.42, 0.04, 0.49, 1)
    static let settle = curve(0.30, 0, 0.40, 1)
    static let edgeFit = curve(0.42, 0, 0.58, 1)

    // Fractions of a single ring's travel, except for the shared split in seconds.
    static let splitTurn = 0.30
    static let splitSlide = 0.32
    static let splitSeam = 0.115
    static let splitCenter = 0.63
    static let splitJoin = 0.22
    static let unwindTurn = 0.90

    static let drawn = sweep + 2 * sweepStep
    static let release = drawn + hold
    static let doorDuration = opening - 2 * releaseStep

    // Quick launch alternatives. A late load extends only the centered pose.
    static let glideDuration = 0.285
    static let slideDuration = 0.140
    static let fadeDuration = 0.160
    static let nameHold = 0.140
    static let nameExit = 0.095
    static let centerDelay = 0.036
    static let centerDuration = 0.156
    static let riseDelay = 0.107
    static let riseDuration = 0.213
    static let glide = curve(0.32, 0.025, 0.21, 1)
    static let slide = curve(0.15, 0.65, 0.26, 1)
    static let dissolve = curve(0.30, 0, 0.35, 1)
    static let centerMark = curve(0.42, 0, 0.25, 1)
    static let rise = curve(0.34, 0, 0.25, 1)

    private static func curve(_ x: CGFloat, _ y: CGFloat, _ u: CGFloat, _ v: CGFloat) -> UnitCurve {
        .bezier(startControlPoint: .init(x: x, y: y), endControlPoint: .init(x: u, y: v))
    }
}

enum PlateEnding: String, CaseIterable {
    case peel = "Peel"
    case split = "Split"
    case unwind = "Unwind"
    case glide = "Glide"
    case slideFade = "Slide + fade"
    case wordmark = "Wordmark"

    fileprivate var timing: (release: Double, opening: Double) {
        typealias M = PlateMotion
        switch self {
        case .glide: return (M.release, M.glideDuration)
        case .slideFade: return (M.slideDuration, M.fadeDuration)
        case .wordmark: return (M.nameHold, M.riseDelay + M.riseDuration)
        default: return (M.release, M.opening)
        }
    }
}

/// Use at the window root. The content keeps its identity during launch and after the doors leave.
/// IntroView(ready: store.isReady, ending: .peel) { HomeView() }
struct IntroView<Content: View>: View {
    private enum Phase { case idle, drawing, locked, opening, finished }

    private let ready: Bool
    private let ending: PlateEnding
    private let speed: Double
    private let onFinish: () -> Void
    private let content: Content

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scene
    @State private var phase: Phase
    @State private var seconds = 0.0
    @State private var faded = false
    @State private var simpleLaunch = false

    init(ready: Bool, ending: PlateEnding = .peel, enabled: Bool = true, speed: Double = 1,
         onFinish: @escaping () -> Void = {}, @ViewBuilder content: () -> Content) {
        self.ready = ready
        self.ending = ending
        self.speed = max(0.1, speed)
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
                    withAnimation(.linear(duration: ending.timing.release / speed), completionCriteria: .removed) {
                        seconds = ending.timing.release
                    } completion: {
                        if phase == .drawing { phase = .locked }
                    }
                }
            }
            // Re-evaluate the live flag, even if it changed while the sweep was playing.
            // Nothing ticks while locked. A late load resumes from the same held frame.
            .onChange(of: phase == .locked && ready && scene != .background) { _, go in
                guard go else { return }
                phase = .opening
                if simpleLaunch {
                    withAnimation(PlateMotion.reducedFade, completionCriteria: .removed) {
                        faded = true
                    } completion: { finish() }
                } else {
                    withAnimation(.linear(duration: ending.timing.opening / speed), completionCriteria: .removed) {
                        seconds = ending.timing.release + ending.timing.opening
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
        let style: PlateEnding = reduced ? .peel : ending
        let frame = PlateFrame(size: finished ? .zero : size, time: time, ending: style)
        let live = finished || frame.centerIsOpen
        let dark = scheme == .dark
        content
            .scaleEffect(finished || reduced ? 1 : frame.appScale)
            .offset(x: frame.appOffset)
            .background {
                if !finished && !reduced && (ending == .glide || ending == .slideFade || ending == .wordmark) {
                    (dark ? Color.black : Color.white).ignoresSafeArea()
                }
            }
            .allowsHitTesting(live)
            .accessibilityHidden(!live)
            .overlay {
                if !finished {
                    Canvas { context, bounds in
                        // The canvas has its bounds before the first geometry callback.
                        let art = size == .zero ? PlateFrame(size: bounds, time: time, ending: style) : frame
                        // Clip the background and all three rims together. Nonzero winding
                        // keeps overlapping cutouts open, including where all three meet.
                        if !art.openings.isEmpty {
                            context.clip(to: art.openings, options: .inverse)
                        }
                        if !art.sliding || size == .zero {
                            context.fill(Path(CGRect(origin: .zero, size: bounds)), with: .color(dark ? .black : .white))
                        }
                        let ink: Color = dark ? .white : .black
                        context.fill(art.rims, with: .color(ink))
                        if art.nameOpacity > 0 {
                            context.opacity = art.nameOpacity
                            let name = Text(verbatim: "Dossier")
                                .font(.system(size: 40, weight: .bold, design: .rounded))
                                .foregroundColor(ink)
                            context.draw(name, at: CGPoint(x: bounds.width / 2 + art.nameOffset, y: bounds.height / 2))
                        }
                    }
                    .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
                    .ignoresSafeArea()
                    .opacity(faded ? 0 : frame.coverOpacity)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                    .transition(.identity)
                }
            }
    }
}

/// Two joined cubic curves describe a single moving edge. At rest they form a right-facing
/// semicircle. The outer edge, inner edge and opening all use this same coordinate system.
private struct PlateEdge {
    var height: Double      // Half the distance between the flat ends, before shearing.
    var bow: Double         // Distance from the line between the ends to the crown.
    var offset = 0.0
    var shear = 0.0
    var angle = 0.0
    var returnBow: Double?

    func append(to path: inout Path, at hub: CGPoint, width: Double) {
        let dx = cos(angle), dy = sin(angle)
        let k = 0.5522847498307936
        func point(_ x: Double, _ y: Double) -> CGPoint {
            CGPoint(x: hub.x + (offset + x) * dx - y * dy,
                    y: hub.y + (offset + x) * dy + y * dx)
        }

        // Reverse the second edge to close the outline. The two sides share their end caps.
        func side(_ path: inout Path, h: Double, b: Double, tilt: Double, first: Bool) {
            let start = point(-tilt, -h)
            if first { path.move(to: start) } else { path.addLine(to: start) }
            path.addCurve(to: point(b, 0), control1: point(k * b - tilt, -h),
                          control2: point(b - k * tilt, -k * h))
            path.addCurve(to: point(tilt, h), control1: point(b + k * tilt, k * h),
                          control2: point(k * b + tilt, h))
        }
        side(&path, h: height, b: bow, tilt: shear, first: true)
        side(&path, h: -height - width, b: width > 0 ? bow + width : returnBow ?? bow,
             tilt: -shear, first: false)
        path.closeSubpath()
    }
}

private struct PlateFrame {
    // AppIcon-4B.svg in its 1024-unit space. The 16-unit gaps and the 44-unit bore stay empty.
    static let bands: [(inside: Double, outside: Double)] = [(270, 340), (126, 254), (44, 110)]
    static let hubX = 352.0 / 1024
    private typealias M = PlateMotion

    var rims = Path()
    var openings = Path()
    var appScale: CGFloat = 1
    var centerIsOpen = false
    var appOffset: CGFloat = 0
    var sliding = false
    var coverOpacity = 1.0
    var nameOpacity = 0.0
    var nameOffset: CGFloat = 18

    init(size: CGSize, time seconds: Double, ending: PlateEnding, iconSize: Double? = nil) {
        guard size.width > 0, size.height > 0 else { return }
        var side = iconSize ?? min(192, 0.54 * Double(min(size.width, size.height)))
        let mid = CGPoint(x: size.width / 2, y: size.height / 2)
        var center = mid
        var time = seconds
        let handoff = seconds - ending.timing.release

        // A short launch reuses the vector bands at or before lock. Its own handoff
        // moves the intact mark, so the door geometry below never runs for these styles.
        switch ending {
        case .glide:
            time = min(seconds, M.drawn)
            let progress = M.glide.value(at: max(0, handoff) / M.glideDuration)
            sliding = true
            appOffset = size.width * (1 - progress)
            center.x -= size.width * 0.69 * progress
            appScale = M.initialScale + (1 - M.initialScale) * progress
            centerIsOpen = appOffset + 22 < mid.x
        case .slideFade:
            time = M.drawn
            let enter = M.slide.value(at: min(1, seconds / M.slideDuration))
            let fade = M.dissolve.value(at: max(0, handoff) / M.fadeDuration)
            center.y += 26 * (1 - enter) - 9 * fade
            coverOpacity = 1 - fade
            appScale = M.initialScale + (1 - M.initialScale) * M.slide.value(at: max(0, handoff) / M.fadeDuration)
            centerIsOpen = fade >= 0.5
        case .wordmark:
            time = M.drawn
            let elapsed = max(0, handoff)
            let centered = M.centerMark.value(at: min(1, max(0, elapsed - M.centerDelay) / M.centerDuration))
            let up = max(0, elapsed - M.riseDelay) / M.riseDuration
            let rise = M.rise.value(at: up)
            nameOpacity = 1 - M.dissolve.value(at: min(1, elapsed / M.nameExit))
            nameOffset += 79 * centered
            center.x -= 79 * (1 - centered)
            center.y -= size.height * 0.19 * rise
            side = 69 + 9 * centered - 24 * rise
            coverOpacity = 1 - M.dissolve.value(at: up)
            appScale = M.initialScale + (1 - M.initialScale) * rise
            centerIsOpen = coverOpacity <= 0.5
        default: appScale = M.initialScale
        }
        let lift = M.initialMarkScale + (1 - M.initialMarkScale) * M.lift.value(at: time / M.drawn)
        let unit = side * lift / 1024
        let hub = CGPoint(x: center.x + side * (Self.hubX - 0.5), y: center.y)
        let x = Double(size.width - hub.x)
        let y = Double(mid.y)
        let elapsed = time - M.release
        let step = M.releaseStep / M.doorDuration

        for (i, band) in Self.bands.enumerated() {
            let radius = band.inside * unit
            let width = (band.outside - band.inside) * unit
            let p = (elapsed - Double(i) * M.releaseStep) / M.doorDuration
            if p <= 0 {
                let draw = M.draw.value(at: (time - Double(2 - i) * M.sweepStep) / M.sweep)
                guard draw > 0 else { continue }
                let start = Double.pi * (i == 1 ? 0.5 - draw : -0.5)
                let end = Double.pi * (i == 1 ? 0.5 : draw - 0.5)
                var ring = Path()
                ring.addArc(center: hub, radius: radius, startAngle: .radians(start),
                            endAngle: .radians(end), clockwise: false)
                ring.addArc(center: hub, radius: radius + width, startAngle: .radians(end),
                            endAngle: .radians(start), clockwise: true)
                ring.closeSubpath()
                rims.addPath(ring)
                continue
            }

            let travel = M.travel.value(at: p)
            let stretch = M.stretch.value(at: p)
            let flex = M.flex.value(at: p)
            let bend = 4 * flex * (1 - flex)
            var edge: PlateEdge
            switch ending {
            case .glide, .slideFade, .wordmark:
                return // These timelines end the ring sweep at M.drawn.
            case .peel:
                // The top end leads left while the trailing end rolls to the right.
                edge = PlateEdge(height: radius + 1.27 * y * stretch,
                                 bow: radius + x * (0.58 * travel + 0.71 * stretch),
                                 offset: x * (1.28 * travel - 0.68 * stretch), shear: 0.55 * x * bend)
                if i == 2 {
                    let pull = Self.pairedTravel(p, step: step, curve: M.stretch)
                    edge.returnBow = radius - (radius + 2.58 * x) * pull
                }
            case .split:
                if i == 2 {
                    // The small band crosses the hinge as the two big bands turn apart.
                    edge = PlateEdge(height: radius + 0.55 * y * stretch, bow: radius + 1.34 * x * stretch,
                                     offset: 0.12 * x * travel, angle: 0.94 * .pi * M.stretch.value(at: p / M.splitCenter))
                    edge.returnBow = radius - (radius + 1.40 * x) * stretch
                } else {
                    let turn = M.stretch.value(at: p / M.splitTurn)
                    let slide = M.travel.value(at: (p - M.splitSlide) / (1 - M.splitSlide))
                    edge = PlateEdge(height: radius + 1.82 * x * stretch, bow: radius + 0.43 * y * stretch,
                                     offset: 0.73 * y * slide, angle: (i == 0 ? 1 : -1) * .pi / 2 * turn)
                    let join = M.stretch.value(at: (elapsed - 2 * M.releaseStep) / M.splitJoin)
                    let seam = M.stretch.value(at: (p - M.splitTurn) / M.splitSeam)
                    let back = radius * (1 - join) - edge.offset * (1 + 0.72 * join)
                    if seam > 0 { edge.returnBow = edge.bow + (back - edge.bow) * seam }
                }
            case .unwind:
                // The long axis turns with each band. Unequal axes keep the opening oblique.
                let reach = hypot(x, y)
                edge = PlateEdge(height: radius + 1.18 * reach * stretch,
                                 bow: radius + reach * (0.80 * travel + 0.37 * flex),
                                 offset: -0.025 * reach * bend, shear: -0.13 * reach * bend,
                                 angle: 1.32 * .pi * M.stretch.value(at: p / M.unwindTurn))
                if i == 2 {
                    let pull = Self.pairedTravel(p, step: step, curve: M.travel)
                    edge.returnBow = radius - (radius + 1.20 * reach) * pull * (0.5 + 0.5 * pull)
                }
            }
            edge.append(to: &rims, at: hub, width: width * (1 + 0.4 * flex))
            if edge.returnBow != nil { edge.append(to: &openings, at: hub, width: 0) }
        }

        guard elapsed > 0 else { return }
        let duration = ending == .split ? min(M.settleDuration, M.doorDuration * M.splitTurn - M.settleDelay) : M.settleDuration
        let settled = M.settle.value(at: (elapsed - M.settleDelay) / duration)
        appScale = M.initialScale + (1 - M.initialScale) * settled
        guard !openings.isEmpty else { return }
        if appScale < 1 {
            // Ease the last fraction of the transform out before exposing any full-bleed edge.
            let box = openings.boundingRect
            let extentX = max(mid.x - box.minX, box.maxX - mid.x) / mid.x
            let extentY = max(mid.y - box.minY, box.maxY - mid.y) / mid.y
            let room = max(0, 1 - max(extentX, extentY))
            appScale = 1 - min(room, (1 - appScale) * M.edgeFit.value(at: room / 0.38))
        }
        let pad: CGFloat = 22
        centerIsOpen = openings.contains(mid)
            && openings.contains(CGPoint(x: mid.x - pad, y: mid.y))
            && openings.contains(CGPoint(x: mid.x + pad, y: mid.y))
            && openings.contains(CGPoint(x: mid.x, y: mid.y - pad))
            && openings.contains(CGPoint(x: mid.x, y: mid.y + pad))
    }

    // Peel and Unwind share a single opening. The last rim is one side of it. The outer two
    // pull the other side back from the instant the last one releases. This keeps text exposed
    // instead of sending two more narrow bands across it as each rim passes.
    private static func pairedTravel(_ p: Double, step: Double, curve: UnitCurve) -> Double {
        func distance(_ lead: Double) -> Double {
            let start = curve.value(at: lead)
            return (curve.value(at: p + lead) - start) / max(0.0001, 1 - start)
        }
        return 0.55 * distance(2 * step) + 0.45 * distance(step)
    }
}

/// Setup uses the same final vector geometry as the animation.
struct DossierPlate: View {
    let size: CGFloat
    static let hub = UnitPoint(x: PlateFrame.hubX, y: 0.5)

    var body: some View {
        PlateFrame(size: CGSize(width: size, height: size), time: PlateMotion.drawn,
                   ending: .peel, iconSize: size).rims
            .fill(.foreground)
            .frame(width: size, height: size)
    }
}

#if DEBUG
#Preview("Dossier • Quick launches") {
    PlatePreview(styles: [.glide, .slideFade, .wordmark], ending: .slideFade)
}

#Preview("Dossier • Ring openings") {
    PlatePreview(styles: [.peel, .split, .unwind], ending: .peel)
}

private struct PlatePreview: View {
    let styles: [PlateEnding]
    @State var ending: PlateEnding
    @State private var replay = 0
    @State private var light = false
    @State private var slow = false
    @State private var delayed = false
    @State private var ready = true

    init(styles: [PlateEnding], ending: PlateEnding) {
        self.styles = styles
        _ending = State(initialValue: ending)
    }

    var body: some View {
        IntroView(ready: ready, ending: ending, speed: slow ? PlateMotion.previewSpeed : 1) {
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
                Picker("Opening", selection: $ending) {
                    ForEach(styles, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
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
