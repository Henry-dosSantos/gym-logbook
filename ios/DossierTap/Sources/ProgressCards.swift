import DossierCore
import SwiftUI

// The Goals section at the top of Progress, and an exercise page's best weight for each rep count.

/// How a goal stands: worked out once, for the exercise page's card and for the row on Progress.
struct GoalStanding {
    let status: GoalStatus
    /// The latest session on the goal's own measure, in the log's units. Nil before one counts.
    let latest: ProgressPoint?
    /// How far along the bar the lift is, from where it stood three months ago to the goal.
    let progress: Double
    /// The sessions the bar covers and the goal, at the goal's own reps and in the log's units. Below zero for an
    /// assisted exercise.
    private let sessions: [GoalSteps.Moment]
    private let target: Double
    private let day: Date
    private let reachedOn: Date?
    private let today: Date
    /// A goal in reps or time: nothing here is a weight.
    private let counts: RepsOf?

    /// `points`: the exercise's sessions the goal goes by (`ChartData.sessions(for:)`), not yet on its measure.
    init(_ goal: Goal, points: [ProgressPoint], now: Date) {
        let measured = pacePoints(points, goal)
        status = goalStatus(goal, goalPoints(points, goal), pace: measured, now)
        latest = measured.last
        (sessions, target) = goalMoments(goal, points, now: now, calendar: .current)
        day = goal.date
        reachedOn = goal.reachedOn
        today = now
        counts = goal.repsOf
        let base = sessions.first?.value ?? 0, span = target - base
        progress = status == .reached ? 1 : span > 0 ? min(1, max(0, ((sessions.last?.value ?? base) - base) / span)) : 0
    }

    /// The bar's stops in the unit shown.
    func steps(scale: WeightScale, units: String) -> GoalSteps {
        func shown(_ value: Double) -> Double { counts != nil ? value : scale.shown(value) }
        return GoalSteps(sessions: sessions.map { .init(date: $0.date, value: shown($0.value), estimated: $0.estimated) }, goal: shown(target),
                         by: day, reached: status == .reached, reachedOn: reachedOn, today: today,
                         units: counts == .time ? GoalSteps.time : counts != nil ? GoalSteps.reps : units)
    }

    /// "205 now" (`short`) or "205 \u{00D7} 5 now". A set of other reps than the goal's stands where it is worth at the
    /// goal's: "290 \u{00D7} 4 \u{2248} 316 \u{00D7} 1" for a goal of 1. Nil before a session counts.
    func nowWords(_ goal: Goal, scale: WeightScale, units: String, assisted: Bool, short: Bool = false) -> String? {
        guard let set = latest.map({ scale.set($0.best) }) else { return nil }
        if let counts { return "\(short && counts != .time ? set.countText : set.repsPhrase) now" }
        let asked = goal.set(assisted: assisted).countText
        if assisted || set.countText == asked { return (short && set.countText == asked ? set.weightText ?? Format.short(set) : Format.short(set)) + " now" }
        let steps = self.steps(scale: scale, units: units)
        guard let worth = steps.now else { return Format.short(set) + " now" }
        return "\(Format.short(set)) \u{2248} \(steps.label(worth)) \u{00D7} \(asked)"
    }

    /// "3", or "under 1", as the goal's own sheet says it.
    static func weekly(_ load: Double, scale: WeightScale) -> String {
        let shown = scale.shown(load)
        return shown < 1 ? "under 1" : jsNumber(shown.rounded(.up))
    }

    /// "2 reps a month", or "a week" once it is one or more a week. Rounded up like the weights, but for a sliver.
    /// A goal in time: "10 sec a week".
    static func amount(perWeek: Double, _ kind: RepsOf) -> String {
        let weekly = perWeek >= 0.95, amount = max(1, Int(((weekly ? perWeek : perWeek * 52 / 12) - 0.2).rounded(.up)))
        let words = kind == .time ? SetMeasure.seconds(Double(amount)).phrase : Format.reps(amount)
        return "\(words) a \(weekly ? "week" : "month")"
    }

