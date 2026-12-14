import DossierCore
import SwiftUI

/// The chart's period on one slider: 1M 3M 6M 9M 1Y 2Y 3Y All, evenly spaced, and YTD wherever today puts it (its
/// label sits above the track, so it never collides with the others). The thumb is magnetic: it sticks to a stop
/// until the finger moves well past it, with a heavy tick at each one. Only letting go chooses a period, so the
/// chart does not change while the finger is still moving.
struct PeriodSlider: View {
    let stops: [PeriodStop]
    let selected: ProgressPeriod
    /// Called once, when the finger lifts on a stop other than the selected one (or a label is tapped).
    let onCommit: (ProgressPeriod) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// While dragging: the thumb's position, 0...1.
    @State private var dragPosition: Double?
    /// The stop under the thumb while dragging, for the label highlight and the tick.
    @State private var hovered: ProgressPeriod?

    /// How close, in points, the thumb must come to a stop to stick to it.
    private let magnet: CGFloat = 16
    private let thumb: CGFloat = 28
    private let inset: CGFloat = 16

    private func position(of period: ProgressPeriod) -> Double {
        stops.first(where: { $0.period == period })?.position ?? 1
    }

    var body: some View {
        GeometryReader { geo in
            let width = max(1, geo.size.width - inset * 2)
            let shownPeriod = hovered ?? selected
            let thumbPosition = dragPosition ?? position(of: selected)
            ZStack(alignment: .topLeading) {
                // YTD label, above the track.
                ForEach(stops.filter { $0.period == .ytd }, id: \.period) { stop in
                    label(stop.period, highlighted: shownPeriod == stop.period)
                        .position(x: inset + width * stop.position, y: 10)
                }
                // Track.
                Capsule()
                    .fill(Color(uiColor: .systemGray4))
                    .frame(width: width, height: 4)
                    .position(x: inset + width / 2, y: 34)
                Capsule()
                    .fill(Theme.text)
                    .frame(width: max(4, width * thumbPosition), height: 4)
                    .position(x: inset + width * thumbPosition / 2, y: 34)
                // Stops.
                ForEach(stops, id: \.period) { stop in
                    Circle()
                        .fill(stop.position <= thumbPosition ? Theme.text : Color(uiColor: .systemGray3))
                        .frame(width: 8, height: 8)
                        .position(x: inset + width * stop.position, y: 34)
                }
                // Thumb.
                Circle()
                    .fill(Color.white)
                    .frame(width: thumb, height: thumb)
                    .glassEffect(.regular.interactive(), in: Circle())
                    .scaleEffect(dragPosition == nil ? 1 : 1.18)
                    .position(x: inset + width * thumbPosition, y: 34)
                    .animation(reduceMotion ? nil : .spring(duration: 0.22, bounce: 0.3), value: dragPosition == nil)
                // Labels of the fixed stops, below the track.
                ForEach(stops.filter { $0.period != .ytd }, id: \.period) { stop in
                    label(stop.period, highlighted: shownPeriod == stop.period)
                        .position(x: inset + width * stop.position, y: 60)
                        .onTapGesture { commit(stop.period) }
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in drag(to: value.location.x, width: width) }
                    .onEnded { _ in release() }
            )
        }
        .frame(height: 74)
        .sensoryFeedback(.impact(weight: .heavy, intensity: 1), trigger: hovered) { old, new in
            old != nil && new != nil && old != new
        }
        .accessibilityElement()
        .accessibilityLabel("Period")
        .accessibilityValue(selected.title)
        .accessibilityAdjustableAction { direction in
            guard let i = stops.firstIndex(where: { $0.period == selected }) else { return }
            let j = direction == .increment ? min(stops.count - 1, i + 1) : max(0, i - 1)
            if j != i { onCommit(stops[j].period) }
        }
    }

    private func label(_ period: ProgressPeriod, highlighted: Bool) -> some View {
        Text(period.title)
            .font(.caption.weight(highlighted ? .heavy : .semibold))
            .fontDesign(.rounded)
            .foregroundStyle(highlighted ? Theme.onText : Theme.text)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background {
                if highlighted { Capsule().fill(Theme.text) }
            }
            .fixedSize()
            .animation(Theme.quick, value: highlighted)
    }

    private func drag(to x: CGFloat, width: CGFloat) {
        let raw = min(1, max(0, Double((x - inset) / width)))
        guard let nearest = nearestStop(stops, to: raw) else { return }
        let sticky = abs(nearest.position - raw) * width <= magnet
        dragPosition = sticky ? nearest.position : raw
        hovered = nearest.period
    }

    private func release() {
        let target = hovered ?? nearestStop(stops, to: dragPosition ?? 0)?.period
        if let target { commit(target) }
        // The thumb springs from where the finger left it onto the chosen stop.
        withAnimation(reduceMotion ? nil : .spring(duration: 0.3, bounce: 0.25)) {
            dragPosition = nil
            hovered = nil
        }
    }

    private func commit(_ period: ProgressPeriod) {
        guard period != selected else { return }
        onCommit(period)
    }
}
