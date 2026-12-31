import DossierCore
import DossierLink
import SwiftUI

/// What the walkthrough draws over the app: the dimming with a hole on the highlighted control, a dot that shows the
/// gesture, a bubble that says what to do, and the cards: the first one, the list of topics, and the last. It lives in its
/// own window (see `Walkthrough`), laid out in that window's coordinates.
struct CoachOverlay: View {
    private var tour: Walkthrough { .shared }

    var body: some View {
        ZStack {
            // Takes every touch the highlight doesn't let through.
            Color.clear.contentShape(Rectangle())
                .onTapGesture { tour.tapped() }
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
                if let step = tour.step, step.waits, !tour.handsOn, tour.dot.width > 1 {
                    GestureDot(gesture: step.gesture, area: tour.dot)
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
/// forth. Under Reduce Motion the bubble's icon says it alone.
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
            .scaleEffect(spot.scale * (0.8 + 0.2 * spot.shown))
            .opacity(spot.shown)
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
            .contentShape(Rectangle())
            .onTapGesture { Walkthrough.shared.tapped() }
            HStack(spacing: 12) {
                CoachProgress(value: progress)
                Button("Skip") { Walkthrough.shared.skip() }
                    .buttonStyle(GlassCapsuleStyle())
                    .fixedSize()
                    .accessibilityHint(Walkthrough.shared.skipEnds ? "Ends the tutorial" : "Back to the list of topics")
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
        .overlay { Theme.squircle.strokeBorder(Theme.edge, lineWidth: 1) }
        .shadow(color: .black.opacity(0.3), radius: 18, y: 8)
        .contentShape(Theme.squircle)
        // It shares the screen with the control it is about: any larger, it covered that on a small iPhone.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private var words: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: step.gesture.symbol)
                .font(.title3.weight(.semibold))
                .foregroundStyle(Theme.accentInk)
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

/// How much of the topic is behind you.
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

private extension Walkthrough.Topic {
    var title: String {
        switch self {
        case .basics: "Your first workout"
        case .workout: "More in a workout"
        case .history: "Look back, plan ahead"
        case .progress: "Charts and goals"
        case .classes: "Your classes"
        case .beyond: "Watch, widgets and Siri"
        }
    }

    /// Names what is in it, so the list alone says what the app can do.
    var detail: String {
        switch self {
        case .basics: "Start, log a set, finish"
        case .workout: "Warm-ups, drop sets, rest, supersets"
        case .history: "Fix or move a workout, change your plan"
        case .progress: "Read a lift’s line, zoom in, set a goal"
        case .classes: "Log a class after it"
        case .beyond: "Log sets without opening the app"
        }
    }

    var symbol: String {
        switch self {
        case .basics: "play.fill"
        case .workout: "dumbbell.fill"
        case .history: "calendar"
        case .progress: "chart.line.uptrend.xyaxis"
        case .classes: "figure.pilates"
        case .beyond: "applewatch"
        }
    }
}

/// The first card, the list of topics, the one about the Apple Watch and the rest outside the app, and the last one: the
/// app's own short card, on the bottom edge.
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
                      "Do a short practice workout, right in the app. It takes about a minute, and then you choose what else to see.\n\nThe workouts in the tutorial are samples, not yours. Nothing you do here touches your own log.")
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
            case .topics:
                if tour.finished.isEmpty {
                    words("Tutorial", "Choose what to see. It runs on sample workouts, so your own log stays as it is.")
                } else if tour.finished == [.basics] {
                    words("That’s a workout", "You’re ready for your own. Want to see more first? Each takes under a minute.")
                } else if tour.finished.isSuperset(of: tour.topics) {
                    words("That’s all of it", "You’ve seen everything here. Time for your own workout.")
                } else {
                    words("What’s next?", "Choose another, or go and train.")
                }
                topicList
                if tour.firstTime {
                    Text("They stay in Settings, under Help and tips.")
                        .font(.footnote)
                        .foregroundStyle(Theme.mid)
                        .fixedSize(horizontal: false, vertical: true)
                }
            case .beyond:
                HStack {
                    Spacer(minLength: 0)
                    WatchLayoutPreview(layout: tour.sample?.prefs.watchLayout ?? WatchLayout.one, width: 100)
                        .padding(6)
                        .overlay {
                            RoundedRectangle(cornerRadius: 29, style: .continuous)
                                .strokeBorder(Theme.text.opacity(0.3), lineWidth: 2)
                        }
                        .accessibilityHidden(true)
                    Spacer(minLength: 0)
                }
                Text("iPhone in your bag?")
                    .font(.title.bold())
                    .fontDesign(.rounded)
                    .accessibilityAddTraits(.isHeader)
                    .fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: 14) {
                    outside("applewatch", "Apple Watch", "Log sets and see your rest on your wrist. Not there yet? Add Dossier in the Watch app on this iPhone.")
                    outside("lock.fill", "Lock Screen", "Shows your rest and the next set. Log set can be one of its corner buttons too.")
                    outside("square.grid.2x2.fill", "Widgets", "Today’s workout on your Home Screen. Hold an empty spot, tap Edit, then Add Widget.")
                    outside("mic.fill", "Siri", "\u{201C}Log my set in Dossier.\u{201D} It says back what it logged.")
                }
            case .done:
                HStack {
                    Spacer(minLength: 0)
                    Image(systemName: "iphone.radiowaves.left.and.right")
                        .font(.system(size: 52, weight: .semibold))
                        .foregroundStyle(Theme.accentInk)
                        // It shakes, like the phone should.
                        .symbolEffect(.wiggle, options: .repeat(.periodic(delay: 1.2)), isActive: tour.cardUp && !reduceMotion)
                        .accessibilityHidden(true)
                    Spacer(minLength: 0)
                }
                words("I need your feedback",
                      "Don’t like something? Need another button or a new feature? Does an animation look terrible? Whatever it is, \(tour.shakeIsOff ? "turn on Shake to report in Settings, under Feedback, then " : "")shake your \(Device.name) right on that screen and tell me.\n\nThe report shows me the screen and what you were doing. You see all of it before you send it.")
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
        case .welcome: action("Start tutorial", id: "coach.start", skip: true) { tour.choose(.basics) }
        case .topics:
            action(tour.firstTime ? "I’m ready to train" : tour.finished.isEmpty ? "Close" : "Done", id: "coach.ready", skip: false) { tour.closeCard() }
        case .beyond: action("Got it", id: "coach.beyond.next", skip: false) { tour.closeCard() }
        case .done: action("Start logging", id: "coach.done", skip: false) { tour.closeCard() }
        }
    }

