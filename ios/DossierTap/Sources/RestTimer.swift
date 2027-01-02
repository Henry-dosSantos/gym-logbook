import DossierCore
import DossierLink
import SwiftUI

enum RestFormat {
    /// 84 -> "1:24".
    static func clock(_ seconds: Int) -> String {
        let s = max(0, seconds)
        return "\(s / 60):" + (s % 60 < 10 ? "0" : "") + "\(s % 60)"
    }

    /// 84 -> "1 minute 24 seconds", for VoiceOver.
    static func spoken(_ seconds: Int) -> String {
        let s = max(0, seconds)
        var parts: [String] = []
        if s / 60 > 0 { parts.append(s / 60 == 1 ? "1 minute" : "\(s / 60) minutes") }
        if s % 60 > 0 || s == 0 { parts.append(s % 60 == 1 ? "1 second" : "\(s % 60) seconds") }
        return parts.joined(separator: " ")
    }
}

struct RestAlert: Equatable {
    let title: String
    let body: String
}

extension AppModel {
    /// The next exercise and its first set, once the one on screen has its sets. Nil before that.
    var comingUp: (name: String, set: String?)? {
        comingUpSet.map { next in (next.name, next.set.map { Format.times($0, units: unit(next.name)) }) }
    }

    /// The same with the set itself, in the unit it is shown in.
    private var comingUpSet: (name: String, set: SetInput?)? {
        guard currentDone, !warmupMode, !dropMode, let name = workoutNextName else { return nil }
        guard cardioSpec(name) == nil else { return (name, nil) }
        let set = comingSet(name)
        guard set.weight != nil || set.count > 0 || set.failure || set.measure != nil else { return (name, nil) }
        return (name, scale(for: name).set(set))
    }

    /// What the voice says at the end of a rest: "Time's up. Bench. 275 for 5." (`RestSpeech.opening` first).
    var restSpeech: String {
        let opening = RestSpeech.opening
        // A drop on the tiles is no set to rest for.
        guard sessionActive, !dropMode, let current else { return restLine(opening: opening, exercise: nil, set: nil) }
        if let next = comingUpSet { return restLine(opening: opening, exercise: next.name, set: next.set) }
        let set = cardioSpec(current) != nil || needsWeight ? nil : displaySet(draft)
        return restLine(opening: opening, exercise: current, set: set, warmup: warmupMode)
    }

    /// What the notification at the end of a rest says: the exercise, then "205 lb × 5 reps · Set 3". Once its sets
    /// are done, the next exercise and its first set.
    var restAlert: RestAlert {
        guard let current else { return RestAlert(title: "Rest over", body: "Time for the next set") }
        if let next = comingUp {
            return RestAlert(title: next.name, body: "Next exercise" + (next.set.map { " \u{00B7} \($0)" } ?? ""))
        }
        if cardioSpec(current) != nil || dropMode { return RestAlert(title: current, body: "Rest over") }
        let place = warmupMode ? "Warm-up \(currentWarmups.count + 1)" : "Set \(currentSets.count + 1)"
        return RestAlert(title: current, body: "\(Format.times(displaySet(draft), units: liftUnit)) \u{00B7} \(place)")
    }

    /// The bar for the set after this rest: what comes off and goes on, from the sets logged so far. All of it stays
    /// when the weight does, or with nothing logged yet. Nil when the set has no bar, or its plates don't make it.
    var restPlates: PlateChange? {
        guard let current, loadsPlates(current), cardioSpec(current) == nil,
              // Its sets are done: the card names the next exercise.
              warmupMode || !currentDone || workoutNextName == nil,
              let next = barWeight(displaySet(draft)) else { return nil }
        let done = currentWarmups + (warmupMode ? [] : currentSets)
        let bar = DossierCore.barWeight(settings, current, unit: liftUnit)
        return Plates.change(to: next, after: done.compactMap { barWeight(displaySet($0)) }, unit: liftUnit, bar: bar)
            ?? Plates.change(to: next, after: [next], unit: liftUnit, bar: bar)
    }

    /// What a set loads on one bar. Nil for bodyweight, Max and a pair.
    private func barWeight(_ set: SetInput) -> Double? { set.pair ? nil : set.weight?.value }
}

