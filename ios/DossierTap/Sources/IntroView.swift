import SwiftUI

/// The mark's lines draw in, the app opens in a circle from it, and the mark drops into place as the play symbol of
/// Today's main button, which spreads out around it. On a page without one the circle just opens through the mark. The
/// screen underneath is live throughout. Let SwiftUI remove the cover when that actually finishes, including when the
/// system shortens or skips the animation.
struct IntroView: View {
    let onFinish: () -> Void

    @EnvironmentObject private var model: AppModel
    @Environment(AppRoute.self) private var route
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase
    @State private var playing = false

    var body: some View {
        Opening(time: playing && !reduceMotion ? OpeningMoment.end : 0, still: reduceMotion)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { OpeningSpot.shared.screen = $0 }
            .ignoresSafeArea()
            // A plain fade only under Reduce Motion.
            .opacity(reduceMotion && playing ? 0 : 1)
            .accessibilityHidden(true)
            .task(id: phase) {
                // Let the initial tab layout finish before starting the sweep on a cold launch.
                guard phase != .background, !playing else { return }
                // Something of iOS's over the app from the start (a question, a call) keeps it inactive: the first
                // screen still comes up behind it instead of staying black until that is answered.
                if phase == .active { await Task.yield() } else { try? await Task.sleep(for: .seconds(1)) }
                guard !Task.isCancelled else { return }
                OpeningSpot.shared.inFlight = !reduceMotion && route.tab == .today && !model.showWelcome
                    && model.logProblem == nil
                let play = reduceMotion ? Animation.easeInOut(duration: 0.18).delay(0.08)
                    : .linear(duration: OpeningMoment.end)
                withAnimation(play, completionCriteria: .removed) {
                    playing = true
                } completion: {
                    OpeningSpot.shared.inFlight = false
                    onFinish()
                    LaunchGate.open()
                }
            }
            .onDisappear { OpeningSpot.shared.inFlight = false }
    }
}

// MARK: - Where the mark lands

/// Today's main button as it lies on screen, for the opening to draw the mark into.
@MainActor @Observable
final class OpeningSpot {
    struct Button: Equatable {
        var frame = CGRect.zero, icon = CGRect.zero, words = CGRect.zero
        var text = "", symbol = "", radius: CGFloat = 0
        var type = DynamicTypeSize.large
    }
    static let shared = OpeningSpot()
    var button = Button()
    var screen = CGRect.zero
    /// The opening is playing on Today.
    var inFlight = false

    /// Where the mark is on its way to. Nil once it is there, on a page whose main button carries no symbol, and before
    /// the button has been laid out.
    var landing: Button? {
        guard inFlight, button.icon.width > 1, button.words.width > 1, screen.contains(button.frame),
              button.frame.contains(button.icon) else { return nil }
        return button
    }
}

/// The words and symbol of Today's main button. The opening ends exactly on them.
struct OpeningLabel: View {
    let words: String
    let symbol: String
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        Label {
            Text(words)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                    OpeningSpot.shared.button.words = frame
                    OpeningSpot.shared.button.text = words
                    OpeningSpot.shared.button.type = type
                }
        } icon: {
            Image(systemName: symbol)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                    OpeningSpot.shared.button.icon = frame
                    OpeningSpot.shared.button.symbol = symbol
                }
        }
    }
}

/// The opening draws the button until the mark has landed on it. On iOS 26 the real one stays out of sight until then: the
/// shadow of its glass would stand there waiting, round an empty shape. Not quite gone, so that it takes a tap from the
/// start. iOS 27's glass has no such shadow, and covering it is enough.
private struct OpensFromMark: ViewModifier {
    let radius: CGFloat

    func body(content: Content) -> some View {
        let flying = OpeningGlass.current.shadow > 0 && OpeningSpot.shared.landing != nil
        content
            .opacity(flying ? 0.001 : 1)
            .animation(nil, value: flying)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                OpeningSpot.shared.button.frame = frame
                OpeningSpot.shared.button.radius = radius
            }
    }
}

extension View {
    /// The button the opening's mark turns into. Its label is an `OpeningLabel`.
    func opensFromMark(radius: CGFloat) -> some View { modifier(OpensFromMark(radius: radius)) }
}

