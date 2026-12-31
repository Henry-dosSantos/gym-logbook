import DossierCore
import SwiftUI

/// The timer on a cardio form: Start now, Pause, Finish. It is only the time it began at, kept on disk, so it goes on
/// counting with the card closed, the iPhone locked or the app gone. One at a time.
@MainActor
@Observable final class CardioClock {
    static let shared = CardioClock()

    struct Run: Codable, Equatable {
        /// What is being timed: "Outdoor Walk", "BJJ".
        let name: String
        let began: Date
        /// When it was last set going. Nil while paused.
        var resumed: Date?
        /// The seconds from before that.
        var banked: TimeInterval = 0

        func elapsed(at now: Date) -> TimeInterval {
            banked + max(0, resumed.map { now.timeIntervalSince($0) } ?? 0)
        }
    }

    private(set) var run: Run? {
        didSet {
            let data = run.flatMap { try? JSONEncoder().encode($0) }
            UserDefaults.standard.set(data, forKey: Self.key)
        }
    }

    private static let key = "cardio.clock"

    private init() {
        guard let data = UserDefaults.standard.data(forKey: Self.key),
              let saved = try? JSONDecoder().decode(Run.self, from: data),
              // Left on since yesterday: nobody is still out there.
              Date.now.timeIntervalSince(saved.began) < 24 * 3600 else { return }
        run = saved
    }

    func isTiming(_ name: String) -> Bool { run.map { normName($0.name) == normName(name) } ?? false }

    func start(_ name: String) {
        guard run == nil else { return }
        run = Run(name: name, began: .now, resumed: .now)
    }

    func pause() {
        guard var now = run, now.resumed != nil else { return }
        now.banked = now.elapsed(at: .now)
        now.resumed = nil
        run = now
    }

    func resume() {
        guard var now = run, now.resumed == nil else { return }
        now.resumed = .now
        run = now
    }

    /// Stops it and gives the whole minutes it counted, one at least.
    func finish() -> Double { max(1, (finishSeconds() / 60).rounded()) }

    /// Stops it and gives the whole seconds it counted, one at least, for a hold.
    func finishSeconds() -> Double {
        let seconds = run?.elapsed(at: .now) ?? 0
        run = nil
        return max(1, seconds.rounded())
    }
}

/// The form while its timer runs: when it began, the time, Pause and Finish.
struct CardioTimerPage: View {
    let name: String
    let standalone: Bool
    /// A short phone, during a workout.
    let tight: Bool
    /// During a workout: the exercise after this one, as on the form.
    let skipTo: String?
    let onSkip: () -> Void
    /// What Finish fills in on the form.
    var fills = "minutes"
    let onClose: () -> Void
    let onFinish: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let clock = CardioClock.shared
    /// The run as the page last saw it: Finish clears it, and the page keeps its time as it slides away.
    @State private var kept: CardioClock.Run?

    private var run: CardioClock.Run? { clock.run ?? kept }
    private var paused: Bool { run?.resumed == nil }

    var body: some View {
        VStack(alignment: .leading, spacing: tight ? 8 : Theme.group) {
            if standalone { CardBar(title: name, close: onClose) }
            if let run {
                let line = "Started \(run.began.formatted(date: .omitted, time: .shortened))" + (paused ? ", paused" : "")
                Text(line)
                    .font(.subheadline.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(Theme.mid)
                    .rolls(line)
                    .animation(reduceMotion ? nil : Theme.snappy, value: paused)
                if standalone { Spacer(minLength: 0) }
                time(run)
                if standalone { Spacer(minLength: 0) }
            }
            HStack(spacing: 10) {
                Button {
                    if paused { clock.resume() } else { clock.pause() }
                } label: {
                    Text(paused ? "Resume" : "Pause").rolls(paused, alignment: .center)
                        .animation(reduceMotion ? nil : Theme.snappy, value: paused)
                }
                .buttonStyle(.glassSquircle).felt()
                Button("Finish", action: onFinish)
                    .buttonStyle(.primary)
                    .accessibilityHint("Fills in the \(fills)")
                if let skipTo { SkipExerciseButton(next: skipTo, action: onSkip) }
            }
        }
        .padding(standalone ? 20 : 0)
        .frame(maxWidth: .infinity, maxHeight: standalone ? .infinity : nil, alignment: .topLeading)
        .background(standalone ? Theme.background : Color.clear)
        .onAppear { kept = clock.run }
        .onChange(of: clock.run) { _, now in if let now { kept = now } }
    }

    private func time(_ run: CardioClock.Run) -> some View {
        TimelineView(.periodic(from: run.resumed ?? run.began, by: 1)) { context in
            // A tick can come a hair before its second.
            let seconds = Int(run.elapsed(at: context.date) + 0.05)
            Text(Self.clockText(seconds))
                .font(Theme.number(tight ? 56 : 88))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.4)
                .contentTransition(.numericText())
                .animation(reduceMotion ? nil : Theme.snappy, value: seconds)
                .frame(maxWidth: .infinity)
                .accessibilityLabel("Time")
                .accessibilityValue(RestFormat.spoken(seconds))
        }
        .padding(.vertical, tight ? 4 : 16)
    }

    /// "24:06", and "1:04:06" from an hour on.
    static func clockText(_ seconds: Int) -> String {
        let s = max(0, seconds)
        return s < 3600 ? RestFormat.clock(s) : String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
    }
}
