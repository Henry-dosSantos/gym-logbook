import DossierCore
import SwiftUI

/// The way to a goal: weight up, time across, each stop a step up on its day (`GoalStairs`). What is done is a solid line,
/// what is left a dotted one up to the ring at the goal's day, and the dot is where the lift stands. The same graph for a
/// row on Progress and for the exercise's own card.
struct GoalStairsChart: View {
    let steps: GoalSteps
    let assisted: Bool
    /// The days the goal is likely to be reached. Nil with too little to go by, or turned off in Settings.
    var likely: ClosedRange<Date>? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .caption) private var height: CGFloat = 124

    var body: some View {
        let stairs = GoalStairs(steps, likely: likely)
        // A stop more or less, or another unit, makes other stairs: they take the old ones' place.
        ZStack {
            if let stairs {
                Canvas { context, size in GoalStairsDrawing(stairs: stairs, steps: steps, assisted: assisted, size: size).draw(context) }
                    .id(stairs)
                    .transition(Theme.change)
            }
        }
        .frame(maxWidth: .infinity)
        // Without a climb there is only the goal's own line and the days under it.
        // The likely days stand over the goal's line, in room of their own.
        .frame(height: min(height, 200) * ((stairs?.steps.isEmpty == false ? 1 : 0.45) + (stairs?.likely == nil ? 0 : 0.15)))
        .animation(reduceMotion ? nil : Theme.spring, value: stairs)
        // Larger than this the likely days found no room on it and were left out.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        // The words around it say it all.
        .accessibilityHidden(true)
    }
}

extension Path {
    /// Level up to `point`'s place, then straight up or down to it: how every line of workouts goes from one to the next, as
    /// on the goal's graph (Henry, 2027-01-02). Nothing was lifted in between, so no slant says it was.
    mutating func step(to point: CGPoint) {
        if let last = currentPoint { addLine(to: CGPoint(x: point.x, y: last.y)) }
        addLine(to: point)
    }
}

/// One drawing of the stairs. Words that would touch others, the dot or the ring are left out.
struct GoalStairsDrawing {
    let stairs: GoalStairs
    let steps: GoalSteps
    let assisted: Bool
    let size: CGSize

    private static let dot: CGFloat = 12
    private static let ring: CGFloat = 10
    private static let line: CGFloat = 2.5

    private func weight(_ value: Double) -> String { assisted && value == 0 ? "No help" : steps.label(value) }
    private func day(_ date: Date) -> String { date.formatted(.dateTime.month(.abbreviated).day()) }

    /// "At this pace, Jan 29 to Feb 12", "At this pace, by Jan 14" when it could be any day now. Never "likely": two
    /// weeks are too few for that (`GoalOutlook`).
    static func words(_ likely: ClosedRange<Date>, now: Date = Date()) -> String {
        func day(_ date: Date) -> String { date.formatted(.dateTime.month(.abbreviated).day()) }
        if likely.lowerBound <= now { return "At this pace, by \(day(likely.upperBound))" }
        let one = Calendar.log.isDate(likely.lowerBound, inSameDayAs: likely.upperBound)
        return "At this pace, \(day(likely.lowerBound))" + (one ? "" : " to \(day(likely.upperBound))")
    }

    func draw(_ context: GraphicsContext) {
        func words(_ text: String, bright: Bool) -> GraphicsContext.ResolvedText {
            context.resolve(Text(text).font(.caption.weight(bright ? .semibold : .medium)).monospacedDigit()
                .foregroundStyle(bright ? Theme.text : Theme.mid))
        }
        func measure(_ text: GraphicsContext.ResolvedText) -> CGSize { text.measure(in: CGSize(width: 1000, height: 200)) }

        // Room for the weights on the left and the days at the bottom.
        let weights = [steps.goal] + stairs.steps.map(\.weight).reversed()
        let sides = weights.enumerated().map { index, value in (value: value, text: words(weight(value), bright: index == 0)) }
        let wide = sides.map { measure($0.text).width }.max() ?? 0
        let tall = measure(words("0", bright: false)).height
        let left = wide + 8, reach = Self.dot / 2 + 2
        let over = stairs.likely == nil ? 0 : tall * 0.5 + 7
        let plot = CGRect(x: left + reach, y: tall / 2 + 2 + over, width: max(1, size.width - left - reach * 2),
                          height: max(1, size.height - tall * 1.5 - 8 - over))
        // The lowest step stands a little over the floor.
        let climb = plot.height * 0.9
        func point(_ place: GoalStairs.Place) -> CGPoint {
            CGPoint(x: plot.minX + plot.width * place.x, y: plot.minY + climb * (1 - place.y))
        }
        func path(_ places: [GoalStairs.Place]) -> Path { Path { $0.addLines(places.map(point)) } }

        // Weights, the goal's first: with little room, the ones nearest to it stay.
        var lowest = -CGFloat.infinity
        for (index, side) in sides.enumerated() {
            let y = plot.minY + climb * (1 - stairs.up(side.value))
            var level = Path()
            level.move(to: CGPoint(x: left, y: y))
            level.addLine(to: CGPoint(x: size.width, y: y))
            if index == 0 {
                context.stroke(level, with: .color(Theme.line(0.45, strong: 0.8)), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [2, 5]))
            } else {
                context.stroke(level, with: .color(Theme.line(0.1, strong: 0.35)), lineWidth: 1)
            }
            if y - lowest >= tall * 0.95 {
                context.draw(side.text, at: CGPoint(x: wide, y: y), anchor: .trailing)
                lowest = y
            }
        }

