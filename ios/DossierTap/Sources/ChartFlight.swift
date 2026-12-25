import CoreText
import DossierCore
import SwiftUI
import UIKit

// An exercise on Progress opens into its chart, and folds back into its row: the row is a card that grows to the whole
// page, its small line bends into the big one, and its name and last set go to where the page has them. The page comes in
// from the card's lower edge as the row leaves by its upper one, so nothing fades and nothing is drawn twice.
//
// The page itself is the system's (`NavigationStack`): it is pushed and popped without an animation behind pictures of
// both, and the pictures move. A swipe back, Reduce Motion and a row that is not on screen keep the system's own way.

/// What flies from the row to the page.
enum FlightPart: String { case card, name, value, line }

/// A view's place on screen, looked up when it is asked for: nothing is measured while the list scrolls.
private final class FlightMark: UIView {
    static let marks = NSHashTable<FlightMark>.weakObjects()
    var id = ""
    var face = FlightFace()

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { Self.marks.remove(self) } else { Self.marks.add(self) }
    }

    static func find(_ id: String) -> FlightMark? { marks.allObjects.first { $0.id == id && $0.window != nil } }

    /// In the window.
    var rect: CGRect { convert(bounds, to: nil) }

    var navigation: UINavigationController? {
        var next: UIResponder? = self
        while let current = next {
            if let nav = current as? UINavigationController { return nav }
            if let nav = (current as? UIViewController)?.navigationController { return nav }
            next = current.next
        }
        return nil
    }
}

/// The letters of a name that flies, in points as shown.
struct FlightFace: Equatable {
    var size: CGFloat = 17
    var bold = false
    var centered = false
}

private struct FlightMarker: UIViewRepresentable {
    let id: String
    var face = FlightFace()

    func makeUIView(context: Context) -> FlightMark {
        let view = FlightMark()
        view.isUserInteractionEnabled = false
        view.isAccessibilityElement = false
        view.id = id
        view.face = face
        return view
    }

    func updateUIView(_ view: FlightMark, context: Context) { (view.id, view.face) = (id, face) }
}

/// The big chart's line as it was last drawn, in the chart's own space (`TrendPlot`).
final class FlightLine: @unchecked Sendable {
    var points: [CGPoint] = []
    /// The session in orange.
    var dot: CGPoint?
    /// Where the line is cut off at the left.
    var left: CGFloat = 0
    /// The words over the chart: another workout's, in orange, while one is picked on the line.
    var words = ""
    var picked = false

    /// Evenly spread over the line, for bending one into another.
    var course: [CGPoint] { FlightCourse.along(points, from: left) }
}

enum FlightCourse {
    static let count = 200

    /// The curve through `points` as both charts draw it: level at every session, its handles a quarter of the way in.
    static func along(_ points: [CGPoint], from left: CGFloat = -.infinity) -> [CGPoint] {
        guard let first = points.first, let last = points.last, last.x > first.x else { return [] }
        let start = max(first.x, left)
        var i = 0
        return (0..<count).map { step in
            let x = start + (last.x - start) * CGFloat(step) / CGFloat(count - 1)
            while i < points.count - 2, points[i + 1].x < x { i += 1 }
            let a = points[i], b = points[i + 1]
            guard b.x > a.x else { return CGPoint(x: x, y: b.y) }
            let part = Double((x - a.x) / (b.x - a.x))
            var low = 0.0, high = 1.0
            for _ in 0..<18 {
                let t = (low + high) / 2, u = 1 - t
                if 0.75 * u * u * t + 2.25 * u * t * t + t * t * t < part { low = t } else { high = t }
            }
            let t = (low + high) / 2
            return CGPoint(x: x, y: a.y + (b.y - a.y) * CGFloat(3 * (1 - t) * t * t + t * t * t))
        }
    }
}

/// One word of a name and where it stands. A name can take one line in the row and two on the page, so each word goes to
/// its own place.
private struct FlightWord {
    let text: String
    let center: CGPoint
    let size: CGFloat

    func moved(by y: CGFloat) -> FlightWord {
        FlightWord(text: text, center: CGPoint(x: center.x, y: center.y + y), size: size)
    }

