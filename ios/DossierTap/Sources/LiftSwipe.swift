import DossierCore
import SwiftUI
import UIKit

// While logging, a sideways swipe on the exercise's name goes to the next exercise or the one before (Henry's pick,
// 2026-12-30). The name goes with the finger, the other one comes in behind it, and let go they carry on at the finger's
// own speed, as the workout's name and the week do on Today (NameSwipe.swift, WeekSwipe.swift). Past the first and the
// last exercise it gives a little and goes back.

/// The exercise's name as it is written: "WARM-UP - " in its colour goes before it.
struct LiftName: Equatable {
    var name: String
    var prefix = ""
}

/// Where the names stand. Read only by the line of names, so a finger on it never draws the page again.
@MainActor @Observable final class LiftSlide {
    /// Between two whole numbers while a finger or a glide is on its way.
    fileprivate var place: CGFloat = 0
    /// Where the name showing stands.
    @ObservationIgnored private(set) var page = 0
    /// How the names go on once the finger has let go.
    @ObservationIgnored private(set) var glide: Animation?
    /// The names beside the one showing, and one the page has not taken yet.
    @ObservationIgnored private var beside: [Int: LiftName] = [:]
    @ObservationIgnored private var arriving = false
    /// From one name to the next, in points.
    @ObservationIgnored var span: CGFloat = 360

    /// The name at `page`. `now`: the exercise on the page.
    fileprivate func name(at page: Int, now: LiftName) -> LiftName? {
        guard page == self.page else { return beside[page] }
        // For the moment between the finger letting go and the page having the new exercise.
        if arriving, let coming = beside[page], coming.name != now.name { return coming }
        return now
    }

    /// The page has the new exercise.
    fileprivate func landed() { arriving = false }

    /// A finger has taken the line.
    fileprivate func begin(before: String?, after: String?) {
        arriving = false
        var names: [Int: LiftName] = [:]
        for (at, name) in [(page - 1, before), (page + 1, after)] {
            guard let name else { continue }
            // Still on its way out: as it was drawn.
            names[at] = beside[at].flatMap { $0.name == name ? $0 : nil } ?? LiftName(name: name)
        }
        beside = names
    }

    fileprivate func follow(_ dx: CGFloat) {
        let there = beside[page + (dx < 0 ? 1 : -1)] != nil
        let way = there ? min(span, max(-span, dx)) : rubber(dx, room: 90)
        place = CGFloat(page) - way / max(1, span)
    }

    /// Let go at `speed` (points a second, to the right). `way`: 1 to the next name, -1 to the one before, 0 back to
    /// where it was. `turn` takes the page there too.
    fileprivate func settle(_ way: Int, speed: CGFloat, now: LiftName, turn: (_ forward: Bool) -> Void) {
        let goes = way != 0 && beside[page + way] != nil
        let next = goes ? page + way : page
        // As a share of what is left to go, held to what comes to rest without running past it.
        let left = CGFloat(next) - place
        let start = abs(left) < 0.01 ? 0 : min(16, max(-4, -speed / max(1, span) / left))
        let glide = Animation.interpolatingSpring(duration: 0.34, bounce: 0, initialVelocity: start)
        self.glide = glide
        withAnimation(glide) {
            if goes {
                beside[page] = now
                arriving = true
                page = next
            }
            place = CGFloat(next)
        }
        if goes { turn(way > 0) }
    }
}

/// The names on their line. As high as the one showing, and on the way between two of them as far between their heights,
/// so what stands under a name of two lines moves with the finger too. As wide as the wider one (see `LiftLine`).
/// `room`: from its leading edge to the buttons at the end of the line, where a name on its way is cut off.
struct LiftNames<Label: View>: View {
    let slide: LiftSlide
    let now: LiftName
    let span: CGFloat
    let room: CGFloat
    @ViewBuilder let label: (LiftName) -> Label

    var body: some View {
        LiftStrip(place: slide.place, span: span, room: room, name: { slide.name(at: $0, now: now) }, label: label)
            // The page's own spring comes with the new exercise, and carried a name past its place.
            .animation(slide.glide, value: slide.page)
            .onChange(of: now.name) { _, _ in slide.landed() }
    }
}

private struct LiftStrip<Label: View>: View, Animatable {
    var place: CGFloat
    let span: CGFloat
    let room: CGFloat
    let name: (Int) -> LiftName?
    let label: (LiftName) -> Label

    var animatableData: CGFloat {
        get { place }
        set { place = newValue }
    }

    /// The one showing, or the two that share the line.
    private var pages: [Int] {
        let near = place.rounded()
        if abs(place - near) < 0.0005 { return [Int(near)] }
        let low = Int(place.rounded(.down))
        return [low, low + 1].filter { name($0) != nil }
    }

