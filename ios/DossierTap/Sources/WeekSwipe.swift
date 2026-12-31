import DossierCore
import SwiftUI
import UIKit

// A sideways swipe on Today's week brings in the next one or the one before (Henry's pick 15, 2026-12-25). The tiles go
// with the finger and the other week comes in behind them; above them a line then says which week it is, with a way
// back. Only this week is ever laid out until a finger is on its way across.

/// Which week stands on Today, and where the weeks are while one gives way to the next. Weeks count from this one: 1 is
/// the next, -1 the last.
@MainActor @Observable final class WeekSlide {
    /// The place showing: its week, but for `Stand`.
    private(set) var page = 0
    /// The places with tiles in them: one at rest, the two that share the strip on the way.
    private(set) var drawn = [0]
    /// Between two whole numbers while a finger or a glide is on its way. Read only by `SlidOver`, so that nothing is
    /// drawn again as it changes.
    fileprivate var place: CGFloat = 0
    /// On the way back to this week from further off, that week stands right beside it.
    private var stand: Stand?
    private struct Stand: Equatable { let place, week: Int }
    /// From one week to the next, in points.
    @ObservationIgnored fileprivate var span: CGFloat = 360
    /// The weeks there are to see.
    @ObservationIgnored fileprivate var range = 0...0
    /// Counts movements, so the end of an earlier one can't cut into a later one.
    @ObservationIgnored private var turn = 0

    /// Half a year ahead.
    static let ahead = 26
    private static let curve = Animation.timingCurve(0.2, 0.75, 0.25, 1, duration: 0.3)

    /// The week showing.
    var week: Int { week(at: page) }

    func week(at place: Int) -> Int {
        if let stand, stand.place == place { return stand.week }
        return place
    }

    private func draw(_ places: ClosedRange<Int>) {
        let next = Set(drawn).union(places).filter(range.contains).sorted()
        if next != drawn { drawn = next }
    }

    fileprivate func follow(_ dx: CGFloat) {
        turn += 1
        if stand != nil { stand = nil }
        var to = CGFloat(page) - min(1, max(-1, dx / max(1, span)))
        // Past the first or the last week it gives a little and no more.
        let low = CGFloat(range.lowerBound), high = CGFloat(range.upperBound)
        if to < low { to = low + rubber((to - low) * span, room: 90) / span }
        if to > high { to = high + rubber((to - high) * span, room: 90) / span }
        draw(Int(to.rounded(.down))...Int(to.rounded(.up)))
        place = to
    }

    /// `way`: 1 to the next week, -1 to the one before, 0 back to where it was. `speed`: the finger's, points a second to
    /// the right.
    fileprivate func settle(_ way: Int, speed: CGFloat = 0) {
        if way == 0, drawn.count == 1, place == CGFloat(page) { return }
        let next = min(range.upperBound, max(range.lowerBound, page + way))
        glide(to: next, by: .letGo(left: CGFloat(next) - place, speed: -speed / max(1, span)))
    }

    private func glide(to next: Int, by curve: Animation? = nil) {
        turn += 1
        let this = turn
        draw(min(page, next)...max(page, next))
        withAnimation(curve ?? Self.curve) {
            page = next
            place = CGFloat(next)
        } completion: {
            guard self.turn == this else { return }
            if self.stand != nil { self.stand = nil }
            if self.drawn != [next] { self.drawn = [next] }
        }
    }

    /// Without a slide, under Reduce Motion.
    fileprivate func step(_ way: Int) { jump(to: min(range.upperBound, max(range.lowerBound, page + way))) }

    private func jump(to week: Int) {
        turn += 1
        stand = nil
        page = week
        place = CGFloat(week)
        drawn = [week]
    }

    /// "This week": the week showing leaves by the side it came from, however far off it is.
    fileprivate func goHome() {
        guard page != 0 else { return }
        guard !Theme.reduceMotion else { return jump(to: 0) }
        let far = Stand(place: page > 0 ? 1 : -1, week: week)
        jump(to: far.place)
        stand = far
        let this = turn
        // Once that is drawn, which looks as it did before: the glide begins from beside this week, not from far off.
        CalmFrame.run { if self.turn == this { self.glide(to: 0) } }
    }

    /// Out of sight, or a new day: this week again.
    func reset() { if page != 0 || drawn != [0] { jump(to: 0) } }
}

/// The weeks on their strip. `tiles` draws one of them.
struct WeekPages<Tiles: View>: View {
    let slide: WeekSlide
    @ViewBuilder let tiles: (Int) -> Tiles

    /// Clear space between two weeks.
    private static var gap: CGFloat { 14 }