        // The stairs.
        let climbed = stairs.climbed
        if !stairs.steps.isEmpty, climbed.count > 1, let first = climbed.first, let last = climbed.last {
            var under = path(climbed)
            under.addLine(to: CGPoint(x: point(last).x, y: plot.maxY))
            under.addLine(to: CGPoint(x: point(first).x, y: plot.maxY))
            under.closeSubpath()
            context.fill(under, with: .linearGradient(Gradient(colors: [Theme.ink.opacity(0.2), Theme.ink.opacity(0)]),
                                                      startPoint: CGPoint(x: 0, y: plot.minY), endPoint: CGPoint(x: 0, y: plot.maxY)))
        }
        // Level with the goal, the goal's own line leads there.
        if stairs.now?.y != 1 {
            context.stroke(path(stairs.ahead), with: .color(Theme.line(0.55, strong: 0.9)),
                           style: StrokeStyle(lineWidth: Self.line, lineCap: .round, lineJoin: .round, dash: [0.5, 6]))
        }
        context.stroke(path(climbed), with: .color(Theme.ink), style: StrokeStyle(lineWidth: Self.line, lineCap: .round, lineJoin: .round))

        var taken: [CGRect] = []
        // The days the goal is likely to be reached: a soft bar on its line, the words over it.
        if let likely = stairs.likely {
            let from = plot.minX + plot.width * stairs.across(likely.lowerBound), to = plot.minX + plot.width * stairs.across(likely.upperBound)
            let thick: CGFloat = 9, middle = (from + to) / 2, long = max(thick, to - from)
            let bar = CGRect(x: min(middle - long / 2, size.width - long), y: plot.minY - thick / 2, width: long, height: thick)
            context.fill(Path(roundedRect: bar, cornerRadius: thick / 2), with: .color(Theme.line(0.26, strong: 0.55)))
            taken.append(bar)
            let text = words(Self.words(likely), bright: true), room = measure(text)
            if room.width <= size.width {
                let start = max(0, min(size.width - room.width, middle - room.width / 2))
                context.draw(text, at: CGPoint(x: start, y: bar.minY - room.height - 1), anchor: .topLeading)
            }
        }

        // The goal's ring, but for one the dot would run into on the last days.
        func circle(_ center: CGPoint, _ width: CGFloat) -> CGRect {
            CGRect(x: center.x - width / 2, y: center.y - width / 2, width: width, height: width)
        }
        let end = point(stairs.goal), now = stairs.now.map(point)
        if !stairs.reached, now.map({ hypot($0.x - end.x, $0.y - end.y) >= (Self.dot + Self.ring) / 2 + 2 }) ?? true {
            let place = circle(end, Self.ring)
            context.fill(Path(ellipseIn: place), with: .color(Theme.tile))
            context.stroke(Path(ellipseIn: place), with: .color(Theme.ink), lineWidth: 2)
            taken.append(place)
        }
        if let now {
            // A gap in the card's own color sets the dot off from the line.
            context.fill(Path(ellipseIn: circle(now, Self.dot + 5)), with: .color(Theme.tile))
            context.fill(Path(ellipseIn: circle(now, Self.dot)), with: .color(stairs.reached ? Theme.success : Theme.timer))
            taken.append(circle(now, Self.dot + 5))
        }

        // The first day stands at the bottom when no month is near it, so not on its step as well.
        let months = monthStarts
        func x(_ date: Date) -> CGFloat { plot.minX + plot.width * stairs.across(date) }
        let showsFirst = months.first.map { x($0) - plot.minX > 48 } ?? true

        // The day of each step, on the step as far as it reaches.
        for (index, step) in stairs.steps.enumerated() where index > 0 || !showsFirst {
            let place = point(stairs.place(step)), text = words(day(step.date), bright: !step.done), room = measure(text)
            let next = index + 1 < stairs.steps.count ? stairs.steps[index + 1] : nil
            // The last step done ends at the dot, the last one ahead at the goal.
            let stop = step.done && next?.done != true ? now?.x ?? place.x : next.map { point(stairs.place($0)).x } ?? end.x
            let spot = CGRect(x: place.x + 3, y: place.y - room.height - 3, width: room.width, height: room.height)
            // Clear of the goal's own line too.
            guard spot.maxX + 3 <= stop, spot.minY >= plot.minY, !taken.contains(where: { $0.intersects(spot) }) else { continue }
            context.draw(text, at: spot.origin, anchor: .topLeading)
            taken.append(spot)
        }

        // Along the bottom: the goal's day, then the months, and the first day when no month stands near it.
        let bottom = size.height - tall
        var days: [CGRect] = []
        func along(_ text: String, at x: CGFloat, bright: Bool = false) {
            let text = words(text, bright: bright), room = measure(text)
            let start = max(left, min(size.width - room.width, x - room.width / 2))
            let spot = CGRect(x: start, y: bottom, width: room.width, height: room.height)
            guard !days.contains(where: { $0.insetBy(dx: -8, dy: 0).intersects(spot) }) else { return }
            context.draw(text, at: spot.origin, anchor: .topLeading)
            days.append(spot)
        }
        along(day(stairs.goalDate), at: end.x, bright: true)
        if showsFirst, stairs.from < stairs.to { along(day(stairs.from), at: plot.minX) }
        for month in months.reversed() { along(month.formatted(.dateTime.month(.abbreviated)), at: x(month)) }
    }

    /// The first of each month on the graph.
    private var monthStarts: [Date] {
        let calendar = Calendar.log
        guard var month = calendar.dateInterval(of: .month, for: stairs.from)?.start else { return [] }
        var found: [Date] = []
        while month <= stairs.to, found.count < 120 {
            if month >= calendar.startOfDay(for: stairs.from) { found.append(month) }
            guard let next = calendar.date(byAdding: .month, value: 1, to: month) else { break }
            month = next
        }
        return found
    }
}