    /// "3 reps to go", "15 sec to go".
    static func toGo(_ left: Double, _ kind: RepsOf) -> String {
        if kind == .time { return SetMeasure.seconds(max(1, left.rounded(.up))).phrase + " to go" }
        return SetInput(weight: nil, count: max(0.5, (left * 2).rounded() / 2)).repsPhrase + " to go"
    }

    /// "On pace", "Behind · 3 lb a week needed": pounds of the goal's own weight (`Goal.share`), not of
    /// the estimated max it is worth.
    static func words(_ status: GoalStatus, share: Double, scale: WeightScale, units: String, assisted: Bool, counts: RepsOf?) -> String {
        if let counts {
            if case let .behind(perWeek) = status { return "Behind \u{00B7} \(amount(perWeek: perWeek, counts)) needed" }
            if case let .past(left?) = status { return "\(toGo(left, counts)). The date has passed." }
        }
        switch status {
        case .reached: return "Reached"
        case .onPace: return "On pace"
        case let .behind(perWeek):
            return "Behind \u{00B7} \(weekly(perWeek * share, scale: scale)) \(units) \(assisted ? "less " : "")a week needed"
        case let .past(toGo):
            guard let toGo else { return "The date has passed." }
            // Whole pounds or half kilos, and never "0 to go".
            let step = units == "kg" ? 0.5 : 1
            let left = max(step, (scale.shown(toGo) / step).rounded() * step)
            return "\(jsNumber(left)) \(units) \(assisted ? "less help" : "to go"). The date has passed."
        case .noTrend: return "Not enough data yet"
        }
    }
}

/// One goal on Progress: the exercise and what is asked of it, the bar, then the lift now and how it is going.
struct GoalRow: View {
    let name: String
    let goal: Goal
    let standing: GoalStanding
    let scale: WeightScale
    let units: String
    let assisted: Bool

    private var reached: Bool { standing.status == .reached }

    private var asked: String {
        let set = scale.set(goal.set(assisted: assisted))
        if goal.repsOf != nil { return Format.set(set) }
        guard let weight = Format.weight(set, units: units) else { return "\(set.repsPhrase), no help" }
        return "\(weight) \u{00D7} \(set.countText)"
    }

    /// Read out only: the bar's end shows it. A goal that was reached has no day to be reached by.
    private var day: String { reached ? "" : " by \(goal.date.formatted(.dateTime.month(.abbreviated).day()))" }

    private var now: String? { standing.nowWords(goal, scale: scale, units: units, assisted: assisted) }

    private var words: String { GoalStanding.words(standing.status, share: assisted ? 1 : goal.share, scale: scale, units: units, assisted: assisted, counts: goal.repsOf) }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            // A long name takes the line for itself.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    title.fixedSize()
                    Spacer(minLength: 0)
                    target.fixedSize()
                }
                VStack(alignment: .leading, spacing: 2) {
                    title
                    target
                }
            }
            let steps = standing.steps(scale: scale, units: units)
            VStack(spacing: 4) {
                GoalBar(progress: standing.progress, reached: reached, steps: steps)
                GoalWeights(steps: steps, assisted: assisted)
            }
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    if let now {
                        Text(now).fixedSize()
                        Spacer(minLength: 0)
                    }
                    Text(words).foregroundStyle(Theme.mid).fixedSize()
                }
                VStack(alignment: .leading, spacing: 2) {
                    if let now { Text(now) }
                    Text(words).foregroundStyle(Theme.mid)
                }
            }
            .font(.subheadline.weight(.medium).monospacedDigit())
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name), goal \(asked.replacingOccurrences(of: "\u{00D7}", with: "for"))\(day)"
                            + (now.map { ", \($0.replacingOccurrences(of: "\u{00D7}", with: "for").replacingOccurrences(of: "\u{2248}", with: "is about"))" } ?? "")
                            + ". \(words.replacingOccurrences(of: " \u{00B7}", with: ","))")
    }

    private var title: some View { Text(name).font(.body.weight(.semibold)) }

    private var target: some View {
        Text(asked)
            .font(.subheadline.weight(.medium).monospacedDigit())
    }
}

