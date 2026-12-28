import DossierCore
import DossierLink
import SwiftUI

/// What the walkthrough draws over the app: the dimming with a hole on the highlighted control, a dot that shows the
/// gesture, a bubble that says what to do, and the cards it opens and ends with. It lives in its own window (see
/// `Walkthrough`), laid out in that window's coordinates.
struct CoachOverlay: View {
    private var tour: Walkthrough { .shared }

    var body: some View {
        ZStack {
            // Takes every touch the highlight doesn't let through.
            Color.clear.contentShape(Rectangle())
            CoachSpotlight()
            if let step = tour.step {
                CoachPlacement(focus: tour.focus, touch: tour.touch, insets: tour.insets) {
                    CoachBubble(step: step, offersNext: tour.offersNext, progress: tour.progress)
                }
                .id(step.id)
                .transition(Theme.grow())
                // Set out loud: on its way out a view without one drops under the dimming.
                .zIndex(1)
            }
            Color.black.opacity(tour.cardDim ? 0.6 : 0)
                .allowsHitTesting(false)
                .zIndex(2)
            if let card = tour.card {
                CoachCard(card: card, insets: tour.insets, height: tour.size.height)
                    .id(card)
                    .zIndex(3)
            }
        }
        .ignoresSafeArea()
    }
}

// MARK: - Highlight

/// The dimming, the ring around the control and the dot. Apart from the rest, because it moves with every frame.
private struct CoachSpotlight: View {
    private var tour: Walkthrough { .shared }
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let hole = tour.hole
        let shape = RoundedRectangle(cornerRadius: tour.holeRadius, style: .continuous)
        // The dimming alone gives the size, the screen's. The ring opens up past the screen's edges, and counted in it
        // made everything drawn here wider than the screen.
        DimmedAround(hole: hole, radius: tour.holeRadius)
            .fill(.black.opacity(scheme == .dark ? 0.68 : 0.5), style: FillStyle(eoFill: true))
            .overlay(alignment: .topLeading) {
                shape
                    .strokeBorder(Theme.accent, lineWidth: 3)
                    .frame(width: max(0, hole.width), height: max(0, hole.height))
                    .offset(x: hole.minX, y: hole.minY)
            }
            .overlay(alignment: .topLeading) {
                if let step = tour.step, step.waits, !tour.handsOn, tour.touch.width > 1 {
                    GestureDot(gesture: step.gesture, area: tour.touch)
                        .id(step.id)
                        // It shrinks away by itself (`Spot`).
                        .transition(.identity)
                }
            }
        .opacity(tour.dim)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct DimmedAround: Shape {
    let hole: CGRect
    let radius: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path(rect)
        if hole.width > 0, hole.height > 0 {
            path.addRoundedRect(in: hole, cornerSize: CGSize(width: radius, height: radius), style: .continuous)
        }
        return path
    }
}

/// A dot that does the gesture over and over where the finger should: a tap, a swipe to the left, a slide back and
/// forth, two fingers spreading. Under Reduce Motion the bubble's icon says it alone.
private struct GestureDot: View {
    let gesture: CoachStep.Gesture
    let area: CGRect
    @State private var began = Date()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var period: Double {
        switch gesture {
        case .tap: 1.7
        case .swipe: 2.0
        case .slide: 3.2
        case .pinch: 2.4
        case .look: 1
        }
    }

    var body: some View {
        if !reduceMotion {
            TimelineView(.animation) { context in
                let time = context.date.timeIntervalSince(began)
                let t = max(0, time).truncatingRemainder(dividingBy: period) / period
                ZStack(alignment: .topLeading) {
                    ForEach(Array(spots(t).enumerated()), id: \.offset) { _, spot in
                        dot(spot)
                    }
                }
            }
        }
    }

    private struct Spot {
        let point: CGPoint
        let scale: CGFloat
        /// 0 gone, 1 there.
        let shown: Double
    }