    var body: some View {
        // How far the line is from standing still: only then does a name go out of sight before the buttons.
        let moving = min(1, abs(place - place.rounded()) * span / 24)
        LiftLine(place: place, span: span) {
            ForEach(pages, id: \.self) { page in
                // A stack of its own: a name changed without a swipe still pushes the old one out (see the label).
                ZStack(alignment: .topLeading) {
                    if let name = name(page) { label(name) }
                }
                .layoutValue(key: LiftPage.self, value: page)
                .transition(.identity)
            }
        }
        .mask(alignment: .topLeading) {
            HStack(spacing: 0) {
                Rectangle()
                LinearGradient(colors: [.black, .black.opacity(1 - moving)], startPoint: .leading, endPoint: .trailing)
                    .frame(width: 18)
            }
            // On the left as far as the edge of the screen.
            .frame(width: room + 60)
            .padding(.vertical, -20)
            .offset(x: -60)
        }
        // Between names of three lines and one the line is lower than the longer name: its last words go out of sight
        // before the count under them, not across it.
        .mask {
            VStack(spacing: 0) {
                Rectangle()
                LinearGradient(colors: [.black, .black.opacity(1 - moving)], startPoint: .top, endPoint: .bottom)
                    .frame(height: 6)
            }
            // The names stand outside their own line on the way: the sides are the mask's above.
            .padding(.horizontal, -4000)
            .padding(.top, -20)
            .padding(.bottom, -20 + 16 * moving)
        }
    }
}

private struct LiftPage: LayoutValueKey {
    static let defaultValue = 0
}

private struct LiftLine: Layout {
    let place: CGFloat
    let span: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let low = place.rounded(.down), part = place - low
        func size(_ page: Int) -> CGSize? {
            subviews.first { $0[LiftPage.self] == page }?.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
        }
        let first = size(Int(low)), second = size(Int(low) + 1)
        guard let from = first ?? second, let to = second ?? first else { return .zero }
        // The line is laid out again in the width it says here. Anything less than the wider name needs broke that name
        // over two lines on its way, across the count under it ("Leg / Extensions" beside "Calf Raises").
        return CGSize(width: max(from.width, to.width), height: from.height + (to.height - from.height) * part)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for name in subviews {
            name.place(at: CGPoint(x: bounds.minX + (CGFloat(name[LiftPage.self]) - place) * span, y: bounds.minY),
                       proposal: ProposedViewSize(width: proposal.width, height: nil))
        }
    }
}

/// The same touch as the workout's name takes (`NameSwipe`): a tap stays a tap, an upright drag scrolls.
struct LiftSwipe: UIGestureRecognizerRepresentable {
    let slide: LiftSlide
    let now: LiftName
    /// The exercises before and after this one, asked as a finger sets off.
    let beside: () -> (before: String?, after: String?)
    let turn: (_ forward: Bool) -> Void

    private static let reach: CGFloat = 10

    @MainActor final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var began = Date.distantPast
        /// The finger held the name still first: the trash has come up, and the name stays where it is.
        var held = false

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            (other.view as? UIScrollView)?.panGestureRecognizer === other
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> SidewaysDrag {
        let drag = SidewaysDrag()
        drag.reach = Self.reach
        drag.slack = 8
        drag.ratio = 1.4
        drag.overTaps = true
        drag.delegate = context.coordinator
        return drag
    }

    /// From rest where the swipe is recognized, and under the finger a little later.
    private static func follow(_ dx: CGFloat) -> CGFloat {
        guard abs(dx) < 2 * reach else { return dx }
        return (dx < 0 ? -1 : 1) * max(0, abs(dx) - reach) * 2
    }

    func handleUIGestureRecognizerAction(_ drag: SidewaysDrag, context: Context) {
        let dx = drag.travel.dx, touch = context.coordinator
        if drag.state == .began {
            touch.began = Date()
            touch.held = HoldGate.holding
            if !touch.held {
                let names = beside()
                slide.begin(before: names.before, after: names.after)
            }
        }
        guard !touch.held else { return }
        switch drag.state {
        case .began, .changed:
            guard !Theme.reduceMotion else { return }
            // Over the first moments it glides to the finger, also from the middle of the last swipe's way.
            let left = 1 - Date().timeIntervalSince(touch.began) / 0.2
            withAnimation(left > 0 ? .interactiveSpring(response: 0.01 + 0.12 * left, dampingFraction: 1) : nil) {
                slide.follow(Self.follow(dx))
            }
        case .ended:
            let speed = drag.speed
            // A flick counts however short it is. One back to where it came from takes the swipe back.
            let goes = speed * dx < 0 && abs(speed) > 150 ? false : abs(dx) > 38 || abs(speed) > 250
            if Theme.reduceMotion {
                if goes { turn(dx < 0) }
            } else {
                slide.settle(goes ? (dx < 0 ? 1 : -1) : 0, speed: speed, now: now, turn: turn)
            }
        case .cancelled, .failed:
            slide.settle(0, speed: 0, now: now, turn: turn)
        default: break
        }
    }
}
