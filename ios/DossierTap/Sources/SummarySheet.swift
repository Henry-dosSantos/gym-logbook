import DossierCore
import SwiftUI

/// After Finish: a ring that draws itself, a green check that pops in, then the day's numbers and any new bests.
/// The whole thing is one `phase` stepped from `.task`, about 1.2 seconds, every element on its own spring.
struct SummarySheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// 0 empty, 1 ring draws, 2 disc fills and check draws, 3 title and numbers, 4 + i: new-best row i.
    @State private var phase = 0

    private var bests: [Best] { newBests(model.doc, model.settings, model.now) }

    /// With Reduce Motion everything is a short fade instead of a draw, spring or slide.
    private func motion(_ animation: Animation) -> Animation {
        reduceMotion ? .easeOut(duration: 0.2) : animation
    }

    var body: some View {
        let bests = bests
        VStack(spacing: 24) {
            badge
                .padding(.top, 36)

            Text(model.today.day ?? "Workout")
                .font(.largeTitle.bold())
                .fontDesign(.rounded)
            .opacity(phase >= 3 ? 1 : 0)
            .offset(y: phase >= 3 || reduceMotion ? 0 : 14)
            .animation(motion(Theme.spring), value: phase)

            HStack(spacing: 40) {
                Stat(value: "\(phase >= 3 ? model.today.exercises.count : 0)", label: "Exercises",
                     number: Double(phase >= 3 ? model.today.exercises.count : 0))
                Stat(value: "\(phase >= 3 ? model.today.setCount : 0)", label: "Sets",
                     number: Double(phase >= 3 ? model.today.setCount : 0))
            }
            .opacity(phase >= 3 ? 1 : 0)
            .offset(y: phase >= 3 || reduceMotion ? 0 : 14)
            .animation(motion(Theme.spring), value: phase)

            if let note = model.note {
                Text(note)
                    .font(.body)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .opacity(phase >= 3 ? 1 : 0)
                    .animation(motion(Theme.spring), value: phase)
            }

            if !bests.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text("New best")
                        .font(.headline)
                    ForEach(Array(bests.enumerated()), id: \.element.name) { i, best in
                        bestRow(best)
                            .opacity(phase >= 4 + i ? 1 : 0)
                            .offset(y: phase >= 4 + i || reduceMotion ? 0 : 10)
                            .animation(motion(Theme.spring), value: phase)
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.tile, in: Theme.squircle)
                .opacity(phase >= 4 ? 1 : 0)
                .animation(motion(Theme.spring), value: phase)
            }

            Spacer()

            Button("Close") { dismiss() }
                .buttonStyle(PrimaryButtonStyle(height: 60, radius: 22))
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 8)
        .presentationDetents([.large])
        .task { await play() }
    }

    // MARK: Pieces

    /// The green ring, the disc that fills it and the white check.
    private var badge: some View {
        ZStack {
            Circle()
                .fill(Theme.reward)
                .padding(4)
                .scaleEffect(phase >= 2 || reduceMotion ? 1 : 0.85)
                .opacity(phase >= 2 ? 1 : 0)
                .animation(motion(.spring(duration: 0.55, bounce: 0.45)), value: phase)

            Circle()
                .trim(from: 0, to: phase >= 1 ? 1 : 0)
                .stroke(Theme.reward, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .padding(4)
                .animation(motion(.easeInOut(duration: 0.5)), value: phase)

            Checkmark()
                .trim(from: 0, to: phase >= 2 ? 1 : 0)
                .stroke(Color.white, style: StrokeStyle(lineWidth: 9, lineCap: .round, lineJoin: .round))
                .frame(width: 50, height: 38)
                .animation(motion(.easeOut(duration: 0.3)), value: phase)
        }
        .frame(width: 120, height: 120)
        .accessibilityElement()
        .accessibilityLabel("Workout done")
    }

    private func bestRow(_ best: Best) -> some View {
        HStack {
            Image(systemName: "arrow.up")
                .fontWeight(.bold)
                .foregroundStyle(Theme.reward)
            Text(best.name).font(.body.weight(.semibold))
            Spacer(minLength: 8)
            Text(Format.set(best.set, units: model.prefs.units))
                .font(.body.monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
    }

    // MARK: Choreography

    private func pause(_ milliseconds: Int) async {
        try? await Task.sleep(for: .milliseconds(milliseconds))
    }

    /// Steps `phase` and fires the haptics in time with it: three rising taps while the ring draws, success as the
    /// check lands, a light tap per new best.
    @MainActor
    private func play() async {
        Haptics.prepare()
        let count = bests.count
        if reduceMotion {
            phase = 4 + count
            Haptics.success()
            return
        }
        phase = 1
        Haptics.rise(0.4)
        await pause(170)
        Haptics.rise(0.6)
        await pause(170)
        Haptics.rise(0.8)
        await pause(160)
        guard !Task.isCancelled else { return }

        phase = 2
        await pause(300)
        Haptics.success()
        guard !Task.isCancelled else { return }

        phase = 3
        await pause(250)
        for i in 0..<count {
            guard !Task.isCancelled else { return }
            phase = 4 + i
            Haptics.row()
            await pause(80)
        }
        phase = 4 + count
    }
}

/// A check mark as a path, so it can be trimmed to draw itself.
private struct Checkmark: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.midY + rect.height * 0.1))
        path.addLine(to: CGPoint(x: rect.width * 0.36, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        return path
    }
}