    private func dot(_ spot: Spot) -> some View {
        Circle()
            .fill(Theme.accent.opacity(0.9))
            .overlay { Circle().strokeBorder(.white, lineWidth: 2.5) }
            .shadow(color: .black.opacity(0.35), radius: 5, y: 2)
            .frame(width: 30, height: 30)
            // Comes and goes by its size.
            .scaleEffect(max(0.001, spot.scale * spot.shown))
            .offset(x: spot.point.x - 15, y: spot.point.y - 15)
    }

    /// Where the dots are at `t` (0 to 1) of one round.
    private func spots(_ t: Double) -> [Spot] {
        let middle = CGPoint(x: area.midX, y: area.midY)
        switch gesture {
        case .tap:
            // Off the label: toward the trailing end of a wide button, the lower corner of a small one.
            let point = CGPoint(x: area.width > 120 ? area.maxX - min(40, area.width * 0.16) : area.midX + 9, y: area.width > 120 ? area.midY : area.midY + 11)
            let press = Self.ease(t, 0.18, 0.34) - Self.ease(t, 0.42, 0.56)
            return [Spot(point: point, scale: 1.15 - 0.35 * press, shown: Self.shown(t, 0, 0.14, 0.62, 0.78))]
        case .swipe:
            let start = area.minX + min(area.width * 0.72, 210)
            let travel = min(area.width * 0.55, 150) * Self.ease(t, 0.2, 0.62)
            return [Spot(point: CGPoint(x: start - travel, y: middle.y), scale: 1, shown: Self.shown(t, 0, 0.16, 0.56, 0.72))]
        case .slide:
            let reach = area.width * 0.3
            let x = middle.x + reach * cos(t * 2 * .pi)
            return [Spot(point: CGPoint(x: x, y: middle.y), scale: 1, shown: 1)]
        case .pinch:
            let apart = 22 + min(70, area.width * 0.2) * Self.ease(t, 0.18, 0.66)
            let shown = Self.shown(t, 0, 0.16, 0.72, 0.88)
            return [-1.0, 1.0].map { side in
                Spot(point: CGPoint(x: middle.x + side * apart, y: middle.y - side * apart * 0.45), scale: 1, shown: shown)
            }
        case .look:
            return []
        }
    }

    /// 0 before `a`, 1 after `b`, eased between.
    private static func ease(_ t: Double, _ a: Double, _ b: Double) -> Double {
        let x = min(1, max(0, (t - a) / (b - a)))
        return x * x * (3 - 2 * x)
    }

    private static func shown(_ t: Double, _ a: Double, _ b: Double, _ c: Double, _ d: Double) -> Double {
        ease(t, a, b) - ease(t, c, d)
    }
}

// MARK: - Bubble

/// Puts the bubble under the highlight, or above it, wherever it fits; when neither has the room it covers the end of
/// the highlight that isn't the part to touch. Measured in the same pass, so it opens where it stays.
private struct CoachPlacement: Layout {
    let focus: CGRect
    let touch: CGRect
    let insets: UIEdgeInsets

    private static let gap: CGFloat = 14
    private static let edge: CGFloat = 16

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let bubble = subviews.first else { return }
        let top = insets.top + 4
        let bottom = bounds.height - max(insets.bottom, 8) - 8
        // Clear of an iPhone Duo's strip with the clock and the tabs, too.
        let left = insets.left + Self.edge
        let right = bounds.width - insets.right - Self.edge
        var width = min(right - left, 400)
        func tall(_ width: CGFloat) -> CGFloat {
            min(bubble.sizeThatFits(ProposedViewSize(width: width, height: nil)).height, bottom - top)
        }
        var height = tall(width)
        var x = min(max(focus.midX - width / 2, left), right - width)
        let y: CGFloat
        // The room beside the control, for one too tall to leave any over or under it (the calendar of an open Duo).
        let after = right - focus.maxX - Self.gap
        let before = focus.minX - Self.gap - left
        if focus.maxY + Self.gap + height <= bottom {
            y = focus.maxY + Self.gap
        } else if focus.minY - Self.gap - height >= top {
            y = focus.minY - Self.gap - height
        } else if max(after, before) >= 260 {
            width = min(max(after, before), 400)
            height = tall(width)
            x = after >= before ? focus.maxX + Self.gap : focus.minX - Self.gap - width
            y = min(max(touch.midY - height / 2, top), bottom - height)
        } else if touch.midY < bounds.height / 2 {
            y = bottom - height
        } else {
            y = top
        }
        bubble.place(at: CGPoint(x: bounds.minX + x, y: bounds.minY + y), anchor: .topLeading,
                     proposal: ProposedViewSize(width: width, height: height))
    }
}

