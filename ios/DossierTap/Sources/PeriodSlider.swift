import DossierCore
import SwiftUI

/// Track the finger continuously, then settle on the nearest named period.
struct PeriodSlider: View {
    let stops: [PeriodStop]
    let selected: ProgressPeriod
    @Binding var dragPosition: Double?
    let onCommit: (ProgressPeriod) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @GestureState private var tracking = false
    /// When this drag took the thumb.
    @State private var grabbed = Date.distantPast

    private let thumb: CGFloat = 18
    private let inset: CGFloat = 16

    private func position(of period: ProgressPeriod) -> Double {
        stops.first(where: { $0.period == period })?.position ?? 1
    }

    var body: some View {
        GeometryReader { geo in
            let width = max(1, geo.size.width - inset * 2)
            let shownPeriod = dragPosition.flatMap { nearestStop(stops, to: $0)?.period } ?? selected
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
                    .fill(Theme.text)
                    .frame(width: thumb, height: thumb)
                    .overlay { Circle().strokeBorder(Theme.background, lineWidth: 2) }
                    .position(x: inset + width * thumbPosition, y: 34)
                // Labels of the fixed stops, below the track.
                ForEach(stops.filter { $0.period != .ytd }, id: \.period) { stop in
                    label(stop.period, highlighted: shownPeriod == stop.period)
                        .position(x: inset + width * stop.position, y: 65)

                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .updating($tracking) { _, active, _ in active = true }
                    .onChanged { value in
                        guard abs(value.translation.width) > 1 else { return }
                        if dragPosition == nil { grabbed = value.time }
                        // A finger can land anywhere on the slider: the thumb (and the chart) glides to it, closer
                        // and closer behind, then stays under it. It used to jump there in one frame.
                        let left = 1 - value.time.timeIntervalSince(grabbed) / 0.3
                        withAnimation(left > 0 && !reduceMotion
                                      ? .interactiveSpring(response: 0.01 + 0.16 * left, dampingFraction: 1) : nil) {
                            dragPosition = min(1, max(0, (value.location.x - inset) / width))
                        }
                    }
                    .onEnded { value in
                        let x = min(1, max(0, (value.location.x - inset) / width))
                        let tap = abs(value.translation.width) <= 2
                        let candidates = tap && value.location.y > 50 ? stops.filter { $0.period != .ytd } : stops
                        let target = tap && value.location.y < 20 ? .ytd : nearestStop(candidates, to: x)?.period
                        settle(target ?? selected)
                    }
            )
        }
        .frame(height: 80)
        .reservesHorizontalDrag()
        .onChange(of: tracking) { _, active in
            if !active && dragPosition != nil { settle(selected) }
        }
        .sensoryFeedback(.selection, trigger: dragPosition.flatMap { nearestStop(stops, to: $0)?.period }) { old, new in
            old != nil && new != nil && old != new
        }
        .accessibilityElement()
        .accessibilityLabel("Period")
        .accessibilityValue(selected.title)
        .accessibilityAdjustableAction { direction in
            guard let i = stops.firstIndex(where: { $0.period == selected }) else { return }
            let j = direction == .increment ? min(stops.count - 1, i + 1) : max(0, i - 1)
            if j != i { settle(stops[j].period) }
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

    private func settle(_ target: ProgressPeriod) {
        withAnimation(reduceMotion ? nil : .smooth(duration: dragPosition == nil ? 0.33 : 0.18)) {
            dragPosition = nil
            if target != selected { onCommit(target) }
        }
    }
}