/// The heaviest weight done for at least 1 to 10 reps, a tile each. Orange: set in the last 30 days. A tap opens the
/// day it was done.
struct RepBestsCard: View {
    let bests: [RepBest]
    let scale: WeightScale
    let units: String
    let assisted: Bool
    /// Tiles in a row at the usual text sizes.
    let columns: Int
    /// The day a log entry was done.
    let date: (Int) -> Date?
    let now: Date
    let open: (Int) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    private func isNew(_ best: RepBest) -> Bool {
        guard let day = date(best.entry),
              let since = Calendar.current.date(byAdding: .day, value: -30, to: Calendar.current.startOfDay(for: now)) else { return false }
        return day >= since
    }

    /// "315", or "0" for an assisted exercise done with no help.
    private func number(_ best: RepBest) -> String { jsNumber(scale.shown(best.set.weight?.value ?? 0)) }

    private var each: Bool { bests.contains { $0.set.pair } }

    /// More than one row's worth is split evenly: six tiles stand three and three, not five and one. With large words a
    /// number like 156.49 needs a wider tile than a fifth.
    private var inARow: Int {
        if typeSize.isAccessibilitySize { return 2 }
        let most = typeSize > .xLarge && bests.contains { number($0).count > 4 } ? min(columns, 4) : columns
        guard bests.count > most else { return most }
        let rows = (bests.count + most - 1) / most
        return (bests.count + rows - 1) / rows
    }

    var body: some View {
        let fresh = Set(bests.filter(isNew).map(\.reps))
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(assisted ? "Least help for each rep count" : "Best for each rep count")
                    .font(.headline)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Text(each ? "\(units) each" : units)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Theme.mid)
                    .fixedSize()
            }
            .padding(.horizontal, 2)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: inARow),
                      spacing: 6) {
                ForEach(bests, id: \.reps) { best in
                    Button { open(best.entry) } label: { tile(best, new: fresh.contains(best.reps)) }
                        .buttonStyle(.fluid)
                        .accessibilityLabel(spoken(best, new: fresh.contains(best.reps)))
                        .accessibilityHint("Opens that workout in History")
                        .accessibilityIdentifier("progress.repbest")
                        .transition(Theme.grow())
                }
            }
            if !fresh.isEmpty {
                Text("Orange: set in the last 30 days")
                    .font(.footnote)
                    .foregroundStyle(Theme.mid)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 2)
                    .transition(Theme.unfold)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.tile, in: Theme.squircle)
        .animation(Theme.snappy, value: bests)
        .animation(Theme.snappy, value: units)
    }

    private func tile(_ best: RepBest, new: Bool) -> some View {
        VStack(spacing: 1) {
            Text(Format.reps(best.reps))
                .font(.caption.weight(.medium))
            Text(number(best))
                .font(.title3.bold())
                .fontDesign(.rounded)
                .monospacedDigit()
                .contentTransition(.numericText())
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .padding(.horizontal, 4)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, minHeight: 56)
        .picked(new, in: Theme.squircleSmall, off: Theme.text.opacity(0.1), fill: Theme.restOverFill, ink: Theme.finished)
        .overlay {
            if new { Theme.squircleSmall.strokeBorder(Theme.finished, lineWidth: 1.5).transition(Theme.sweep) }
        }
        .contentShape(Theme.squircleSmall)
    }

    private func spoken(_ best: RepBest, new: Bool) -> String {
        let day = date(best.entry).map { ", \($0.formatted(.dateTime.month(.wide).day().year()))" } ?? ""
        return "\(Format.reps(best.reps)), \(number(best)) \(units)\(best.set.pair ? " each" : "")\(day)\(new ? ", new" : "")"
    }
}
