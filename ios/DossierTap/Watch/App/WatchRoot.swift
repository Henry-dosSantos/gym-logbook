import DossierLink
import SwiftUI
import WatchKit

/// Orange of the phone's rest timer (LivePalette.timer). An accent only: the rest ring, the selected number's
/// outline, the "open your iPhone" warning. Buttons are gray and Log set is white (Henry, 2026-12-20).
private let timerOrange = Color(red: 1, green: 159 / 255, blue: 10 / 255)
private let buttonGray = Color(white: 0.17)
/// Labels under or beside the numbers: the phone's Theme.mid on the watch's black. Never the system gray.
private let midInk = Color.white.opacity(0.72)
/// Where a full-screen logging screen starts: just under the clock row (about 38 pt on a 46 mm watch).
private let watchTopInset = (WKInterfaceDevice.current().screenBounds.height * 0.155).rounded()

/// The display's corner radius in points. watchOS has no call for it: these are measured from each simulator's
/// display mask (tools/WatchQA, watchOS 27.3), by screen width. The corners are squircles, so each value is the
/// smallest circle that stays inside the corner on every row (a few points more than where the curve meets the
/// edge). 205 (Ultra 1 and 2) is not in the 27.3 simulator: its value is the 49 mm one scaled to its width, not
/// measured. An unknown size gets about the same share of its width.
private let watchCorner: CGFloat = {
    let width = WKInterfaceDevice.current().screenBounds.width
    let measured: [Int: CGFloat] = [162: 33, 176: 44, 184: 41, 187: 52, 198: 47, 205: 72, 208: 60, 211: 74]
    return measured[Int(width.rounded())] ?? (width * 0.3).rounded()
}()

/// How far in from the side of the display a capsule `height` tall has to start, sitting `bottom` above the bottom
/// edge, for its round ends to stay inside the display's rounded corner. Full width, the bottom button's corners
/// were cut off by the glass on the 41, 42, 45, 46 and 49 mm watches.
private func cornerClearance(height: CGFloat, bottom: CGFloat) -> CGFloat {
    let end = height / 2
    // The end's centre has to stay within `reach` of the corner's centre; it sits `down` below that centre.
    let reach = watchCorner - end
    let down = watchCorner - bottom - end
    guard reach > 0, down > 0 else { return 0 }
    return reach - (max(0, reach * reach - down * down)).squareRoot() + 1
}

/// Space between the screen's content and the bottom of the display on the logging screens: 4 pt on the 40 mm
/// watch, up to 11 on the 49 mm. The rounder the display's corners, the further the bottom button has to come in
/// from the sides to clear them; sitting a little higher there, it stays nearly as wide as the rows above it
/// (at 4 pt everywhere it was 70% of the screen's width on the 49 mm watch).
private let watchBottomGap: CGFloat = (4 + max(0, watchCorner - 30) * 0.15).rounded()

/// Every watch button dips by a few points while pressed, whatever its size, like the phone's .press style (PressScale
/// in Sources/Theme.swift).
private struct WatchPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.modifier(WatchDip(isPressed: configuration.isPressed))
    }
}

private struct WatchDip: ViewModifier {
    let isPressed: Bool
    @State private var side = Side()

    private final class Side { var length: CGFloat = 0 }

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGFloat.self) { max($0.size.width, $0.size.height) } action: { side.length = $0 }
            .scaleEffect(isPressed ? 1 - (side.length > 0 ? min(0.06, 6 / side.length) : 0.035) : 1)
            .opacity(isPressed ? 0.8 : 1)
            .animation(watchMotion(.snappy(duration: 0.15)), value: isPressed)
    }
}

private extension ContentTransition {
    /// The phone's `digits` (Sources/Moves.swift): up as a number grows, down as it shrinks.
    static func digits(_ words: String) -> ContentTransition { .numericText(value: rollValue(words)) }
}

private extension View {
    /// Words that change in place: the old ones blur away as the new ones come into focus. The phone's `rolls`
    /// (Sources/Moves.swift): the same coming as going, so a quick change back turns it round where it is.
    func rolls<Words: Hashable>(_ words: Words, alignment: Alignment = .leading) -> some View {
        ZStack(alignment: alignment) {
            RoomForWords { self }.id(words)
                .transition(.blurReplace(.downUp))
        }
    }
}

private extension View {
    /// `AnyTransition.grow` for a button that keeps its place in the bar.
    func stands(_ shows: Bool) -> some View { scaleEffect(shows ? 1 : 0.8).opacity(shows ? 1 : 0) }

    /// A large button's shape. With the wrist down a solid white one is most of the display's light: an outline there, in
    /// the same place and size (Apple: dim large bright areas, keep the layout).
    func brightCapsule(_ fill: Color, dimmed: Bool) -> some View {
        background {
            Capsule().fill(dimmed ? .black : fill)
            Capsule().strokeBorder(.white.opacity(dimmed ? 0.6 : 0), lineWidth: 1.5)
        }
    }
}

private extension AnyTransition {
    /// The phone's `Theme.grow` (Sources/Moves.swift): fades in as it grows the last of its size.
    static func grow(_ anchor: UnitPoint = .center) -> AnyTransition {
        .scale(scale: 0.8, anchor: anchor).combined(with: .opacity)
    }
}

/// The phone's (Sources/Moves.swift): a point more room than the words asked for, or rounding cuts them short.
private struct RoomForWords: Layout {
    private func roomy(_ room: ProposedViewSize) -> ProposedViewSize {
        ProposedViewSize(width: room.width.map { $0 + 1 }, height: room.height.map { $0 + 1 })
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        subviews.first?.sizeThatFits(roomy(proposal)) ?? .zero
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: roomy(proposal))
    }
}

/// Watch motion: the curve, or none under Reduce Motion.
private func watchMotion(_ animation: Animation) -> Animation? {
    WKAccessibilityIsReduceMotionEnabled() ? nil : animation
}

/// Everything a page draws, kept so that a page on its way out still shows what it showed.
private struct Shown: Equatable {
    /// Which page.
    enum Place { case idle, day, cardio, both, one, held, rest, list }

    /// Counts the pages that have been shown.
    var id = 0
    let place: Place
    let state: WatchState
    let reachable: Bool
    let waiting: Int
    let logging: Bool
    let starting: Bool
    let picked: String?
    let dropping: Bool