/// A ring that drains as the rest runs out. Redrawn every frame (every second under Reduce Motion), so it moves
/// smoothly without being animated by hand.
struct RestRing: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let size: CGFloat
    let lineWidth: CGFloat
    var track: Color = Theme.tile
    /// Stands still at this much left: the card is closing.
    var held: Double? = nil
    /// Where a finger has turned the ring's end to, in rounds from the top.
    var turn: Double? = nil
    /// A white knob at the ring's end, to turn it by.
    var knob = false
    /// The last seconds: nearly twice as thick, about the same line.
    var grown = false
    /// How far the ring was from its new place when the rest last changed (\u{2212}15, +15, a turn, Skip), and when that
    /// was.
    @State private var glide: (gap: Double, start: Date)?
    /// How grown the ring was when `grown` last changed (0 to 1), and when that was.
    @State private var swell: (from: Double, start: Date)?

    private struct Rest: Equatable {
        let end: Date?
        let total: TimeInterval
        let turn: Double?

        func fraction(at date: Date) -> Double {
            if let turn { return turn }
            guard let end, total > 0 else { return 0 }
            return max(0, min(1, end.timeIntervalSince(date) / total))
        }
    }

    private var rest: Rest { Rest(end: model.restEnds, total: model.restTotal, turn: turn) }
    private static let glideTime = 0.35

    var body: some View {
        Group {
            if reduceMotion {
                TimelineView(.periodic(from: .now, by: 1)) { context in ring(at: context.date) }
            } else {
                TimelineView(.animation) { context in ring(at: context.date) }
            }
        }
        // The ring is placed by the clock on every frame, so a changed rest used to put it somewhere else in one
        // frame. It runs from where it was to where it belongs instead.
        .onChange(of: rest) { old, new in
            // Under the finger it is where the finger is.
            guard !reduceMotion, old.end != nil, new.turn == nil else { return }
            let now = Date(), place = new.fraction(at: now)
            var gap = old.fraction(at: now) + self.gap(at: now) - place
            // Turned more than once round, then full: only the last part of the way back.
            if place >= 1, gap > 1 { gap -= gap.rounded(.down) }
            glide = (gap, now)
        }
        .onChange(of: grown) { old, _ in
            guard !reduceMotion else { return }
            let now = Date()
            swell = (swelled(at: now, to: old), now)
        }
    }

    /// What is left of the last glide: all of it at the start, eased out to none.
    private func gap(at date: Date) -> Double {
        guard let glide else { return 0 }
        let left = 1 - min(1, max(0, date.timeIntervalSince(glide.start) / Self.glideTime))
        return glide.gap * left * left * left
    }

    /// 0: its usual width; 1: grown.
    private func swelled(at date: Date, to grown: Bool) -> Double {
        let end: Double = grown ? 1 : 0
        guard let swell, !reduceMotion else { return end }
        let left = 1 - min(1, max(0, date.timeIntervalSince(swell.start) / Self.glideTime))
        return end + (swell.from - end) * left * left * left
    }

    private func ring(at date: Date) -> some View {
        let place = held ?? max(0, rest.fraction(at: date) + gap(at: date))
        let fraction = min(1, place)
        let lineWidth = self.lineWidth * (1 + 0.85 * swelled(at: date, to: grown))
        return ZStack {
            Circle().stroke(track, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: fraction)
                .stroke(Theme.timer, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                // Moved by the clock alone; a tap's own animation on top would make it lag behind.
                .animation(nil, value: fraction)
            if knob {
                Circle()
                    .fill(.white)
                    .overlay { Circle().strokeBorder(.black.opacity(0.12), lineWidth: 1) }
                    .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
                    .frame(width: self.lineWidth * 2.2, height: self.lineWidth * 2.2)
                    .offset(y: -size / 2)
                    .rotationEffect(.degrees(360 * place))
                    .animation(nil, value: place)
            }
        }
        .frame(width: size, height: size)
    }
}

/// What comes after the rest: the next set, big, with its plates; or the next exercise once this one is done.
private struct RestNext: View {
    @EnvironmentObject private var model: AppModel
    @ScaledMetric(relativeTo: .largeTitle) private var size: CGFloat = 38

    private struct Next { let over: String; var place = ""; let big: String; var spoken: String; var plates: PlateChange? }

    private var next: Next? {
        guard let current = model.current else { return nil }
        if model.currentDone, !model.warmupMode, let name = model.workoutNextName {
            return Next(over: "Next exercise", big: name, spoken: "Next exercise, \(name)")
        }
        if cardioSpec(current) != nil { return Next(over: "Next", big: current, spoken: "Next, \(current)") }
        let set = model.displaySet(model.draft)
        let place = model.warmupMode ? "Warm-up \(model.currentWarmups.count + 1)" : "Set \(model.currentSets.count + 1)"
        let plates = model.restPlates
        let words = plates.map { Self.words($0) } ?? []
        return Next(over: current, place: place, big: Format.short(set),
                    spoken: "\(current), \(place), \(Format.set(set, units: model.liftUnit))"
                        + (words.isEmpty ? "" : ". Each side: " + words.joined(separator: ", ")), plates: plates)
    }