/// What the main button's tinted glass comes out as, read off films: its white in Dark, its black in Light, and how dark
/// its shadow is there.
private struct OpeningGlass {
    let white: Double, black: Double, shadow: Double
    static let current: OpeningGlass = {
        if #available(iOS 27, *) { return OpeningGlass(white: 249, black: 14, shadow: 0) }
        return OpeningGlass(white: 244, black: 26, shadow: 0.075)
    }()
}

// MARK: - Drawing it

/// One moment of the opening, `time` seconds in. One clock runs all of it, so every part sets off from exactly where
/// the last one left it.
private struct Opening: View, Animatable {
    var time: Double
    /// Reduce Motion: the whole mark, standing still.
    let still: Bool
    @Environment(\.colorScheme) private var colorScheme
    var animatableData: Double {
        get { time }
        set { time = newValue }
    }

    private enum Copy { case words, symbol }

    var body: some View {
        let button = OpeningSpot.shared.landing
        Canvas { canvas, size in
            let now = OpeningMoment(time: time, still: still, screen: size, button: button)
            if let button { draw(button, now, in: canvas, size) } else { drawAlone(now, in: canvas, size) }
        } symbols: {
            if let button {
                Text(button.text)
                    .primaryWords()
                    // A hair more room than they took, or they are cut short.
                    .frame(width: button.words.width + 2, height: button.words.height + 2)
                    .dynamicTypeSize(button.type)
                    .tag(Copy.words)
                Image(systemName: button.symbol)
                    .primaryWords()
                    .dynamicTypeSize(button.type)
                    .tag(Copy.symbol)
            }
        }
    }

    /// No button to land on: the circle opens through the mark.
    private func drawAlone(_ now: OpeningMoment, in canvas: GraphicsContext, _ size: CGSize) {
        var outside = canvas
        outside.clip(to: now.hole, options: .inverse)
        outside.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.black))
        outside.fill(now.lines, with: .color(.white))
    }

    private func draw(_ button: OpeningSpot.Button, _ now: OpeningMoment, in canvas: GraphicsContext, _ size: CGSize) {
        let glass = OpeningGlass.current
        if glass.shadow == 0 {
            // The real button stands under all this. Its place stays empty until the one drawn here has reached it.
            canvas.fill(Path(roundedRect: button.frame.insetBy(dx: -3, dy: -3), cornerRadius: button.radius + 3, style: .continuous),
                        with: .color(Theme.background))
        }
        var cover = canvas
        cover.clip(to: now.hole, options: .inverse)
        cover.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.black))

        // In Light the black around the mark is what turns into the button; in Dark a white button spreads under the
        // mark, whose lines go black on it.
        let dark = colorScheme == .dark
        let fill = Color(white: (dark ? glass.white : glass.black * now.risen) / 255)
        let plate = dark ? Color.black : fill
        let spreads = now.pill.height > 0.5
        let shape = spreads ? Path(roundedRect: now.pill, cornerRadius: now.pillRadius, style: .continuous) : Path()
        /// Clear of what it passes over: today's day in the week strip has the button's own color.
        func clearEdge() {
            if spreads, now.margin > 0.05 { canvas.stroke(shape, with: .color(Theme.background), lineWidth: 2 * now.margin) }
        }

        if !dark, spreads {
            clearEdge()
            var raised = canvas
            if glass.shadow > 0 { raised.addFilter(.shadow(color: .black.opacity(glass.shadow), radius: 9, y: 4)) }
            raised.fill(shape, with: .color(fill))
        }
        // Solid between the lines and a little around them, so the app's words never show through the mark.
        if now.opened > 0 {
            canvas.fill(now.outline, with: .color(plate))
            canvas.stroke(now.outline, with: .color(plate), style: StrokeStyle(lineWidth: 10 * (1 - now.shrunk), lineJoin: .round))
        }
        if dark {
            paint(now, .white, in: canvas)
            clearEdge()
            canvas.fill(shape, with: .color(fill))
        }
        var inside = canvas
        if spreads { inside.clip(to: shape) }
        // The mark on it, until the button's own symbol stands in for it.
        if now.symbol == nil || !now.plays, spreads || !dark { paint(now, Theme.onText, in: dark ? inside : canvas) }
        guard spreads else { return }

        if let words = inside.resolveSymbol(id: Copy.words) {
            var shown = inside
            shown.clip(to: Path(now.wordsShown))
            shown.draw(words, at: now.words)
        }
        if let symbol = inside.resolveSymbol(id: Copy.symbol), let icon = now.symbol { inside.draw(symbol, in: icon) }
    }

    private func paint(_ now: OpeningMoment, _ color: Color, in canvas: GraphicsContext) {
        canvas.fill(now.lines, with: .color(color))
        if now.rounding > 0.05 {
            canvas.stroke(now.lines, with: .color(color), style: StrokeStyle(lineWidth: 2 * now.rounding, lineJoin: .round))
        }
    }
}

