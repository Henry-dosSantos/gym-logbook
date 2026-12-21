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
    /// The name column of a long workout's rows.
    @ScaledMetric(relativeTo: .subheadline) private var nameColumn: CGFloat = 116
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

    /// How tightly the summary is packed. The sheet tries each in turn and keeps the first that fits the screen
    /// without scrolling, so a finished workout is one clean screenshot: every exercise and every weight in view.
    /// Only a workout too long even for `.tightest` scrolls.
    fileprivate enum Density {
        /// Big check, big title, the two counts as large numbers, highlights as cards.
        case roomy
        /// Check beside the title, highlights as cards.
        case regular
        /// Small check, smaller type, highlights as one line each.
        case tight
        /// As tight, with warm-ups counted on the name line instead of shown as pills.
        case tightest
        /// Name on the left, sets beside it: one line for most exercises, for long workouts.
        case inline
        /// As inline, in the smallest type that still reads well in a screenshot.
        case inlineSmall

        var badge: CGFloat { switch self { case .roomy: 96; case .regular: 56; case .tight, .tightest: 40; case .inline, .inlineSmall: 34 } }
        var title: Font { switch self { case .roomy: .largeTitle.bold(); case .regular: .title.bold(); case .tight, .tightest: .title2.bold(); case .inline, .inlineSmall: .title3.bold() } }
        var name: Font {
            switch self {
            case .roomy: .title3.weight(.semibold)
            case .regular: .body.weight(.semibold)
            case .tight, .tightest, .inline: .subheadline.weight(.semibold)
            case .inlineSmall: .footnote.weight(.semibold)
            }
        }
        var meta: Font { switch self { case .roomy: .subheadline; case .regular: .footnote; case .tight, .tightest, .inline, .inlineSmall: .caption } }
        var pill: Font { switch self { case .roomy: .body; case .regular: .subheadline; case .tight, .tightest, .inline: .footnote; case .inlineSmall: .caption } }
        var pillPadH: CGFloat { switch self { case .roomy: 12; case .regular: 10; case .tight, .tightest: 8; case .inline: 7; case .inlineSmall: 5 } }
        var pillPadV: CGFloat { switch self { case .roomy: 7; case .regular: 5; case .tight, .tightest, .inline: 3; case .inlineSmall: 2 } }
        var pillGap: CGFloat { switch self { case .roomy: 8; case .regular: 6; case .tight, .tightest: 5; case .inline, .inlineSmall: 4 } }
        /// Space above and below each exercise inside the list.
        var rowPad: CGFloat { switch self { case .roomy: 12; case .regular: 9; case .tight: 6; case .tightest: 5; case .inline: 5; case .inlineSmall: 4 } }
        var gap: CGFloat { switch self { case .roomy: 20; case .regular: 14; case .tight, .tightest: 10; case .inline, .inlineSmall: 8 } }
        var cards: Bool { self == .roomy || self == .regular }
        var showWarmups: Bool { self == .roomy || self == .regular || self == .tight }
        var inlineRows: Bool { self == .inline || self == .inlineSmall }
    }

    var body: some View {
        let bests = bests
        VStack(spacing: 12) {
            Group {
                if screen.columns {
                    HStack(alignment: .top, spacing: 32) {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 16) {
                                header(.regular)
                                highlights(bests, .regular)
                            }
                        }
                        .scrollBounceBehavior(.basedOnSize)
                        .frame(maxWidth: 360)
                        fitted { density in exerciseList(density, bests: bests) }
                    }
                } else {
                    fitted { density in
                        VStack(alignment: .leading, spacing: density.gap) {
                            header(density)
                            highlights(bests, density)
                            exerciseList(density, bests: bests)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

            HStack(spacing: 10) {
                // Settings > Finished workout > Cooldown button.
                if model.prefs.cooldownButton {
                    Button("Cooldown", systemImage: "figure.cooldown") { cooldown = true }
                        .buttonStyle(GlassCapsuleStyle(height: 52, fullWidth: true))
                        .opacity(phase >= 3 ? 1 : 0)
                        .animation(motion(Theme.spring), value: phase)
                }
                Button("Close") { dismiss() }
                    .buttonStyle(PrimaryButtonStyle(height: 52, radius: 26))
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

    /// The first density whose content fits the height without scrolling; past the tightest, it scrolls.
    private func fitted<Content: View>(@ViewBuilder _ content: @escaping (Density) -> Content) -> some View {
        ViewThatFits(in: .vertical) {
            content(.roomy)
            content(.regular)
            content(.tight)
            content(.tightest)
            content(.inline)
            content(.inlineSmall)
            ScrollView {
                content(.inlineSmall)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    /// "Dec 20 · 6 exercises · 21 sets · 25 min cardio", and "· lb" when the rows leave the unit out.
    private func factsLine(_ density: Density) -> String {
        var parts: [String] = []
        if let entry = todayEntry(model.doc, model.now) { parts.append(Format.date("\(entry.month)/\(entry.day)")) }
        let n = model.today.exercises.count
        if model.today.setCount > 0 {
            parts.append(n == 1 ? "1 exercise" : "\(n) exercises")
            parts.append(Format.setCount(model.today.setCount))
        }
        if cardioMinutes > 0 { parts.append("\(jsNumber(cardioMinutes)) min cardio") }
        if density.inlineRows {
            let units = Set(model.loggedSteps.compactMap(\.lift).map { model.unit($0.name) })
            if units.count == 1, let unit = units.first { parts.append(unit) }
        }
        return parts.joined(separator: " · ")
    }

    /// The check, the workout's name, the date and the counts.
    @ViewBuilder
    private func header(_ density: Density) -> some View {
        Group {
            if density == .roomy {
                VStack(spacing: 14) {
                    badge(density.badge)
                    title(density)
                    HStack(spacing: 32) {
                        if model.today.setCount > 0 || cardioMinutes == 0 {
                            Stat(value: "\(phase >= 3 ? model.today.exercises.count : 0)", label: "Exercises",
                                 number: Double(phase >= 3 ? model.today.exercises.count : 0))
                        }
                        if model.today.setCount > 0 {
                            Stat(value: "\(phase >= 3 ? model.today.setCount : 0)", label: "Sets",
                                 number: Double(phase >= 3 ? model.today.setCount : 0))
                        }
                        if cardioMinutes > 0 {
                            let minutes = phase >= 3 ? cardioMinutes : 0
                            Stat(value: jsNumber(minutes), label: "Cardio min", number: minutes)
                        }
                    }
                    .opacity(phase >= 3 ? 1 : 0)
                    .offset(y: phase >= 3 || reduceMotion ? 0 : 14)
                    .animation(motion(Theme.spring), value: phase)
                    if let entry = todayEntry(model.doc, model.now) {
                        Text(Format.date("\(entry.month)/\(entry.day)"))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.mid)
                            .opacity(phase >= 3 ? 1 : 0)
                            .animation(motion(Theme.spring), value: phase)
                    }
                }
                .frame(maxWidth: .infinity)
            } else {
                HStack(spacing: 14) {
                    badge(density.badge)
                    VStack(alignment: .leading, spacing: 2) {
                        title(density)
                        Text(factsLine(density))
                            .font(density == .regular ? .subheadline.weight(.semibold) : .footnote.weight(.semibold))
                            .foregroundStyle(Theme.mid)
                            .monospacedDigit()
                            .fixedSize(horizontal: false, vertical: true)
                            .opacity(phase >= 3 ? 1 : 0)
                            .animation(motion(Theme.spring), value: phase)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(summaryLabel(bests))
    }

    private func title(_ density: Density) -> some View {
        Text(model.today.day ?? "Workout")
            .font(density.title)
            .fontDesign(.rounded)
            .multilineTextAlignment(density == .roomy ? .center : .leading)
            .fixedSize(horizontal: false, vertical: true)
            .opacity(phase >= 3 ? 1 : 0)
            .offset(y: phase >= 3 || reduceMotion ? 0 : 14)
            .animation(motion(Theme.spring), value: phase)
    }

    /// New bests, goals reached, the day's insight and note. Cards when there is room; one line each when not.
    @ViewBuilder
    private func highlights(_ bests: [Best], _ density: Density) -> some View {
        if density.cards {
            details(bests)
            // The day's line ("Push logged. 5 exercises.") only when there is room; the header says the same.
            if density == .roomy && bests.isEmpty && model.today.setCount > 0 && !model.insightHeadline.isEmpty {
                Text(model.insightHeadline)
                    .font(density == .roomy ? .body : .subheadline)
                    .fixedSize(horizontal: false, vertical: true)
                    .opacity(phase >= 3 ? 1 : 0)
                    .animation(motion(Theme.spring), value: phase)
            }
        } else {
            if !bests.isEmpty {
                compactLine("arrow.up", Theme.accent,
                            (bests.count == 1 ? "New best: " : "New bests: ") + bests.map(\.name).joined(separator: ", "))
            }
            if !reached.isEmpty {
                compactLine("checkmark.circle.fill", Theme.success,
                            "Goal reached: " + reached.map { "\($0.name) \(goalText($0))" }.joined(separator: ", "))
            }
        }
        if let note = model.note {
            Text(note)
                .font(density.cards ? .body : .footnote)
                .fixedSize(horizontal: false, vertical: true)
                .opacity(phase >= 3 ? 1 : 0)
                .animation(motion(Theme.spring), value: phase)
        }
    }

    private func compactLine(_ symbol: String, _ color: Color, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: symbol).fontWeight(.bold).foregroundStyle(color)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
        .font(.footnote.weight(.semibold))
        .opacity(phase >= 4 ? 1 : 0)
        .animation(motion(Theme.spring), value: phase)
    }

    /// Every exercise in the order it was done, in one tile: the name, then each set as a pill. A new best's set is
    /// the accent pill with an arrow.
    private func exerciseList(_ density: Density, bests: [Best]) -> some View {
        let entry = todayEntry(model.doc, model.now)
        let steps = model.loggedSteps
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(steps.enumerated()), id: \.element.id) { index, step in
                if index > 0 { Divider() }
                VStack(alignment: .leading, spacing: 0) {
                    if let exercise = step.lift {
                        exerciseRow(exercise, warmups: entry.map { warmups($0, exercise.name, model.settings) } ?? [],
                                    best: bests.first { model.key($0.name) == exercise.key }?.set, density)
                    }
                    ForEach(Array(step.bouts.enumerated()), id: \.offset) { _, bout in
                        let layout = density.inlineRows
                            ? AnyLayout(HStackLayout(alignment: .top, spacing: 10))
                            : AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                        layout {
                            Text(bout.name).font(density.name)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(width: density.inlineRows ? nameColumn * (density == .inlineSmall ? 0.86 : 1) : nil,
                                       alignment: .leading)
                            Text(bout.summary).font(density.pill.monospacedDigit())
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, density.rowPad)
                    }
                }
            }
        }
        .padding(.horizontal, density == .roomy ? 18 : 14)
        .padding(.vertical, density.rowPad / 2)
        .background(Theme.tile, in: Theme.squircle)
        .opacity(phase >= 3 ? 1 : 0)
        .accessibilityHidden(phase < 3)
        .animation(motion(Theme.spring), value: phase)
    }

    private func exerciseRow(_ exercise: TodayExercise, warmups: [SetInput], best: SetInput?, _ density: Density) -> some View {
        let scale = model.scale(for: exercise.name)
        let unit = model.unit(exercise.name)
        let weighed = (warmups + exercise.sets).contains { if case .number = $0.weight { return true } else { return false } }
        let bestIndex = best.flatMap { b in exercise.sets.firstIndex(of: b) }
        var meta = exercise.sets.isEmpty ? "Warm-up" : Format.setCount(exercise.sets.count)
        if !density.showWarmups && !warmups.isEmpty && !exercise.sets.isEmpty {
            meta += warmups.count == 1 ? " + 1 warm-up" : " + \(warmups.count) warm-ups"
        }
        if weighed { meta += " · \(unit)" }
        let pills = PillFlow(spacing: density.pillGap) {
            if density.showWarmups || exercise.sets.isEmpty {
                ForEach(Array(warmups.enumerated()), id: \.offset) { _, set in
                    pill("W " + Format.short(scale.set(set)), style: .warmup, density)
                }
            }
            ForEach(Array(exercise.sets.enumerated()), id: \.offset) { index, set in
                pill((index == bestIndex ? "\u{2191} " : "") + Format.short(scale.set(set)),
                     style: index == bestIndex ? .best : .set, density)
            }
        }
        return Group {
            if density.inlineRows {
                // Long workouts: the name in a column on the left, the sets beside it.
                HStack(alignment: .top, spacing: 10) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(exercise.name)
                            .font(density.name)
                            .fixedSize(horizontal: false, vertical: true)
                        if !warmups.isEmpty && !exercise.sets.isEmpty {
                            Text(verbatim: warmups.count == 1 ? "+ 1 warm-up" : "+ \(warmups.count) warm-ups")
                                .font(density.meta)
                                .foregroundStyle(Theme.mid)
                        }
                    }
                    .padding(.top, density.pillPadV)
                    .frame(width: nameColumn * (density == .inlineSmall ? 0.86 : 1), alignment: .leading)
                    pills
                }
            } else {
                VStack(alignment: .leading, spacing: density.pillGap + 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(exercise.name)
                            .font(density.name)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        Text(verbatim: meta)
                            .font(density.meta)
                            .foregroundStyle(Theme.mid)
                            .fixedSize()
                    }
                    pills
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, density.rowPad)
        .background(Theme.tile)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(([exercise.name] + warmups.map { "Warm-up " + Format.set(scale.set($0), units: unit) }
                             + exercise.sets.map { Format.set(scale.set($0), units: unit) }).joined(separator: ", "))
        .modifier(SummarySwipeDelete {
            if let entry = model.currentEntry { remove = FinishedExercise(entry: entry, name: exercise.name) }
        })
    }

    private enum PillStyle { case warmup, set, best }

    private func pill(_ text: String, style: PillStyle, _ density: Density) -> some View {
        Text(verbatim: text)
            .font(density.pill.weight(style == .best ? .bold : .medium).monospacedDigit())
            .foregroundStyle(style == .warmup ? Theme.mid : style == .best ? Theme.accent : Theme.text)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, density.pillPadH)
            .padding(.vertical, density.pillPadV)
            .background(style == .best ? Theme.accent.opacity(0.16) : Theme.text.opacity(0.1), in: Capsule())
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

    /// The green ring, the disc that fills it and the white check, drawn at 120 pt and scaled to `size`.
    private func badge(_ size: CGFloat) -> some View {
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
        .scaleEffect(size / 120)
        .frame(width: size, height: size)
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