    /// "Take off 45", "Add 35 + 10". Empty when nothing changes.
    private static func words(_ change: PlateChange, broken: Bool = false) -> [String] {
        [("Take off", change.off), ("Add", change.on)].compactMap { word, plates in
            plates.isEmpty ? nil : word + (broken ? "\n" : " ") + plates.map(jsNumber).joined(separator: " + ")
        }
    }

    var body: some View {
        if let next {
            VStack(spacing: 10) {
                HStack(spacing: Theme.group) {
                    VStack(alignment: .leading, spacing: 2) {
                        // On one line, or a long name with the set's number under it.
                        ViewThatFits(in: .horizontal) {
                            Text(next.place.isEmpty ? next.over : "\(next.over) · \(next.place)").lineLimit(1)
                            VStack(alignment: .leading, spacing: 0) {
                                Text(next.over).lineLimit(2).minimumScaleFactor(0.8)
                                if !next.place.isEmpty { Text(next.place).lineLimit(1) }
                            }
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.mid)
                        Text(next.big)
                            .font(Theme.number(size))
                            .monospacedDigit()
                            .lineLimit(2).minimumScaleFactor(0.5)
                    }
                    .layoutPriority(1)
                    Spacer(minLength: 0)
                    if let plates = next.plates, !plates.changes, !plates.after.isEmpty {
                        NextPlates(steps: plates.steps, unit: model.liftUnit)
                            .transition(Theme.grow(.trailing))
                    }
                }
                if let plates = next.plates, plates.changes {
                    change(plates)
                        .transition(Theme.unfold)
                }
            }
            .padding(.horizontal, 20).padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 92, alignment: .leading)
            .background(Theme.tile, in: Theme.squircle)
            .animation(Theme.spring, value: next.plates)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(next.spoken)
        }
    }

    /// What to do at the bar, and how it looks once done.
    private func change(_ plates: PlateChange) -> some View {
        VStack(spacing: 10) {
            Divider()
            // The bar is the point of it: before it goes, the words put their plates on a line of their own.
            ViewThatFits(in: .horizontal) {
                eachSide(plates, drawing: 0)
                eachSide(plates, drawing: 1)
                eachSide(plates, drawing: 2)
                eachSide(plates, broken: true, drawing: 1)
                eachSide(plates, broken: true, drawing: 2)
                eachSide(plates)
            }
        }
    }

    /// `drawing`: the size of the bar beside the words. Nil: more plates than there is room for.
    private func eachSide(_ plates: PlateChange, broken: Bool = false, drawing: Int? = nil) -> some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Each side")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.mid)
                ForEach(Self.words(plates, broken: broken), id: \.self) { line in
                    Text(line)
                        .font(.title3.weight(.bold))
                        .fontDesign(.rounded)
                        .foregroundStyle(Theme.restOver)
                        .fixedSize(horizontal: false, vertical: true)
                        .transition(Theme.unfold)
                }
            }
            Spacer(minLength: drawing == nil ? 0 : Theme.group)
            if let drawing { NextPlates(steps: plates.steps, unit: model.liftUnit, large: drawing) }
        }
    }
}

/// How long ago the rest ran out: "Rest over +0:24", or the time alone where the bar is narrow.
struct RestOverText: View {
    let since: Date
    /// How much of "Rest over" shows before the time, 0 to 1. Its room opens and closes with it, so the two never cross.
    var words: CGFloat = 1
    /// Nil: the usual size.
    var size: CGFloat?

    var body: some View {
        HStack(spacing: 0) {
            DrawsOut(share: words, from: .trailing) { Text("Rest over").fixedSize().padding(.trailing, 6) }
                .clipped()
                .opacity(min(1, max(0, (words - 0.3) / 0.7)))
            // The room is the sample's, not the running time's: a `TimelineView` kept the size it had at its last second,
            // and the pill around it stood too narrow until the next one.
            time("+0:00")
                .hidden()
                .overlay {
                    TimelineView(.periodic(from: since, by: 1)) { context in
                        let seconds = max(0, Int(context.date.timeIntervalSince(since)))
                        time("+\(RestFormat.clock(seconds))")
                            .contentTransition(.numericText())
                            .animation(Theme.snappy, value: seconds)
                    }
                    .fixedSize()
                }
        }
        .font((size.map { Font.system(size: $0) } ?? Font.subheadline).weight(.semibold))
        .foregroundStyle(Theme.restOver)
        .lineLimit(1)
        .fixedSize()
    }