    /// The words of `text` as they stand in `rect`, set in `face`.
    static func lay(_ text: String, in rect: CGRect, _ face: FlightFace) -> [FlightWord] {
        var size = face.size
        while true {
            let style = NSMutableParagraphStyle()
            style.alignment = face.centered ? .center : .natural
            let font = UIFont.systemFont(ofSize: size, weight: face.bold ? .bold : .semibold)
            let storage = NSTextStorage(string: text, attributes: [.font: font, .paragraphStyle: style])
            let layout = NSLayoutManager()
            let box = NSTextContainer(size: CGSize(width: rect.width + 1, height: .greatestFiniteMagnitude))
            box.lineFragmentPadding = 0
            layout.addTextContainer(box)
            storage.addLayoutManager(layout)
            layout.ensureLayout(for: box)
            let height = layout.usedRect(for: box).height
            // Smaller where the title is (`minimumScaleFactor`).
            if height > rect.height + size * 0.6, size > face.size * 0.8 { size *= 0.97; continue }
            let whole = text as NSString
            var out: [FlightWord] = []
            var at = 0
            for word in text.components(separatedBy: " ") {
                let length = (word as NSString).length
                defer { at += length + 1 }
                guard length > 0, at + length <= whole.length else { continue }
                let glyphs = layout.glyphRange(forCharacterRange: NSRange(location: at, length: length), actualCharacterRange: nil)
                let place = layout.boundingRect(forGlyphRange: glyphs, in: box)
                out.append(FlightWord(text: word, center: CGPoint(x: rect.minX + place.midX, y: rect.midY - height / 2 + place.midY),
                                      size: size))
            }
            return out
        }
    }
}

/// A value's letters: the row's plain ones grow heavier on the way to the page's.
private enum FlightValue {
    static func font(_ size: CGFloat, at: CGFloat) -> Font {
        let weight: Font.Weight = at < 0.12 ? .regular : at < 0.3 ? .medium : at < 0.55 ? .semibold : .bold
        return .system(size: size, weight: weight, design: at < 0.3 ? .default : .rounded).monospacedDigit()
    }

    /// The size at which `text` is `width` wide, in the row's letters or the page's.
    static func size(_ text: String, width: CGFloat, page: Bool) -> CGFloat {
        // Measured at the size itself: the system sets small letters wider apart than large ones.
        var size: CGFloat = page ? 32 : 15
        for _ in 0..<3 {
            var face = UIFont.systemFont(ofSize: size, weight: page ? .bold : .regular).fontDescriptor
            if page { face = face.withDesign(.rounded) ?? face }
            face = face.addingAttributes([.featureSettings: [[UIFontDescriptor.FeatureKey.type: kNumberSpacingType,
                                                              UIFontDescriptor.FeatureKey.selector: kMonospacedNumbersSelector]]])
            let wide = (text as NSString).size(withAttributes: [.font: UIFont(descriptor: face, size: size)]).width
            guard wide > 0 else { break }
            size *= width / wide
        }
        return size
    }
}

@MainActor @Observable
final class ChartFlight {
    static let shared = ChartFlight()

    /// The row a chart was opened from: only that one is marked.
    private(set) var row: String?
    /// What the page leaves out while it flies.
    private(set) var hidden: Set<FlightPart> = []
    fileprivate var scene: Scene?
    /// 0 in the row, 1 on the page.
    fileprivate var progress: CGFloat = 0
    /// What flew out of the row, and flies back in.
    @ObservationIgnored private var flown: Set<FlightPart> = []
    @ObservationIgnored let line = FlightLine()

    /// What a row shows.
    struct Content: Equatable {
        let name: String
        let value: String?
        let spark: [Double]
        /// The card's corners in the list.
        var radius: CGFloat = 0
    }

    fileprivate struct Scene {
        let content: Content
        /// What the value says now: the page's words on the way back, until they turn into the row's.
        var value: String?
        var picked = false
        /// Its size in the row and on the page.
        var small: CGFloat = 15
        var large: CGFloat = 40
        fileprivate var nameFrom: [FlightWord] = []
        fileprivate var nameTo: [FlightWord] = []
        /// The list, while the page is already open behind it. Nil on the way back: the list itself is there.
        var library: UIImage?
        var libraryRect: CGRect = .zero
        var row: UIImage?
        var page: UIImage?
        var pageRect: CGRect = .zero
        var from: [FlightPart: CGRect]
        var to: [FlightPart: CGRect] = [:]
        var course: [CGPoint] = []
        var dot: CGPoint?
        /// Everything but what flies is still the page's own: before the way back.
        var bare = false
    }

