import DossierCore
import SwiftUI
import UIKit

// The workout's name at the top of Today and of Edit plan: a sideways swipe anywhere on its line goes through the
// workouts. The name goes with the finger, the next one comes in behind it from the side the finger came from, and
// they glide on the same way when it lets go.

/// Where the names on one line stand. Read only by the names themselves, so a finger on them never draws the page again.
@MainActor @Observable final class NameSlide {
    /// The names gone past, 1 for each: between two whole numbers while a finger or a glide is on its way.
    fileprivate var place: CGFloat = 0
    /// Where the name showing stands.
    @ObservationIgnored fileprivate var page = 0
    /// The names on their way, as they were drawn: the page under them has moved on already.
    fileprivate var kept: [Int: String] = [:]
    /// From one name to the next, in points.
    @ObservationIgnored fileprivate var span: CGFloat = 320
    /// Counts swipes, so that the end of an earlier glide can't cut into a later one.
    @ObservationIgnored fileprivate var turn = 0
    /// The name picked last, not told yet: see `settle`.
    @ObservationIgnored private var pending: (() -> Void)?
    /// It was told, and the page is about to have it.
    @ObservationIgnored private var told = false
    /// The way the last change went, for what changes with the name (`Theme.sweep(along:)`).
    @ObservationIgnored let way = SwipeWay()

    fileprivate func name(_ page: Int, title: String, names: () -> [String]) -> String {
        if let name = kept[page] { return name }
        if page == self.page { return title }
        let ring = names()
        guard !ring.isEmpty else { return title }
        return ring[Self.step(from: kept[self.page] ?? title, by: page - self.page, in: ring)]
    }

    /// Round and round. A name that isn't one of them starts at either end.
    private static func step(from name: String, by way: Int, in ring: [String]) -> Int {
        guard let now = index(of: name, in: ring) else { return way > 0 ? 0 : ring.count - 1 }
        return ((now + way) % ring.count + ring.count) % ring.count
    }

    /// By what the names mean, not how they are written ("push", "Push").
    private static func index(of name: String, in ring: [String]) -> Int? {
        if let same = ring.firstIndex(of: name) { return same }
        guard let key = normalizeDay(name).key else { return nil }
        return ring.firstIndex { normalizeDay($0).key == key }
    }

    fileprivate func follow(_ dx: CGFloat) {
        turn += 1
        told = false
        place = CGFloat(page) - min(1, max(-1, dx / max(1, span)))
    }

    /// The page has the picked name now. Until then the names on the line stay as they were drawn: dropped with the
    /// glide's end, the old name was back for a moment and rolled over to the new one a second time.
    fileprivate func landed() {
        guard told else { return }
        told = false
        kept = [:]
    }

    /// `way`: 1 to the next name, -1 to the one before, 0 back to where it was. `waits`: what a new name changes under
    /// it follows once the name has arrived. Done as it set off, working out Today's new workout held up the first
    /// frame until the glide's time had passed, and the name jumped into place. Of several quick swipes only the last
    /// name is told.
    fileprivate func settle(_ way: Int, title: String, names: () -> [String], waits: Bool, choose: @escaping (Int) -> Void) {
        turn += 1
        let this = turn, ring = names(), old = kept[page] ?? title
        var chosen: Int?
        if way != 0, ring.count > 1 {
            // What came in under the finger is what is picked, whatever order the names are in by now.
            let coming = name(page + way, title: title, names: names)
            chosen = ring.firstIndex(of: coming)
            if chosen != nil {
                kept[page] = old
                kept[page + way] = coming
                page += way
                self.way.forward = way > 0
            }
        }
        if waits, let chosen { pending = { choose(chosen) } }
        // A curve that ends when it says so: a spring counts as over while the name still has a few points to go, and
        // the page's work held it there.
        withAnimation(.timingCurve(0.2, 0.75, 0.25, 1, duration: 0.3)) {
            place = CGFloat(page)
        } completion: {
            guard self.turn == this else { return }
            guard let tell = self.pending else { return self.kept = [:] }
            self.pending = nil
            self.told = true
            tell()
            // For a name that was not taken after all.
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(1.5))
                if self.turn == this { self.landed() }
            }
        }
        if !waits, let chosen { choose(chosen) }
    }
}

/// Read while a change is drawn, never watched.
final class SwipeWay {
    /// To the next one: things move to the left.
    var forward = false
}

/// The names on their line, `names` in the order a swipe goes through them. `lead` and `trail`: the room beside the line,
/// to the edge of the screen or of what stands there, that a name on its way may cross.
struct SwipedNames<Label: View>: View {
    let slide: NameSlide
    let title: String
    let names: () -> [String]
    var lead: CGFloat = 0
    var trail: CGFloat = 0
    @ViewBuilder let label: (String) -> Label

    var body: some View {
        GeometryReader { line in
            let span = line.size.width + max(lead, trail)
            NameStrip(place: slide.place, span: span, size: line.size, lead: lead, trail: trail) { page in
                label(slide.name(page, title: title, names: names))
            }
            .onChange(of: span, initial: true) { _, now in slide.span = now }
            .onChange(of: title) { _, _ in slide.landed() }
        }
    }
}

