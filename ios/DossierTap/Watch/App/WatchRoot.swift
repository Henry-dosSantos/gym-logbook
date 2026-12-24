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

/// Every watch button dips a little while pressed, like the phone's .press style.
private struct WatchPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .opacity(configuration.isPressed ? 0.8 : 1)
            .animation(watchMotion(.snappy(duration: 0.15)), value: configuration.isPressed)
    }
}

private extension View {
    /// Words that change in place: the old ones roll up and out as the new ones come up from under them. The phone's
    /// `rolls` (Sources/Moves.swift): nothing fades on the watch either.
    func rolls<Words: Hashable>(_ words: Words, alignment: Alignment = .leading) -> some View {
        ZStack(alignment: alignment) {
            RoomForWords { self }.id(words)
                .transition(.asymmetric(insertion: .move(edge: .bottom), removal: .move(edge: .top)))
        }
        .clipped()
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

/// One of three screens: nothing open on the phone, the rest countdown, or the set to log.
struct WatchRoot: View {
    @ObservedObject private var link = PhoneLink.shared
    /// Bumped when a rest runs out, so the screen flips to logging on time.
    @State private var restOver = 0
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        let state = link.state
        let showsDay = !state.active && link.waiting == 0 && state.plan?.isFor(.now) == true
        // For the top bar beside the clock (see the toolbar below).
        NavigationStack {
        ZStack {
            if !state.active {
                if !showsDay {
                    IdleScreen(reachable: link.reachable, waiting: link.waiting)
                        .transition(.move(edge: .bottom))
                }
            } else if state.cardio {
                MessageScreen(title: state.exercise, message: "Log cardio on your iPhone.")
                    .transition(.move(edge: .bottom))
            } else if state.resting, let end = state.restEnd {
                RestScreen(state: state, end: end, reachable: link.reachable, waiting: link.waiting, send: link.send)
                    .transition(.move(edge: .trailing))
            } else if state.held {
                MessageScreen(title: link.waiting == 1 ? "Set saved here" : "\(link.waiting) sets saved here",
                              message: "What's next shows up when your iPhone answers.")
                    .transition(.move(edge: .bottom))
            } else {
                Group {
                    if state.layout == WatchLayout.both {
                        BothScreen(state: state, logging: link.logging, send: link.send)
                            .transition(.move(edge: .top))
                    } else {
                        OneScreen(state: state, logging: link.logging, send: link.send)
                            .transition(.move(edge: .bottom))
                    }
                }
                // Use the whole screen: the navigation container's top band is taller than the set count beside the
                // clock needs, and it keeps room at the bottom the logging screens don't need. Each screen starts
                // just under the clock row itself (`watchTopInset`).
                .ignoresSafeArea(.container, edges: [.top, .bottom])
                // "Bench Press · Set 1 of 2" goes in the top bar, left of the clock, so the buttons keep that row
                // (Henry, build 23: the watch is too small to give a line to it).
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        SetTitle(state: state, reachable: link.reachable, waiting: link.waiting)
                    }
                }
                // The rest lies to the right of the set: each comes in from its side as the other leaves by its own.
                // The day lies to the left of both, so the first set of a workout comes in from the right.
                .transition(.asymmetric(insertion: .move(edge: link.fromDay ? .trailing : .leading),
                                        removal: .move(edge: .leading)))
            }
            // Always there, off to the left while a workout is open: taken away by a transition, its words were gone at
            // once and the rest of it stopped half way behind the clock.
            if let plan = link.day {
                DayScreen(plan: plan, returns: link.dayReturns, reachable: link.reachable, starting: link.starting, send: link.send)
                    .ignoresSafeArea(.container, edges: [.top, .bottom])
                    .offset(x: showsDay ? 0 : -(WKInterfaceDevice.current().screenBounds.width + 30))
                    .allowsHitTesting(showsDay)
                    .accessibilityHidden(!showsDay)
                    .zIndex(1)
            }
        }
        }
        .animation(watchMotion(.snappy(duration: 0.25)), value: state.active)
        .animation(watchMotion(.snappy(duration: 0.25)), value: showsDay)
        .animation(watchMotion(.snappy(duration: 0.25)), value: state.cardio)
        .animation(watchMotion(.snappy(duration: 0.25)), value: state.layout)
        .animation(watchMotion(.snappy(duration: 0.25)), value: state.resting)
        .animation(watchMotion(.snappy(duration: 0.25)), value: state.held)
        .animation(watchMotion(.snappy(duration: 0.25)), value: restOver)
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
    }
}

// MARK: Rest