    private static let curve = Animation.timingCurve(0.32, 0.72, 0, 1, duration: 0.48)

    static func id(_ place: String, _ key: String) -> String { place + "/" + key }

    private func rects(_ owner: String) -> [FlightPart: CGRect] {
        var out: [FlightPart: CGRect] = [:]
        for part in [FlightPart.card, .name, .value, .line] {
            if let rect = FlightMark.find(owner + "/" + part.rawValue)?.rect, rect.width > 1, rect.height > 1 { out[part] = rect }
        }
        return out
    }

    private func name(_ text: String, of owner: String) -> [FlightWord] {
        guard let mark = FlightMark.find(owner + "/name") else { return [] }
        return FlightWord.lay(text, in: mark.rect, mark.face)
    }

    /// Where the parts are once they stand still: a page that was just put up moves by its bar for a frame or two.
    @discardableResult
    private func settled(_ owner: String, for frames: Int, _ ready: ([FlightPart: CGRect]) -> Bool) async -> [FlightPart: CGRect] {
        var last: [FlightPart: CGRect] = [:]
        var still = 0
        for _ in 0..<frames {
            await frame()
            let now = rects(owner)
            still = now == last && ready(now) ? still + 1 : 0
            if still == 2 { break }
            last = now
        }
        return last
    }

    private func frame() async { try? await Task.sleep(for: .milliseconds(18)) }

    private func picture(_ view: UIView, updated: Bool) -> UIImage {
        let format = UIGraphicsImageRendererFormat(for: view.traitCollection)
        format.opaque = true
        return UIGraphicsImageRenderer(bounds: view.bounds, format: format).image { _ in
            view.drawHierarchy(in: view.bounds, afterScreenUpdates: updated)
        }
    }

    private func crop(_ image: UIImage, _ rect: CGRect, in whole: CGRect) -> UIImage? {
        let scale = image.scale
        let box = CGRect(x: (rect.minX - whole.minX) * scale, y: (rect.minY - whole.minY) * scale,
                         width: rect.width * scale, height: rect.height * scale)
        return image.cgImage?.cropping(to: box).map { UIImage(cgImage: $0, scale: scale, orientation: .up) }
    }

    /// Opens the page `show` pushes out of row `id`.
    func open(_ id: String, _ content: Content, show: @escaping () -> Void) {
        guard scene == nil else { return }
        guard !Theme.reduceMotion else { return show() }
        row = id
        PageGesture.hold()
        Task {
            // The row marks its parts.
            await frame()
            let from = rects(id)
            guard let card = from[.card], let nav = FlightMark.find(id + "/card")?.navigation, let view = nav.view else {
                PageGesture.release()
                return show()
            }
            let whole = view.convert(view.bounds, to: nil)
            let library = picture(view, updated: false)
            flown = Set(from.keys).subtracting([.card])
            if content.spark.count < 2 { flown.remove(.line) }
            if content.value == nil { flown.remove(.value) }
            line.points = []
            hidden = flown
            progress = 0
            scene = Scene(content: content, value: content.value, library: library, libraryRect: whole, row: crop(library, card, in: whole), from: from)
            scene?.nameFrom = name(content.name, of: id)
            if let value = content.value, let rect = from[.value] {
                scene?.small = FlightValue.size(value, width: rect.width, page: false)
            }
            unanimated(show)
            await settled("page", for: 40) { $0[.name] != nil && (!flown.contains(.line) || ($0[.line] != nil && !line.points.isEmpty)) }
            guard scene != nil else { return PageGesture.release() }
            land(page: picture(view, updated: true), whole)
            // Both pictures are on screen before anything moves: the first frame that has them takes longest.
            await frame()
            await frame()
            withAnimation(Self.curve) {
                progress = 1
                if flown.contains(.value) { scene?.value = line.words }
            } completion: { self.finish() }
        }
    }