    var body: some View {
        let moving = slide.drawn.count > 1
        ZStack(alignment: .topLeading) {
            ForEach(slide.drawn, id: \.self) { place in
                tiles(slide.week(at: place))
                    .modifier(Stands(slide: slide, at: place))
                    .accessibilityHidden(place != slide.page)
                    .transition(.identity)
            }
        }
        .modifier(SlidOver(slide: slide))
        .mask {
            // At rest nothing is cut: today's check stands out over its corner.
            HStack(spacing: 0) {
                LinearGradient(colors: [.black.opacity(moving ? 0 : 1), .black], startPoint: .leading, endPoint: .trailing)
                    .frame(width: 14)
                Rectangle()
                LinearGradient(colors: [.black, .black.opacity(moving ? 0 : 1)], startPoint: .leading, endPoint: .trailing)
                    .frame(width: 14)
            }
            .padding(.horizontal, -8)
            .padding(.vertical, -20)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { slide.span = $0 + Self.gap }
    }
}

/// A week in its place on the strip.
private struct Stands: ViewModifier {
    let slide: WeekSlide
    let at: Int
    func body(content: Content) -> some View { content.offset(x: CGFloat(at) * slide.span) }
}

/// The whole strip where the finger or the glide has it.
private struct SlidOver: ViewModifier {
    let slide: WeekSlide
    func body(content: Content) -> some View { content.offset(x: -slide.place * slide.span) }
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

extension View {
    /// A sideways swipe anywhere on this turns the week. `began` says which weeks there are, as a finger sets off.
    func swipesWeeks(_ slide: WeekSlide, began: @escaping () -> ClosedRange<Int>) -> some View {
        contentShape(Rectangle())
            .gesture(WeekSwipe(slide: slide, began: began))
            .background { WeekRoom() }
            .accessibilityElement(children: .contain)
            .accessibilityScrollAction { edge in
                guard edge == .leading || edge == .trailing else { return }
                slide.range = began()
                slide.step(edge == .trailing ? 1 : -1)
            }
    }
}

/// Keeps the tabs from being paged here. Not while a day is open: a sideways swipe over that still changes tabs.
private struct WeekRoom: View {
    @Environment(DayPeek.self) private var peek
    var body: some View {
        if peek.week == nil { Color.clear.reservesHorizontalDrag() }
    }
}

/// The same touch as the workout's name takes (`NameSwipe`): a tap on a day stays a tap, an upright drag scrolls.
private struct WeekSwipe: UIGestureRecognizerRepresentable {
    let slide: WeekSlide
    let began: () -> ClosedRange<Int>

    private static let reach: CGFloat = 10

    func makeCoordinator(converter: CoordinateSpaceConverter) -> SidewaysDrag.ScrollWaits { SidewaysDrag.ScrollWaits() }

    func makeUIGestureRecognizer(context: Context) -> SidewaysDrag {
        let drag = SidewaysDrag()
        drag.reach = Self.reach
        drag.slack = 8
        drag.ratio = 1.4
        drag.overTaps = true
        drag.delegate = context.coordinator
        return drag
    }

    /// From rest where the swipe is recognized, and under the finger a little later.
    private static func follow(_ dx: CGFloat) -> CGFloat {
        guard abs(dx) < 2 * reach else { return dx }
        return (dx < 0 ? -1 : 1) * max(0, abs(dx) - reach) * 2
    }

    func handleUIGestureRecognizerAction(_ drag: SidewaysDrag, context: Context) {
        let dx = drag.travel.dx
        switch drag.state {
        case .began, .changed:
            if drag.state == .began {
                context.coordinator.began = Date()
                slide.range = began()
            }
            guard !Theme.reduceMotion else { return }
            // Over the first moments it glides to the finger, also from the middle of the last swipe's way.
            let left = 1 - Date().timeIntervalSince(context.coordinator.began) / 0.2
            withAnimation(left > 0 ? .interactiveSpring(response: 0.01 + 0.12 * left, dampingFraction: 1) : nil) {
                slide.follow(Self.follow(dx))
            }
        case .ended:
            let speed = drag.speed
            // A flick counts however short it is. One back to where it came from takes the swipe back.
            let goes = speed * dx < 0 && abs(speed) > 150 ? false : abs(dx) > 60 || abs(speed) > 250
            let way = goes ? (dx < 0 ? 1 : -1) : 0
            if Theme.reduceMotion { slide.step(way) } else { slide.settle(way, speed: speed) }
        case .cancelled, .failed:
            slide.settle(0)
        default: break
        }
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
