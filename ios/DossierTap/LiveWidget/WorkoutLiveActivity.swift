import ActivityKit
import SwiftUI
import WidgetKit

private typealias State = WorkoutActivityAttributes.ContentState

/// Keeps the held open Island's words clear of its round corners: iOS cut the first number of the weight off.
private let islandInset: CGFloat = 10

/// The rest between sets. The countdown and the ring are system timers, so they keep ticking after the app
/// is suspended. At zero they count on, for ten minutes, as the app's own "Rest over" does. The Lock Screen uses the system material: a clear tint on
/// iOS 26 lets Liquid Glass show the wallpaper; StandBy keeps the system default.
struct WorkoutLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: WorkoutActivityAttributes.self) { context in
            ActivityCard(state: context.state, stale: context.isStale)
        } dynamicIsland: { context in
            let state = context.state
            let visible = state.visible(state.island, stale: context.isStale)
            let rest: RestPhase = visible ? RestPhase(state: state, stale: context.isStale) : .idle
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    RestMark(rest: rest)
                        .frame(width: 28, height: 28)
                        .foregroundStyle(.white)
                        // On the middle of the time across the camera from it.
                        .frame(height: 41)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(visible ? (rest.isDone ? "Time to lift" : "Workout") : "Dossier")
                        .padding(.leading, islandInset)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    IslandTime(rest: rest)
                        .padding(.trailing, islandInset)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if visible {
                        RestCaption(state: state)
                            .padding(.horizontal, islandInset)
                            .padding(.bottom, 4)
                    }
                }
            } compactLeading: {
                // The same ring as on the Lock Screen and in the Island held open: one thing in three places.
                RestMark(rest: rest, line: 3)
                    .frame(width: 20, height: 20)
                    .foregroundStyle(.white)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(visible ? (rest.isDone ? "Time to lift" : "Workout") : "Dossier")
            } compactTrailing: {
                if visible {
                    if case .idle = rest {
                        if state.cardio == true {
                            Image(systemName: "waveform.path.ecg")
                        } else {
                            CompactSet(number: state.setNumber)
                        }
                    } else {
                        CompactTime(rest: rest)
                    }
                }
            } minimal: {
                MinimalRest(rest: rest)
            }
            .keylineTint(rest.isDone ? LivePalette.timer : .white.opacity(0.5))
        }
        // A card of its own in the Watch's Smart Stack and in CarPlay. Without it both showed the two halves of the
        // Island: a symbol and a time, and never the exercise.
        .supplementalActivityFamilies([.small])
    }
}

private extension WorkoutActivityAttributes.ContentState {
    func visible(_ mode: WorkoutVisibility?, stale: Bool) -> Bool {
        (mode ?? .workout).showsDetails(timerRunning: !stale && (restEnd.map { $0 > .now } ?? false))
    }
}

// MARK: - Phase

/// Counting, just finished, or not resting.
private enum RestPhase {
    case running(start: Date, end: Date)
    /// Over since then (nil from an activity started on an older build).
    case done(since: Date?)
    case idle

    init(state: State, stale: Bool) {
        if let end = state.restEnd {
            // `staleDate` is the rest's end, so a refresh at zero can swap in the bell while the app is asleep.
            if stale || end <= .now {
                self = .done(since: end)
            } else {
                let total = max(1, state.restTotal)
                self = .running(start: end.addingTimeInterval(-total), end: end)
            }
        } else if state.restDone {
            self = .done(since: state.restOver)
        } else {
            self = .idle
        }
    }

    var isDone: Bool {
        if case .done = self { return true }
        return false
    }

    var symbol: String {
        switch self {
        case .running: return "timer"
        case .done: return "bell.fill"
        case .idle: return "dumbbell.fill"
        }
    }

    var interval: ClosedRange<Date>? {
        if case .running(let start, let end) = self, end > start { return start...end }
        return nil
    }

    var over: Date? {
        if case .done(let since) = self { return since }
        return nil
    }
}

/// The rest as a ring that drains; full, with the bell in it, once it is over. The dumbbell with no rest going.
private struct RestMark: View {
    let rest: RestPhase
    var tint = LivePalette.timer
    var line: CGFloat = 4