    /// Folds the page back into the row it came from. `leave` takes the page away. False when there is no such row, or a
    /// flight is on.
    func close(_ content: Content, leave: @escaping () -> Void) -> Bool {
        guard scene == nil else { return true }
        guard !Theme.reduceMotion, let row, let nav = FlightMark.find("page/name")?.navigation, let view = nav.view else { return false }
        let page = rects("page")
        flown = flown.filter { page[$0] != nil }
        PageGesture.hold()
        progress = 1
        var scene = Scene(content: content, from: page)
        scene.to = page
        scene.course = line.course
        scene.dot = line.dot
        scene.picked = line.picked
        scene.bare = true
        scene.value = line.words
        scene.nameTo = name(content.name, of: "page")
        scene.nameFrom = scene.nameTo
        if let rect = page[.value] { scene.large = FlightValue.size(line.words, width: rect.width, page: true) }
        scene.small = scene.large
        scene.libraryRect = view.convert(view.bounds, to: nil)
        self.scene = scene
        hidden = flown
        Task {
            await frame()
            let whole = view.convert(view.bounds, to: nil)
            land(page: picture(view, updated: true), whole)
            unanimated(leave)
            var from = await settled(row, for: 20) { $0[.card] != nil }
            // The row is gone from the list, or scrolled out of it: the page leaves downward.
            let away = CGRect(x: whole.minX, y: whole.maxY, width: whole.width, height: 60)
            if let card = from[.card], card.intersects(whole) {
                let library = picture(view, updated: true)
                self.scene?.row = crop(library, card, in: whole)
            } else {
                from = page.mapValues { $0.offsetBy(dx: 0, dy: whole.height) }
                from[.card] = away
                let below = (self.scene?.nameTo ?? []).map { $0.moved(by: whole.height) }
                self.scene?.nameFrom = below
            }
            self.scene?.from = from
            let place = name(content.name, of: row)
            if from[.name] != nil, !place.isEmpty { self.scene?.nameFrom = place }
            if let value = content.value, let rect = from[.value] {
                self.scene?.small = FlightValue.size(value, width: rect.width, page: false)
            }
            await frame()
            await frame()
            withAnimation(Self.curve) {
                progress = 0
                self.scene?.value = content.value
            } completion: { self.finish() }
        }
        return true
    }

    /// The page is known: its picture, and where its parts are.
    private func land(page: UIImage, _ whole: CGRect) {
        scene?.page = page
        scene?.pageRect = whole
        scene?.to = rects("page")
        scene?.course = line.course
        scene?.dot = line.dot
        scene?.picked = line.picked
        // Worked out first: read inside its own change, `scene` stops the app.
        let words = name(scene?.content.name ?? "", of: "page")
        scene?.nameTo = words
        if let rect = scene?.to[.value] { scene?.large = FlightValue.size(line.words, width: rect.width, page: true) }
        scene?.bare = false
    }

    private func finish() {
        scene = nil
        hidden = []
        PageGesture.release()
    }

    private func unanimated(_ change: () -> Void) {
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still, change)
    }
}

// MARK: - Marks

private struct RowSpot: ViewModifier {
    let id: String
    let part: FlightPart
    let bold: Bool
    @ScaledMetric private var size: CGFloat

    init(id: String, part: FlightPart, size: CGFloat, bold: Bool, style: Font.TextStyle) {
        (self.id, self.part, self.bold) = (id, part, bold)
        _size = ScaledMetric(wrappedValue: size, relativeTo: style)
    }

    func body(content: Content) -> some View {
        let on = ChartFlight.shared.row == id
        content.background { if on { FlightMarker(id: id + "/" + part.rawValue, face: FlightFace(size: size, bold: bold)) } }
    }
}

private struct PageSpot: ViewModifier {
    let part: FlightPart
    @ScaledMetric private var size: CGFloat
    @Environment(\.chartFlies) private var flies

    init(part: FlightPart, size: CGFloat, style: Font.TextStyle) {
        self.part = part
        _size = ScaledMetric(wrappedValue: size, relativeTo: style)
    }

    func body(content: Content) -> some View {
        let out = flies && ChartFlight.shared.hidden.contains(part)
        content
            .foregroundStyle(out ? AnyShapeStyle(.clear) : AnyShapeStyle(.foreground))
            .background { if flies { FlightMarker(id: "page/" + part.rawValue, face: FlightFace(size: size, centered: true)) } }
    }
}

extension EnvironmentValues {
    /// This exercise page was opened from the list on Progress, so it can fly.
    @Entry var chartFlies = false
}

extension View {
    /// A part of a row that flies to the page. `row`: `ChartFlight.id`. The name says how it is written there.
    func fliesFrom(_ row: String, _ part: FlightPart, size: CGFloat = 17, bold: Bool = false,
                   style: Font.TextStyle = .body) -> some View {
        modifier(RowSpot(id: row, part: part, size: size, bold: bold, style: style))
    }
    /// Where that part lands. Its words are left out while they fly.
    func fliesTo(_ part: FlightPart, size: CGFloat = 17, style: Font.TextStyle = .headline) -> some View {
        modifier(PageSpot(part: part, size: size, style: style))
    }
    /// The bar's back button folds the page into its row; the swipe back stays the system's.
    func foldsBack(_ fold: @escaping () -> Bool) -> some View { background { BackFold(fold: fold) } }
}

