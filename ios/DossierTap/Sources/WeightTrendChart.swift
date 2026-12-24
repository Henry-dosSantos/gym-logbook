import Combine
import QuartzCore
import SwiftUI
import UIKit

/// Pass the whole history in the display unit. A window only changes what is drawn.
/// Keep this view's identity stable and pass exerciseID when sharing it between lifts.
struct WeightTrendChart: View {
    struct Sample: Equatable {
        let date: Date
        let weight: Double
    }

    private let input: TrendInput
    @StateObject private var motion: TrendMotion
    @GestureState private var finger: Double?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .largeTitle) private var numberSize: CGFloat = 46
    @ScaledMetric(relativeTo: .caption2) private var labelSize: CGFloat = 11

    init(_ samples: [Sample], unit: String, goal: Double? = nil,
         range: ClosedRange<Date>? = nil, exerciseID: String = "") {
        let input = TrendInput(samples: samples, unit: unit, goal: goal.flatMap { $0.isFinite ? $0 : nil },
                               range: range, exercise: exerciseID)
        self.input = input
        _motion = StateObject(wrappedValue: TrendMotion(input))
    }

    var body: some View {
        let frame = motion.frame
        let cursor = finger.flatMap { frame.cursor(at: $0) }
        let reading = cursor?.sample ?? motion.latest
        let fontSize = min(labelSize, 16)
        VStack(alignment: .leading, spacing: 12) {
            header(reading)
            GeometryReader { proxy in
                let layout = TrendLayout(size: proxy.size, font: fontSize)
                TrendSurface(frame: frame, old: motion.fadingOut, fraction: motion.fraction, layout: layout)
                    .equatable()
                    .overlay {
                        if let cursor {
                            Canvas { context, _ in layout.draw(cursor, in: &context) }
                                .transition(.identity)
                        }
                    }
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0).updating($finger) { value, x, transaction in
                        transaction.animation = nil
                        x = (value.location.x - layout.plot.minX) / layout.plot.width
                    })
                    .sensoryFeedback(.impact(flexibility: .soft, intensity: 0.45), trigger: cursor?.sample.date) {
                        previous, next in
                        next != nil && previous != next
                    }
            }
            .frame(height: 184 + 3 * fontSize)
        }
        .transaction { $0.animation = nil }
        .onChange(of: input) { _, new in motion.show(new, reduceMotion: reduceMotion) }
        .onChange(of: reduceMotion) { motion.finish() }
        .onDisappear { motion.finish() }
    }

    private func header(_ sample: Sample?) -> some View {
        let weight = sample?.weight
        return VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(weight.map(trendNumber) ?? "—")
                    .font(.system(size: min(numberSize, 68), weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(reduceMotion ? ContentTransition.opacity : .numericText(value: weight ?? 0))
                    .animation(finger != nil ? nil : (reduceMotion ? .easeOut(duration: 0.18) : .snappy(duration: 0.32)),
                               value: weight)
                Text(input.unit).font(.headline)
                Spacer(minLength: 4)
                if let goal = input.goal {
                    HStack(spacing: 5) {
                        Path { path in
                            path.move(to: CGPoint(x: 0, y: 1))
                            path.addLine(to: CGPoint(x: 20, y: 1))
                        }
                        .stroke(style: StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                        .frame(width: 20, height: 2)
                        Text("Goal \(trendNumber(goal))")
                    }
                    .font(.subheadline.weight(.semibold))
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.45)
            Text(sample?.date.formatted(date: .abbreviated, time: .omitted)
                 ?? (input.range == nil ? "No weights logged" : "No weights in this range"))
                .font(.subheadline.weight(.medium))
        }
        .foregroundStyle(.primary)
    }
}

// MARK: - Geometry in unit coordinates

private typealias Reading = WeightTrendChart.Sample

private func trendNumber(_ value: Double) -> String {
    value.formatted(.number.precision(.fractionLength(0...2)))
}

private struct TrendInput: Equatable {
    var samples: [Reading]
    var unit: String
    var goal: Double?
    var range: ClosedRange<Date>?
    var exercise: String

    // Keep the heaviest measurement at an identical instant. An x coordinate has just one y.
    var history: [Reading] {
        let sorted = samples.filter { $0.date.timeIntervalSinceReferenceDate.isFinite && $0.weight.isFinite }
            .sorted { $0.date < $1.date }
        var result = [Reading]()
        for point in sorted {
            if let last = result.last, last.date == point.date {
                if point.weight > last.weight { result[result.count - 1] = point }
            } else {
                result.append(point)
            }
        }
        return result
    }
}

private struct TrendAxis: Equatable {
    var start: Double
    var span: Double

    func position(_ value: Double) -> Double { (value - start) / span }

    // Interpolate the projection, not the endpoints. A guide and a data point at the
    // same value then travel together, even when zooming from a year down to a week.
    func toward(_ other: Self, _ t: Double) -> Self {
        if self == other || t == 0 { return self }
        if t == 1 { return other }
        let scale = (1 - t) / span + t / other.span
        let origin = ((1 - t) * start / span + t * other.start / other.span) / scale
        return Self(start: origin, span: 1 / scale)
    }

    var tickStep: Double {
        let raw = span / 4
        let power = pow(10.0, floor(log10(raw)))
        for multiple in [1.0, 2, 2.5, 5, 10] where multiple * power >= raw { return multiple * power }
        return raw
    }
}

private struct TrendNode: Equatable {
    let sample: Reading
    var x: Double
    var y: Double
    var radius: Double
    var recordRadius: Double
    var spacing: Double

    func collapsed(for reading: Reading? = nil) -> Self {
        Self(sample: reading ?? sample, x: x, y: y, radius: 0, recordRadius: 0, spacing: spacing)
    }
}

private struct TrendCursor {
    let x: Double
    let y: Double
    let sample: Reading
}

private struct TrendFrame: Equatable {
    let historyCount: Int
    var nodes = [TrendNode]()
    var time = TrendAxis(start: 0, span: 1)
    var weight = TrendAxis(start: 0, span: 1)
    var goalY = 0.0
    var goalLength = 0.0

    init(history: [Reading], input: TrendInput) {
        historyCount = history.count
        let visible = history.filter { input.range?.contains($0.date) ?? true }
        guard let first = visible.first, let last = visible.last else { return }

        let start = input.range?.lowerBound ?? first.date
        let end = input.range?.upperBound ?? last.date
        let seconds = end.timeIntervalSince(start)
        time = TrendAxis(start: start.timeIntervalSinceReferenceDate - (seconds > 0 ? 0 : 43200),
                         span: seconds > 0 ? seconds : 86400)

        let goal = input.goal
        var low = goal ?? first.weight
        var high = low
        for point in visible {
            low = min(low, point.weight)
            high = max(high, point.weight)
        }
        let pad = max((high - low) * 0.12, abs(high) * 0.015, 1)
        weight = TrendAxis(start: low - pad, span: high - low + 2 * pad)
        if let goal {
            goalY = 1 - weight.position(goal)
            goalLength = 1
        }
        let record = history.max { $0.weight < $1.weight }
        nodes = visible.enumerated().map { i, point in
            let best = history.count > 1 && point == record
            let before = i == 0 ? 1 : point.date.timeIntervalSince(visible[i - 1].date) / time.span
            let after = i + 1 == visible.count ? 1 : visible[i + 1].date.timeIntervalSince(point.date) / time.span
            return TrendNode(sample: point, x: time.position(point.date.timeIntervalSinceReferenceDate),
                             y: 1 - weight.position(point.weight),
                             radius: point == last ? 4 : 2.75, recordRadius: best ? 5 : 0,
                             spacing: point == last ? 1 : min(before, after))
        }
    }

    // The cubic's horizontal handles are a third of the interval, so x(t) is linear.
    // Follow it continuously but report the closest real lift, never an invented weight.
    func cursor(at x: Double) -> TrendCursor? {
        guard let first = nodes.first, let last = nodes.last else { return nil }
        if x <= first.x { return TrendCursor(x: first.x, y: first.y, sample: first.sample) }
        if x >= last.x { return TrendCursor(x: last.x, y: last.y, sample: last.sample) }
        var left = 0, right = nodes.count - 1
        while right - left > 1 {
            let mid = (left + right) / 2
            if nodes[mid].x <= x { left = mid } else { right = mid }
        }
        let a = nodes[left], b = nodes[right]
        let t = (x - a.x) / (b.x - a.x)
        let y = a.y + (b.y - a.y) * t * t * (3 - 2 * t)
        return TrendCursor(x: x, y: y, sample: t < 0.5 ? a.sample : b.sample)
    }
}

// MARK: - One interruptible motion

private struct TrendMorph {
    private var from: TrendFrame
    private var to: TrendFrame
    private var pairs: [(TrendNode, TrendNode)] = []

    init(from a: TrendFrame, to b: TrendFrame, sameSeries: Bool) {
        from = a
        to = b
        if a.nodes.isEmpty, let first = b.nodes.first {
            from = b
            from.goalLength = 0
            from.nodes = [first.collapsed()]
        } else if b.nodes.isEmpty, let last = a.nodes.last {
            to = a
            to.goalLength = 0
            to.nodes = [last.collapsed()]
        }
        if from.goalLength == 0 { from.goalY = to.goalY }
        if to.goalLength == 0 { to.goalY = from.goalY }

        let old = from.nodes, new = to.nodes
        guard !old.isEmpty, !new.isEmpty else { return }
        pairs.reserveCapacity(max(old.count, new.count))
        if sameSeries, old[0].sample.date <= new[new.count - 1].sample.date,
           new[0].sample.date <= old[old.count - 1].sample.date {
            // Merge on date. A point entering or leaving the window shares a neighbour's
            // position at one end. The extra zero-length cubic does not alter that path.
            var i = 0, j = 0
            while i < old.count || j < new.count {
                if j == new.count || (i < old.count && old[i].sample.date < new[j].sample.date) {
                    pairs.append((old[i], new[max(0, j - 1)].collapsed(for: old[i].sample)))
                    i += 1
                } else if i == old.count || new[j].sample.date < old[i].sample.date {
                    pairs.append((old[max(0, i - 1)].collapsed(), new[j]))
                    j += 1
                } else {
                    pairs.append((old[i], new[j]))
                    i += 1
                    j += 1
                }
            }
            // An interrupted merge can still contain retired dates. Never carry more
            // vertices forward than the current geometry or the incoming full history.
            if pairs.count <= max(old.count, b.historyCount) { return }
            pairs.removeAll(keepingCapacity: true)
        }
        // Unrelated histories correspond by rank. Repeat actual vertices, never
        // resample across a peak. This also absorbs stale vertices from a prior switch.
        let n = max(old.count, new.count)
        func index(_ i: Int, _ count: Int) -> Int { i * (count - 1) / max(1, n - 1) }
        for i in 0..<n {
            let p = index(i, old.count), q = index(i, new.count)
            let source = i > 0 && p == index(i - 1, old.count) ? old[p].collapsed() : old[p]
            let target = i > 0 && q == index(i - 1, new.count) ? new[q].collapsed() : new[q]
            pairs.append((source, target))
        }
    }

    func frame(at t: Double) -> TrendFrame {
        func mix(_ a: Double, _ b: Double) -> Double { a + (b - a) * t }
        var result = to
        result.time = from.time.toward(to.time, t)
        result.weight = from.weight.toward(to.weight, t)
        result.goalY = mix(from.goalY, to.goalY)
        result.goalLength = mix(from.goalLength, to.goalLength)
        result.nodes = pairs.map { a, b in
            TrendNode(sample: b.sample, x: mix(a.x, b.x), y: mix(a.y, b.y),
                      radius: mix(a.radius, b.radius), recordRadius: mix(a.recordRadius, b.recordRadius),
                      spacing: mix(a.spacing, b.spacing))
        }
        return result
    }
}

@MainActor
private final class TrendMotion: NSObject, ObservableObject {
    @Published private(set) var frame: TrendFrame
    private(set) var fadingOut: TrendFrame?
    private(set) var fraction = 1.0
    var latest: Reading? { target.nodes.last?.sample }

    private var input: TrendInput
    private var history: [Reading]
    private var target: TrendFrame
    private var morph: TrendMorph?
    private var link: CADisplayLink?
    private var start = 0.0
    private var celebrating = false
    private var landed = false
    private let impact = UIImpactFeedbackGenerator(style: .light)

    init(_ input: TrendInput) {
        let history = input.history
        self.input = input
        self.history = history
        let initial = TrendFrame(history: history, input: input)
        target = initial
        frame = initial
        super.init()
    }

    func show(_ next: TrendInput, reduceMotion: Bool) {
        let same = input.exercise == next.exercise && input.unit == next.unit
        let readings = input.samples == next.samples ? history : next.history
        let destination = TrendFrame(history: readings, input: next)
        // A new window, a unit change, a correction or a tie must never celebrate.
        if same, !history.isEmpty, readings.count == history.count + 1,
           let latest = readings.last, latest == destination.nodes.last?.sample {
            celebrating = readings.starts(with: history) && history.allSatisfy { $0.weight < latest.weight }
        } else {
            celebrating = false
        }
        if celebrating { impact.prepare() }
        landed = false
        input = next
        history = readings
        target = destination

        // The last displayed frame is the source, including during a record's settle.
        // Retarget the running display link. There are no delayed completions to cancel.
        fadingOut = reduceMotion ? frame : nil
        fraction = reduceMotion ? 0 : 1
        morph = reduceMotion ? nil : TrendMorph(from: frame, to: target, sameSeries: same)
        start = CACurrentMediaTime()
        if link == nil {
            let clock = CADisplayLink(target: self, selector: #selector(tick(_:)))
            clock.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
            clock.add(to: .main, forMode: .common)
            link = clock
        }
        tick(at: 0)
    }

    @objc private func tick(_ clock: CADisplayLink) {
        tick(at: max(0, clock.targetTimestamp - start))
    }

    private func tick(at elapsed: Double) {
        let reduced = fadingOut != nil
        let travel = reduced ? 0.18 : 0.34
        let t = min(1, elapsed / travel)
        if celebrating && !landed && t >= 1 {
            landed = true
            impact.impactOccurred()
        }
        if t >= 1 && (reduced || !celebrating || elapsed >= travel + 0.16) {
            finish()
            return
        }
        if reduced {
            fraction = t * t * (3 - 2 * t)
            frame = target
            return
        }
        // A single ease-out drives every coordinate. Only the record dot overshoots.
        let progress = 1 - pow(1 - t, 3)
        var pose = morph?.frame(at: progress) ?? target
        if celebrating, !pose.nodes.isEmpty {
            let settle = max(0, (elapsed - travel) / 0.16)
            let pulse = t * t * (1 - settle) * (1 - settle) * cos(settle * 2 * .pi)
            pose.nodes[pose.nodes.count - 1].recordRadius += 1.8 * pulse
        }
        frame = pose
    }

    func finish() {
        link?.invalidate()
        link = nil
        morph = nil
        fadingOut = nil
        fraction = 1
        frame = target
    }
}

// MARK: - Drawing

// A finger move only invalidates the marker overlay and the readout. While resting,
// comparing the two identical arrays of nodes takes the shared-storage fast path.
private struct TrendSurface: View, Equatable {
    let frame: TrendFrame
    let old: TrendFrame?
    let fraction: Double
    let layout: TrendLayout

    var body: some View {
        Canvas { context, _ in
            if let old {
                context.opacity = 1 - fraction
                layout.draw(old, in: &context)
                context.opacity = fraction
            }
            layout.draw(frame, in: &context)
        }
    }
}

private struct TrendLayout: Equatable {
    let size: CGSize
    let font: CGFloat
    let plot: CGRect

    init(size: CGSize, font: CGFloat) {
        self.size = size
        self.font = font
        let gutter = min(size.width * 0.28, font * 5.3)
        plot = CGRect(x: gutter, y: 11, width: max(1, size.width - gutter - 11),
                      height: max(1, size.height - 26 - 2 * font))
    }

    private func point(_ x: Double, _ y: Double) -> CGPoint {
        CGPoint(x: plot.minX + x * plot.width, y: plot.minY + y * plot.height)
    }

    private func circle(_ center: CGPoint, _ radius: CGFloat) -> CGRect {
        CGRect(x: center.x - radius, y: center.y - radius, width: 2 * radius, height: 2 * radius)
    }

    func draw(_ frame: TrendFrame, in context: inout GraphicsContext) {
        guard let first = frame.nodes.first else { return }
        axes(frame, in: &context)
        if frame.goalLength > 0 {
            var goal = Path()
            goal.move(to: point(0, frame.goalY))
            goal.addLine(to: point(frame.goalLength, frame.goalY))
            context.stroke(goal, with: .color(.primary), style: StrokeStyle(lineWidth: 1.25, dash: [4, 4]))
        }

        var curve = Path(), dots = Path()
        var last = point(first.x, first.y)
        curve.move(to: last)
        for (i, node) in frame.nodes.enumerated() {
            let p = point(node.x, node.y)
            if i > 0 {
                let dx = (p.x - last.x) / 3
                curve.addCurve(to: p, control1: CGPoint(x: last.x + dx, y: last.y),
                               control2: CGPoint(x: p.x - dx, y: p.y))
            }
            // Keep dense samples in the curve and hit testing. Only draw dots with room.
            let radius = min(node.radius, node.spacing * plot.width * 0.26)
            if radius > 1.25 { dots.addEllipse(in: circle(p, radius)) }
            last = p
        }
        context.stroke(curve, with: .color(.primary),
                       style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
        context.fill(dots, with: .color(.primary))
        let background = Color(uiColor: .systemBackground)
        for node in frame.nodes where node.recordRadius > 0 {
            let p = point(node.x, node.y)
            context.fill(Path(ellipseIn: circle(p, node.recordRadius * 1.36)), with: .color(background))
            context.fill(Path(ellipseIn: circle(p, node.recordRadius)), with: .color(.orange))
        }
    }

    func draw(_ cursor: TrendCursor, in context: inout GraphicsContext) {
        let center = point(cursor.x, cursor.y)
        let background = Color(uiColor: .systemBackground)
        var rule = Path()
        rule.move(to: point(cursor.x, 0))
        rule.addLine(to: point(cursor.x, 1))
        context.stroke(rule, with: .color(Color(uiColor: .separator)), lineWidth: 1)
        context.fill(Path(ellipseIn: circle(center, 8)), with: .color(background))
        context.fill(Path(ellipseIn: circle(center, 5.75)), with: .color(.primary))
        context.fill(Path(ellipseIn: circle(center, 2.75)), with: .color(background))
    }

    private func label(_ text: String, in context: GraphicsContext) -> GraphicsContext.ResolvedText {
        context.resolve(Text(text).font(.system(size: font, weight: .semibold, design: .rounded))
            .monospacedDigit().foregroundColor(.primary))
    }

    private func axes(_ frame: TrendFrame, in context: inout GraphicsContext) {
        let weights = frame.weight
        let step = weights.tickStep
        let first = ceil(weights.start / step)
        var rules = Path()
        for i in 0...4 {
            let value = (first + Double(i)) * step
            let y = plot.maxY - weights.position(value) * plot.height
            guard y >= plot.minY - 0.01, y <= plot.maxY + 0.01 else { continue }
            let text = label(trendNumber(value), in: context)
            // Fit the text into a dedicated gutter. Even an unusually long fractional
            // weight or an accessibility font cannot draw into the stroke or the cursor.
            let width = text.measure(in: CGSize(width: 1000, height: 100)).width
            let scale = min(1, max(0, plot.minX - 14) / max(1, width))
            var axis = context
            axis.translateBy(x: plot.minX - 14, y: y)
            axis.scaleBy(x: scale, y: scale)
            axis.draw(text, at: .zero, anchor: .trailing)
            rules.move(to: CGPoint(x: plot.minX, y: y))
            rules.addLine(to: CGPoint(x: plot.maxX, y: y))
        }
        context.stroke(rules, with: .color(Color(uiColor: .separator)), lineWidth: 0.65)

        let time = frame.time
        let day = 86400.0
        let slots = max(2, min(5, floor(plot.width / (font * 6))))
        let interval = time.span / slots
        let days = [1.0, 2, 3, 5, 7, 14, 21, 28, 60, 90, 180, 365]
        let spacing = interval < day ? interval : (days.first { $0 * day >= interval }.map { $0 * day } ?? interval)
        let onePoint = frame.nodes.count == 1 && time.span <= day
        let start = onePoint ? frame.nodes[0].sample.date.timeIntervalSinceReferenceDate
            : ceil(time.start / spacing) * spacing
        var trailing: CGFloat = -1
        for i in 0...(onePoint ? 0 : 5) {
            let value = start + Double(i) * spacing
            let x = plot.minX + plot.width * time.position(value)
            guard x <= plot.maxX + 0.01 else { break }
            let date = Date(timeIntervalSinceReferenceDate: value)
            let title: String
            if spacing < day && !onePoint {
                title = date.formatted(.dateTime.hour().minute())
            } else if time.span > 300 * day {
                title = date.formatted(.dateTime.month(.abbreviated).year(.twoDigits))
            } else {
                title = date.formatted(.dateTime.month(.abbreviated).day())
            }
            let text = label(title, in: context)
            let width = text.measure(in: CGSize(width: 1000, height: 100)).width
            let left = min(x - width / 2, size.width - width)
            guard left >= trailing else { continue }
            context.draw(text, at: CGPoint(x: left, y: plot.maxY + 14), anchor: .topLeading)
            trailing = left + width + 10
        }
    }
}

#if DEBUG
private struct TrendDemo: View {
    typealias Sample = WeightTrendChart.Sample
    private static let day = 86400.0
    private static let base = Date(timeIntervalSinceReferenceDate: 797601600)
    private static let lifts = ["Bench press", "Squat", "Deadlift"]
    private static let history: [[Sample]] = {
        func series(_ weights: [Double], every days: Int) -> [Sample] {
            weights.enumerated().map { i, weight in
                let offset = Double(i - weights.count + 1) * Double(days) * day
                return Sample(date: base.addingTimeInterval(offset), weight: weight)
            }
        }
        let dense = (0..<500).map { i -> Double in
            let x = Double(i)
            return (285 + x / 4 + 9 * sin(x / 16) + 4 * sin(x / 3)).rounded()
        }
        return [
            series([225, 235, 230, 245, 250, 240, 245, 260, 255, 270, 265, 280, 275, 285, 280, 295, 290], every: 7),
            series([105, 112.5, 110, 115, 125, 122.5, 130, 135, 130, 137.5, 140], every: 10),
            series(dense, every: 2)
        ]
    }()

    @State private var sessions = TrendDemo.history
    @State private var exercise = 0
    @State private var days = 0
    // Load an actual short history so the button also exercises 0 → 1 and 1 → 2.
    private var sampleCount: Binding<Int> {
        Binding {
            let count = sessions[exercise].count
            return count <= 2 ? count : -1
        } set: { count in
            let full = Self.history[exercise]
            sessions[exercise] = count < 0 ? full : Array(full.suffix(count))
        }
    }

    var body: some View {
        let samples = sessions[exercise]
        let end = samples.last?.date ?? Self.base
        let range = days == 0 ? nil : end.addingTimeInterval(-Double(days) * Self.day)...end
        VStack(alignment: .leading, spacing: 24) {
            Picker("Exercise", selection: $exercise) {
                ForEach(Self.lifts.indices, id: \.self) { i in Text(Self.lifts[i]).tag(i) }
            }
            WeightTrendChart(samples, unit: exercise == 1 ? "kg" : "lb", goal: [315, 150, nil][exercise],
                             range: range, exerciseID: Self.lifts[exercise])
            Picker("Range", selection: $days) {
                Text("1M").tag(30)
                Text("3M").tag(90)
                Text("1Y").tag(365)
                Text("All").tag(0)
            }
            Picker("Samples", selection: sampleCount) {
                Text("0").tag(0)
                Text("1").tag(1)
                Text("2").tag(2)
                Text("All (\(samples.count > 2 ? samples.count : Self.history[exercise].count))").tag(-1)
            }
            Button {
                let best = samples.map(\.weight).max() ?? Self.history[exercise].last?.weight ?? 0
                sessions[exercise].append(Sample(date: end.addingTimeInterval(4 * Self.day),
                                                 weight: best + (exercise == 1 ? 2.5 : 5)))
            } label: {
                Text(samples.isEmpty ? "Log first lift" : "Log new best").font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 56)
                    .foregroundStyle(Color(uiColor: .systemBackground))
                    .background(Color.primary, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            }
            .buttonStyle(.plain)
        }
        .pickerStyle(.segmented)
        .padding(20)
    }
}

#Preview("Progress · Dark") { TrendDemo().preferredColorScheme(.dark) }
#Preview("Progress · Light") { TrendDemo().preferredColorScheme(.light) }
#endif