    /// The topics, one tap each. One that is done is ticked, and can be done again.
    private var topicList: some View {
        VStack(spacing: 0) {
            ForEach(tour.topics, id: \.self) { topic in
                let done = tour.finished.contains(topic)
                if topic != tour.topics.first { Divider().padding(.leading, typeSize.isAccessibilitySize ? 16 : 56) }
                Button { tour.choose(topic) } label: {
                    HStack(spacing: 12) {
                        // At the largest text sizes the words need the picture's room.
                        if !typeSize.isAccessibilitySize {
                            Image(systemName: topic.symbol)
                                .font(.body.weight(.semibold))
                                .foregroundStyle(Theme.accentInk)
                                .frame(width: 28)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(topic.title).font(.headline).fontDesign(.rounded)
                            Text(topic.detail).font(.footnote).foregroundStyle(Theme.mid)
                        }
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        if done {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.title3)
                                .foregroundStyle(Theme.success)
                        }
                    }
                    .foregroundStyle(Theme.text)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.row)
                .accessibilityValue(done ? "Done" : "")
                .accessibilityIdentifier("coach.topic.\(topic)")
            }
        }
        .lightsRows(in: Theme.squircle)
        .background(Theme.tile, in: Theme.squircle)
    }

    /// One way to use the app from outside it.
    private func outside(_ symbol: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            if !typeSize.isAccessibilitySize {
                Image(systemName: symbol)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Theme.accentInk)
                    .frame(width: 28)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline).fontDesign(.rounded)
                Text(text).font(.subheadline)
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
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