    @MainActor init(_ link: PhoneLink) {
        state = link.state
        reachable = link.reachable
        waiting = link.waiting
        logging = link.logging
        starting = link.starting
        picked = link.picked
        dropping = link.dropping
        if !state.active {
            place = waiting == 0 && state.plan?.isFor(.now) == true ? .day : .idle
        } else if state.cardio {
            place = .cardio
        } else if link.picking {
            place = .list
        } else if state.resting {
            place = .rest
        } else if state.held {
            place = .held
        } else {
            place = state.layout == WatchLayout.both ? .both : .one
        }
    }

    var isSet: Bool { place == .both || place == .one }

    /// Undo is the iPhone's to do: not without it, nor for a set it has not got yet.
    var canUndo: Bool { place == .rest && reachable && waiting == 0 && state.undo != nil }

    /// The same goes for a drop.
    var canDrop: Bool { place == .rest && reachable && waiting == 0 && state.dropFrom != nil }

    /// A drop is being built: beside the clock is the way back out of it.
    var isDrop: Bool { isSet && state.drop != nil }

    /// Another day is another page: its lines are not the ones before with other words in them.
    func isSamePage(as other: Shown) -> Bool {
        place == other.place && (place != .day || (state.plan?.kind == other.state.plan?.kind
            && state.plan?.name == other.state.plan?.name && state.plan?.date == other.state.plan?.date))
    }
}

/// The pages of a change, one in the other's place: a fade at almost full size, the phone's `Theme.settle`. They used to
/// push each other aside at every set and every rest, like slides (Henry, 2026-12-30). The list is a step deeper: it
/// comes over the page from the right, which gives way by a third, the phone's `Theme.over` and `.under`. Pages do not
/// come and go by transitions: a screen's own ran together with the one around it, and the words inside a leaving page
/// were gone at once. Here nothing is taken away before it is out of sight. `at` runs through the pages: at 3 page 3 is in
/// place, at 3.5 page 4 is half way in.
private struct Pages: View, Animatable {
    struct Page: Identifiable {
        let id: Int
        /// The list, which lies over the page it was opened from.
        let isOver: Bool
        let view: AnyView
    }

    let pages: [Page]
    var at: CGFloat
    var animatableData: CGFloat {
        get { at }
        set { at = newValue }
    }

    var body: some View {
        let width = WKInterfaceDevice.current().screenBounds.width + 30
        ZStack {
            ForEach(pages) { page in
                let now = look(page)
                page.view
                    .scaleEffect(now.size, anchor: .top)
                    .opacity(now.seen)
                    .offset(x: width * now.aside)
                    .zIndex(page.isOver ? 1 : 0)
                    .allowsHitTesting(page.id == pages.last?.id)
                    .accessibilityHidden(page.id != pages.last?.id)
                    .transition(.identity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private struct Look {
        /// In widths of the display.
        var aside: CGFloat = 0
        var size: CGFloat = 1
        var seen: CGFloat = 1
    }

    private func look(_ page: Page) -> Look {
        let past = at - CGFloat(page.id)
        guard let other = pages.first(where: { $0.id == page.id + (past < 0 ? -1 : 1) }) else { return Look() }
        // How much of it is in place: 0 gone, 1 there.
        let there = max(0, 1 - abs(past))
        if page.isOver { return Look(aside: 1 - there) }
        if other.isOver { return Look(aside: -0.3 * (1 - there), seen: 0.4 + 0.6 * there) }
        // Half way each shows only faintly: with more of both, the one was read through the other.
        let x = min(1, max(0, (there - 0.35) / 0.62))
        return Look(size: 0.97 + 0.03 * there, seen: x * x * (3 - 2 * x))
    }
}

/// One page at a time: the day, the set to log, the rest countdown, or a message.
struct WatchRoot: View {
    @ObservedObject private var link = PhoneLink.shared
    /// Bumped when a rest runs out, so the screen flips to logging on time.
    @State private var restOver = 0
    /// The page on screen last, after those still leaving.
    @State private var trail: [Shown] = []
    /// Where the pages are (`Pages.at`).
    @State private var at: CGFloat = 0
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        let state = link.state
        let _ = restOver
        let live = Shown(link)
        let shown = pages(live)
        // For the top bar beside the clock (see the toolbar below).
        NavigationStack {
            Pages(pages: shown.indices.map { i in
                Pages.Page(id: shown[i].id, isOver: shown[i].place == .list, view: AnyView(page(shown[i])))
            }, at: at)
            // "Set 1 of 2" goes in the top bar, left of the clock, so the buttons keep that row (Henry, build 23: the
            // watch is too small to give a line to it). It stays there, empty, beside the other pages.
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    let set = shown.last { $0.isSet } ?? live
                    ZStack(alignment: .leading) {
                        SetTitle(state: set.state, reachable: set.reachable, waiting: set.waiting,
                                 page: set.id, shows: shown.last?.isSet == true && shown.last?.isDrop == false)
                        UndoButton(shows: shown.last?.canUndo == true) { link.send(.undo) }
                        DropButton(shows: shown.last?.canDrop == true, besideUndo: shown.last?.canUndo == true,
                                   dropping: link.dropping, action: link.dropSet)
                        ListTitle(day: "Drop \((shown.last { $0.isDrop } ?? live).state.drop ?? 1)", reachable: live.reachable,
                                  shows: shown.last?.isDrop == true) { link.send(.leaveDrop) }
                        ListTitle(day: state.day ?? "Workout", reachable: live.reachable, shows: shown.last?.place == .list,
                                  close: link.closeList)
                    }
                }
            }
        }
        .onChange(of: live, initial: true) { _, _ in turn(to: live) }
        // Labels follow the wearer's text size; the fixed-height rows still fit up to this size.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        // The wrist came up: the phone may have moved on while the watch slept.
        .onChange(of: scenePhase) { _, phase in if phase == .active { link.woke() } }
        .task(id: state.restEnd) {
            // The rest is over: tap the wrist and show the set.
            guard let end = state.restEnd, end.timeIntervalSinceNow > 0 else { return }
            try? await Task.sleep(for: .seconds(end.timeIntervalSinceNow))
            guard !Task.isCancelled else { return }
            // Only on time. With the wrist down watchOS can suspend the app, and this sleep then returns when the
            // wrist comes back up, long after the rest ended: a tap then would be late and for nothing (the iPhone's
            // notification is what reaches a lowered wrist, see PhoneLink).
            if Date().timeIntervalSince(end) < 3 { link.tapRestOver() }
            restOver += 1
        }
        .task(id: state.headsUp == true ? state.restEnd : nil) {
            // Its last ten seconds, on time or not at all, as above. A rest that begins with less has none.
            guard state.headsUp == true, let end = state.restEnd else { return }
            let start = end.addingTimeInterval(-Double(restHeadsUp))
            guard start.timeIntervalSinceNow > 0 else { return }
            try? await Task.sleep(for: .seconds(start.timeIntervalSinceNow))
            guard !Task.isCancelled, Date().timeIntervalSince(start) < 1.5 else { return }
            link.tapRestEnding()
        }
    }

    /// The pages to draw: the last one with what is true now, unless it is about to make way for another.
    private func pages(_ live: Shown) -> [Shown] {
        guard var last = trail.last else { return [live] }
        guard last.isSamePage(as: live) else { return trail }
        let id = last.id
        last = live
        last.id = id
        return trail.dropLast() + [last]
    }

    private func turn(to live: Shown) {
        var live = live
        guard let last = trail.last else { trail = [live]; return }
        if last.isSamePage(as: live) {
            live.id = last.id
            trail[trail.count - 1] = live
            return
        }
        live.id = last.id + 1
        trail.append(live)
        withAnimation(watchMotion(.smooth(duration: 0.35))) {
            at = CGFloat(live.id)
        } completion: {
            // Off the display by now, unless another page came meanwhile: that one's own end does it.
            if trail.last?.id == live.id { trail = Array(trail.suffix(1)) }
        }
    }

    @ViewBuilder
    private func page(_ shown: Shown) -> some View {
        let state = shown.state
        switch shown.place {
        case .idle:
            IdleScreen(reachable: shown.reachable, waiting: shown.waiting)
        case .day:
            if let plan = state.plan {
                DayScreen(plan: plan, reachable: shown.reachable, starting: shown.starting, send: link.send)
                    .ignoresSafeArea(.container, edges: [.top, .bottom])
            }
        case .cardio:
            MessageScreen(title: state.exercise, message: "Log cardio on your iPhone.")
        case .held:
            MessageScreen(title: shown.waiting == 1 ? "Set saved here" : "\(shown.waiting) sets saved here",
                          message: "What’s next shows up when your iPhone answers.")
        // Use the whole screen: the navigation container's top band is taller than the set count beside the clock
        // needs, and it keeps room at the bottom these pages don't need. Each starts just under the clock row itself
        // (`watchTopInset`).
        case .rest:
            RestScreen(state: state, end: state.restEnd ?? .now, reachable: shown.reachable, waiting: shown.waiting, open: link.openList, send: link.send)
                .padding(.top, watchTopInset)
                .ignoresSafeArea(.container, edges: [.top, .bottom])
        case .both:
            BothScreen(state: state, logging: shown.logging, open: link.openList, send: link.send)
                .ignoresSafeArea(.container, edges: [.top, .bottom])
        case .one:
            OneScreen(state: state, logging: shown.logging, open: link.openList, send: link.send)
                .ignoresSafeArea(.container, edges: [.top, .bottom])
        case .list:
            ListScreen(state: state, picked: shown.picked, dropping: shown.dropping, pick: link.pick, drop: link.dropSet)
                .padding(.top, watchTopInset)
                // Solid: it slides over the page it was opened from.
                .background(.black)
                .ignoresSafeArea(.container, edges: [.top, .bottom])
        }
    }
}

// MARK: Rest

private struct RestScreen: View {
    let state: WatchState
    let end: Date
    let reachable: Bool
    let waiting: Int
    let open: () -> Void
    let send: (WatchCommand) -> Void
    /// The wrist is down.
    @Environment(\.isLuminanceReduced) private var dimmed

