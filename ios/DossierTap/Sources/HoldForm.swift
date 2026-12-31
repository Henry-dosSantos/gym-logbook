import DossierCore
import SwiftUI

/// The Cardio card's form for a plank, wall sit or hang: how long and how many sets, each with the cardio form's slider.
/// It opens on last time. Logged, they are sets of the exercise like any other (`AppModel.logHold`).
struct HoldForm: View {
    let name: String
    let timed: Bool
    let onLog: ([SetInput]) -> Void
    /// Kept as it was when the form opened: logging, which closes the card, doesn't change it on the way out.
    @State private var last: (date: DayDate, sets: [SetInput])?
    @State private var seconds: Double
    @State private var sets: Int
    @State private var typing = false
    @State private var sliding = false
    @EnvironmentObject private var model: AppModel
    @CloseCard private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let clock = CardioClock.shared
    /// The slider's end: five minutes, or past last time's.
    private let longest: Double
    private let before: (seconds: Double, sets: Int)?
    private let opened: KeptHold

    init(name: String, last: (date: DayDate, sets: [SetInput])?, timed: Bool, onLog: @escaping ([SetInput]) -> Void) {
        self.name = name
        self.timed = timed
        self.onLog = onLog
        let start = holdStart(last?.sets ?? [])
        before = last == nil ? nil : start
        longest = max(300, (start.seconds / 60).rounded(.up) * 60)
        _last = State(initialValue: last)
        let opened = KeptHold(name: name, seconds: start.seconds, sets: min(Self.most, start.sets))
        self.opened = opened
        let kept = Unsaved.value(.hold, as: KeptHold.self).flatMap { $0.name == name ? $0 : nil } ?? opened
        _seconds = State(initialValue: kept.seconds)
        _sets = State(initialValue: kept.sets)
    }

    /// The time and sets on the form while they aren't the ones it opened with.
    private var kept: KeptHold? {
        let now = KeptHold(name: name, seconds: seconds, sets: sets)
        return now != opened || typing ? now : nil
    }

    private static let most = 10
    private var time: SetMeasure { .seconds(seconds) }
    private var timing: Bool { timed && clock.isTiming(name) }

    var body: some View {
        ZStack(alignment: .top) {
            if timing {
                CardioTimerPage(name: name, standalone: true, tight: false, skipTo: nil, onSkip: {}, fills: "time",
                                onClose: { dismiss() }, onFinish: { seconds = clock.finishSeconds() })
                    .transition(Theme.over).zIndex(1)
            } else {
                form.transition(Theme.under)
            }
        }
        .clipped()
        .animation(reduceMotion ? nil : Theme.snappy, value: timing)
        .sensoryFeedback(.impact(weight: .medium), trigger: timing)
        .keepsUnsaved(.hold, kept)
        .task {
            // The time that was being typed.
            guard Unsaved.value(.number, as: KeptNumber.self)?.about == "\(name).time" else { return }
            await Unsaved.settled()
            if !Task.isCancelled, !timing { typing = true }
        }
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: Theme.group) {
            CardBar(title: name, close: { dismiss() })
            if let last {
                let day = last.date == model.todayDate ? "today" : last.date.date().formatted(.dateTime.month(.abbreviated).day())
                Text("Last time, \(day): \(holdSummary(last.sets))")
                    .font(.subheadline.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(Theme.mid)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            ScrollView {
                VStack(spacing: Theme.group) {
                    let face = time.face
                    tile(face.unit == "min" ? "Minutes" : "Seconds", face.value, spoken: time.phrase, number: seconds,
                         slider: Binding(get: { seconds }, set: { seconds = min(longest, max(5, ($0 / 5).rounded() * 5)) }),
                         range: 5...longest, step: 5, mark: before?.seconds, onType: { typing = true }) { up in
                        if case let .seconds(next) = time.stepped(up: up) { seconds = next }
                    }
                    tile("Sets", "\(sets)", spoken: "\(sets)", number: Double(sets),
                         slider: Binding(get: { Double(sets) }, set: { sets = min(Self.most, max(1, Int($0.rounded()))) }),
                         range: 1...Double(Self.most), step: 1, mark: before.map { Double($0.sets) }) { up in
                        sets = min(Self.most, max(1, sets + (up ? 1 : -1)))
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDisabled(sliding)
            Button("Log") { onLog(Array(repeating: SetInput(weight: nil, measure: time), count: sets)) }
                .buttonStyle(.primary).felt()
            // One timer at a time: another exercise's may still be going.
            if timed, clock.run == nil {
                Button { clock.start(name) } label: { Label("Start now", systemImage: "stopwatch") }
                    .buttonStyle(.glassSquircle)
                    .accessibilityHint("Starts a timer that fills in the time")
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.background)
        .cardCover(isPresented: $typing) {
            TypeValueCard(title: "Time", start: time.face.value, mark: .colon, keptAs: "\(name).time",
                          usable: { SetMeasure.typedSeconds($0) != nil }) { raw in
                if let n = SetMeasure.typedSeconds(raw) { withAnimation(Theme.quick) { seconds = n } }
                typing = false
            } cancel: { typing = false }
        }
    }

    private func tile(_ label: String, _ value: String, spoken: String, number: Double, slider: Binding<Double>,
                      range: ClosedRange<Double>, step: Double, mark: Double?, onType: (() -> Void)? = nil,
                      press: @escaping (Bool) -> Void) -> some View {
        func pressed(_ up: Bool) { withAnimation(reduceMotion ? nil : Theme.quick) { press(up) } }
        return VStack(spacing: 4) {
            HStack(spacing: 8) {
                stepButton("minus") { pressed(false) }
                VStack(spacing: 1) {
                    Text(label).font(.footnote.weight(.bold)).textCase(.uppercase)
                    Text(value)
                        .font(Theme.number(40))
                        .monospacedDigit()
                        .contentTransition(.numericText(value: number))
                        .lineLimit(1).minimumScaleFactor(0.55)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .contentShape(Rectangle())
                        .onTapGesture { onType?() }
                }
                stepButton("plus") { pressed(true) }
            }
            CardioSlider(value: slider, range: range, step: step, mark: mark, sliding: $sliding)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 12)
        .padding(.top, 9)
        .padding(.bottom, 4)
        .frame(maxWidth: .infinity)
        .background(Theme.tile, in: Theme.squircle)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(label)
        .accessibilityValue(spoken)
        .accessibilityAdjustableAction { pressed($0 == .increment) }
    }

    private func stepButton(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .frame(width: Theme.tap, height: Theme.tap)
                .background(Theme.text.opacity(0.08), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.press)
        // The slider under it ticks with the value.
        .holdToRepeat(haptic: false, action)
        .accessibilityLabel(symbol == "plus" ? "More" : "Less")
    }
}