/// Where everything is at one moment. Parts of the whole: the lines draw in over the first 0.48, the circle opens from
/// 0.38 and the mark sets off at 0.44.
private struct OpeningMoment {
    /// About a second from the tap on the icon: iOS takes the first half of it to open the app.
    static let end = 0.467

    /// The circle the app shows through, and how far it has opened.
    private(set) var hole = Path()
    let opened: CGFloat
    /// The three lines, from half rings to a play symbol cut in three to a whole one, and the outline around them.
    let lines: Path, outline: Path
    /// How much the corners of the play symbol are rounded, and how far the mark has shrunk to its size.
    private(set) var rounding: CGFloat = 0, shrunk: CGFloat = 0
    /// The button that spreads from the mark, how much of its height it has, and the clear edge it keeps on the way.
    private(set) var pill = CGRect.zero, pillRadius: CGFloat = 0, risen: CGFloat = 0, margin: CGFloat = 0
    /// The middle of the button's words, and the part of them uncovered so far.
    private(set) var words = CGPoint.zero, wordsShown = CGRect.zero
    /// The button's own symbol once it stands in for the mark, and whether the mark is on its way to being that symbol.
    private(set) var symbol: CGRect?, plays = true

    init(time: Double, still: Bool, screen: CGSize, button: OpeningSpot.Button?) {
        let part = time / Self.end, drawing = 0.48, leaves = 0.44
        let size: CGFloat = 192, plate = DossierPlate.lines.last!.upperBound / 1024 * size
        let start = CGPoint(x: screen.width / 2 + size * (DossierPlate.hub.x - 0.5), y: screen.height / 2)
        let draw = UnitCurve.bezier(startControlPoint: UnitPoint(x: 0.26, y: 0), endControlPoint: UnitPoint(x: 0.16, y: 1))
        let drawn = (0..<3).map { still ? 1 : draw.value(at: Self.unit((part / drawing - 0.1 * Double($0)) / 0.8)) }
        let radius = plate * Self.mix(0.88, 1, still ? 1 : CGFloat(1 - pow(1 - Self.unit(part / drawing), 3)))

        let open = UnitCurve.bezier(startControlPoint: UnitPoint(x: 0.42, y: 0), endControlPoint: UnitPoint(x: 0.35, y: 1))
        opened = still ? 0 : CGFloat(open.value(at: Self.unit((part - 0.38) / 0.62)))

        guard let button else {
            hole = Self.circle(start, opened, screen)
            lines = Self.mark(at: start, height: radius, width: radius, sharp: 0, closed: 0, drawn: drawn, inset: 0)
            outline = Path()
            return
        }

        /// How far along its way the mark is, in time.
        let way = (part - leaves) / (1 - leaves)
        let move = UnitCurve.bezier(startControlPoint: UnitPoint(x: 0.42, y: 0), endControlPoint: UnitPoint(x: 0.25, y: 1))
        let moved = CGFloat(move.value(at: Self.unit(way / 0.96)))
        plays = button.symbol == "play.fill"
        // Sooner where it goes out, so that it has gone before the other symbol grows there.
        shrunk = CGFloat(move.value(at: Self.unit(way / (plays ? 0.88 : 0.64))))
        // The symbol fills a little less than the room it takes. Any other symbol grows where the mark goes out.
        let icon = button.icon, fills: CGFloat = plays ? 0.88 : 0
        let last = CGSize(width: icon.width * fills, height: icon.height * fills / 2)
        let end = CGPoint(x: icon.midX - last.width / 2, y: icon.midY)
        let hub = CGPoint(x: Self.mix(start.x, end.x, moved), y: Self.mix(start.y, end.y, moved))
        let height = Self.mix(radius, last.height, shrunk), width = Self.mix(radius, last.width, shrunk)
        hole = Self.circle(hub, opened, screen)

        let sharp = CGFloat(UnitCurve.easeInOut.value(at: Self.unit((way - 0.02) / 0.42)))
        let closed = CGFloat(UnitCurve.easeInOut.value(at: Self.unit((way - 0.28) / 0.36)))
        let corner = min(1.5 * sharp, height / 3)
        rounding = corner * closed
        lines = Self.mark(at: hub, height: height, width: width, sharp: sharp, closed: closed, drawn: drawn, inset: corner)
        outline = Self.mark(at: hub, height: height, width: width, sharp: sharp, closed: 1, drawn: [1, 1, 1], inset: 0)

        // Round first, then wide, always around the mark.
        risen = Self.settle((way - 0.2) / 0.26)
        let wide = Self.settle((way - 0.25) / 0.7)
        let tall = button.frame.height * risen
        let middle = CGPoint(x: hub.x + width / 2, y: hub.y + (button.frame.midY - icon.midY) * risen)
        let left = Self.mix(tall / 2, icon.midX - button.frame.minX, wide)
        let right = Self.mix(tall / 2, button.frame.maxX - icon.midX, wide)
        pill = CGRect(x: middle.x - left, y: middle.y - tall / 2, width: left + right, height: tall)
        pillRadius = min(Self.mix(tall / 2, button.radius, wide), tall / 2)
        margin = 6 * min(1, hypot(end.x - hub.x, end.y - hub.y) / 40)

        let edge = hub.x + width
        words = CGPoint(x: button.words.midX + edge - (end.x + last.width), y: button.words.midY + hub.y - end.y)
        wordsShown = CGRect(x: edge, y: pill.minY, width: (button.frame.maxX - icon.maxX) * Self.settle((way - 0.36) / 0.5),
                            height: tall)
        if plays, way >= 0.64 {
            // The same solid shape by now, still moving: from here on it is the button's own symbol.
            let scale = height / last.height
            symbol = CGRect(x: hub.x + (icon.minX - end.x) * scale, y: hub.y - icon.height / 2 * scale,
                            width: icon.width * scale, height: icon.height * scale)
        } else if !plays {
            let scale = Self.settle((way - 0.48) / 0.48)
            symbol = CGRect(x: hub.x - icon.width / 2 * scale, y: hub.y - icon.height / 2 * scale,
                            width: icon.width * scale, height: icon.height * scale)
        }
    }

