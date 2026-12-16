import DossierCore
import SwiftUI

/// After Finish: a ring that draws itself, a green check that pops in, then the day's numbers, any new bests and
/// any goal the workout reached. The whole thing is one `phase` stepped from `.task`, about 1.2 seconds, every
/// element on its own spring.
struct SummarySheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// 0 empty, 1 ring draws, 2 disc fills and check draws, 3 title and numbers, 4 + i: row i, the new bests first
    /// and then the goals reached.
    @State private var phase = 0
    /// The goals this workout reached, worked out once when the sheet opens (marking them celebrated would
    /// otherwise empty the list while it is on screen).
    @State private var reached: [ReachedGoal] = []
    @ScaledMetric(relativeTo: .body) private var disc: CGFloat = 24
    @Environment(\.horizontalSizeClass) private var hSize
    @Environment(\.verticalSizeClass) private var vSize

    private var screen: ScreenSize { ScreenSize(horizontal: hSize, vertical: vSize) }

    private var bests: [Best] { newBests(model.doc, model.settings, model.now) }

    /// With Reduce Motion everything is a short fade instead of a draw, spring or slide.
    private func motion(_ animation: Animation) -> Animation {
        reduceMotion ? .easeOut(duration: 0.2) : animation
    }

    var body: some View {
        let bests = bests
        VStack(spacing: 24) {
            ScrollView {
                VStack(spacing: 24) {
                    celebration(bests)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(summaryLabel(bests))

                    if let entry = todayEntry(model.doc, model.now) {
                        workoutOverview(entry)
                            .opacity(phase >= 3 ? 1 : 0)
                            .accessibilityHidden(phase < 3)
                            .animation(motion(Theme.spring), value: phase)
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)

            Button("Close") { dismiss() }
                .buttonStyle(.primary)
        }
        .padding(.horizontal, screen.margin)
        .padding(.top, 8)
        .padding(.bottom, 8)
        .background(Theme.background, in: Theme.squircleLarge)
        .task { await play() }
    }

    @ViewBuilder
    private func celebration(_ bests: [Best]) -> some View {
        if screen.wide {
            HStack(alignment: .center, spacing: 48) {
                VStack(spacing: 24) { headline }
                    .frame(maxWidth: .infinity)
                VStack(spacing: 24) { details(bests) }
                    .frame(maxWidth: .infinity)
            }
        } else {
            VStack(spacing: 24) {
                headline
                details(bests)
            }
        }
    }

    private func workoutOverview(_ entry: Entry) -> some View {
        let exercises = model.orderedToday
        let cardio = cardioEntries(entry)
        // Warm-ups are kept out of TodayState's working sets. Include exercises logged only as warm-ups too.
        let warmupOnlyNames = warmupOnlyExercises(entry, excluding: Set(exercises.map(\.key)))

        return LazyVStack(spacing: 12) {
            ForEach(exercises, id: \.key) { exercise in
                exerciseCard(exercise.name, sets: exercise.sets, warmups: warmups(entry, exercise.name, model.settings))
            }
            ForEach(warmupOnlyNames, id: \.self) { name in
                exerciseCard(name, sets: [], warmups: warmups(entry, name, model.settings))
            }
            ForEach(Array(cardio.enumerated()), id: \.offset) { _, bout in
                overviewCard(bout.name) {
                    Text(bout.summary)
                        .font(.subheadline)
                }
            }
        }
    }

    private func warmupOnlyExercises(_ entry: Entry, excluding logged: Set<String>) -> [String] {
        var seen = logged
        return entry.lines.compactMap { line in
            guard isWarmupLine(line), let name = line.name,
                  seen.insert(exerciseKey(name, model.settings.aliases)).inserted,
                  !warmups(entry, name, model.settings).isEmpty else { return nil }
            return name
        }
    }

    private func exerciseCard(_ name: String, sets: [SetInput], warmups: [SetInput]) -> some View {
        overviewCard(name) {
            ForEach(Array(warmups.enumerated()), id: \.offset) { index, set in
                setRow("Warm-up \(index + 1)", set)
            }
            ForEach(Array(sets.enumerated()), id: \.offset) { index, set in
                setRow("Set \(index + 1)", set)
            }
        }
    }

    private func setRow(_ label: String, _ set: SetInput) -> some View {
        let value = Format.set(set, units: model.prefs.units)
        return LabeledContent(label) {
            Text(set.weight == nil ? "Bodyweight · \(value)" : value)
                .monospacedDigit()
        }
        .font(.subheadline)
        .foregroundStyle(Theme.text)
    }

    private func overviewCard<Content: View>(_ name: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(name)
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            content()
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.tile, in: Theme.squircle)
    }

    /// The check, the title and the two counts.
    @ViewBuilder
    private var headline: some View {
        badge

        Text(model.today.day ?? "Workout")
            .font(.largeTitle.bold())
            .fontDesign(.rounded)
            .opacity(phase >= 3 ? 1 : 0)
            .offset(y: phase >= 3 || reduceMotion ? 0 : 14)
            .animation(motion(Theme.spring), value: phase)

        Text(model.insightHeadline)
            .font(.title3.weight(.semibold))
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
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
    }

    /// The note, the new bests and the goals reached.
    @ViewBuilder
    private func details(_ bests: [Best]) -> some View {
        if let note = model.note {
            Text(note)
                .font(.body)
                .frame(maxWidth: .infinity, alignment: .leading)
                .opacity(phase >= 3 ? 1 : 0)
                .animation(motion(Theme.spring), value: phase)
        }

        if !bests.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text(bests.count == 1 ? "New best" : "New bests")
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

        if !reached.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("Goal reached")
                    .font(.headline)
                ForEach(Array(reached.enumerated()), id: \.element.key) { i, goal in
                    goalRow(goal)
                        .opacity(phase >= 4 + bests.count + i ? 1 : 0)
                        .offset(y: phase >= 4 + bests.count + i || reduceMotion ? 0 : 10)
                        .animation(motion(Theme.spring), value: phase)
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.tile, in: Theme.squircle)
            .opacity(phase >= 4 + bests.count ? 1 : 0)
            .animation(motion(Theme.spring), value: phase)
        }
    }

    /// "Workout done. Push, 5 exercises, 17 sets. Note: ... New best: Bench, 290 lb for 4 reps. Goal reached: ..."
    private func summaryLabel(_ bests: [Best]) -> String {
        let units = model.prefs.units
        let n = model.today.exercises.count
        let exerciseText = n == 1 ? "1 exercise" : "\(n) exercises"
        var parts = ["Workout done", model.insightHeadline,
                     "\(model.today.day ?? "Workout"), \(exerciseText), \(Format.setCount(model.today.setCount))"]
        if let note = model.note { parts.append("Note: \(note)") }
        if !bests.isEmpty {
            let word = bests.count == 1 ? "New best" : "New bests"
            parts.append(word + ": " + bests.map { "\($0.name), \(Format.set($0.set, units: units))" }.joined(separator: "; "))
        }
        if !reached.isEmpty {
            parts.append("Goal reached: " + reached.map { "\($0.name), \(goalText($0))" }.joined(separator: "; "))
        }
        return parts.joined(separator: ". ")
    }

    /// "315 lb for 3 reps".
    private func goalText(_ item: ReachedGoal) -> String {
        Format.set(SetInput(weight: .number(item.goal.weight), reps: item.goal.reps), units: model.prefs.units)
    }

    // MARK: Pieces

    /// The green ring, the disc that fills it and the white check.
    private var badge: some View {
        ZStack {
            Circle()
                .fill(Theme.success)
                .padding(4)
                .scaleEffect(phase >= 2 || reduceMotion ? 1 : 0.85)
                .opacity(phase >= 2 ? 1 : 0)
                .animation(motion(.spring(duration: 0.55, bounce: 0.45)), value: phase)

            Circle()
                .trim(from: 0, to: phase >= 1 ? 1 : 0)
                .stroke(Theme.success, style: StrokeStyle(lineWidth: 8, lineCap: .round))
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
                .foregroundStyle(Theme.text)
            Text(best.name).font(.body.weight(.semibold))
            Spacer(minLength: 8)
            Text(Format.set(best.set, units: model.prefs.units))
                .font(.body.monospacedDigit())
                .foregroundStyle(Theme.accent)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
    }

    /// A green filled check disc and "Bench: 315 lb for 3 reps".
    private func goalRow(_ goal: ReachedGoal) -> some View {
        HStack(spacing: 10) {
            Circle()
                .fill(Theme.success)
                .frame(width: disc, height: disc)
                .overlay {
                    Image(systemName: "checkmark")
                        .font(.footnote.weight(.heavy))
                        .foregroundStyle(.white)
                }
            Text("\(goal.name): \(goalText(goal))")
                .font(.body.weight(.semibold))
        }
    }

    // MARK: Choreography

    private func pause(_ milliseconds: Int) async {
        try? await Task.sleep(for: .milliseconds(milliseconds))
    }

    /// Steps `phase` and fires the haptics in time with it: three rising taps while the ring draws, success as the
    /// check lands, a light tap per new best and a success per goal reached.
    @MainActor
    private func play() async {
        Haptics.prepare()
        // Worked out and marked once: a goal is celebrated here or on its Progress page, never twice.
        let store = GoalStore.shared
        reached = goalsReachedToday(model.doc, model.settings, store.goals, model.now,
                                    skipping: Set(store.celebrated.filter { $0.value }.keys))
        for goal in reached { store.markCelebrated(goal.key) }
        let count = bests.count + reached.count
        phase = reduceMotion ? 4 + count : 1
        Haptics.success()
        guard !reduceMotion else { return }
        await pause(500)
        guard !Task.isCancelled else { return }
        phase = 2
        await pause(300)
        guard !Task.isCancelled else { return }
        phase = 3
        await pause(250)
        for i in 0..<count {
            guard !Task.isCancelled else { return }
            phase = 4 + i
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
