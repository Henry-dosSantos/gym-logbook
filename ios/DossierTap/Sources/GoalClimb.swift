import DossierCore
import SwiftUI

/// On the goal sheet: the exercise so far, and the climb from here to the goal. It moves with every change to the
/// numbers above it.
struct GoalClimb: View {
    let path: GoalPath
    /// The latest session's set ("205 × 5") and the goal's ("215 × 5"), in the unit shown.
    let now: String?
    let goal: String
    /// From the log's unit to the one shown.
    let scale: WeightScale
    let units: String
    let assisted: Bool
    let reps: Int
    /// A goal in reps or time, not a weight.
    let counts: RepsOf?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var headline: String {
        if path.reached { return "You can already do this" }
        if let counts {
            guard let toGo = path.toGo else { return "No set to count yet" }
            let start = GoalStanding.toGo(toGo, counts)
            return path.perWeek.map { "\(start), \(GoalStanding.amount(perWeek: $0, counts))" } ?? start
        }
        if path.toGo == nil, !path.steps.isEmpty { return "Strong enough on paper. Now lift it" }
        guard let toGo = path.toGo else { return "No set of \(reps) or more \(reps == 1 ? "rep" : "reps") yet" }
        // Whole pounds or half kilos, and never "0 to go".
        let step = units == "kg" ? 0.5 : 1
        let left = max(step, (scale.shown(toGo) / step).rounded() * step)
        let start = "\(jsNumber(left)) \(units) \(assisted ? "less help" : "to go")"
        guard let week = path.perWeek.map(scale.shown) else { return start }
        // The goal's card rounds what a week needs up too.
        return start + (week < 1 ? ", under 1 \(units) a week" : ", about \(jsNumber(week.rounded(.up))) \(units) a week")
    }

    private var day: String { path.date.formatted(.dateTime.month(.abbreviated).day()) }

    private var curve: GoalCurve {
        let line = path.sampled(GoalCurve.count)
        let all = line + [path.target]
        guard let first = path.steps.first?.date, let last = path.steps.last?.date, let low = all.min(), let high = all.max() else {
            return GoalCurve(split: 0, goal: 0.5, line: Array(repeating: 0.5, count: GoalCurve.count))
        }
        func place(_ value: Double) -> Double { high > low ? (value - low) / (high - low) : 0.5 }
        let whole = path.date.timeIntervalSince(first)
        return GoalCurve(split: whole > 0 ? min(1, max(0, last.timeIntervalSince(first) / whole)) : 0,
                         goal: place(path.target), line: line.map(place))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(headline)
                .font(.headline)
                .fixedSize(horizontal: false, vertical: true)
                .contentTransition(.digits(headline))
                .animation(Theme.quick, value: headline)
            if !path.steps.isEmpty {
                GoalCurveView(curve: curve)
                    .frame(height: 110)
                    .animation(reduceMotion ? nil : Theme.spring, value: curve)
                    .transition(Theme.unfold)
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { marks }
                VStack(alignment: .leading, spacing: 4) { marks }
            }
            .font(.subheadline.weight(.semibold))
            .monospacedDigit()
        }
        .animation(reduceMotion ? nil : Theme.snappy, value: path.steps.isEmpty)
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.tile, in: Theme.squircle)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var marks: some View {
        if let now {
            Text("Now \(now)").foregroundStyle(Theme.mid).fixedSize().accessibilityLabel("Now \(now.replacingOccurrences(of: "\u{00D7}", with: "for"))").transition(Theme.grow(.leading))
            Spacer(minLength: 0)
        }
        Text("\(goal) by \(day)")
            .foregroundStyle(Theme.finished)
            .contentTransition(.digits(goal))
            .animation(Theme.quick, value: goal + day)
            .fixedSize()
            .accessibilityLabel("\(goal.replacingOccurrences(of: "\u{00D7}", with: "for")) by \(day)")
    }
}

/// The chart's shape in fractions of its height, the same number of points whatever the log holds, so any two can turn
/// into each other.
private struct GoalCurve: VectorArithmetic, Sendable {
    static let count = 90
    /// How far across the latest session stands; the goal is always at the end.
    var split: Double
    var goal: Double
    var line: [Double]

    static var zero: GoalCurve { GoalCurve(split: 0, goal: 0, line: []) }
    private static func join(_ a: [Double], _ b: [Double], _ sum: (Double, Double) -> Double) -> [Double] {
        (0..<max(a.count, b.count)).map { sum($0 < a.count ? a[$0] : 0, $0 < b.count ? b[$0] : 0) }
    }
    static func + (a: GoalCurve, b: GoalCurve) -> GoalCurve {
        GoalCurve(split: a.split + b.split, goal: a.goal + b.goal, line: join(a.line, b.line, +))
    }
    static func - (a: GoalCurve, b: GoalCurve) -> GoalCurve {
        GoalCurve(split: a.split - b.split, goal: a.goal - b.goal, line: join(a.line, b.line, -))
    }
    mutating func scale(by factor: Double) {
        split *= factor
        goal *= factor
        for i in line.indices { line[i] *= factor }
    }
    var magnitudeSquared: Double { split * split + goal * goal + line.reduce(0) { $0 + $1 * $1 } }
}

private struct GoalCurveView: View, Animatable {
    var curve: GoalCurve

    var animatableData: GoalCurve {
        get { curve }
        set { curve = newValue }
    }

    var body: some View {
        let curve = curve
        Canvas { context, size in
            // Room for the goal's ring.
            let edge = 11.0
            let width = size.width - edge * 2, height = size.height - edge * 2
            func spot(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: edge + width * x, y: edge + height * (1 - y)) }
            let points = curve.line.enumerated().map { i, y in
                spot(curve.split * Double(i) / Double(max(1, curve.line.count - 1)), y)
            }
            guard let first = points.first, let last = points.last else { return }
            var line = Path()
            line.addLines(points)
            var area = line
            area.addLine(to: CGPoint(x: last.x, y: size.height))
            area.addLine(to: CGPoint(x: first.x, y: size.height))
            area.closeSubpath()
            context.fill(area, with: .linearGradient(Gradient(colors: [Theme.text.opacity(0.22), Theme.text.opacity(0)]),
                                                     startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            let end = spot(1, curve.goal)
            var climb = Path()
            climb.move(to: last)
            climb.addLine(to: end)
            context.stroke(climb, with: .color(Theme.finished), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, dash: [1, 7]))
            context.stroke(line, with: .color(Theme.text), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
            func disc(_ center: CGPoint, _ radius: Double) -> Path {
                Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
            }
            context.fill(disc(last, 5), with: .color(Theme.text))
            // The card's own color behind the ring, so the climb ends at it.
            context.fill(disc(end, 10), with: .color(Theme.tile))
            context.stroke(disc(end, 9), with: .color(Theme.finished), lineWidth: 2.5)
            context.fill(disc(end, 4), with: .color(Theme.finished))
        }
        .accessibilityHidden(true)
    }
}
