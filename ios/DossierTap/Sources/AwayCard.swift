import DossierCore
import SwiftUI

// Time away (Henry's pick 13, 2026-12-25): Edit plan > Going away picks the first and last day of a trip. Through it Today says
// Away, the week shows it, and the workouts wait behind it (`goingAway` in Away.swift).

/// Picks the first and last day of a trip, or moves those of `trip`. The first day starts on the day the card was opened
/// for, so choosing the last one is enough. Once a trip has begun, only its last day can move.
struct AwayCard: View {
    /// The trip being changed.
    let trip: ClosedRange<DayDate>?
    /// Handed what the trip changes, for when the card is gone.
    let leave: (@escaping () -> Void) -> Void
    @EnvironmentObject private var model: AppModel
    @CloseCard private var dismiss
    @State private var start: DayDate
    @State private var until: DayDate?
    /// The day the month sets.
    @State private var choosing = End.last
    /// The month showing, as year * 12 + month - 1.
    @State private var month: Int
    @State private var way = PageWay()
    private let calendar = Calendar.log

    /// The longest trip, in days.
    private static let longest = 365

    private enum End { case first, last }

    init(start: DayDate, trip: ClosedRange<DayDate>? = nil, leave: @escaping (@escaping () -> Void) -> Void) {
        _start = State(initialValue: start)
        self.trip = trip
        self.leave = leave
        let shown = trip?.upperBound ?? start
        _until = State(initialValue: trip?.upperBound)
        _month = State(initialValue: Self.index(shown))
    }