private struct NameStrip<Label: View>: View, Animatable {
    var place: CGFloat
    let span: CGFloat
    let size: CGSize
    let lead: CGFloat
    let trail: CGFloat
    let label: (Int) -> Label

    var animatableData: CGFloat {
        get { place }
        set { place = newValue }
    }

    /// The one showing, or the two that share the line.
    private var pages: [Int] {
        let near = place.rounded()
        if abs(place - near) < 0.0005 { return [Int(near)] }
        let low = Int(place.rounded(.down))
        return [low, low + 1]
    }

    var body: some View {
        // How far the line is from standing still: only then does a name go out of sight at either end of it.
        let moving = min(1, abs(place - place.rounded()) * span / 24)
        ZStack(alignment: .leading) {
            ForEach(pages, id: \.self) { page in
                label(page)
                    .frame(width: size.width, height: size.height, alignment: .leading)
                    .offset(x: (CGFloat(page) - place) * span)
                    .transition(.identity)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .leading)
        .mask {
            HStack(spacing: 0) {
                LinearGradient(colors: [.black.opacity(1 - moving), .black], startPoint: .leading, endPoint: .trailing)
                    .frame(width: 18)
                Rectangle()
                LinearGradient(colors: [.black, .black.opacity(1 - moving)], startPoint: .leading, endPoint: .trailing)
                    .frame(width: 18)
            }
            .padding(.leading, -lead)
            .padding(.trailing, -trail)
            .padding(.vertical, -20)
        }
    }
}

extension View {
    /// A sideways swipe anywhere on this goes through `names`. `began`: the swipe has taken the finger from whatever else
    /// was waiting for it here.
    func swipesNames(_ slide: NameSlide, title: String, names: @escaping () -> [String], enabled: Bool = true,
                     waits: Bool = false, began: @escaping () -> Void = {}, choose: @escaping (Int) -> Void) -> some View {
        contentShape(Rectangle())
            .gesture(NameSwipe(slide: slide, title: title, names: names, enabled: enabled, waits: waits, began: began, choose: choose))
    }
}

private struct NameSwipe: UIGestureRecognizerRepresentable {
    let slide: NameSlide
    let title: String
    let names: () -> [String]
    let enabled: Bool
    let waits: Bool
    let began: () -> Void
    let choose: (Int) -> Void

    /// Where a swipe is recognized.
    private static let reach: CGFloat = 10

    func makeCoordinator(converter: CoordinateSpaceConverter) -> SidewaysDrag.ScrollWaits { SidewaysDrag.ScrollWaits() }

    /// Taken sooner than on a row (`RowSwipe`): names are flicked through, and nothing here is deleted.
    func makeUIGestureRecognizer(context: Context) -> SidewaysDrag {
        let drag = SidewaysDrag()
        drag.reach = Self.reach
        drag.slack = 8
        drag.ratio = 1.4
        drag.overTaps = true
        drag.isEnabled = enabled
        drag.delegate = context.coordinator
        return drag
    }

    func updateUIGestureRecognizer(_ drag: SidewaysDrag, context: Context) { drag.isEnabled = enabled }

    /// From rest where the swipe is recognized, and under the finger a little later.
    private static func follow(_ dx: CGFloat) -> CGFloat {
        guard abs(dx) < 2 * reach else { return dx }
        return (dx < 0 ? -1 : 1) * max(0, abs(dx) - reach) * 2
    }

    func handleUIGestureRecognizerAction(_ drag: SidewaysDrag, context: Context) {
        let dx = drag.travel.dx
        switch drag.state {
        case .began, .changed:
            if drag.state == .began {
                context.coordinator.began = Date()
                began()
            }
            guard !Theme.reduceMotion else { return }
            // Over the first moments it glides to the finger, also from the middle of the last swipe's way.
            let left = 1 - Date().timeIntervalSince(context.coordinator.began) / 0.2
            withAnimation(left > 0 ? .interactiveSpring(response: 0.01 + 0.12 * left, dampingFraction: 1) : nil) {
                slide.follow(Self.follow(dx))
            }
        case .ended:
            let speed = drag.speed
            // A flick counts however short it is. One back to where it came from takes the swipe back.
            let goes = speed * dx < 0 && abs(speed) > 150 ? false : abs(dx) > 38 || abs(speed) > 250
            if Theme.reduceMotion {
                if goes { slide.step(dx < 0 ? 1 : -1, title: title, names: names, choose: choose) }
            } else {
                slide.settle(goes ? (dx < 0 ? 1 : -1) : 0, title: title, names: names, waits: waits, choose: choose)
            }
        case .cancelled, .failed:
            slide.settle(0, title: title, names: names, waits: waits, choose: choose)
        default: break
        }
    }
}

extension NameSlide {
    /// Under Reduce Motion the names stay where they are and one takes the other's place.
    fileprivate func step(_ way: Int, title: String, names: () -> [String], choose: (Int) -> Void) {
        let ring = names()
        guard ring.count > 1 else { return }
        choose(Self.step(from: title, by: way, in: ring))
    }
}