    /// Out of reach, +15 and Skip can't get to the phone: say so, as the logging screens do. After a set the phone has
    /// not confirmed they work here.
    private var warning: String? {
        waiting > 0 ? waitingText(waiting) : reachable ? nil : "No iPhone"
    }

    /// "205 × 5" and "Set 3", what the rest is for. Nil while the phone has not said what comes next.
    private var next: (set: String?, place: String)? {
        if state.held { return nil }
        if state.upNext != nil { return (nil, "Next up") }
        return (state.shortSet, state.warmup.map { "Warm-up \($0)" } ?? "Set \(state.setNumber)")
    }

    var body: some View {
        VStack(spacing: 6) {
            Group {
                if let warning {
                    Text(warning)
                        .contentTransition(.digits(warning))
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(timerOrange)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .frame(maxWidth: .infinity)
                } else {
                    NameButton(name: state.upNext ?? state.exercise, largest: 17, centered: true, opens: state.opensList, open: open)
                }
            }
            .frame(height: 20)
            .rolls(warning == nil)
            .animation(watchMotion(.snappy(duration: 0.25)), value: warning)
            TimelineView(.periodic(from: .now, by: 0.5)) { context in
                let left = max(0, end.timeIntervalSince(context.date))
                let fraction = state.restTotal > 0 ? left / state.restTotal : 0
                // The last ten seconds: larger, alone, in a thicker ring.
                let closing = !dimmed && Int(left.rounded(.up)) <= restHeadsUp
                // With the wrist down watchOS draws this once a minute, so a time worked out here stood still. The system
                // counts its own timer text on, and the ring is whole and dim: part of one would be up to a minute old.
                let slow = dimmed && context.cadence == .minutes
                GeometryReader { room in
                    // The ring is as big as the space allows and the time is sized from it, so the digits always sit
                    // inside the ring (at a fixed 40 pt they ran over its stroke on every watch).
                    let usual: CGFloat = 7
                    let diameter = max(40, min(room.size.width, room.size.height) - usual)
                    // It grows inward: outward there is no room.
                    let width: CGFloat = closing ? 11 : usual
                    ZStack {
                        Group {
                            Circle().stroke(buttonGray, lineWidth: width)
                            Circle()
                                .trim(from: 0, to: slow ? 1 : fraction)
                                .stroke(timerOrange.opacity(dimmed ? 0.45 : 1), style: StrokeStyle(lineWidth: width, lineCap: .round))
                                .rotationEffect(.degrees(-90))
                                .animation(.linear(duration: 0.5), value: fraction)
                        }
                        .padding((width - usual) / 2)
                        .animation(watchMotion(.snappy(duration: 0.35)), value: closing)
                        // The 40 mm watch's ring has room for the time and the set, not for which set it is.
                        let roomy = diameter >= 84
                        // Its font grows for the last seconds, in the same place: scaled, the gaps between the digits kept
                        // those of the other size.
                        let small: CGFloat = next == nil ? 0.32 : 0.28, large: CGFloat = 0.4
                        VStack(spacing: 0) {
                            (dimmed ? Text(timerInterval: min(end, end.addingTimeInterval(-state.restTotal))...end, countsDown: true)
                                : Text(closing ? "\(Int(left.rounded(.up)))" : clock(left)))
                                .multilineTextAlignment(.center)
                                .font(.system(size: diameter * (closing ? large : small), weight: .heavy, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(.white)
                                .contentTransition(.digits("\(Int(left.rounded(.up)))"))
                                // As long as the ring takes to thicken, so they arrive together.
                                .animation(watchMotion(.snappy(duration: closing ? 0.35 : 0.2)), value: clock(left))
                                .minimumScaleFactor(0.5)
                                .lineLimit(1)
                                .frame(width: diameter * 0.74)
                                // As tall as it is written, or the lower room under it would shrink it.
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(height: diameter * small * 1.2)
                                .animation(watchMotion(.snappy(duration: 0.35)), value: closing)
                            if let next {
                                if let set = next.set {
                                    Text(set)
                                        .font(.system(size: diameter * 0.16, weight: .bold, design: .rounded))
                                        .monospacedDigit()
                                        .foregroundStyle(.white)
                                        .contentTransition(.digits(set))
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.6)
                                        .transition(.grow())
                                }
                                if roomy || next.set == nil {
                                    Text(next.place)
                                        .font(.system(size: max(11, diameter * 0.115), weight: .semibold, design: .rounded))
                                        .foregroundStyle(midInk)
                                        .contentTransition(.digits(next.place))
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.7)
                                        .frame(width: diameter * 0.62)
                                        .transition(.grow())
                                }
                            }
                        }
                        .animation(watchMotion(.snappy(duration: 0.25)), value: "\(next?.set ?? "")\(next?.place ?? "")")
                        // The chord of the ring at the digits' height, less the stroke and a little air.
                        .frame(width: diameter * 0.74)
                    }
                    .frame(width: diameter, height: diameter)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .accessibilityElement()
                .accessibilityLabel("Rest, \(Int(left.rounded(.up))) seconds left" + (next.map { ". Then \($0.place)\($0.set.map { ", " + $0 } ?? "")" } ?? ""))
            }
            HStack(spacing: 8) {
                BigButton(label: "+15", height: 48) { send(.addRest) }
                    .accessibilityLabel("Add 15 seconds")
                BigButton(label: "Skip", height: 48) { send(.skipRest) }
                    .accessibilityLabel("Skip rest")
            }
            // In from the sides as far as the display's round corners ask, as Log set does.
            .padding(.horizontal, max(0, (cornerClearance(height: 48, bottom: watchBottomGap) - 4).rounded(.up)))
        }
        .padding(.horizontal, 4)
        // Down to where Log set stands: the ring gets the room under the buttons.
        .padding(.bottom, watchBottomGap)
        .ignoresSafeArea(.container, edges: .bottom)
    }

    private func clock(_ seconds: TimeInterval) -> String {
        let s = Int(seconds.rounded(.up))
        return "\(s / 60):" + String(format: "%02d", s % 60)
    }
}

// MARK: Another exercise

/// Today's lifts, each with what is left of it. A tap goes to it, on the iPhone too; the one on screen before goes back.
private struct ListScreen: View {
    let state: WatchState
    /// Tapped, and not answered by the phone yet.
    let picked: String?
    let dropping: Bool
    let pick: (String) -> Void
    let drop: () -> Void

