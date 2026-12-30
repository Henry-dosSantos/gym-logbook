import DossierCore
import SwiftUI

// Time away (Henry's pick 13, 2026-12-25): Edit plan > Going away picks the last day of a trip. Until then Today says
// Away, the week shows it, and the workouts wait behind it (`goingAway` in Away.swift).

/// Picks the last day of a trip that begins on `start`, or moves the last day of `trip`.
struct AwayCard: View {
    let start: DayDate
    /// The trip being changed.
    let trip: ClosedRange<DayDate>?
    /// Handed what the trip changes, for when the card is gone.
    let leave: (@escaping () -> Void) -> Void
    @EnvironmentObject private var model: AppModel
    @CloseCard private var dismiss
    @State private var until: DayDate?
    /// The month showing, as year * 12 + month - 1.
    @State private var month: Int
    @State private var way = PageWay()
    private let calendar = Calendar.log

    /// The longest trip, in days.
    private static let longest = 365

    init(start: DayDate, trip: ClosedRange<DayDate>? = nil, leave: @escaping (@escaping () -> Void) -> Void) {
        self.start = start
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
                    .buttonStyle(.glassSquircle)
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .padding(.horizontal, 20)
        .padding(.top, 22)
        .padding(.bottom, 20)
        .frame(maxWidth: .infinity)
        .cardSurface()
        .sensoryFeedback(.selection, trigger: until)
    }

    // MARK: What it says

    private var words: some View {
        let title = until.map { "Until \(AwayText.day($0))" } ?? "Pick your last day away"
        let next = waiting
        return VStack(alignment: .leading, spacing: 4) {
            if start > model.todayDate {
                Text("From \(AwayText.day(start))")
                    .font(.subheadline.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(title)
                .font(.title2.bold())
                .fontDesign(.rounded)
                .rolls(title, past: Theme.lines)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text(next)
                .font(.body)
                .rolls(next, past: Theme.lines)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// "Pull waits for you on Monday."
    private var waiting: String {
        guard let until else { return "Your workouts wait until you’re back." }
        guard let next = model.workoutAfterTrip(from: start, until: until) else { return "Your workouts wait until you’re back." }
        // The weekday says it all on the day after the trip.
        let day = next.day == until.adding(days: 1) ? next.day.date().formatted(.dateTime.weekday(.wide)) : AwayText.day(next.day)
        return "\(next.name) waits for you on \(day)."
    }

    // MARK: The month

    private var first: DayDate { DayDate(year: month / 12, month: month % 12 + 1, day: 1) }
    private var last: DayDate { start.adding(days: Self.longest - 1) }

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
        .disabled(!(Self.index(start)...Self.index(last)).contains(month + by))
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
        let open = day >= start && day <= last
        let ends = day == until
        let away = until.map { day >= start && day < $0 } ?? (day == start)
        return Button {
            withAnimation(Theme.snappy) { until = day }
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
        let app = model, start = self.start
        leaveThen { withAnimation(Theme.spring) { app.goAway(from: start, until: until) } }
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

/// Beside "Away" on Today: changes the trip's last day.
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
        .buttonStyle(.fluid)
        .accessibilityLabel("Change your time away")
        .cardCover(isPresented: $open) {
            AwayCard(start: model.todayDate, trip: trip) { $0() }.environmentObject(model)
        }
    }
}

/// In place of the plan on Today while away: when it ends, and what comes then. A tap changes the last day.
struct AwayTile: View {
    let trip: ClosedRange<DayDate>
    @PageModel private var model: AppModel
    @State private var open = false

    var body: some View {
        let back = AwayText.back(trip), next = self.next
        Button { open = true } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(back).font(.title3.bold()).fontDesign(.rounded).rolls(back, past: Theme.lines)
                    .fixedSize(horizontal: false, vertical: true)
                if let next {
                    Text(next).font(.body).rolls(next, past: Theme.lines).fixedSize(horizontal: false, vertical: true)
                }
            }
            .multilineTextAlignment(.leading)
            .foregroundStyle(Theme.text)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.press)
        .accessibilityHint("Changes your last day away")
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
            .accessibilityHint(trip == nil ? "Picks the last day of a trip" : "Changes or ends the trip")
            .cardCover(isPresented: $open, pageStays: true) {
                AwayCard(start: max(trip?.lowerBound ?? date, model.firstFreeDay), trip: trip, leave: leave)
                    .environmentObject(model)
            }
    }
}
