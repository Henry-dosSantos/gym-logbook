import DossierCore
import SwiftUI

/// After Finish: a ring that draws itself, a green check that pops in, then the day's numbers, any new bests and
/// any goal the workout reached. The whole thing is one `phase` stepped from `.task`, about half a second, every
/// element on its own spring.
struct SummarySheet: View {
    let celebrate: Bool
    @EnvironmentObject private var model: AppModel
    @CloseCard private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// 0 empty, 1 ring draws, 2 disc fills and check draws, 3 title and numbers, 4 + i: row i, the new bests first
    /// and then the goals reached.
    @State private var phase = 0
    @State private var remove: FinishedExercise?
    /// The goals this workout reached, worked out once when the sheet opens (marking them celebrated would
    /// otherwise empty the list while it is on screen).
    @State private var reached: [ReachedGoal] = []
    @State private var cooldown = false
    @ScaledMetric(relativeTo: .body) private var disc: CGFloat = 24
    @Environment(\.horizontalSizeClass) private var hSize
    @Environment(\.verticalSizeClass) private var vSize

    private var screen: ScreenSize { ScreenSize(horizontal: hSize, vertical: vSize) }

    private var cardioMinutes: Double {
        guard let entry = model.currentEntry else { return 0 }
        return model.cardio(on: entry).reduce(0) { $0 + $1.minutes }
    }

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