    private static func unit(_ value: Double) -> Double { min(1, max(0, value)) }
    private static func mix(_ from: CGFloat, _ to: CGFloat, _ part: CGFloat) -> CGFloat { from + (to - from) * part }

    /// A spring without a bounce, at rest at 1.
    private static func settle(_ part: Double) -> CGFloat {
        guard part > 0 else { return 0 }
        guard part < 1 else { return 1 }
        let way = 6.8
        return CGFloat((1 - (1 + way * part) * exp(-way * part)) / (1 - (1 + way) * exp(-way)))
    }

    private static func circle(_ middle: CGPoint, _ opened: CGFloat, _ screen: CGSize) -> Path {
        guard opened > 0 else { return Path() }
        let reach = hypot(max(middle.x, screen.width - middle.x), max(middle.y, screen.height - middle.y)) + 3
        return Path(ellipseIn: CGRect(x: middle.x - reach * opened, y: middle.y - reach * opened,
                                      width: 2 * reach * opened, height: 2 * reach * opened))
    }

    /// The mark with its hub at `hub`. `sharp` takes its half circles to the straight sides of a play symbol, `closed`
    /// takes the gaps out, `inset` leaves room for the stroke that rounds the corners.
    private static func mark(at hub: CGPoint, height: CGFloat, width: CGFloat, sharp: CGFloat, closed: CGFloat,
                             drawn: [Double], inset: CGFloat) -> Path {
        let high = max(0.01, height - inset), broad = max(0.01, width - 1.6 * inset), steps = 48
        let edge = DossierPlate.lines.last!.upperBound
        func point(_ part: CGFloat, _ angle: Double) -> CGPoint {
            let across = CGFloat(cos(angle)), down = CGFloat(sin(angle))
            let reach = part * mix(high, 1 / (across / broad + abs(down) / high), sharp)
            return CGPoint(x: hub.x + 0.6 * inset + reach * across, y: hub.y + reach * down)
        }
        var path = Path()
        for (index, line) in DossierPlate.lines.enumerated() where drawn[index] > 0 {
            let outer = line.upperBound / edge
            // Closed, each reaches a little under the next one in: edge to edge, a hairline showed between them.
            let inner = mix(line.lowerBound / edge, index == 0 ? 0 : DossierPlate.lines[index - 1].upperBound / edge - 0.04, closed)
            // The middle line draws in from the other end.
            let turn = Double.pi * drawn[index], from = index == 1 ? Double.pi / 2 - turn : -Double.pi / 2
            let angles = (0...steps).map { from + turn * Double($0) / Double(steps) }
            path.addLines(angles.map { point(outer, $0) } + angles.reversed().map { point(inner, $0) })
            path.closeSubpath()
        }
        return path
    }
}