private struct CoachBubble: View {
    let step: CoachStep
    let offersNext: Bool
    let progress: Double

    var body: some View {
        // When the words are too long for the screen they scroll; the buttons always show.
        VStack(alignment: .leading, spacing: 12) {
            ViewThatFits(in: .vertical) {
                words
                ScrollView { words }.scrollBounceBehavior(.basedOnSize)
            }
            HStack(spacing: 12) {
                CoachProgress(value: progress)
                Button("Skip") { Walkthrough.shared.end() }
                    .buttonStyle(GlassCapsuleStyle())
                    .fixedSize()
                    .accessibilityHint("Ends the tutorial")
                    .accessibilityIdentifier("coach.skip")
                if offersNext {
                    Button("Next") { Walkthrough.shared.next() }
                        .buttonStyle(PrimaryButtonStyle(height: Theme.tap, fullWidth: false, radius: Theme.tap / 2))
                        .fixedSize()
                        .transition(Theme.grow(.trailing))
                        .accessibilityIdentifier("coach.next")
                }
            }
        }
        .padding(16)
        .background(Theme.tile, in: Theme.squircle)
        .overlay { Theme.squircle.strokeBorder(Theme.text.opacity(0.16), lineWidth: 1) }
        .shadow(color: .black.opacity(0.3), radius: 18, y: 8)
        .contentShape(Theme.squircle)
        // It shares the screen with the control it is about: any larger, it covered that on a small iPhone.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private var words: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: step.gesture.symbol)
                .font(.title3.weight(.semibold))
                .foregroundStyle(Theme.accent)
                .frame(minWidth: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                // On every step: the workouts behind it look like a real log.
                Text("Tutorial \u{00B7} sample workouts")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.mid)
                Text(step.title)
                    .font(.headline)
                    .fontDesign(.rounded)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("coach.\(step.id)")
                Text(step.text)
                    .font(.subheadline)
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }
}

/// How much of the tour is behind you.
private struct CoachProgress: View {
    let value: Double

    var body: some View {
        GeometryReader { room in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.text.opacity(0.18))
                Capsule().fill(Theme.accent)
                    .frame(width: max(5, room.size.width * min(1, max(0, value))))
            }
        }
        .frame(height: 5)
        .frame(maxWidth: .infinity)
        .accessibilityElement()
        .accessibilityLabel("Tutorial progress")
        .accessibilityValue("\(Int((value * 100).rounded())) percent")
    }
}

// MARK: - Cards