                    VStack(alignment: .leading, spacing: Theme.group) {
                        Text("Summary")
                            .font(.title2.bold())
                            .accessibilityAddTraits(.isHeader)
                        if bests.isEmpty && model.today.setCount > 0 {
                            Text(model.insightHeadline)
                                .font(.body)
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        if let note = model.note {
                            Text(note).font(.body)
                        }
                        if let entry = todayEntry(model.doc, model.now) {
                            workoutOverview(entry)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .opacity(phase >= 3 ? 1 : 0)
                    .accessibilityHidden(phase < 3)
                    .animation(motion(Theme.spring), value: phase)
                }
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)

            VStack(spacing: 10) {
                // Settings > Finished workout > Cooldown button.
                if model.prefs.cooldownButton {
                    Button("Cooldown", systemImage: "figure.cooldown") { cooldown = true }
                        .buttonStyle(.glassCapsule)
                        .opacity(phase >= 3 ? 1 : 0)
                        .animation(motion(Theme.spring), value: phase)
                }
                Button("Close") { dismiss() }
                    .buttonStyle(.primary)
            }
        }
        .padding(.horizontal, screen.margin)
        .padding(.top, 8)
        .padding(.bottom, 8)
        .background(Theme.background, in: Theme.squircleLarge)
        .cardCover(item: $remove) { ref in
            ConfirmCard(title: "Delete \(ref.name)?", message: "Remove its sets, warm-ups and notes from this workout?",
                        confirmTitle: "Delete", confirm: {
                remove = nil
                guard model.currentEntry == ref.entry else { return }
                model.deleteExercise(ref.name)
                reached.removeAll { $0.key == model.key(ref.name) }
            }, cancel: { remove = nil })
        }
        .cardCover(isPresented: $cooldown, tall: true) {
            CooldownCard().environmentObject(model)
        }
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
        LazyVStack(alignment: .leading, spacing: 12) {
            ForEach(model.loggedSteps) { step in
                if let exercise = step.lift {
                    exerciseCard(exercise.name, sets: exercise.sets,
                                 warmups: warmups(entry, exercise.name, model.settings))
                }
                ForEach(Array(step.bouts.enumerated()), id: \.offset) { _, bout in
                    overviewCard(bout.name) { Text(bout.summary).font(.subheadline) }
                }
            }
        }
    }

    private func exerciseCard(_ name: String, sets: [SetInput], warmups: [SetInput]) -> some View {
        overviewCard(name) {
            ForEach(Array(warmups.enumerated()), id: \.offset) { index, set in
                setRow("Warm-up \(index + 1)", set, name)
            }
            ForEach(Array(sets.enumerated()), id: \.offset) { index, set in
                setRow("Set \(index + 1)", set, name)
            }
        }
        .modifier(SummarySwipeDelete {
            if let entry = model.currentEntry { remove = FinishedExercise(entry: entry, name: name) }
        })
    }

    private func setRow(_ label: String, _ set: SetInput, _ name: String) -> some View {
        let value = Format.set(model.scale(for: name).set(set), units: model.unit(name))
        let setText = set.weight == nil ? "Bodyweight · \(value)" : value
        return Text("\(Text(label).foregroundStyle(Theme.mid)) · \(Text(setText).monospacedDigit())")
            .font(.subheadline)
            .multilineTextAlignment(.leading)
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

        HStack(spacing: 32) {
            if model.today.setCount > 0 || cardioMinutes == 0 {
                Stat(value: "\(phase >= 3 ? model.today.exercises.count : 0)", label: "Exercises",
                     number: Double(phase >= 3 ? model.today.exercises.count : 0))

            }
            if cardioMinutes > 0 {
                let minutes = phase >= 3 ? cardioMinutes : 0
                Stat(value: jsNumber(minutes), label: "Cardio min", number: minutes)
            }
        }
        .opacity(phase >= 3 ? 1 : 0)
        .offset(y: phase >= 3 || reduceMotion ? 0 : 14)
        .animation(motion(Theme.spring), value: phase)
    }

    /// Highlights above the workout breakdown.
    @ViewBuilder
    private func details(_ bests: [Best]) -> some View {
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
            .padding(14)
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

    /// "Workout done. Push, 5 exercises. Note: ... New best: Bench, 290 lb for 4 reps. Goal reached: ..."
    private func summaryLabel(_ bests: [Best]) -> String {
        let n = model.today.exercises.count
        let exerciseText = n == 1 ? "1 exercise" : "\(n) exercises"
        var parts = ["Workout done", model.today.day ?? "Workout"]
        if model.today.setCount > 0 {
            parts += [exerciseText]
        }
        if cardioMinutes > 0 { parts.append("\(jsNumber(cardioMinutes)) minutes of cardio") }
        if !bests.isEmpty {
            let word = bests.count == 1 ? "New best" : "New bests"
            parts.append(word + ": " + bests.map { "\($0.name), \(Format.set(model.scale(for: $0.name).set($0.set), units: model.unit($0.name)))" }.joined(separator: "; "))
        }
        if !reached.isEmpty {
            parts.append("Goal reached: " + reached.map { "\($0.name), \(goalText($0))" }.joined(separator: "; "))
        }
        return parts.joined(separator: ". ")
    }

    /// "315 lb for 3 reps".
    private func goalText(_ item: ReachedGoal) -> String {
        Format.set(SetInput(weight: .number(model.scale(for: item.name).shown(item.goal.weight)), reps: item.goal.reps), units: model.unit(item.name))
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
                .animation(motion(.spring(duration: 0.35, bounce: 0.4)), value: phase)

            Circle()
                .trim(from: 0, to: phase >= 1 ? 1 : 0)
                .stroke(Theme.success, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .padding(4)
                .animation(motion(.easeInOut(duration: 0.26)), value: phase)

            Checkmark()
                .trim(from: 0, to: phase >= 2 ? 1 : 0)
                .stroke(Color.white, style: StrokeStyle(lineWidth: 9, lineCap: .round, lineJoin: .round))
                .frame(width: 50, height: 38)
                .animation(motion(.easeOut(duration: 0.18)), value: phase)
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
            Text(Format.set(model.scale(for: best.name).set(best.set), units: model.unit(best.name)))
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
        let store = GoalStore.shared
        if !celebrate {
            reached = goalsReachedToday(model.doc, model.settings, store.goals, model.now)
            phase = 4 + bests.count + reached.count
            return
        }
        Haptics.prepare()
        // Worked out and marked once: a goal is celebrated here or on its Progress page, never twice.
        reached = goalsReachedToday(model.doc, model.settings, store.goals, model.now,
                                    skipping: Set(store.celebrated.filter { $0.value }.keys))
        for goal in reached { store.markCelebrated(goal.key) }
        let count = bests.count + reached.count
        phase = reduceMotion ? 4 + count : 1
        Haptics.success()
        guard !reduceMotion else { return }
        await pause(200)
        guard !Task.isCancelled else { return }
        phase = 2
        await pause(120)
        guard !Task.isCancelled else { return }
        phase = 3
        await pause(60)
        for i in 0..<count {
            guard !Task.isCancelled else { return }
            phase = 4 + i
            await pause(35)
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

private struct SummarySwipeDelete: ViewModifier {
    let request: () -> Void
    @GestureState private var offset: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .offset(x: offset)
            .background(alignment: .trailing) {
                if offset < -8 {
                    Image(systemName: "trash.fill").font(.title2)
                        .foregroundStyle(.white)
                        .frame(width: 64).frame(maxHeight: .infinity)
                        .background(.red, in: Theme.squircleSmall)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(Rectangle())
            // Clearly sideways only (four times as far across as down), so scrolling the summary never pulls a row.
            .simultaneousGesture(DragGesture(minimumDistance: 30)
                .updating($offset) { value, offset, _ in
                    let d = value.translation
                    if -d.width > abs(d.height) * 4 { offset = max(-78, d.width) }
                }
                .onEnded { value in
                    let d = value.translation
                    if d.width < -70, -d.width > abs(d.height) * 4 { request() }
                })
            .accessibilityAction(named: "Delete exercise", request)
    }
}