private extension Path {
    /// A piece of a ring, the right half of it unless told otherwise. Its ends are straight.
    mutating func addBand(around hub: CGPoint, _ radii: ClosedRange<CGFloat>, _ angles: ClosedRange<Double> = -90...90) {
        let start = Angle.degrees(angles.lowerBound), end = Angle.degrees(angles.upperBound)
        move(to: CGPoint(x: hub.x + radii.upperBound * cos(start.radians), y: hub.y + radii.upperBound * sin(start.radians)))
        addArc(center: hub, radius: radii.upperBound, startAngle: start, endAngle: end, clockwise: false)
        if radii.lowerBound > 0 {
            addArc(center: hub, radius: radii.lowerBound, startAngle: end, endAngle: start, clockwise: true)
        } else {
            addLine(to: hub)
        }
        closeSubpath()
    }
}

/// The three solid bands of design/app-icon/AppIcon-4B.svg in its 1024-unit coordinate space.
/// Flat stroke ends leave a straight spine. The two 16-unit gaps and the 44-unit bore are clear.
struct DossierPlate: View {
    let size: CGFloat
    static let hub = UnitPoint(x: 352.0 / 1024, y: 0.5)
    static let lines: [ClosedRange<CGFloat>] = [44...110, 126...254, 270...340]

    var body: some View {
        Path { path in
            for radii in Self.lines {
                path.addBand(around: CGPoint(x: size * Self.hub.x, y: size * Self.hub.y),
                             (radii.lowerBound * size / 1024)...(radii.upperBound * size / 1024))
            }
        }
        .frame(width: size, height: size)
    }
}

/// Work that can wait until the launch intro has finished, so nothing heavy runs on the main thread while the
/// mark is moving (a blocked frame there shows as a jump). Runs at once if the intro is already over.
@MainActor
enum LaunchGate {
    private static var isOpen = false
    private static var waiting: [() -> Void] = []
    /// Setup is handing over to the app, and until when the screen moves after that (`CACurrentMediaTime`).
    private static var held = false
    private static var movesUntil: TimeInterval = 0

    static func afterIntro(_ work: @escaping () -> Void) {
        if isOpen { work() } else { waiting.append(work) }
    }

    /// Returns once the intro has gone, or setup has given way to the app.
    static func opened() async {
        await withCheckedContinuation { go in afterIntro { go.resume() } }
    }

    /// For work heavy enough to stop a slide. After setup Today shows and a card comes up: the other pages, built
    /// before that, held up Start's answer by more than a second on a slow Mac, and the widgets' file stopped the card.
    static func whenCalm(_ work: @escaping () -> Void) {
        afterIntro {
            let wait = movesUntil - CACurrentMediaTime()
            if wait > 0 { DispatchQueue.main.asyncAfter(deadline: .now() + wait, execute: work) } else { work() }
        }
    }

    /// Setup is about to give way to the app: closed until `open`.
    static func hold() {
        isOpen = false
        held = true
    }

    static func open() {
        guard !isOpen else { return }
        isOpen = true
        if held { movesUntil = CACurrentMediaTime() + 1.4 }
        held = false
        let queued = waiting
        waiting = []
        queued.forEach { $0() }
    }
}