private struct RestScreen: View {
    let state: WatchState
    let end: Date
    let reachable: Bool
    let waiting: Int
    let send: (WatchCommand) -> Void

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
                        .contentTransition(.numericText())
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(timerOrange)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .frame(maxWidth: .infinity)
                } else {
                    ExerciseName(name: state.upNext ?? state.exercise, largest: 17, centered: true)
                }
            }
            .frame(height: 20)
            .rolls(warning == nil)
            .animation(watchMotion(.snappy(duration: 0.25)), value: warning)
            TimelineView(.periodic(from: .now, by: 0.5)) { context in
                let left = max(0, end.timeIntervalSince(context.date))
                let fraction = state.restTotal > 0 ? left / state.restTotal : 0
                GeometryReader { room in
                    // The ring is as big as the space allows and the time is sized from it, so the digits always sit
                    // inside the ring (at a fixed 40 pt they ran over its stroke on every watch).
                    let width: CGFloat = 7
                    let diameter = max(40, min(room.size.width, room.size.height) - width)
                    ZStack {
                        Circle().stroke(buttonGray, lineWidth: width)
                        Circle()
                            .trim(from: 0, to: fraction)
                            .stroke(timerOrange, style: StrokeStyle(lineWidth: width, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .animation(.linear(duration: 0.5), value: fraction)
                        // The 40 mm watch's ring has room for the time and the set, not for which set it is.
                        let roomy = diameter >= 84
                        VStack(spacing: 0) {
                            Text(clock(left))
                                .font(.system(size: diameter * (next == nil ? 0.32 : 0.28), weight: .heavy, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(.white)
                                .contentTransition(.numericText(countsDown: true))
                                .animation(watchMotion(.snappy(duration: 0.2)), value: clock(left))
                                .minimumScaleFactor(0.5)
                                .lineLimit(1)
                            if let next {
                                if let set = next.set {
                                    Text(set)
                                        .font(.system(size: diameter * 0.16, weight: .bold, design: .rounded))
                                        .monospacedDigit()
                                        .foregroundStyle(.white)
                                        .contentTransition(.numericText())
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.6)
                                        // Grows in and shrinks away: nothing fades on the watch either.
                                        .transition(.scale(scale: 0.01))
                                }
                                if roomy || next.set == nil {
                                    Text(next.place)
                                        .font(.system(size: max(11, diameter * 0.115), weight: .semibold, design: .rounded))
                                        .foregroundStyle(midInk)
                                        .contentTransition(.numericText())
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.7)
                                        .frame(width: diameter * 0.62)
                                        .transition(.scale(scale: 0.01))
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

// MARK: Log the set: both at once

/// Weight and reps rows, each with its own round − and +.
private struct BothScreen: View {
    let state: WatchState
    let logging: Bool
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
                ExerciseName(name: state.exercise, largest: small ? 17 : 20)
                    .frame(height: nameHeight)
                stepperRow(value: state.weight, unit: state.unit.isEmpty ? nil : state.unit, size: row,
                           what: "weight", down: .weightDown, up: .weightUp)
                stepperRow(value: state.failure ? "F" : state.reps, unit: state.repsUnit,
                           size: row, what: "reps", down: .repsDown, up: .repsUp)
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
                .accessibilityLabel(what == "weight" ? "Less weight" : "Fewer reps")
            VStack(spacing: 0) {
                Text(value)
                    // With a unit under it, the number leaves that line its height: the row never grows past `size`.
                    .font(.system(size: unit == nil ? size * 0.62 : min(size * 0.62, size - 17), weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .contentTransition(.numericText())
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
                .accessibilityLabel(what == "weight" ? "More weight" : "More reps")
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
                ExerciseName(name: state.exercise, largest: small ? 17 : 20)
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
                        .accessibilityLabel(editingReps ? "Fewer reps" : "Less weight")
                    WideButton(symbol: "plus", height: buttons) { send(editingReps ? .repsUp : .weightUp) }
                        .accessibilityLabel(editingReps ? "More reps" : "More weight")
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
                    .contentTransition(.numericText())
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
        // The next exercise's name rolls in from under the last one.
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

private extension WatchState {
    var repsUnit: String { failure ? "failure" : (reps == "1" ? "rep" : "reps") }

    /// The set being built as the phone's pills write it: "205 × 5", "60s × 10" for a pair, "12 reps" for bodyweight.
    var shortSet: String {
        guard !needsWeight, weight != "BW" else { return failure ? "Failure" : "\(reps) \(repsUnit)" }
        return "\(weight)\(unit.hasSuffix(" each") ? "s" : "") \u{00D7} \(failure ? "F" : reps)"
    }
}

/// "Set 3 of 4" beside the clock, "Warm-up 2" while the phone is on warm-ups, or the warning when the phone can't be reached.
private struct SetTitle: View {
    let state: WatchState
    let reachable: Bool
    let waiting: Int
    /// Comes up from under its line with the screen it belongs to; it stood there before that screen had arrived.
    @State private var up = false

    var body: some View {
        // Beside the clock: just the set count, so the time keeps its place. The exercise name runs full width
        // under the bar (`ExerciseName`).
        Text(waiting > 0 ? waitingText(waiting) : reachable ? set : "No iPhone")
        .contentTransition(.numericText())
        // Sets to send, the set and no iPhone take each other's place; within one only the number changes.
        .rolls(waiting > 0 ? 0 : reachable ? 1 : 2)
        .font(.headline.weight(.bold))
        .fontDesign(.rounded)
        .foregroundStyle(reachable && waiting == 0 ? .white : timerOrange)
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        // Up to the clock: any wider and watchOS hides the time (about 110 pt on 46 mm).
        .frame(maxWidth: WKInterfaceDevice.current().screenBounds.width - 98, alignment: .leading)
        .offset(y: up ? 0 : 40)
        .clipped()
        .onAppear { withAnimation(watchMotion(.snappy(duration: 0.25))) { up = true } }
        // Level with the time: the bar centres its items a little below the clock.
        .offset(y: -9)
        .animation(watchMotion(.snappy(duration: 0.25)), value: set)
        .animation(watchMotion(.snappy(duration: 0.25)), value: reachable)
        .animation(watchMotion(.snappy(duration: 0.25)), value: waiting)
        .accessibilityElement(children: .combine)
    }

    private var set: String {
        if let warmup = state.warmup { return "Warm-up \(warmup)" }
        // An extra set past the plan is just "Set 5", never "Set 5 of 4".
        return state.targetSets >= state.setNumber ? "Set \(state.setNumber) of \(state.targetSets)" : "Set \(state.setNumber)"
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
            Text(state.needsWeight ? "Add weight" : state.warmup == nil ? "Log set" : "Log warm-up")
                .font(.title2.weight(.heavy))
                .fontDesign(.rounded)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                // Clear of the round ends: "Add weight" touched both on the 40 mm watch.
                .padding(.horizontal, height * 0.32)
                .foregroundStyle(state.needsWeight ? midInk : Color.black)
                .frame(maxWidth: .infinity)
                .frame(height: height)
                .background(state.needsWeight ? buttonGray : .white, in: Capsule())
                .contentShape(Capsule())
                .contentTransition(.numericText())
                .animation(watchMotion(.snappy(duration: 0.25)), value: state.needsWeight)
                .animation(watchMotion(.snappy(duration: 0.25)), value: state.warmup == nil)
                .opacity(logging ? 0.6 : 1)
                .animation(watchMotion(.snappy(duration: 0.15)), value: logging)
        }
        .buttonStyle(WatchPress())
        .disabled(state.needsWeight || logging)
        .padding(.horizontal, inset)
    }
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
                .contentShape(Circle())
        }
        .buttonStyle(WatchPress())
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
    /// It is sliding back in after a workout: its new words are there already, they don't roll on the way.
    let returns: Bool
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
                    // Each line of words is one piece that moves with the room it has, or what rolls in stands apart.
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
                    .transition(.scale(scale: 0.01, anchor: .topLeading))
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
                    .transition(.scale(scale: 0.01, anchor: .topLeading))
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
            .animation(returns ? nil : watchMotion(.snappy(duration: 0.25)), value: plan)
        }
        .padding(.horizontal, 6)
        .padding(.top, watchTopInset)
        .padding(.bottom, watchBottomGap)
        .background(.black)
    }

    private var title: String { plan.kind == .rest ? "Rest day" : plan.name }

    /// Right under the name.
    private var under: String? {
        switch plan.kind {
        case .workout:
            if !reachable { return "iPhone not in reach" }
            return plan.exercises == 0 ? nil : plan.exercises == 1 ? "1 exercise" : "\(plan.exercises) exercises"
        case .done: return "Completed"
        // In the lines the workout's own words stand in, so one rolls over the other when the day changes.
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
                .foregroundStyle(ready ? Color.black : midInk)
                .frame(maxWidth: .infinity)
                .frame(height: height)
                .background(ready ? Color.white : buttonGray, in: Capsule())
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

    var body: some View {
        VStack(spacing: 8) {
            Text(title)
                .rolls(title, alignment: .center)
                .animation(watchMotion(.snappy(duration: 0.25)), value: title)
                .font(.title3.weight(.heavy))
                .fontDesign(.rounded)
                .lineLimit(2)
                .multilineTextAlignment(.center)
            Text(message)
                .rolls(message, alignment: .center)
                .animation(watchMotion(.snappy(duration: 0.25)), value: message)
                .font(.body)
                .multilineTextAlignment(.center)
                .foregroundStyle(midInk)
        }
        .padding(.horizontal, 6)
    }
}