/// The first card, the Apple Watch card and the last one: the app's own short card, on the bottom edge.
private struct CoachCard: View {
    let card: Walkthrough.Card
    let insets: UIEdgeInsets
    /// The screen's.
    let height: CGFloat
    private var tour: Walkthrough { .shared }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            // At the largest text sizes the words scroll; the buttons always show.
            VStack(spacing: Theme.section) {
                ViewThatFits(in: .vertical) {
                    content
                    ScrollView { content }.scrollBounceBehavior(.basedOnSize).softEdges()
                }
                buttons
            }
            .padding(24)
            .frame(maxWidth: 520)
            .cardSurface()
            .padding(.bottom, insets.bottom)
        }
        .padding(.top, insets.top + 40)
        // One piece, words and buttons included, sliding by its own offset like the app's cards.
        .geometryGroup()
        .offset(y: tour.cardUp || reduceMotion ? 0 : height)
        .opacity(tour.cardUp || !reduceMotion ? 1 : 0)
    }

    @ViewBuilder private var content: some View {
        VStack(alignment: .leading, spacing: Theme.section) {
            switch card {
            case .welcome:
                words("This is a tutorial",
                      "Do a practice workout, look back at it and watch a lift climb, right in the app. It takes about two minutes.\n\nThe workouts in the tutorial are samples, not yours. Nothing you do here touches your own log.")
                if tour.asksClasses {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Do you take classes too?").font(.headline)
                        // Side by side, each name broke in the middle of a word at the largest text sizes.
                        let line = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
                        line {
                            classChoice(.solidCore)
                            classChoice(.pilates)
                        }
                    }
                }
            case .watch:
                HStack {
                    Spacer(minLength: 0)
                    WatchLayoutPreview(layout: tour.sample?.prefs.watchLayout ?? WatchLayout.one, width: 132)
                        .padding(7)
                        .overlay {
                            RoundedRectangle(cornerRadius: 37, style: .continuous)
                                .strokeBorder(Theme.text.opacity(0.3), lineWidth: 2)
                        }
                        .accessibilityHidden(true)
                    Spacer(minLength: 0)
                }
                words("Wear your Apple Watch",
                      "Log sets and see your rest from your wrist, with the phone in your bag. If Dossier isn't on your watch yet, add it in the Watch app on this iPhone.")
            case .done:
                HStack {
                    Spacer(minLength: 0)
                    Image(systemName: "iphone.radiowaves.left.and.right")
                        .font(.system(size: 52, weight: .semibold))
                        .foregroundStyle(Theme.accent)
                        // It shakes, like the phone should.
                        .symbolEffect(.wiggle, options: .repeat(.periodic(delay: 1.2)), isActive: tour.cardUp && !reduceMotion)
                        .accessibilityHidden(true)
                    Spacer(minLength: 0)
                }
                words("I need your feedback",
                      "Don't like something? Need another button or a new feature? Does an animation look terrible? Whatever it is, \(tour.shakeIsOff ? "turn on Shake to report in Settings, under Feedback, then " : "")shake your \(Device.name) right on that screen and tell me.\n\nThe report shows me the screen and what you were doing. You see all of it before you send it.")
                Text("Your own log is just as you left it. To do this tutorial again, open Settings, then Help and tips.")
                    .font(.footnote)
                    .foregroundStyle(Theme.mid)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var buttons: some View {
        switch card {
        case .welcome: action("Start tutorial", id: "coach.start", skip: true) { tour.start() }
        case .watch: action("Next", id: "coach.watch.next", skip: false) { tour.closeCard() }
        case .done: action("Start logging", id: "coach.done", skip: false) { tour.closeCard() }
        }
    }

    private func words(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.title.bold())
                .fontDesign(.rounded)
                .accessibilityAddTraits(.isHeader)
            Text(text).font(.body)
        }
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func action(_ title: String, id: String, skip: Bool, run: @escaping () -> Void) -> some View {
        VStack(spacing: Theme.group) {
            Button(title, action: run)
                .buttonStyle(.primary)
                .accessibilityIdentifier(id)
            if skip {
                Button("Skip") { tour.end() }
                    .buttonStyle(GlassCapsuleStyle(height: 48, fullWidth: true))
                    .accessibilityIdentifier("coach.skip")
            }
        }
    }

    private func classChoice(_ kind: CardioActivity) -> some View {
        let on = tour.classes.contains(kind)
        return Button {
            withAnimation(Theme.snappy) {
                if on { tour.classes.remove(kind) } else { tour.classes.insert(kind) }
            }
        } label: {
            Label(kind.title, systemImage: on ? "checkmark" : "plus")
                .font(.subheadline.weight(.semibold))
                .fontDesign(.rounded)
                .contentTransition(.symbolEffect(.replace))
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity, minHeight: 48)
                .contentShape(Capsule())
                .picked(on, in: Capsule())
        }
        .buttonStyle(.glassPress)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