    private static func index(_ day: DayDate) -> Int { day.year * 12 + day.month - 1 }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.group) {
            CardBar(title: "Away", closeLabel: "Cancel", close: { dismiss() }, confirmEnabled: until != nil, confirm: save)
            words
            VStack(spacing: 4) {
                monthBar
                weekdays
                days
                    .turnsPage(month, way)
                    .holdsPages(way, margin: 8)
            }
            .padding(.horizontal, 12)
            .padding(.top, 6)
            .padding(.bottom, 10)
            .background(Theme.tile, in: Theme.squircle)
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
            if let trip {
                Button(trip.lowerBound > model.todayDate ? "Cancel this trip" : "I’m back", action: takeBack)
                    .buttonStyle(.glassSquircle).felt()
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .padding(.horizontal, 20)
        .padding(.top, 22)
        .padding(.bottom, 20)
        .frame(maxWidth: .infinity)
        .cardSurface()
        .sensoryFeedback(.selection, trigger: [start, until])
    }

    // MARK: What it says

    private var words: some View {
        let next = waiting
        return VStack(alignment: .leading, spacing: Theme.group) {
            HStack(spacing: Theme.group) {
                end(.first, "First day", begun ? trip?.lowerBound : start)
                end(.last, "Last day", until)
            }
            .fixedSize(horizontal: false, vertical: true)
            Text(next)
                .font(.body)
                .rolls(next)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// One of the trip's two days. A tap has the month set it; the ring shows which one it sets.
    private func end(_ which: End, _ title: String, _ day: DayDate?) -> some View {
        let fixed = which == .first && begun
        let value = day.map { $0.date().formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()) } ?? "Choose"
        return Button { choose(which) } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.footnote.weight(.semibold)).foregroundStyle(Theme.mid)
                Text(value).font(.title3.bold()).fontDesign(.rounded).monospacedDigit().rolls(value)
                    .foregroundStyle(fixed ? Theme.mid : Theme.text)
            }
            .fixedSize(horizontal: false, vertical: true)
            .multilineTextAlignment(.leading)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(Theme.tile, in: Theme.squircleSmall)
            .modifier(TypingRing(on: choosing == which))
            .contentShape(Theme.squircleSmall)
        }
        .buttonStyle(.press)
        .disabled(fixed)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(day.map(AwayText.day) ?? "Not chosen")
        .accessibilityAddTraits(choosing == which ? [.isButton, .isSelected] : .isButton)
    }

    /// The trip being changed has days behind it: its first day is past.
    private var begun: Bool { trip.map { $0.lowerBound < model.firstFreeDay } ?? false }

    private func choose(_ which: End) {
        withAnimation(Theme.snappy) { choosing = which }
        // To the month that day is in.
        let shown = Self.index(which == .first ? start : until ?? start)
        guard shown != month else { return }
        way.forward = shown > month
        withAnimation(Theme.snappy) { month = shown }
    }

    private func take(_ day: DayDate) {
        withAnimation(Theme.snappy) {
            guard choosing == .first else { until = day; return }
            start = day
            if let last = until, last < day || last > day.adding(days: Self.longest - 1) { until = nil }
            // On to the last day when that is still to choose.
            if until == nil { choosing = .last }
        }
    }

    /// "Pull waits for you on Monday."
    private var waiting: String {
        guard let until else { return "Your workouts wait until you’re back." }
        guard let next = model.workoutAfterTrip(from: start, until: until, moving: trip) else { return "Your workouts wait until you’re back." }
        // The weekday says it all on the day after the trip.
        let day = next.day == until.adding(days: 1) ? next.day.date().formatted(.dateTime.weekday(.wide)) : AwayText.day(next.day)
        return "\(next.name) waits for you on \(day)."
    }

    // MARK: The month

    private var first: DayDate { DayDate(year: month / 12, month: month % 12 + 1, day: 1) }
    /// The days the month can set now: a first day from today on, a last day from the first one on.
    private var range: ClosedRange<DayDate> {
        let from = choosing == .first ? model.firstFreeDay : start
        return from...from.adding(days: Self.longest - 1)
    }

    private var monthBar: some View {
        let title = first.date().formatted(.dateTime.month(.wide).year())
        return HStack {
            turn(-1, "chevron.left", "Previous month")
            Spacer(minLength: 0)
            Text(title).font(.headline).fontDesign(.rounded).rolls(title, alignment: .center)
            Spacer(minLength: 0)
            turn(1, "chevron.right", "Next month")
        }
        .foregroundStyle(Theme.text)
    }

    private func turn(_ by: Int, _ symbol: String, _ label: String) -> some View {
        Button {
            way.forward = by > 0
            withAnimation(Theme.snappy) { month += by }
        } label: {
            Image(systemName: symbol).font(.body.weight(.semibold)).frame(width: Theme.tap, height: Theme.tap)
                .contentShape(Rectangle())
        }
        .buttonStyle(.press)
        .disabled(!(Self.index(range.lowerBound)...Self.index(range.upperBound)).contains(month + by))
        .accessibilityLabel(label)
    }

    private var weekdays: some View {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols, from = calendar.firstWeekday - 1
        let ordered = Array(symbols[from...] + symbols[..<from])
        return HStack(spacing: 0) {
            ForEach(Array(ordered.enumerated()), id: \.offset) { _, symbol in
                Text(symbol).font(.caption.weight(.semibold)).foregroundStyle(Theme.mid).frame(maxWidth: .infinity)
            }
        }
        .accessibilityHidden(true)
    }

    /// Always six weeks high, so the arrows stay under the finger from month to month.
    private var days: some View {
        let count = calendar.range(of: .day, in: .month, for: first.date())?.count ?? 30
        let lead = (first.weekday(calendar) - calendar.firstWeekday + 7) % 7
        return VStack(spacing: 0) {
            ForEach(0..<6, id: \.self) { row in
                HStack(spacing: 0) {
                    ForEach(0..<7, id: \.self) { column in
                        let day = row * 7 + column - lead + 1
                        if (1...count).contains(day) {
                            cell(DayDate(year: first.year, month: first.month, day: day))
                        } else {
                            Color.clear.frame(maxWidth: .infinity).frame(height: 42)
                        }
                    }
                }
            }
        }
    }

    private func cell(_ day: DayDate) -> some View {
        let open = range.contains(day)
        // A trip that has begun shows all of its days, and only its last one as set here.
        let first = begun ? trip?.lowerBound ?? start : start
        let ends = day == until || (day == start && !begun)
        let away = until.map { day >= first && day <= $0 } ?? (day == start)
        return Button {
            take(day)
        } label: {
            Text("\(day.day)")
                .font(.body.weight(open ? .semibold : .regular))
                .monospacedDigit()
                .foregroundStyle(ends ? Theme.onText : open ? Theme.text : Theme.mid)
                .frame(width: 38, height: 38)
                .background {
                    if ends {
                        Circle().fill(Theme.text).transition(Theme.grow())
                    } else if away {
                        Circle().fill(Theme.text.opacity(0.16)).transition(Theme.grow())
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 42)
                .contentShape(Rectangle())
        }
        .buttonStyle(.press)
        .disabled(!open)
        .accessibilityLabel(AwayText.day(day) + (away ? ", away" : ""))
        .accessibilityAddTraits(ends ? .isSelected : [])
    }

    // MARK: Saving

    private func save() {
        guard let until else { return }
        let app = model, start = self.start, trip = self.trip
        leaveThen { withAnimation(Theme.spring) { app.goAway(from: start, until: until, moving: trip) } }
    }

    private func takeBack() {
        guard let trip else { return }
        let app = model, day = max(trip.lowerBound, model.todayDate)
        leaveThen { withAnimation(Theme.spring) { app.backEarly(on: day) } }
    }

    private func leaveThen(_ change: @escaping () -> Void) {
        dismiss { [leave] in leave(change) }
    }
}