    var body: some View {
        ScrollViewReader { reader in
            ScrollView {
                VStack(spacing: 6) {
                    ForEach(state.exercises ?? [], id: \.name) { exercise in
                        row(exercise)
                        // Under the one it opens on, so it is in view: with no rest there is no other way to it.
                        if exercise.name == state.exercise, state.dropFrom != nil { dropRow }
                    }
                }
                .padding(.horizontal, 2)
                // The last one comes up clear of the display's round corners.
                .padding(.bottom, max(8, (watchCorner * 0.4).rounded()))
            }
            // Still off the display here: a long workout opens with the exercise it is on in view.
            .onAppear { reader.scrollTo(state.exercise, anchor: .center) }
        }
    }

    private var dropRow: some View {
        Button {
            WKInterfaceDevice.current().play(.click)
            drop()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "arrow.down").font(.system(size: 15, weight: .bold))
                Text("Drop set").font(.system(size: 17, weight: .bold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .background(Color(white: 0.22), in: Capsule())
            .contentShape(Capsule())
            .opacity(dropping ? 0.6 : 1)
            .animation(watchMotion(.snappy(duration: 0.15)), value: dropping)
        }
        .buttonStyle(WatchPress())
        .accessibilityHint("Less weight right away, logged with the last set")
    }

    private func row(_ exercise: WatchExercise) -> some View {
        Button { pick(exercise.name) } label: {
            VStack(alignment: .leading, spacing: 0) {
                Text(exercise.name)
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .minimumScaleFactor(0.6)
                    .multilineTextAlignment(.leading)
                Text(exercise.note)
                    .font(.footnote.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(midInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, minHeight: 50, alignment: .leading)
            .background(exercise.over ? Color(white: 0.11) : Color(white: 0.22),
                        in: RoundedRectangle(cornerRadius: 17, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 17, style: .continuous))
            // Waits for the phone, as Log set and Start do.
            .opacity(picked == exercise.name ? 0.6 : 1)
            .animation(watchMotion(.snappy(duration: 0.15)), value: picked)
        }
        .buttonStyle(WatchPress())
        .id(exercise.name)
        .accessibilityLabel("\(exercise.name), \(exercise.note)")
        .accessibilityAddTraits(exercise.name == state.exercise ? .isSelected : [])
    }
}

/// The exercise's name on a set or a rest: a tap opens the list of today's.
private struct NameButton: View {
    let name: String
    let largest: CGFloat
    var centered = false
    /// There is another exercise to go to.
    let opens: Bool
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            ExerciseName(name: name, largest: largest, centered: centered)
                // The line is low: a tap counts up to the clock and down to the buttons, which lie over it.
                .padding(.vertical, 12)
                .contentShape(Rectangle())
        }
        .buttonStyle(WatchPress())
        .padding(.vertical, -12)
        .disabled(!opens)
        .accessibilityHint(opens ? "Opens today’s exercises" : "")
    }
}

// MARK: Log the set: both at once

/// Weight and reps rows, each with its own round − and +.
private struct BothScreen: View {
    let state: WatchState
    let logging: Bool
    let open: () -> Void
    let send: (WatchCommand) -> Void
    /// Turning the crown moves the weight one step per notch.
    @State private var crown = 0.0

