import DossierCore
import SwiftUI

// A sideways swipe on Today's week brings in the next one or the one before (Henry's pick 15, 2026-12-25). The weeks lie
// in Apple's own paged scroll view: a finger that lands while one still glides catches it where it is and goes on from
// there, and the glide is no work for the page. Moved by the app itself, each quick swipe first had to run after the one
// before it (Henry, 2027-01-02: "it is laggy when i swipe quickly").

/// Which week stands on Today. Weeks count from this one: 1 is the next, -1 the last.
@MainActor @Observable final class WeekSlide {
    /// The place in the middle of the strip: its week, but for `stand`. It changes halfway from one to the next, and
    /// changed by the app it takes the strip along.
    fileprivate var place = 0
    /// The week the words over the tiles are of.
    private(set) var week = 0
    /// On the way back to this week from further off, that week stands right beside it.
    private var stand: Stand?
    private struct Stand: Equatable { let place, week: Int }
    @ObservationIgnored private var turn = 0

    /// Half a year ahead.
    static let ahead = 26

    fileprivate func week(at place: Int) -> Int {
        if let stand, stand.place == place { return stand.week }
        return place
    }

    /// The strip has another week in its middle.
    fileprivate func passed(_ now: Int) {
        guard place != now else { return }
        place = now
        // By itself: the words come in over the tiles, which the finger has.
        withAnimation(Theme.motion(.smooth(duration: 0.3), instant: true)) { week = week(at: now) }
    }

    /// A finger on the strip: what a tap on "This week" set off is over.
    fileprivate func taken() {
        turn += 1
        if stand != nil { stand = nil }
    }

    private func jump(to place: Int, as stand: Stand? = nil) {
        turn += 1
        var now = Transaction(animation: nil)
        now.disablesAnimations = true
        withTransaction(now) {
            self.stand = stand
            self.place = place
            week = week(at: place)
        }
    }

    /// "This week": the week showing leaves by the side it came from, however far off it is.
    fileprivate func goHome() {
        guard place != 0 else { return }
        guard !Theme.reduceMotion else { return jump(to: 0) }
        let side = place > 0 ? 1 : -1
        if side != place { jump(to: side, as: Stand(place: side, week: week)) }
        turn += 1
        let this = turn
        // Once that is drawn, which looks as it did before: the glide begins from beside this week, not from far off.
        CalmFrame.run {
            guard self.turn == this else { return }
            withAnimation(.smooth(duration: 0.35)) {
                self.place = 0
                self.week = 0
            } completion: {
                if self.turn == this, self.stand != nil { self.stand = nil }
            }
        }
    }

    /// Out of sight, or a new day: this week again.
    func reset() { if place != 0 { jump(to: 0) } }
}

/// The weeks on their strip. `tiles` draws one of them.
struct WeekPages<Tiles: View>: View {
    let slide: WeekSlide
    /// The weeks there are to see.
    let weeks: ClosedRange<Int>
    /// How far the tiles go on under the page's edge as they leave.
    let edge: CGFloat
    @ViewBuilder let tiles: (Int) -> Tiles

    /// Room over the tiles for today's check, which stands out over its corner.
    private static var over: CGFloat { 8 }

    var body: some View {
        ScrollView(.horizontal) {
            // Only the weeks in sight are laid out. At rest the next one begins where the page ends.
            LazyHStack(spacing: max(14, edge)) {
                ForEach(weeks, id: \.self) { place in
                    WeekPage(slide: slide, place: place, tiles: tiles)
                        .containerRelativeFrame(.horizontal)
                }
            }
            .scrollTargetLayout()
            .padding(.vertical, Self.over)
        }
        .contentMargins(.horizontal, edge, for: .scrollContent)
        .scrollTargetBehavior(.viewAligned(limitBehavior: .alwaysByOne))
        .scrollIndicators(.hidden)
        .scrollPosition(id: Binding { slide.place } set: { if let place = $0 { slide.passed(place) } }, anchor: .center)
        .onScrollPhaseChange { _, phase in if phase == .interacting { slide.taken() } }
        .padding(.horizontal, -edge)
        .padding(.vertical, -Self.over)
        .background { WeekRoom() }
        .accessibilityElement(children: .contain)
    }
}

/// Alone in reading which week stands in for another.
private struct WeekPage<Tiles: View>: View {
    let slide: WeekSlide
    let place: Int
    let tiles: (Int) -> Tiles
    var body: some View { tiles(slide.week(at: place)) }
}

/// The words over a week that isn't this one. Alone in reading which week shows, with `changed`: the tiles are not drawn
/// again for it in the middle of a swipe.
struct WeekWords: View {
    let slide: WeekSlide
    let days: (Int) -> [WeekDay]
    let today: DayDate
    let changed: () -> Void

    var body: some View {
        let week = slide.week
        VStack(spacing: 0) {
            if week != 0 {
                WeekBar(slide: slide, days: days(week), today: today)
                    .padding(.bottom, 10)
                    .transition(Theme.unfold)
            }
        }
        .onChange(of: week) { _, _ in changed() }
    }
}

/// "January 3 to 9", and the way back.
struct WeekBar: View {
    let slide: WeekSlide
    let days: [WeekDay]
    let today: DayDate

    var body: some View {
        let title = Self.title(days, today: today)
        HStack(spacing: 12) {
            Text(title)
                .font(.headline)
                .fontDesign(.rounded)
                .rolls(title)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            Button("This week") { slide.goHome() }
                .buttonStyle(.glassCapsule)
                .fixedSize()
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    /// "January 3 to 9", "December 27 to January 2", "3 to 9 January" where the day comes first. The year only for a
    /// week far off.
    static func title(_ days: [WeekDay], today: DayDate) -> String {
        guard let first = days.first?.date, let last = days.last?.date else { return "" }
        func words(_ day: DayDate) -> String { day.date().formatted(.dateTime.month(.wide).day()) }
        let span: String
        if first.month != last.month {
            span = "\(words(first)) to \(words(last))"
        } else if words(first).first?.isNumber == true {
            span = "\(first.day) to \(words(last))"
        } else {
            span = "\(words(first)) to \(last.day)"
        }
        let far = abs(last.date().timeIntervalSince(today.date())) > 300 * 24 * 3600
        return far ? "\(span), \(last.year)" : span
    }
}

/// Keeps the tabs from being paged here. Not while a day is open: a sideways swipe over that still changes tabs.
private struct WeekRoom: View {
    @Environment(DayPeek.self) private var peek
    var body: some View {
        if peek.week == nil { Color.clear.reservesHorizontalDrag() }
    }
}

extension AppModel {
    /// The weeks Today's strip can show: from the first workout's to half a year on.
    var weeksToShow: ClosedRange<Int> {
        let first = history.map(\.date).min() ?? todayDate
        let from = firstDayOfWeek(min(first, todayDate)).date(), to = firstDayOfWeek(todayDate).date()
        let back = Calendar.log.dateComponents([.day], from: from, to: to).day ?? 0
        return -(back / 7)...WeekSlide.ahead
    }
}