private struct BackFold: UIViewRepresentable {
    let fold: () -> Bool

    final class Hook: UIView {
        var fold: () -> Bool = { false }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil else { return }
            var next: UIResponder? = self
            while let current = next {
                if let page = current as? UIViewController, let nav = page.navigationController, nav.viewControllers.contains(page) {
                    page.navigationItem.backAction = UIAction { [weak self, weak nav] _ in
                        if self?.fold() != true { nav?.popViewController(animated: true) }
                    }
                    return
                }
                next = current.next
            }
        }
    }

    func makeUIView(context: Context) -> Hook {
        let hook = Hook()
        hook.isUserInteractionEnabled = false
        hook.fold = fold
        return hook
    }

    func updateUIView(_ hook: Hook, context: Context) { hook.fold = fold }
}

// MARK: - The flight

/// Over the navigation stack, for as long as something flies.
struct FlightStage: View {
    var body: some View {
        let flight = ChartFlight.shared
        ZStack {
            if let scene = flight.scene {
                GeometryReader { room in
                    let corner = room.frame(in: .global).origin
                    ZStack(alignment: .topLeading) {
                        // Touches wait until it has landed.
                        Color.clear.contentShape(Rectangle())
                        if let library = scene.library {
                            Image(uiImage: library).offset(x: scene.libraryRect.minX - corner.x, y: scene.libraryRect.minY - corner.y)
                        }
                        FlightCard(scene: scene, corner: corner, at: flight.progress)
                    }
                }
                .ignoresSafeArea()
                .accessibilityHidden(true)
                .transition(.identity)
            }
        }
    }
}

private struct FlightCard: View, Animatable {
    let scene: ChartFlight.Scene
    let corner: CGPoint
    var at: CGFloat

    var animatableData: CGFloat {
        get { at }
        set { at = newValue }
    }

    private func mix(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * at }

    /// How far the parts that fly are on their way: they reach their places before the page has come to rest and ride up
    /// with it from there, so they stay clear of its buttons and beside its lines.
    private var joined: CGFloat {
        let left = 1 - min(1, at / 0.6)
        return 1 - left * left
    }

    private func join(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * joined }

    /// How far below its place the page still is.
    private var drop: CGFloat {
        guard let row = scene.from[.card], !scene.bare else { return 0 }
        return (row.maxY - scene.pageRect.minY) * (1 - at)
    }

    private func place(_ rect: CGRect) -> CGRect { rect.offsetBy(dx: -corner.x, dy: -corner.y) }