    var body: some View {
        if let interval = rest.interval {
            RestRing(interval: interval, tint: tint)
        } else if rest.isDone {
            GeometryReader { room in
                Circle().strokeBorder(tint, lineWidth: line)
                    .overlay { Image(systemName: "bell.fill").font(.system(size: room.size.width * 0.4, weight: .bold)).foregroundStyle(tint) }
            }
        } else {
            GeometryReader { room in
                Image(systemName: rest.symbol)
                    .font(.system(size: room.size.width * 0.78, weight: .semibold))
                    .frame(width: room.size.width, height: room.size.height)
            }
        }
    }
}

/// The room the widest of these times takes and no more: a running time asks for all it is offered. On the Lock Screen a
/// long name ended in dots beside it, and in the Island it left a gap at the camera. Always wide enough for the time
/// that counts on after the rest, so nothing beside it moves when the rest ends.
private struct TimeRoom<Time: View>: View {
    let widest: [String]
    let font: Font
    @ViewBuilder let time: Time

    var body: some View {
        ZStack(alignment: .trailing) {
            ForEach(widest, id: \.self) { Text($0).font(font).monospacedDigit().lineLimit(1).fixedSize() }
        }
        .hidden()
        .accessibilityHidden(true)
        .overlay(alignment: .trailing) { time }
    }
}

private extension RestPhase {
    /// Ten minutes or more takes a digit more.
    var isLong: Bool { interval.map { $0.upperBound.timeIntervalSince($0.lowerBound) >= 600 } ?? false }
}

// MARK: - Lock Screen

/// The Lock Screen's card, or the small one of the Watch and CarPlay.
private struct ActivityCard: View {
    let state: State
    let stale: Bool
    @Environment(\.activityFamily) private var family

    var body: some View {
        let visible = state.visible(state.lockScreen, stale: stale)
        if family == .small {
            SmallRest(state: state, rest: visible ? RestPhase(state: state, stale: stale) : .idle, visible: visible)
        } else if visible {
            LockScreenRest(state: state, stale: stale)
        } else {
            Label("Dossier", systemImage: "dumbbell.fill").font(.headline).padding(14)
        }
    }
}

/// The Smart Stack's: 152 by 69.5 points on the smallest Watch, 198 by 81.5 on the largest. The time first, then what it
/// is for; with no rest, the exercise and its set.
private struct SmallRest: View {
    let state: State
    let rest: RestPhase
    let visible: Bool

    var body: some View {
        ViewThatFits(in: .vertical) {
            lines(large: 28, name: 15, set: 13)
            lines(large: 22, name: 13, set: 12)
            lines(large: 20, name: 12, set: 11)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func lines(large: CGFloat, name: CGFloat, set: CGFloat) -> some View {
        let digits = Font.system(size: large, weight: .semibold, design: .rounded)
        VStack(alignment: .leading, spacing: 0) {
            if !visible {
                Label("Dossier", systemImage: "dumbbell.fill").font(.system(size: name + 2, weight: .semibold))
            } else if case .idle = rest {
                line(state.exercise, .system(size: name, weight: .semibold)).opacity(0.72)
                if !state.weight.isEmpty { line(state.weight, digits).contentTransition(.numericText()) }
            } else {
                HStack(spacing: 6) {
                    if let interval = rest.interval {
                        Countdown(interval: interval, font: digits, alignment: .leading)
                    } else if let since = rest.over {
                        OverTime(since: since, font: digits, alignment: .leading).foregroundStyle(LivePalette.timer)
                    } else {
                        Text("Rest over").font(digits).foregroundStyle(LivePalette.timer)
                    }
                    Spacer(minLength: 0)
                    RestMark(rest: rest, line: 3).frame(width: large * 0.8, height: large * 0.8).accessibilityHidden(true)
                }
                line(state.exercise, .system(size: name, weight: .semibold))
                if !state.weight.isEmpty {
                    line(state.weight, .system(size: set, weight: .medium)).opacity(0.72).contentTransition(.numericText())
                }
            }
        }
    }

    private func line(_ words: String, _ font: Font) -> some View {
        Text(words).font(font).monospacedDigit().lineLimit(1).minimumScaleFactor(0.55)
    }
}

private struct LockScreenRest: View {
    let state: State
    let stale: Bool
    @Environment(\.showsWidgetContainerBackground) private var showsBackground
    @Environment(\.colorScheme) private var scheme

    private var rest: RestPhase { RestPhase(state: state, stale: stale) }

    /// Clear on the Lock Screen so the system glass shows through. Nil in StandBy, where the system
    /// background blends into the bezel.
    private var backgroundTint: Color? {
        showsBackground ? .clear : nil
    }

    /// Dark enough to read where the Lock Screen is light, as in the app.
    private var orange: Color {
        scheme == .light ? Color(red: 199 / 255, green: 84 / 255, blue: 0) : LivePalette.timer
    }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            RestMark(rest: rest, tint: orange)
                .foregroundStyle(.primary)
                .frame(width: 28, height: 28)
                .accessibilityHidden(true)
            RestCaption(state: state, onIsland: false)
            if rest.interval != nil || rest.over != nil {
                // One room for both times: the name and the set stay where they are when the rest ends.
                TimeRoom(widest: rest.isLong ? ["88:88", "+8:88"] : ["+8:88"], font: Self.digits) {
                    // Orange numbers were hard to read over a colorful wallpaper: only the ring is orange.
                    if let interval = rest.interval {
                        Countdown(interval: interval, font: Self.digits).foregroundStyle(.primary)
                    } else if let since = rest.over {
                        OverTime(since: since, font: Self.digits).foregroundStyle(.primary)
                    }
                }
            }
        }
        .padding(14)
        .activityBackgroundTint(backgroundTint)
        .activitySystemActionForegroundColor(.primary)
    }