enum AwayText {
    /// "Sunday, January 3"
    static func day(_ day: DayDate) -> String {
        day.date().formatted(.dateTime.weekday(.wide).month(.wide).day())
    }

    /// "Back Monday, January 4": the day after a trip.
    static func back(_ trip: ClosedRange<DayDate>) -> String { "Back " + day(trip.upperBound.adding(days: 1)) }
}

/// Beside "Away" on Today: changes the trip's days.
struct AwayButton: View {
    let trip: ClosedRange<DayDate>
    @PageModel private var model: AppModel
    @State private var open = false

    var body: some View {
        Button { open = true } label: {
            Image(systemName: "airplane")
                .font(.body.weight(.semibold))
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .foregroundStyle(Theme.text)
                .frame(width: Theme.tap, height: Theme.tap)
                .background(Theme.tile, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.press)
        .accessibilityLabel("Change your time away")
        .cardCover(isPresented: $open) {
            AwayCard(start: model.todayDate, trip: trip) { $0() }.environmentObject(model)
        }
    }
}

/// In place of the plan on Today while away: when it ends, and what comes then. A tap changes the trip.
struct AwayTile: View {
    let trip: ClosedRange<DayDate>
    @PageModel private var model: AppModel
    @State private var open = false

    var body: some View {
        let back = AwayText.back(trip), next = self.next
        Button { open = true } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(back).font(.title3.bold()).fontDesign(.rounded).rolls(back)
                    .fixedSize(horizontal: false, vertical: true)
                if let next {
                    Text(next).font(.body).rolls(next).fixedSize(horizontal: false, vertical: true)
                }
            }
            .multilineTextAlignment(.leading)
            .foregroundStyle(Theme.text)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.press)
        .accessibilityHint("Changes your days away")
        .cardCover(isPresented: $open) {
            AwayCard(start: model.todayDate, trip: trip) { $0() }.environmentObject(model)
        }
    }

    /// "Pull is next."
    private var next: String? {
        guard let next = model.nextWorkout(after: trip.upperBound) else { return nil }
        return next.day == trip.upperBound.adding(days: 1) ? "\(next.name) is next."
            : "\(next.name) is next, on \(AwayText.day(next.day))."
    }
}

/// At the end of Edit plan. `leave` closes the editor and then makes the change.
struct GoingAwayButton: View {
    let date: DayDate
    let leave: (@escaping () -> Void) -> Void
    @EnvironmentObject private var model: AppModel
    @State private var open = false

    var body: some View {
        let trip = model.trip(on: date)
        Button(trip.map { "Away until \($0.upperBound.date().formatted(.dateTime.month(.wide).day()))" } ?? "Going away",
               systemImage: "airplane") { open = true }
            .buttonStyle(.glassSquircle)
            .accessibilityHint(trip == nil ? "Chooses the first and last day of a trip" : "Changes or ends the trip")
            .cardCover(isPresented: $open, pageStays: true) {
                AwayCard(start: max(trip?.lowerBound ?? date, model.firstFreeDay), trip: trip, leave: leave)
                    .environmentObject(model)
            }
    }
}