    var body: some View {
        let start = place(scene.from[.card] ?? .zero)
        let end = place(scene.page == nil ? scene.libraryRect : scene.pageRect)
        let card = CGRect(x: mix(start.minX, end.minX), y: mix(start.minY, end.minY),
                          width: mix(start.width, end.width), height: mix(start.height, end.height))
        let flying = ChartFlight.shared.hidden
        ZStack(alignment: .topLeading) {
            if !scene.bare {
                ZStack(alignment: .topLeading) {
                    Theme.tile
                    if let row = scene.row {
                        // The rest of the row goes up and out as the page comes up from under it.
                        Image(uiImage: row)
                            .overlay(alignment: .topLeading) { blanks(start, flying) }
                            .offset(x: start.minX - card.minX, y: -start.height * at * 2.5)
                    }
                    if let page = scene.page {
                        Image(uiImage: page)
                            .offset(x: end.minX - card.minX, y: mix(start.maxY, end.minY) - card.minY)
                    }
                }
                .frame(width: max(0, card.width), height: max(0, card.height), alignment: .topLeading)
                // Round while it is on its way, and square where it ends at the edges of the display.
                .clipShape(RoundedRectangle(cornerRadius: mix(scene.content.radius, 0) + 34 * max(0, min(1, at * 4, (1 - at) * 4)),
                                            style: .continuous))
                .offset(x: card.minX, y: card.minY)
            }
            if flying.contains(.line) { FlightCurve(scene: scene, corner: corner, at: joined, drop: drop) }
            if flying.contains(.name) { name }
            if flying.contains(.value) { value }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// Where the parts that fly stood in the row's picture.
    private func blanks(_ card: CGRect, _ flying: Set<FlightPart>) -> some View {
        // Each from the card's corner: an overlay centers several views on the largest, and pieces of the words stood beside
        // the ones that fly.
        ZStack(alignment: .topLeading) {
            ForEach([FlightPart.name, .value, .line], id: \.self) { part in
                if flying.contains(part), let rect = scene.from[part].map(place) {
                    Theme.tile.frame(width: rect.width + 2, height: rect.height + 2)
                        .offset(x: rect.minX - card.minX - 1, y: rect.minY - card.minY - 1)
                }
            }
        }
    }

    /// Every word of the name on its way from its place in the row to its place in the title.
    private var name: some View {
        let from = scene.nameFrom
        let to = scene.nameTo.count == from.count ? scene.nameTo : from
        return ForEach(from.indices, id: \.self) { i in
            Text(from[i].text)
                .font(.system(size: join(from[i].size, to[i].size), weight: .semibold))
                .foregroundStyle(Theme.text)
                .fixedSize()
                .frame(width: 0, height: 0)
                .offset(x: join(from[i].center.x, to[i].center.x) - corner.x, y: join(from[i].center.y, to[i].center.y + drop) - corner.y)
        }
    }

    @ViewBuilder private var value: some View {
        if let text = scene.value, let from = scene.from[.value].map(place) {
            let to = scene.to[.value].map(place) ?? from
            Text(text)
                .font(FlightValue.font(join(scene.small, scene.large), at: joined))
                .contentTransition(.numericText())
                .foregroundStyle(Theme.mid.mix(with: scene.picked ? Theme.accent : Theme.text, by: joined))
                .fixedSize()
                .frame(width: 0, height: 0, alignment: .leading)
                .offset(x: join(from.minX, to.minX), y: join(from.midY, to.midY + drop))
        }
    }
}

/// The small line on its way to the big one: every stretch of it bends toward its place there.
private struct FlightCurve: View {
    let scene: ChartFlight.Scene
    let corner: CGPoint
    let at: CGFloat
    let drop: CGFloat

    var body: some View {
        let from = (scene.from[.line] ?? .zero).offsetBy(dx: -corner.x, dy: -corner.y)
        let to = scene.to[.line].map { $0.offsetBy(dx: -corner.x, dy: drop - corner.y) } ?? from
        let small = FlightCourse.along(Sparkline.points(scene.content.spark, in: from.size))
        Canvas { context, _ in
            guard !small.isEmpty else { return }
            let big = scene.course.count == small.count ? scene.course : small
            let part = scene.course.isEmpty ? 0 : at
            func mix(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * part }
            func between(_ a: CGPoint, _ b: CGPoint) -> CGPoint {
                CGPoint(x: mix(from.minX + a.x, to.minX + b.x), y: mix(from.minY + a.y, to.minY + b.y))
            }
            let points = zip(small, big).map(between)
            guard let first = points.first, let last = points.last else { return }
            let line = Path { $0.addLines(points) }
            let floor = mix(from.maxY, to.maxY)
            var area = line
            area.addLine(to: CGPoint(x: last.x, y: floor))
            area.addLine(to: CGPoint(x: first.x, y: floor))
            area.closeSubpath()
            context.fill(area, with: .linearGradient(
                Gradient(colors: [Theme.text.opacity(0.22), Theme.text.opacity(0)]),
                startPoint: CGPoint(x: 0, y: mix(from.minY, to.minY + 14)), endPoint: CGPoint(x: 0, y: floor)))
            context.stroke(line, with: .color(Theme.text),
                           style: StrokeStyle(lineWidth: mix(2, 2.5), lineCap: .round, lineJoin: .round))
            let spot = between(small[small.count - 1], scene.dot ?? big[big.count - 1])
            func dot(_ radius: CGFloat, _ color: Color) {
                context.fill(Path(ellipseIn: CGRect(x: spot.x - radius, y: spot.y - radius, width: radius * 2, height: radius * 2)),
                             with: .color(color))
            }
            dot(mix(6, 11), Theme.accent.opacity(0.3))
            dot(mix(3.5, 8), Theme.background)
            dot(mix(3.5, 5), Theme.accent)
        }
        .allowsHitTesting(false)
    }
}