    /// The largest thing on the card, as in Apple's Timer: it is what a glance is for.
    private static let digits = Font.system(size: 40, weight: .semibold, design: .rounded)
}

/// The exercise and the set to do. The numbers are what the lifter came to read, so they are the larger line.
private struct RestCaption: View {
    let state: State
    var onIsland = true

    private func numbers(_ size: CGFloat) -> some View {
        Text(state.weight)
            .font(.system(size: size, weight: .semibold, design: .rounded))
            .monospacedDigit()
            // Only the digits that change roll.
            .contentTransition(.numericText())
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(state.exercise)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(onIsland ? AnyShapeStyle(.white.opacity(0.72)) : AnyShapeStyle(Color.primary.opacity(0.72)))
                // The Lock Screen's words share the row with the time: two lines cut a long name off there.
                .lineLimit(onIsland ? 2 : 3)
                .minimumScaleFactor(0.6)
            // An exercise that comes next may have no set planned.
            if !state.weight.isEmpty {
                ViewThatFits(in: .horizontal) {
                    numbers(20).lineLimit(1).fixedSize()
                    numbers(17).lineLimit(1).fixedSize()
                    numbers(15).lineLimit(2).minimumScaleFactor(0.7)
                }
            }
        }
        .foregroundStyle(onIsland ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Island

private struct IslandTime: View {
    let rest: RestPhase

    var body: some View {
        Group {
            if let interval = rest.interval {
                Countdown(interval: interval, font: .system(size: 34, weight: .semibold, design: .rounded))
            } else if let since = rest.over {
                OverTime(since: since, font: .system(size: 34, weight: .semibold, design: .rounded))
                    .foregroundStyle(LivePalette.timer)
            } else if rest.isDone {
                Image(systemName: "bell.fill")
                    .font(.title2.weight(.semibold))
                    .accessibilityLabel("Time to lift")
            }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .trailing)
    }
}

private struct CompactTime: View {
    let rest: RestPhase

    var body: some View {
        if #available(iOS 27, *) {
            LimitedCompactTime(rest: rest)
        } else {
            CompactTimeBody(rest: rest, limited: false)
        }
    }
}

@available(iOS 27, *)
private struct LimitedCompactTime: View {
    let rest: RestPhase
    @Environment(\.isDynamicIslandLimitedInWidth) private var limited

    var body: some View {
        CompactTimeBody(rest: rest, limited: limited)
    }
}

private struct CompactTimeBody: View {
    let rest: RestPhase
    let limited: Bool

    private static let font = Font.system(.body, design: .rounded, weight: .semibold)