    private func time(_ words: String) -> some View {
        Text(words).fontDesign(.rounded).monospacedDigit()
    }
}

/// The ring with the time in it, which a finger can turn. How far it is turned lives here, so a turn draws nothing else;
/// the rest itself changes when the finger lets go.
private struct TurningRing: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let size: CGFloat
    let clockSize: CGFloat
    /// Skip: the card is closing.
    let held: (fraction: Double, seconds: Int)?
    @State private var turn: RestTurn?
    /// Where the finger was last, in rounds from the top.
    @State private var finger = 0.0

    private static let growth: CGFloat = 1.4
    private var lineWidth: CGFloat { 14 * size / 240 }

    var body: some View {
        let seconds = turn?.seconds ?? held?.seconds ?? model.restRemaining
        // Skipped from the Watch, the empty ring is not the end of a rest.
        let closing = seconds <= restHeadsUp && (model.restEnds != nil || model.restOverSince != nil || held != nil)
        RestRing(size: size, lineWidth: lineWidth, held: held?.fraction, turn: turn?.rounds, knob: true, grown: closing)
            // Over the ring, so the largest text sizes don't push it wider.
            .overlay {
                // The last ten seconds stand alone: "10", not "0:10". They grow as letters do, by the size of the font:
                // drawn large and scaled down, the time stood all the rest long with the narrow gaps of the larger size.
                Text(closing ? "\(max(0, seconds))" : RestFormat.clock(seconds))
                    .font(Theme.number(clockSize * size / 240 * (closing ? Self.growth : 1)))
                    .monospacedDigit()
                    .contentTransition(.digits("\(seconds)"))
                    .foregroundStyle(closing ? Theme.restOver : Theme.text)
                    .fixedSize()
                    .animation(reduceMotion ? nil : Theme.spring, value: seconds)
            }
            .contentShape(RingBand(width: 56))
            // At the first touch, before the page or the card can take it: only the ring itself, not what is inside it.
            .gesture(HoldToDrag(minimumDuration: 0, coordinateSpace: .named("restRing"),
                                began: take, changed: move, ended: letGo))
            .coordinateSpace(name: "restRing")
            .sensoryFeedback(.selection, trigger: turn?.seconds) { _, new in new != nil }
            // The rest ended under the finger (skipped from the Watch).
            .onChange(of: model.restEnds == nil) { _, over in if over { turn = nil } }
            .onDisappear {
                model.endRestTurn(at: nil)
                turn = nil
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Rest")
            .accessibilityValue("\(RestFormat.spoken(model.restRemaining)) left")
            .accessibilityAdjustableAction { way in
                switch way {
                case .increment: model.addRest(15)
                case .decrement: model.addRest(-15)
                @unknown default: break
                }
            }
            // The knob and the grown stroke extend outside the ring's frame.
            .padding(max(12, lineWidth * 1.1 + 3))
    }

    /// The point's place round the ring, from the top; nil near the middle, where a small move is a big turn.
    private func place(_ point: CGPoint) -> Double? {
        let x = point.x - size / 2, y = point.y - size / 2
        guard x * x + y * y > 24 * 24 else { return nil }
        return atan2(x, -y) / (2 * .pi)
    }

    private func take(_ point: CGPoint) {
        guard held == nil, let at = place(point), let left = model.beginRestTurn() else { return }
        finger = at
        turn = RestTurn(left: left, lap: model.restTotal)
    }

    private func move(_ point: CGPoint) {
        guard var turned = turn, let at = place(point) else { return }
        turned.turn(by: at - finger)
        finger = at
        turn = turned
    }

    private func letGo(cancelled: Bool) {
        guard let turned = turn else { return }
        withAnimation(reduceMotion ? nil : Theme.spring) { model.endRestTurn(at: cancelled ? nil : turned.seconds) }
        turn = nil
    }
}

/// The ring's own line, wide enough for a thumb.
private struct RingBand: Shape {
    let width: CGFloat

    func path(in rect: CGRect) -> Path {
        Path(ellipseIn: rect).strokedPath(StrokeStyle(lineWidth: width))
    }
}