    var body: some View {
        GeometryReader { geo in
            // Two rows of round buttons and Log set share the whole height (the title sits beside the clock). On a
            // 46 mm watch the buttons come out about 54 pt, on 41 mm about 46. The 40 mm watch has no room for
            // Apple's 44 everywhere: its rows share what there is (about 41 each), so Log set never runs off the
            // bottom of the screen.
            let small = geo.size.height < 172
            let spacing: CGFloat = small ? 6 : 8
            let nameHeight: CGFloat = small ? 20 : 24
            let rest = geo.size.height - nameHeight - spacing * 3
            let logHeight = max(min(44, (rest / 3).rounded(.down)), min(54, geo.size.height * 0.24))
            let row = max(30, min(56, (rest - logHeight) / 2))
            VStack(spacing: spacing) {
                NameButton(name: state.exercise, largest: small ? 17 : 20, opens: state.opensList, open: open)
                    .frame(height: nameHeight)
                stepperRow(value: state.weight, unit: state.unit.isEmpty ? nil : state.unit, size: row,
                           what: "weight", down: .weightDown, up: .weightUp)
                stepperRow(value: state.failure ? "F" : state.reps, unit: state.repsUnit,
                           size: row, what: state.timeUnit == nil ? "reps" : "time", down: .repsDown, up: .repsUp)
                LogButton(state: state, logging: logging, height: logHeight, width: geo.size.width, send: send)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.horizontal, 2)
        .padding(.top, watchTopInset)
        .padding(.bottom, watchBottomGap)
        .focusable()
        .digitalCrownRotation($crown, from: -1000, through: 1000, by: 1, sensitivity: .low,
                              isContinuous: true, isHapticFeedbackEnabled: true)
        .onChange(of: crown) { old, new in
            let steps = Int(new.rounded()) - Int(old.rounded())
            guard steps != 0 else { return }
            for _ in 0..<abs(steps) { send(steps > 0 ? .weightUp : .weightDown) }
        }
    }

    private func stepperRow(value: String, unit: String?, size: CGFloat, what: String,
                            down: WatchCommand, up: WatchCommand) -> some View {
        HStack(spacing: 4) {
            RoundButton(symbol: "minus", size: size) { send(down) }
                .accessibilityLabel(what == "reps" ? "Fewer reps" : "Less \(what)")
            VStack(spacing: 0) {
                Text(value)
                    // With a unit under it, the number leaves that line its height: the row never grows past `size`.
                    .font(.system(size: unit == nil ? size * 0.62 : min(size * 0.62, size - 17), weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .contentTransition(.digits(value))
                    .animation(watchMotion(.snappy(duration: 0.2)), value: value)
                if let unit {
                    Text(unit)
                        .contentTransition(.numericText())
                        .animation(watchMotion(.snappy(duration: 0.2)), value: unit)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(midInk)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
            }
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .combine)
            RoundButton(symbol: "plus", size: size) { send(up) }
                .accessibilityLabel("More \(what)")
        }
        .frame(height: size)
    }
}

// MARK: Log the set: one at a time

/// The default. Tap weight or reps at the top; the big number and the two wide buttons change that one. The crown
/// changes it too.
private struct OneScreen: View {
    let state: WatchState
    let logging: Bool
    let open: () -> Void
    let send: (WatchCommand) -> Void
    @State private var editingReps = false
    @State private var crown = 0.0

    var body: some View {
        GeometryReader { geo in
            // Big and roomy (Henry, build 23): three rows, every control at least Apple's 44 pt, 7 pt between them.
            // The weight and reps switch is also the read-out (the separate big number repeated it), so it gets
            // the height that is left and its numbers grow with it. The 40 mm watch has no room for three rows of
            // 44: there they share what there is (about 42 each), so Log set never runs off the bottom.
            let small = geo.size.height < 172
            let nameHeight: CGFloat = small ? 20 : 24
            let spacing: CGFloat = small ? 5 : 7
            let rows = geo.size.height - nameHeight - spacing * 3
            let least = min(44, (rows / 3).rounded(.down))
            let logHeight = max(least, min(52, geo.size.height * 0.23))
            let buttons = max(least, min(54, geo.size.height * 0.24))
            let switchHeight = max(least, rows - logHeight - buttons)
            VStack(spacing: spacing) {
                NameButton(name: state.exercise, largest: small ? 17 : 20, opens: state.opensList, open: open)
                    .frame(height: nameHeight)
                HStack(spacing: 0) {
                    choice(state.weight, unit: state.unit.isEmpty ? nil : state.unit, on: !editingReps,
                           size: switchHeight) { editingReps = false }
                    choice(state.failure ? "F" : state.reps, unit: state.repsUnit,
                           on: editingReps, size: switchHeight) { editingReps = true }
                }
                .padding(3)
                .frame(height: switchHeight)
                .background(Color(white: 0.12), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .accessibilityElement(children: .contain)
                HStack(spacing: 6) {
                    WideButton(symbol: "minus", height: buttons) { send(editingReps ? .repsDown : .weightDown) }
                        .accessibilityLabel(editingReps ? (state.timeUnit == nil ? "Fewer reps" : "Less time") : "Less weight")
                    WideButton(symbol: "plus", height: buttons) { send(editingReps ? .repsUp : .weightUp) }
                        .accessibilityLabel(editingReps ? (state.timeUnit == nil ? "More reps" : "More time") : "More weight")
                }
                LogButton(state: state, logging: logging, height: logHeight, width: geo.size.width, send: send)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.horizontal, 2)
        .padding(.top, watchTopInset)
        .padding(.bottom, watchBottomGap)
        .focusable()
        .digitalCrownRotation($crown, from: -1000, through: 1000, by: 1, sensitivity: .low,
                              isContinuous: true, isHapticFeedbackEnabled: true)
        .onChange(of: crown) { old, new in
            let steps = Int(new.rounded()) - Int(old.rounded())
            guard steps != 0 else { return }
            let up: WatchCommand = editingReps ? .repsUp : .weightUp
            let down: WatchCommand = editingReps ? .repsDown : .weightDown
            for _ in 0..<abs(steps) { send(steps > 0 ? up : down) }
        }
        // A new set starts on the weight again.
        .onChange(of: state.token) { _, _ in
            withAnimation(watchMotion(.snappy(duration: 0.2))) { editingReps = false }
        }
    }

    private func choice(_ value: String, unit: String?, on: Bool, size: CGFloat,
                        action: @escaping () -> Void) -> some View {
        Button {
            WKInterfaceDevice.current().play(.click)
            withAnimation(watchMotion(.snappy(duration: 0.2))) { action() }
        } label: {
            // On a short switch (40 mm) the number and its unit close up, so both stay inside the pill.
            VStack(spacing: size < 50 ? -3 : 0) {
                Text(value)
                    .font(.system(size: min(46, size * 0.5), weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .contentTransition(.digits(value))
                    .animation(watchMotion(.snappy(duration: 0.2)), value: value)
                if let unit {
                    Text(unit)
                        .contentTransition(.numericText())
                        .animation(watchMotion(.snappy(duration: 0.2)), value: unit)
                        .font(.footnote.weight(.bold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            }
            // Clear of the outline: "112.5" and "lb each" stood against it.
            .padding(.horizontal, 7)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                if on {
                    RoundedRectangle(cornerRadius: 19, style: .continuous).fill(Color(white: 0.3))
                        .overlay { RoundedRectangle(cornerRadius: 19, style: .continuous).strokeBorder(timerOrange, lineWidth: 2) }
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 19, style: .continuous))
        }
        .buttonStyle(WatchPress())
        .accessibilityLabel(unit.map { "\(value) \($0)" } ?? value)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// The exercise across the whole width under the top bar. A long name shrinks to fit, never "..." (Henry's
/// no-dots rule).
private struct ExerciseName: View {
    let name: String
    /// The size a short name gets; 17 on the smallest watch, where the row is lower.
    var largest: CGFloat = 20
    var centered = false

    var body: some View {
        ViewThatFits(in: .horizontal) {
            ForEach(([20, 18, 17, 16, 14, 12, 11, 10] as [CGFloat]).filter { $0 <= largest }, id: \.self) { size in
                Text(name)
                    .font(.system(size: size, weight: .bold, design: .rounded))
                    .lineLimit(1)
                    .fixedSize()
            }
        }
        // The next exercise's name takes the place of the last one.
        .rolls(name)
        .animation(watchMotion(.snappy(duration: 0.25)), value: name)
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: centered ? .center : .leading)
        .padding(.horizontal, 4)
        .accessibilityAddTraits(.isHeader)
    }
}

/// Sets kept on the watch until the iPhone has them.
private func waitingText(_ count: Int) -> String { count == 1 ? "1 set to send" : "\(count) sets to send" }

/// "Set 3 of 4" beside the clock, "Warm-up 2" while the phone is on warm-ups, or the warning when the phone can't be reached.
private struct SetTitle: View {
    let state: WatchState
    let reachable: Bool
    let waiting: Int
    /// The page these words belong to.
    let page: Int
    /// False beside a page that is no set: the words blur away where they stand, and come back with the next set.
    let shows: Bool

    var body: some View {
        // Beside the clock: just the set count, so the time keeps its place. The exercise name runs full width
        // under the bar (`ExerciseName`).
        Text(waiting > 0 ? waitingText(waiting) : reachable ? set : "No iPhone")
        .contentTransition(.digits(waiting > 0 ? "\(waiting)" : set))
        // Sets to send, the set and no iPhone take each other's place; within one only the number changes.
        .rolls(waiting > 0 ? 0 : reachable ? 1 : 2)
        .font(.headline.weight(.bold))
        .fontDesign(.rounded)
        .foregroundStyle(reachable && waiting == 0 ? .white : timerOrange)
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        // Up to the clock: any wider and watchOS hides the time (about 110 pt on 46 mm).
        .frame(maxWidth: WKInterfaceDevice.current().screenBounds.width - 98, alignment: .leading)
        .animation(watchMotion(.snappy(duration: 0.25)), value: set)
        .animation(watchMotion(.snappy(duration: 0.25)), value: reachable)
        .animation(watchMotion(.snappy(duration: 0.25)), value: waiting)
        // Another page has its own words, whole from the start: they change only when the set does on the same page.
        .id(page)
        .transition(.identity)
        .blur(radius: shows ? 0 : 6)
        .opacity(shows ? 1 : 0)
        .animation(watchMotion(.smooth(duration: 0.35)), value: shows)
        .accessibilityHidden(!shows)
        // Level with the time: the bar centres its items a little below the clock.
        .offset(y: -9)
        .accessibilityElement(children: .combine)
    }

    private var set: String {
        if let warmup = state.warmup { return "Warm-up \(warmup)" }
        // An extra set past the plan is just "Set 5", never "Set 5 of 4".
        return state.targetSets >= state.setNumber ? "Set \(state.setNumber) of \(state.targetSets)" : "Set \(state.setNumber)"
    }
}

/// Beside the clock during a rest: takes back the set just logged. It grows the last of its size in the place the set
/// count leaves, and gives it back the same way.
private struct UndoButton: View {
    let shows: Bool
    let action: () -> Void

    private static let size: CGFloat = 30

    var body: some View {
        RoundButton(symbol: "arrow.uturn.backward", size: Self.size, reach: 7, action: action)
            .accessibilityLabel("Undo last set")
            .stands(shows)
            .animation(watchMotion(.smooth(duration: 0.35)), value: shows)
            .allowsHitTesting(shows)
            .accessibilityHidden(!shows)
            // Level with the time, as the set count is.
            .offset(y: -9)
    }
}

/// Beside Undo during a rest, as on the phone: less weight right away, logged with the set just done. Its arrow alone where the
/// clock leaves no room for the word.
private struct DropButton: View {
    let shows: Bool
    let besideUndo: Bool
    let dropping: Bool
    let action: () -> Void

    private static let size: CGFloat = 30
    private static let past: CGFloat = 36
    /// Up to the clock, as `SetTitle`.
    private static let room = WKInterfaceDevice.current().screenBounds.width - 98

    var body: some View {
        Button {
            WKInterfaceDevice.current().play(.click)
            action()
        } label: {
            ViewThatFits(in: .horizontal) {
                Text("Drop").font(.system(size: 14, weight: .bold, design: .rounded)).fixedSize()
                    .padding(.horizontal, 9)
                    .frame(height: Self.size)
                    .background(buttonGray, in: Capsule())
                Image(systemName: "arrow.down").font(.system(size: 13, weight: .bold))
                    .frame(width: 28, height: 28)
                    .background(buttonGray, in: Circle())
            }
            .foregroundStyle(.white)
            .padding(.vertical, 7)
            .contentShape(Rectangle())
        }
        .buttonStyle(WatchPress())
        .padding(.vertical, -7)
        .opacity(dropping ? 0.6 : 1)
        .accessibilityLabel("Drop set")
        .accessibilityHint("Less weight right away, logged with the last set")
        .frame(width: Self.room - Self.past, alignment: .leading)
        .stands(shows)
        // Out of sight it waits beside Undo, so it never crosses Undo's place on the way.
        .offset(x: shows && !besideUndo ? 0 : Self.past)
        .animation(watchMotion(.smooth(duration: 0.35)), value: shows)
        .allowsHitTesting(shows)
        .accessibilityHidden(!shows)
        // Level with the time, as Undo is.
        .offset(y: -9)
    }
}

/// Beside the clock over the list: the workout's name, which goes back.
private struct ListTitle: View {
    let day: String
    let reachable: Bool
    let shows: Bool
    let close: () -> Void

    var body: some View {
        ZStack(alignment: .leading) {
            if shows {
                Button(action: close) {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.backward").font(.footnote.weight(.heavy))
                        Text(reachable ? day : "No iPhone")
                            .font(.headline.weight(.bold))
                            .fontDesign(.rounded)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                            .rolls(reachable)
                            .animation(watchMotion(.snappy(duration: 0.25)), value: reachable)
                    }
                    .foregroundStyle(reachable ? .white : timerOrange)
                    .frame(height: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(WatchPress())
                .accessibilityLabel("Back, \(day)")
                .transition(.blurReplace(.downUp))
            }
        }
        // Up to the clock, as `SetTitle`.
        .frame(width: WKInterfaceDevice.current().screenBounds.width - 98, height: 44, alignment: .leading)
        .animation(watchMotion(.smooth(duration: 0.35)), value: shows)
        // It takes no more room in the bar than the words did.
        .padding(.vertical, -10)
        // Level with the time, as the set count is.
        .offset(y: -9)
        .allowsHitTesting(shows)
    }
}

/// White, full width. "Add weight" in gray when the exercise needs a weight first.
private struct LogButton: View {
    let state: WatchState
    /// The last tap has not been answered by the phone yet.
    let logging: Bool
    let height: CGFloat
    /// The width it is given, for how far that already is from the display's sides.
    let width: CGFloat
    let send: (WatchCommand) -> Void
    /// The wrist is down.
    @Environment(\.isLuminanceReduced) private var dimmed

    /// What is still missing at each side for the round ends to clear the display's corners.
    private var inset: CGFloat {
        let edge = (WKInterfaceDevice.current().screenBounds.width - width) / 2
        return max(0, (cornerClearance(height: height, bottom: watchBottomGap) - edge).rounded(.up))
    }

    var body: some View {
        Button {
            // A click for the tap; the success or failure tap comes with the phone's answer (PhoneLink).
            WKInterfaceDevice.current().play(.click)
            send(.log)
        } label: {
            Text(state.needsWeight ? "Add weight" : state.drop != nil ? "Log drop" : state.warmup == nil ? "Log set" : "Log warm-up")
                .font(.title2.weight(.heavy))
                .fontDesign(.rounded)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                // Clear of the round ends: "Add weight" touched both on the 40 mm watch.
                .padding(.horizontal, height * 0.32)
                .foregroundStyle(state.needsWeight ? midInk : dimmed ? .white : Color.black)
                .frame(maxWidth: .infinity)
                .frame(height: height)
                .waits(logging, ink: dimmed ? .white : .black)
                .brightCapsule(state.needsWeight ? buttonGray : .white, dimmed: dimmed && !state.needsWeight)
                .contentShape(Capsule())
                .contentTransition(.numericText())
                .animation(watchMotion(.snappy(duration: 0.25)), value: state.needsWeight)
                .animation(watchMotion(.snappy(duration: 0.25)), value: state.warmup == nil)
                .animation(watchMotion(.snappy(duration: 0.25)), value: state.drop == nil)
                .opacity(logging ? 0.6 : 1)
                .animation(watchMotion(.snappy(duration: 0.15)), value: logging)
        }
        .buttonStyle(WatchPress())
        .disabled(state.needsWeight || logging)
        .padding(.horizontal, inset)
    }
}

/// A button's word gives way to the system's spinner once the iPhone has been asked for a second: dimmed alone, a button
/// looked broken while the iPhone opened Dossier.
private struct Waits: ViewModifier {
    let on: Bool
    let ink: Color
    @State private var long = false

    func body(content: Content) -> some View {
        content
            .opacity(long ? 0 : 1)
            .overlay {
                if long { ProgressView().tint(ink).frame(width: 28, height: 28).transition(.grow()) }
            }
            .animation(watchMotion(.snappy(duration: 0.25)), value: long)
            .task(id: on) {
                long = false
                guard on else { return }
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
                long = true
            }
    }
}

private extension View {
    func waits(_ on: Bool, ink: Color) -> some View { modifier(Waits(on: on, ink: ink)) }
}

private struct WideButton: View {
    let symbol: String
    let height: CGFloat
    let action: () -> Void

    var body: some View {
        Button {
            WKInterfaceDevice.current().play(.click)
            action()
        } label: {
            Image(systemName: symbol)
                .font(.system(size: height * 0.42, weight: .bold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .frame(height: height)
                .background(buttonGray, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(WatchPress())
    }
}

// MARK: Pieces

private struct RoundButton: View {
    let symbol: String
    let size: CGFloat
    /// How far around it a tap still counts.
    var reach: CGFloat = 0
    let action: () -> Void

    var body: some View {
        Button {
            WKInterfaceDevice.current().play(.click)
            action()
        } label: {
            Image(systemName: symbol)
                .font(.system(size: size * 0.42, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: size, height: size)
                .background(buttonGray, in: Circle())
                .padding(reach)
                .contentShape(Circle())
        }
        .buttonStyle(WatchPress())
        .padding(-reach)
    }
}

private struct BigButton: View {
    let label: String
    let height: CGFloat
    let action: () -> Void

    var body: some View {
        Button {
            WKInterfaceDevice.current().play(.click)
            action()
        } label: {
            Text(label)
                .font(.title3.bold())
                .fontDesign(.rounded)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.horizontal, height * 0.25)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .frame(height: height)
                .background(buttonGray, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(WatchPress())
    }
}

/// No workout open: what the day holds, and Start when that is a workout.
private struct DayScreen: View {
    let plan: WatchPlan
    let reachable: Bool
    let starting: Bool
    let send: (WatchCommand) -> Void

    var body: some View {
        GeometryReader { geo in
            let small = geo.size.width < 175
            VStack(alignment: .leading, spacing: 0) {
                Spacer(minLength: 0)
                Text(title)
                    .font(.system(size: small ? 30 : 36, weight: .heavy, design: .rounded))
                    .lineLimit(2)
                    .minimumScaleFactor(0.6)
                    .rolls(title)
                    // Each line of words is one piece that moves with the room it has, or what comes in stands apart.
                    .geometryGroup()
                if let under {
                    HStack(spacing: 4) {
                        if plan.kind == .done { Image(systemName: "checkmark.circle.fill").foregroundStyle(timerOrange) }
                        Text(under)
                    }
                    .font(small ? .footnote.weight(.medium) : .body.weight(.medium))
                    .foregroundStyle(plan.kind == .workout && !reachable ? timerOrange : midInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .rolls(under)
                    .geometryGroup()
                    .transition(.grow(.topLeading))
                }
                if let more {
                    VStack(alignment: .leading, spacing: 0) {
                        if let top = more.top {
                            Text(top)
                                .font(small ? .footnote : .body)
                                .fontWeight(plan.kind == .workout ? .semibold : .regular)
                                .foregroundStyle(plan.kind == .workout ? Color.white : midInk)
                        }
                        if let bottom = more.bottom {
                            Text(bottom)
                                .font(plan.kind != .workout ? .title3.weight(.bold) : small ? .footnote.monospacedDigit() : .body.monospacedDigit())
                                .foregroundStyle(plan.kind == .workout ? midInk : Color.white)
                        }
                    }
                    .lineLimit(plan.kind == .workout ? 1 : 2)
                    .minimumScaleFactor(0.65)
                    .rolls("\(more.top ?? "")|\(more.bottom ?? "")")
                    .geometryGroup()
                    .padding(.top, plan.kind == .rest ? 0 : small ? 4 : 8)
                    .transition(.grow(.topLeading))
                }
                Spacer(minLength: 0)
                if plan.kind == .workout {
                    StartButton(ready: reachable, starting: starting,
                                height: min(56, max(44, geo.size.height * 0.24)), width: geo.size.width, send: send)
                        // A long workout name takes two lines, and the first set under it stood almost on Start.
                        .padding(.top, 11)
                        // Past the room under it too, or a strip of it was left when it was taken away.
                        .transition(.move(edge: .bottom).combined(with: .offset(y: watchBottomGap + 10)))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .animation(watchMotion(.snappy(duration: 0.25)), value: reachable)
            .animation(watchMotion(.snappy(duration: 0.25)), value: plan)
        }
        .padding(.horizontal, 6)
        .padding(.top, watchTopInset)
        .padding(.bottom, watchBottomGap)
        .background(.black)
    }

    private var title: String { plan.kind == .rest ? plan.restTitle : plan.name }

    /// Right under the name.
    private var under: String? {
        switch plan.kind {
        case .workout:
            if !reachable { return "iPhone not in reach" }
            return plan.exercises == 0 ? nil : plan.exercises == 1 ? "1 exercise" : "\(plan.exercises) exercises"
        case .done: return "Completed"
        case .rest: return plan.tomorrow == nil ? nil : "Tomorrow"
        case .activity: return "Log it on your iPhone."
        }
    }

    /// The first exercise and its first set; tomorrow on a rest day and once today is done.
    private var more: (top: String?, bottom: String?)? {
        switch plan.kind {
        case .workout:
            guard let first = plan.first else { return nil }
            return (top: first, bottom: plan.firstSet)
        case .activity: return nil
        case .rest: return plan.tomorrow.map { (top: nil, bottom: $0) }
        case .done:
            guard let tomorrow = plan.tomorrow else { return nil }
            return (top: "Tomorrow", bottom: tomorrow)
        }
    }
}

/// White and full width, as Log set is. Gray while the iPhone is out of reach: it starts the workout.
private struct StartButton: View {
    let ready: Bool
    let starting: Bool
    let height: CGFloat
    let width: CGFloat
    let send: (WatchCommand) -> Void
    /// The wrist is down.
    @Environment(\.isLuminanceReduced) private var dimmed

    private var inset: CGFloat {
        let edge = (WKInterfaceDevice.current().screenBounds.width - width) / 2
        return max(0, (cornerClearance(height: height, bottom: watchBottomGap) - edge).rounded(.up))
    }

    var body: some View {
        Button {
            WKInterfaceDevice.current().play(.click)
            send(.start)
        } label: {
            Text("Start")
                .font(.title2.weight(.heavy))
                .fontDesign(.rounded)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.horizontal, height * 0.32)
                .foregroundStyle(ready ? dimmed ? .white : Color.black : midInk)
                .frame(maxWidth: .infinity)
                .frame(height: height)
                .waits(starting, ink: dimmed ? .white : .black)
                .brightCapsule(ready ? Color.white : buttonGray, dimmed: dimmed && ready)
                .contentShape(Capsule())
                .opacity(starting ? 0.6 : 1)
                .animation(watchMotion(.snappy(duration: 0.15)), value: starting)
        }
        .buttonStyle(WatchPress())
        .disabled(!ready || starting)
        .padding(.horizontal, inset)
        .accessibilityLabel("Start workout")
    }
}

private struct IdleScreen: View {
    let reachable: Bool
    let waiting: Int

    var body: some View {
        MessageScreen(title: waiting == 0 ? "Dossier" : waitingText(waiting),
                      message: waiting > 0 ? "Saved on your Watch until your iPhone has \(waiting == 1 ? "it" : "them")."
                          : reachable ? "Start a workout on your iPhone. The rest timer and your sets show up here."
                                         : "Open Dossier on your iPhone to connect.")
    }
}

private struct MessageScreen: View {
    let title: String
    let message: String

    /// The last two words stay on one line: "it." stood on a line of its own.
    private var together: String {
        guard let space = message.lastIndex(of: " ") else { return message }
        return message.replacingCharacters(in: space...space, with: "\u{00A0}")
    }

    var body: some View {
        VStack(spacing: 8) {
            Text(title)
                .rolls(title, alignment: .center)
                .animation(watchMotion(.snappy(duration: 0.25)), value: title)
                .font(.title3.weight(.heavy))
                .fontDesign(.rounded)
                .lineLimit(2)
                .multilineTextAlignment(.center)
            Text(together)
                .rolls(message, alignment: .center)
                .animation(watchMotion(.snappy(duration: 0.25)), value: message)
                .font(.body)
                .multilineTextAlignment(.center)
                .foregroundStyle(midInk)
        }
        .padding(.horizontal, 6)
    }
}