    var body: some View {
        Group {
            if limited, rest.interval != nil || rest.over != nil {
                RingTime(rest: rest)
            } else if let interval = rest.interval {
                TimeRoom(widest: [rest.isLong ? "88:88" : "8:88"], font: Self.font) { Countdown(interval: interval, font: Self.font) }
            } else if let since = rest.over {
                TimeRoom(widest: ["+8:88"], font: Self.font) {
                    OverTime(since: since, font: Self.font).foregroundStyle(LivePalette.timer)
                }
            } else if rest.isDone {
                Image(systemName: "bell.fill")
                    .font(.body.weight(.semibold))
                    .accessibilityLabel("Time to lift")
            }
        }
        .foregroundStyle(.white)
    }
}

/// With no rest going. "S3" alone was a riddle; it stays only where the Island gives 28 points.
private struct CompactSet: View {
    let number: Int

    var body: some View {
        if #available(iOS 27, *) {
            LimitedCompactSet(number: number)
        } else {
            CompactSetBody(number: number, limited: false)
        }
    }
}

@available(iOS 27, *)
private struct LimitedCompactSet: View {
    let number: Int
    @Environment(\.isDynamicIslandLimitedInWidth) private var limited

    var body: some View { CompactSetBody(number: number, limited: limited) }
}

private struct CompactSetBody: View {
    let number: Int
    let limited: Bool

    var body: some View {
        Text(limited ? "S\(number)" : "Set \(number)")
            .font(.system(limited ? .footnote : .body, design: .rounded, weight: .semibold))
            .monospacedDigit()
            .contentTransition(.numericText())
            .foregroundStyle(.white)
            .accessibilityLabel("Set \(number)")
    }
}

/// The Lock Screen's ring with the time inside, for where the Island has room for one small circle only: beside
/// another app's activity, and on a narrow Island. Once the rest is over the ring is full and its time orange.
private struct RingTime: View {
    let rest: RestPhase

    /// Smaller for a rest of ten minutes or more: "10:00" was cut to "10:…".
    private var font: Font {
        .system(size: rest.isLong ? 7 : 9, weight: .bold, design: .rounded)
    }

    var body: some View {
        ZStack {
            if let interval = rest.interval {
                RestRing(interval: interval, tint: LivePalette.timer).accessibilityHidden(true)
                Countdown(interval: interval, font: font, alignment: .center).frame(width: 21)
            } else if let since = rest.over {
                Circle().strokeBorder(LivePalette.timer, lineWidth: 2).accessibilityHidden(true)
                // No plus sign, and still at 9:59: more characters would be too small to read.
                OverTime(since: since, font: font, sign: "", alignment: .center, limit: 599).frame(width: 21)
                    .foregroundStyle(LivePalette.timer)
                    .accessibilityLabel("Rest over")
            }
        }
        // At 30 points the Island cut the ring flat at the top and bottom.
        .frame(width: 26, height: 26)
    }
}

private struct MinimalRest: View {
    let rest: RestPhase

    var body: some View {
        Group {
            if rest.interval != nil || rest.over != nil {
                RingTime(rest: rest)
            } else {
                Image(systemName: rest.symbol)
                    .font(.body.weight(.semibold))
                    .accessibilityLabel(rest.isDone ? "Time to lift" : "Workout")
            }
        }
        .foregroundStyle(.white)
    }
}

private struct Countdown: View {
    let interval: ClosedRange<Date>
    let font: Font
    var alignment = TextAlignment.trailing

    var body: some View {
        Text(timerInterval: interval, countsDown: true)
            .font(font)
            .monospacedDigit()
            .multilineTextAlignment(alignment)
            .contentTransition(.numericText(countsDown: true))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
    }
}

/// How long ago the rest ran out: "+0:24". Stands still at ten minutes, when the app stops counting too.
private struct OverTime: View {
    let since: Date
    let font: Font
    var sign = "+"
    var alignment = TextAlignment.trailing
    var limit: TimeInterval = 600

    var body: some View {
        Text("\(sign)\(Text(timerInterval: since...since.addingTimeInterval(limit), countsDown: false))")
            .font(font)
            .monospacedDigit()
            .multilineTextAlignment(alignment)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
    }
}

/// Drains as the rest runs out, like the app's own ring, even when the app is not running.
private struct RestRing: View {
    let interval: ClosedRange<Date>
    let tint: Color

    var body: some View {
        ProgressView(timerInterval: interval, countsDown: true) {
            EmptyView()
        } currentValueLabel: {
            EmptyView()
        }
        .progressViewStyle(.circular)
        .labelsHidden()
        .tint(tint)
    }
}
