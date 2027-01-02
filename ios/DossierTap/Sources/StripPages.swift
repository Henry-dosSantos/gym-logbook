import DossierCore
import QuartzCore
import SwiftUI

// Pages in an order that lie side by side on one strip, moved by one number: the days and the months in History, the weeks
// in Edit workout. As two transitions (`.turnsPage`), each page had a clock of its own: a tall one set off two frames after
// the one it followed, and up to half a screen of nothing lay between them (Henry's recording of 2027-01-02).
//
//     @State private var weeks = PageTurner(first)
//     StripPages(strip: weeks, shown: week, margin: 10) { week in ... }      draw all of it from `week`
//         .onChange(of: week) { _, week in weeks.slide(to: week) }           or `stand(on:)`, before the change, for no way

/// Where a strip of pages is. `slide` and `stand` move it.
@MainActor @Observable final class PageTurner<Key: Hashable & Comparable & Sendable> {
    private(set) var pages = PageStrip<Key>()
    /// The place the strip is at, or on its way to.
    private(set) var at = 0.0
    /// The least height of it all. A screen scrolled down would drop when a long page is gone and a short one stays.
    private(set) var least: CGFloat = 0
    /// Where it is drawn right now, when that was, and how fast it moves, in places a second.
    @ObservationIgnored private var drawn = (at: 0.0, time: 0.0, speed: 0.0)
    /// From one page to the next.
    private(set) var width: CGFloat = 480
    @ObservationIgnored private var top: CGFloat = 0
    @ObservationIgnored private var turn = 0

    init(_ page: Key? = nil) {
        if let page { pages.replace(with: page) }
    }

    /// The page is there at once: the first one, or one opened from another screen.
    func stand(on page: Key) {
        guard pages.current?.key != page || pages.pages.count > 1 else { return }
        turn += 1
        still {
            least = 0
            pages.replace(with: page, elsewhere: true)
        }
        halt(at: Double(pages.place))
    }

    /// A later page comes in from the right, an earlier one from the left. `scrolled`: for pages that differ in height, how
    /// far the page they are on is scrolled, and where its bottom edge is.
    func slide(to page: Key, scrolled: @escaping () -> (y: CGFloat, bottom: CGFloat) = { (0, 0) }) {
        guard let last = pages.current?.key else { return stand(on: page) }
        guard last != page else { return }
        turn += 1
        let turn = turn
        let scroll = scrolled()
        let room = scroll.y > 0 ? max(0, scroll.bottom - top) : 0
        if Theme.reduceMotion {
            least = room
            withAnimation(Theme.fade) { pages.replace(with: page) }
            return
        }
        // The new page is laid out first, out of sight. The strip sets off once that is done, or its first frames are lost.
        // One on its way waits where it is for that, then goes on at the speed it had: left running, it came out of the
        // wait somewhere else, past the pages that were still there.
        let speed = CACurrentMediaTime() - drawn.time < 0.05 ? drawn.speed : 0
        let from = drawn.at
        if at != from { halt(at: from) }
        still {
            least = room
            _ = pages.turn(to: page, forward: page > last, drawn: from)
        }
        Task { @MainActor in
            guard self.turn == turn else { return }
            let way = Double(pages.place) - from
            // No bounce: past its place, the next page would show an empty edge.
            let pace = Animation.interpolatingSpring(duration: 0.32, bounce: 0, initialVelocity: abs(way) > 0.01 ? speed / way : 0)
            withAnimation(pace, completionCriteria: .logicallyComplete) {
                at = Double(pages.place)
            } completion: {
                guard self.turn == turn else { return }
                // Taken off the screen on the way, it was not drawn to the end.
                self.drawn = (self.at, 0, 0)
                self.still {
                    self.pages.settle()
                    if scrolled().y <= 0 { self.least = 0 }
                }
            }
        }
    }

    func measured(_ frame: CGRect) {
        top = frame.minY
        if width != frame.width { width = frame.width }
    }

    func draws(at place: Double) {
        let now = CACurrentMediaTime(), past = now - drawn.time
        // Drawn twice for one frame, it has no speed of its own.
        if past > 0.006 { drawn.speed = past < 0.1 ? (place - drawn.at) / past : 0 } else if place == drawn.at { return }
        drawn.at = place
        if past > 0.006 { drawn.time = now }
    }

    /// Stands at this place. Set with no animation at all, one under way ran on from there.
    private func halt(at place: Double) {
        withAnimation(.linear(duration: 0)) { at = place }
        drawn = (place, 0, 0)
    }

    private func still(_ change: () -> Void) {
        var now = Transaction(animation: nil)
        now.disablesAnimations = true
        withTransaction(now, change)
    }
}

/// `height`: how tall they all are, where the pages don't say so themselves.
struct StripPages<Key: Hashable & Comparable & Sendable, Page: View>: View {
    let strip: PageTurner<Key>
    let shown: Key?
    let margin: CGFloat
    var height: CGFloat?
    @ViewBuilder let content: (Key) -> Page
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .top) {
            ForEach(strip.pages.pages) { page in
                let live = page.key == shown
                StripPage(key: page.key, live: live, content: content)
                    .equatable()
                    .allowsHitTesting(live)
                    .accessibilityHidden(!live)
                    .offset(x: CGFloat(page.place) * strip.width)
                    .transition(reduceMotion ? Theme.settle : .identity)
            }
        }
        .frame(maxWidth: .infinity, minHeight: strip.least, alignment: .top)
        .modifier(StripMoves(strip: strip))
        .frame(height: height, alignment: .top)
        .padding(.horizontal, margin)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { strip.measured($0) }
        .clipped()
        .padding(.horizontal, -margin)
    }
}

/// One that leaves keeps the look it had: drawn again, it took time from the slide.
private struct StripPage<Key: Hashable & Sendable, Content: View>: View, Equatable {
    let key: Key
    let live: Bool
    let content: (Key) -> Content

    nonisolated static func == (a: StripPage, b: StripPage) -> Bool { a.key == b.key && !b.live }

    var body: some View { content(key) }
}

/// Alone in reading where the strip is going, so that the pages on it are not drawn again when it sets off.
private struct StripMoves<Key: Hashable & Comparable & Sendable>: ViewModifier {
    let strip: PageTurner<Key>
    func body(content: Content) -> some View { content.modifier(StripStep(at: strip.at, strip: strip)) }
}

private struct StripStep<Key: Hashable & Comparable & Sendable>: ViewModifier, Animatable {
    var at: Double
    let strip: PageTurner<Key>
    var animatableData: Double {
        get { at }
        set { at = newValue }
    }

    func body(content: Content) -> some View {
        let _ = { strip.draws(at: at) }()
        content.offset(x: -CGFloat(at) * strip.width)
    }
}