/// The big timer: the ring is the content, and turning its end changes the rest. Under it the set coming next, then
/// -15 / +15 as small glass capsules and Skip on its own row, so a missed -15 or +15 never ends the rest. No primary
/// button here.
struct RestTimerSheet: View {
    @EnvironmentObject private var model: AppModel
    @CloseCard private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .largeTitle) private var clockSize: CGFloat = 64
    /// Skip: the ring and the time stay as they were while the card goes down.
    @State private var held: (fraction: Double, seconds: Int)?

    var body: some View {
        GeometryReader { geo in
            let horizontal = geo.size.width >= 540 && geo.size.width > geo.size.height && !typeSize.isAccessibilitySize
            let diameter = horizontal ? min(geo.size.width * 0.45, geo.size.height * 0.78)
                : min(geo.size.width * 0.8, max(150, geo.size.height - (model.restPlates?.changes == true ? 440 : 330)
                                                       - (model.restOffer == nil ? 0 : 68)))
            ScrollView {
                content(ring: min(diameter, 360), horizontal: horizontal)
                    .frame(maxWidth: .infinity, minHeight: geo.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .padding(.horizontal, Theme.margin)
        .animation(reduceMotion ? nil : Theme.spring, value: model.restRemaining)
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
        // The ring has run out, or the rest was skipped from the Watch: let it sit empty for a moment, then close.
        .task(id: model.restEnds == nil) {
            guard model.restEnds == nil else { return }
            try? await Task.sleep(for: .milliseconds(600))
            if !Task.isCancelled { dismiss() }
        }
    }

    private func content(ring: CGFloat, horizontal: Bool) -> some View {
        let layout = horizontal ? AnyLayout(HStackLayout(spacing: Theme.section))
                                : AnyLayout(VStackLayout(spacing: Theme.section))
        return layout {
            TurningRing(size: ring, clockSize: clockSize, held: held)

            VStack(spacing: Theme.section) {
                RestNext()

                GlassEffectContainer(spacing: Theme.group) {
                    VStack(spacing: Theme.group) {
                        HStack(spacing: Theme.group) {
                            Button {
                                withAnimation(Theme.spring) { model.addRest(-15) }
                            } label: {
                                Text("\u{2212}15")
                            }
                            .buttonStyle(GlassCapsuleStyle(fullWidth: true)).felt()
                            .holdToRepeat { withAnimation(Theme.spring) { model.addRest(-15) } }
                            .accessibilityLabel("15 seconds less")

                            Button {
                                withAnimation(Theme.spring) { model.addRest(15) }
                            } label: {
                                Text("+15")
                            }
                            .buttonStyle(GlassCapsuleStyle(fullWidth: true)).felt()
                            .holdToRepeat { withAnimation(Theme.spring) { model.addRest(15) } }
                            .accessibilityLabel("15 seconds more")
                        }
                        Button("Skip rest") {
                            if let end = model.restEnds, model.restTotal > 0 {
                                held = (max(0, min(1, end.timeIntervalSinceNow / model.restTotal)), model.restRemaining)
                            }
                            withAnimation(Theme.spring) { model.skipRest() }
                            dismiss()
                        }
                        .buttonStyle(GlassCapsuleStyle(fullWidth: true)).felt()
                    }
                    .frame(maxWidth: 360)
                }

                if let offer = model.restOffer {
                    keep(offer.name, RestFormat.clock(offer.seconds), spoken: RestFormat.spoken(offer.seconds))
                        .transition(Theme.unfold)
                }
            }
        }
    }

    /// After −15, +15 or a turn: this rest every time, for this exercise alone. Nothing is kept without the tap.
    private func keep(_ name: String, _ time: String, spoken: String) -> some View {
        HStack(spacing: Theme.group) {
            ViewThatFits(in: .horizontal) {
                Text("\(time) after every \(name) set?").lineLimit(1)
                Text("\(time) after every set of this exercise?").fixedSize(horizontal: false, vertical: true)
            }
            .font(.subheadline.weight(.semibold))
            .monospacedDigit()
            .contentTransition(.digits(time))
            .frame(maxWidth: .infinity, alignment: .leading)
            Button("Keep") { withAnimation(Theme.spring) { model.keepRest() } }
                .buttonStyle(PrimaryButtonStyle(height: Theme.tap, haptic: .impact(weight: .light), fullWidth: false, radius: Theme.tap / 2)).felt()
                .accessibilityLabel("Keep \(spoken) after every set of \(name)")
        }
        .padding(.leading, 4)
        .frame(maxWidth: 360)
    }
}
