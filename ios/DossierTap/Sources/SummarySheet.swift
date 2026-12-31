import DossierCore
import SwiftUI

struct SummarySheet: View {
    let celebrate: Bool
    @EnvironmentObject private var model: AppModel
    @CloseCard private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.horizontalSizeClass) private var hSize
    /// The card sets out before the workout is finished and its page is worked out (`CardRise`).
    @Environment(\.cardUnderWay) private var underWay
    @State private var remove: FinishedExercise?
    @State private var cooldown = false
    @State private var writing = false
    @State private var recap: Recap?
    @State private var started = false

    /// Close, Add note and Share fill the line of a phone held upright.
    private var narrow: Bool { hSize != .regular && !typeSize.isAccessibilitySize }

    var body: some View {
        // Known from the start, or the buttons beside Close came in as the card rose.
        let logged = recap.map { !$0.steps.isEmpty } ?? !model.loggedSteps.isEmpty
        let note = recap == nil ? model.note : recap?.note
        VStack(spacing: 14) {
            GeometryReader { geo in
                if let recap {
                    SummaryContent(recap: recap, size: geo.size, fold: Fold.of(geo), animate: celebrate && !reduceMotion,
                                   started: started, onNote: { writing = true }, onCarry: carry) { exercise in
                        if let entry = model.currentEntry {
                            remove = FinishedExercise(entry: entry, name: exercise)
                        }
                    }
                    .onAppear {
                        guard celebrate, !started else { return }
                        Haptics.prepare()
                        // Not in the tutorial, whose workout is made up.
                        let sound: FinishChoice = model.isSample ? .silent : model.prefs.finishSound
                        FinishSound.prepare(sound)
                        // As soon as it is laid out: every part has its own delay from here (`Entrance.lead`). The card
                        // is on its way meanwhile, and that takes no notice of it (`CardRise`).
                        DispatchQueue.main.async { started = true }
                        // As the check lands.
                        DispatchQueue.main.asyncAfter(deadline: .now() + (reduceMotion ? 0 : 0.54)) {
                            Haptics.success()
                            FinishSound.play(sound)
                        }
                    }
                }
            }
            // Keep the rows on the moving sheet while their individual springs run.
            .geometryGroup()

            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
            layout {
                // Its word goes where the round buttons beside Close leave no room for it.
                if model.prefs.cooldownButton, !narrow {
                    Button("Cooldown", systemImage: "figure.cooldown") { cooldown = true }
                        .buttonStyle(GlassCapsuleStyle(height: 56, fullWidth: true))
                }
                HStack(spacing: 12) {
                    if model.prefs.cooldownButton, narrow {
                        Button("Cooldown", systemImage: "figure.cooldown") { cooldown = true }
                            .labelStyle(.iconOnly)
                            .buttonStyle(GlassCircleStyle(size: 56))
                    }
                    Button("Close") { dismiss() }
                        .buttonStyle(PrimaryButtonStyle(height: 56, radius: 28))
                        .coachMark(.closeSummary, radius: 28)
                    // The day's note, while it is fresh. Once written it stands on the card, and a tap there changes it.
                    if note == nil, logged, !model.isSample {
                        Button { writing = true } label: { Image(systemName: "square.and.pencil") }
                            .buttonStyle(GlassCircleStyle(size: 56))
                            .accessibilityLabel("Add note")
                            .accessibilityIdentifier("summary.note")
                            .transition(Theme.grow(.trailing))
                    }
                    // The walkthrough's workout is made up: nothing to send.
                    if logged, !model.isSample {
                        let picture = recap?.picture ?? WorkoutPicture(title: "", date: "", highlight: nil, rows: [])
                        ShareLink(item: picture, preview: SharePreview("\(picture.title), \(picture.date)", image: picture)) {
                            Image(systemName: "square.and.arrow.up")
                        }
                        .buttonStyle(GlassCircleStyle(size: 56))
                        .accessibilityLabel("Share workout")
                        .accessibilityIdentifier("summary.share")
                        .transition(Theme.grow(.trailing))
                    }
                }
            }
        }
        .padding(.horizontal, hSize == .regular ? 28 : 20)
        .padding(.vertical, 8)
        .background(Theme.background, in: Theme.squircleLarge)
        // Large text is one column, which has to stay on one half.
        .spansFold(typeSize < .xxLarge)
        .cardCover(item: $remove) { ref in
            ClosesCard { dismiss in
                ConfirmCard(title: "Delete \(ref.name)?", message: "Its sets, warm-ups and notes will be deleted from this workout.",
                            confirmTitle: "Delete", confirm: {
                    dismiss {
                        guard model.currentEntry == ref.entry else { return }
                        model.deleteExercise(ref.name)
                    }
                }, cancel: { dismiss() })
            }
        }
        .cardCover(isPresented: $writing, pageStays: true) {
            NoteSheet(onSave: write).environmentObject(model)
        }
        .cardCover(isPresented: $cooldown, tall: true) {
            CooldownCard().environmentObject(model)
        }
        .onChange(of: underWay ? model.text : nil, initial: true) { _, text in
            guard text != nil else { return }
            // Scan history once per edit. Keep this presentation's goals after marking them celebrated.
            let store = model.goals
            var skipped = celebrate ? Set(store.celebrated.filter { $0.value }.keys) : []
            if let recap { skipped.subtract(recap.goals.map(\.key)) }
            let goals = goalsReachedToday(model.doc, model.settings, store.goals, model.now, skipping: skipped)
            // Not on the first one: that is the card's own entrance.
            withAnimation(recap == nil ? nil : Theme.spring) { recap = Recap(model: model, goals: goals) }
            if celebrate {
                for goal in goals where store.celebrated[goal.key] != true { store.markCelebrated(goal.key) }
            }
        }
    }

    /// What was left goes on the next workout, or off it again. The button answers first, as `write` does.
    private func carry() {
        guard var next = recap, let left = next.left else { return }
        let on = !left.added
        next.left?.added = on
        withAnimation(Theme.spring) { recap = next } completion: {
            // Tapped again meanwhile: only the last tap counts.
            guard recap?.left?.added == on else { return }
            model.carry(left, on)
        }
        AccessibilityNotification.Announcement(on ? "Added to \(left.dayName)" : "Removed from \(left.dayName)").post()
    }

    /// The card says it at once and the log follows: saved first, the whole log was worked out again before anything
    /// moved, and the card stood there for a while without the note.
    private func write(_ text: String) {
        let words = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard var next = recap else { return model.saveNote(words) }
        next.note = words.isEmpty ? nil : words
        let shown = next
        model.waitingNote = words
        withAnimation(Theme.spring) { recap = shown } completion: {
            model.saveWaitingNote()
            // A note the log could not take does not stay on the card.
            guard shown.note != model.note else { return }
            var kept = recap ?? shown
            kept.note = model.note
            withAnimation(Theme.spring) { recap = kept }
        }
    }
}

// MARK: - Display values

private struct Recap {
    struct Metric {
        let value: Double
        let label: String
        /// "1:12" for hours and minutes; the number itself when nil.
        var words: String?
        var text: String { words ?? jsNumber(value) }
    }

    struct Lift {
        let name: String
        let unit: String
        let sets: [SetInput]
        let warmups: [SetInput]
        let bestIndex: Int?
        /// What each set gained on the same set last time.
        let gains: [SetGain?]

        func gain(_ index: Int) -> SetGain? { gains.indices.contains(index) ? gains[index] : nil }

        var spoken: String {
            ([name] + warmups.map { "Warm-up " + Format.set($0, units: unit) }
             + sets.enumerated().map { index, set in
                 "Set \(index + 1), " + Format.set(set, units: unit) + (index == bestIndex ? ", personal best" : "")
                     + (gain(index).map { ", " + $0.spoken } ?? "")
             }).joined(separator: ", ")
        }
    }

    struct Step: Identifiable {
        let id: String
        let lift: Lift?
        let bouts: [CardioEntry]
    }

    struct Award {
        var title: String
        let name: String
        let value: String
        let icon: String
        /// By what it is about, so a line taken away goes itself and the others only move up.
        var id: String { "\(isBest) \(name)" }
        /// A best that didn't reach a goal too.
        var isBest: Bool { title == "Personal best" }
    }

    let title: String
    let date: String
    /// "6:12 to 7:04 PM". Nil when the start is not known, and for cardio and classes, which are logged after.
    let times: String?
    var note: String?
    let insight: String?
    let goals: [ReachedGoal]
    let awards: [Award]
    let steps: [Step]
    let metrics: [Metric]
    /// What the workout didn't get to, for the next one.
    var left: AppModel.LeftOver?

    @MainActor
    init(model: AppModel, goals: [ReachedGoal]) {
        self.goals = goals
        let today = model.today
        title = today.day ?? "Workout"
        date = Format.spokenDate(Format.date(today.date))
        note = model.note
        left = model.leftOver()
        let bests = newBests(model.doc, model.settings, model.now)
        let entry = model.currentEntry
        let steps = model.loggedSteps.map { step in
            let lift = step.lift.map { exercise in
                let scale = model.scale(for: exercise.name)
                let warmups = entry.map { model.warmups(entry: $0, exercise.name) } ?? []
                let best = bests.first { model.key($0.name) == exercise.key }
                return Lift(name: exercise.name, unit: model.unit(exercise.name),
                            sets: exercise.sets.map(scale.set), warmups: warmups.map(scale.set),
                            bestIndex: best.flatMap { exercise.sets.firstIndex(of: $0.set) },
                            gains: model.gains(exercise.name, exercise.sets))
            }
            return Step(id: step.id, lift: lift, bouts: step.bouts)
        }
        self.steps = steps
        let lifts = steps.compactMap(\.lift)

        var highlights = bests.map { best in
            // The set that made it, without the drops that followed.
            let set = model.scale(for: best.name).set(best.set.plain)
            return Award(title: "Personal best", name: best.name,
                         value: Format.set(set, units: model.unit(best.name)), icon: "trophy.fill")
        }
        for item in goals {
            var set = item.goal.set(assisted: isAssisted(item.key))
            // "60 lb each" is the goal's 60 lb.
            set.pair = bests.contains { model.key($0.name) == item.key && $0.set.pair }
            let value = Format.set(model.scale(for: item.name).set(set), units: model.unit(item.name))
            if let index = highlights.firstIndex(where: { model.key($0.name) == item.key && $0.value == value }) {
                highlights[index].title = "Personal best, goal reached"
            } else {
                highlights.append(Award(title: "Goal reached", name: item.name, value: value, icon: "target"))
            }
        }
        awards = highlights

        let sets = lifts.reduce(0) { $0 + $1.sets.count }
        let bouts = steps.flatMap(\.bouts)
        let minutes = bouts.reduce(0) { $0 + $1.minutes }
        let warmups = lifts.reduce(0) { $0 + $1.warmups.count }
        // A made-up workout took no time.
        let span = sets > 0 && !model.isSample ? model.finishedTimes : nil
        // The minutes between the two times as they are written.
        let length = span.map { Int(($0.end.timeIntervalSince1970 / 60).rounded(.down) - ($0.start.timeIntervalSince1970 / 60).rounded(.down)) } ?? 0
        times = length > 0 ? span.map { Self.clock($0.start, $0.end) } : nil
        var totals: [Metric] = []
        if sets > 0 {
            let exercises = lifts.filter { !$0.sets.isEmpty }.count
            totals.append(Metric(value: Double(exercises), label: exercises == 1 ? "Exercise" : "Exercises"))
            totals.append(Metric(value: Double(sets), label: sets == 1 ? "Set" : "Sets"))
            if length >= 60 {
                totals.append(Metric(value: Double(length), label: "Hours", words: String(format: "%d:%02d", length / 60, length % 60)))
            } else if length > 0 {
                totals.append(Metric(value: Double(length), label: length == 1 ? "Minute" : "Minutes"))
            }
        } else if warmups > 0 {
            totals.append(Metric(value: Double(warmups), label: warmups == 1 ? "Warm-up set" : "Warm-up sets"))
        }
        if minutes > 0 {
            totals.append(Metric(value: minutes, label: sets > 0 ? "Cardio min" : (minutes == 1 ? "Minute" : "Minutes")))
            if sets == 0 && bouts.count > 1 {
                totals.append(Metric(value: Double(bouts.count), label: "Activities"))
            }
            if sets == 0, bouts.count == 1, let bout = bouts.first {
                if let distance = bout.distance {
                    totals.append(Metric(value: distance, label: bout.distanceUnit == "km" ? "Kilometers" : "Miles"))
                } else if let speed = bout.speed {
                    totals.append(Metric(value: speed, label: bout.speedUnit ?? "mph"))
                }
            }
        }
        metrics = totals

        // The generic "Push logged" line repeats the title and exercise count.
        let line = awards.isEmpty && sets > 0 ? model.insightHeadline : ""
        insight = line.isEmpty || line.hasPrefix("\(title) logged.") ? nil : line
    }

    /// "6:12 to 7:04 PM", "11:40 AM to 12:30 PM", "18:12 to 19:04".
    private static func clock(_ start: Date, _ end: Date) -> String {
        let from = start.formatted(date: .omitted, time: .shortened), to = end.formatted(date: .omitted, time: .shortened)
        // Said once when it is the same for both.
        for half in ["AM", "PM"] where from.hasSuffix(half) && to.hasSuffix(half) {
            return "\(from.dropLast(2).trimmingCharacters(in: .whitespaces)) to \(to)"
        }
        return "\(from) to \(to)"
    }
}

extension Recap {
    /// The workout as a picture to send. Nil with nothing logged.
    var picture: WorkoutPicture? {
        guard !steps.isEmpty else { return nil }
        let bests = awards.filter { $0.title != "Goal reached" }.count
        let reached = awards.count - awards.filter(\.isBest).count
        let parts = [bests == 0 ? nil : bests == 1 ? "1 personal best" : "\(bests) personal bests",
                     reached == 0 ? nil : reached == 1 ? "Goal reached" : "\(reached) goals reached"].compactMap { $0 }
        return WorkoutPicture(title: title, date: date, highlight: parts.isEmpty ? nil : parts.joined(separator: " \u{00B7} "),
                              rows: steps.map { step in
            .init(lift: step.lift.map { .init(name: $0.name, unit: $0.unit, warmups: $0.warmups, sets: $0.sets, best: $0.bestIndex) },
                  bouts: step.bouts.map { bout in
                // A heart rate is health data: it stays on the phone.
                [bout.name, bout.withoutHeart.summary]
            })
        })
    }
}

// MARK: - Layout

private struct SummaryContent: View {
    let recap: Recap
    let size: CGSize
    /// Half open, the crease through the card: the gap between the two halves of the page sits on it.
    let fold: Fold
    let animate: Bool
    let started: Bool
    let onNote: () -> Void
    let onCarry: () -> Void
    let onDelete: (String) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    /// How the page stood once it had come up. It stays so while exercises are deleted: with fewer of them a roomier
    /// size fits, and the whole page changed to that in one frame.
    private struct Opened {
        let density: Density?
        let steps: Int
        let bestsGrouped: Bool
        /// The room over a page that stands in the middle.
        let top: CGFloat
    }
    @State private var pageHeight: CGFloat = 0
    @State private var opened: Opened?
    /// The size in use; nil for the page that scrolls.
    @State private var density: Density?

    /// The sizes to try, roomiest first. Once up, never a roomier one than it came with, but a smaller one when a note
    /// written since takes more room than is left: held to its size, the page ran on under the buttons.
    private var sizes: [Density?] {
        let all: [Density?] = [.spacious, .standard, .compact, .tight, .inline, nil]
        guard let opened else { return all }
        return Array(all.drop { $0 != opened.density })
    }

    private var ready: Bool { !animate || started }
    private var plainBests: Int { recap.awards.filter(\.isBest).count }
    /// Up to three exercises, however many are left of more.
    private var short: Bool { (opened?.steps ?? recap.steps.count) <= 3 }
    private var reward: Color { Theme.accentInk }
    private var largeText: Bool { typeSize >= .xxLarge }
    /// The crease side to side, with room for a half of the page over and under it.
    private var above: CGRect? {
        guard case .horizontal(let crease) = fold, !largeText, !recap.steps.isEmpty,
              crease.minY >= 200, size.height - crease.maxY >= 160 else { return nil }
        return crease
    }
    /// The overview stands apart from the list of sets.
    private var divided: Bool { split || above != nil }
    private var split: Bool { size.width >= 540 && size.width > size.height && !largeText && !recap.steps.isEmpty }

    private enum Density {
        case spacious, standard, compact, tight
        /// The last before the page scrolls: the sets beside the name instead of under it.
        case inline
        var dense: Bool { self != .spacious && self != .standard }
        /// The counts go into the line under the title.
        var tightest: Bool { self == .tight || self == .inline }
        var spacing: CGFloat {
            switch self { case .spacious: 24; case .standard: 16; case .compact: 12; case .tight, .inline: 8 }
        }
        var rowPadding: CGFloat {
            switch self { case .spacious: 15; case .standard: 10; case .compact: 6; case .tight: 3; case .inline: 2 }
        }
        var inset: CGFloat { dense ? 12 : 16 }
        var name: Font { dense ? .footnote.weight(.semibold) : .subheadline.weight(.semibold) }
        var detail: Font { dense ? .caption2 : .caption }
    }

    var body: some View {
        if let above {
            // On a table: the result on the upright half, the sets on the flat one.
            VStack(spacing: above.height) {
                ViewThatFits(in: .vertical) {
                    overview(.standard, stacked: true)
                    overview(.standard, stacked: false)
                    ScrollView { overview(.compact, stacked: false) }.softEdges()
                }
                .frame(height: above.minY)
                fitted(width: size.width)
            }
        } else if split {
            let crease = fold.crease
            let left = crease.map { floor($0.minX) } ?? floor(size.width * 0.38)
            let gap = crease.map { ceil($0.width) } ?? 20
            HStack(alignment: .top, spacing: gap) {
                // Many bests: closer together, all in sight, before they have to scroll.
                ViewThatFits(in: .vertical) {
                    overview(.standard, stacked: true)
                    overview(.standard, stacked: false)
                    overview(.compact, stacked: false)
                    ScrollView { overview(.compact, stacked: false) }
                        .softEdges()
                        .scrollBounceBehavior(.basedOnSize)
                }
                .frame(width: left, height: size.height)
                fitted(width: size.width - left - gap)
            }
        } else {
            fitted(width: size.width)
        }
    }

    private func fitted(width: CGFloat) -> some View {
        fittedPage(width: width)
            .task(id: [size.width, size.height, largeText ? 1 : 0]) {
                opened = nil
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                opened = Opened(density: density, steps: recap.steps.count, bestsGrouped: plainBests > 1,
                                top: recap.steps.count <= 3 ? max(0, (size.height - pageHeight) / 2) : 0)
            }
    }

    @ViewBuilder
    private func fittedPage(width: CGFloat) -> some View {
        if largeText {
            scrolling(.standard, width: width)
        } else {
            // Measure final-size content even while numbers roll in. Keep a full workout in
            // one screenshot when possible, with a readable scrolling fallback.
            ViewThatFits(in: .vertical) {
                ForEach(sizes, id: \.self) { size in
                    Group {
                        if let size { page(size, width: width) } else { scrolling(.standard, width: width) }
                    }
                    .onAppear { density = size }
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { pageHeight = $0 }
            .modifier(Standing(top: opened?.top ?? (short ? nil : 0)))
        }
    }

    /// A short workout, its check over the name, stands in the middle. A longer one starts under the grabber, so the
    /// room left over is in one place. Once up, a page in the middle keeps its top: as it closed up it slid down, over
    /// the words that were on their way out. It goes up only as far as a note needs: measured under a fixed top, a page
    /// with room above it changed to a smaller size.
    private struct Standing: ViewModifier {
        let top: CGFloat?

        func body(content: Content) -> some View {
            Place(top: top) { content }
        }

        private struct Place: Layout {
            let top: CGFloat?

            func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
                let page = subviews.first?.sizeThatFits(proposal) ?? .zero
                return CGSize(width: page.width, height: max(page.height, proposal.height ?? 0))
            }

            func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
                guard let page = subviews.first else { return }
                let room = ProposedViewSize(bounds.size)
                let left = max(0, bounds.height - page.sizeThatFits(room).height)
                page.place(at: CGPoint(x: bounds.minX, y: bounds.minY + min(top ?? left / 2, left)), proposal: room)
            }
        }
    }

    private func scrolling(_ density: Density, width: CGFloat) -> some View {
        ScrollView {
            page(density, width: width)
        }
        // The list stands inside the page's margin: the bar ran through the edge of its cards.
        .scrollIndicators(.hidden)
        .softEdges()
        .scrollBounceBehavior(.basedOnSize)
    }

    private func page(_ density: Density, width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: density.spacing) {
            if !divided {
                overview(density, stacked: density == .spacious && short)
            }
            if !recap.steps.isEmpty { breakdown(density, width: width) }
            if let left = recap.left { leftRow(left, density).transition(Theme.unfold) }
        }
        .frame(width: width, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        // It moves as one: standing in the middle it goes up as a note comes in, and the note, already at its own
        // place, ran through the line above it.
        .geometryGroup()
    }

    private func overview(_ density: Density, stacked: Bool) -> some View {
        VStack(alignment: .leading, spacing: density.spacing) {
            header(density, stacked: stacked)
            if !recap.metrics.isEmpty && !density.tightest {
                metrics(density)
            }
            if !recap.awards.isEmpty {
                awards(density).transition(Theme.unfold)
            }
            if let insight = recap.insight, density == .spacious || largeText {
                Text(insight).font(.subheadline.weight(.medium))
                    .fixedSize(horizontal: false, vertical: true)
                    .modifier(Arrival(ready: ready, delay: 0.31))
                    .transition(Theme.unfold)
            }
            if let note = recap.note {
                Button(action: onNote) {
                    Label { Text(note).rolls(note) } icon: { Image(systemName: "note.text") }
                        .font(density.dense ? .footnote : .body)
                        .foregroundStyle(Theme.text)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.press)
                .accessibilityLabel("Note: \(note)")
                .accessibilityHint("Changes the note")
                .modifier(Arrival(ready: ready, delay: 0.32))
                .transition(Theme.unfold)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func header(_ density: Density, stacked: Bool) -> some View {
        let size: CGFloat = if stacked { divided ? 92 : 136 }
            else if density.dense { 62 }
            else { density == .spacious ? 106 : 90 }
        let badge = FinishBadge(ready: ready, animate: animate)
            .scaleEffect(size / 100)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
        let layout = stacked ? AnyLayout(VStackLayout(spacing: 18)) : AnyLayout(HStackLayout(spacing: 10))
        return layout {
            if stacked { badge }
            VStack(alignment: stacked ? .center : .leading, spacing: density.dense ? 2 : 4) {
                Text(recap.steps.isEmpty ? "No exercises logged" : "Workout complete")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(reward)
                WholeWords(text: recap.title, style: density.dense ? .title : .largeTitle)
                if density.tightest {
                    let counts = recap.metrics.map { "\($0.text) \($0.label.lowercased())" }
                    Text(([recap.date] + counts).joined(separator: " · ")).font(.caption.weight(.medium))
                } else {
                    // On one line, or the times under the date.
                    ViewThatFits(in: .horizontal) {
                        Text([recap.date, recap.times].compactMap { $0 }.joined(separator: ", ")).lineLimit(1)
                        VStack(alignment: stacked ? .center : .leading, spacing: 1) {
                            Text(recap.date)
                            if let times = recap.times { Text(times) }
                        }
                    }
                    .font(density.dense ? .caption.weight(.medium) : .subheadline.weight(.medium))
                }
            }
            .multilineTextAlignment(stacked ? .center : .leading)
            .frame(maxWidth: .infinity, alignment: stacked ? .center : .leading)
            .modifier(Arrival(ready: ready, delay: 0.10))
            if !stacked { badge }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private func metrics(_ density: Density) -> some View {
        let vertical = typeSize.isAccessibilitySize
        let layout = vertical ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 0))
        return layout {
            // By place: "Exercises" that becomes "Exercise" is the same count.
            ForEach(Array(recap.metrics.enumerated()), id: \.offset) { index, item in
                if index > 0 && !vertical {
                    Divider().frame(height: density.dense ? 30 : 42)
                }
                let labels = vertical ? AnyLayout(HStackLayout()) : AnyLayout(VStackLayout(spacing: 1))
                labels {
                    let value = item.text
                    Text(value)
                        .hidden()
                        .overlay {
                            Text(ready ? value : "0")
                                .contentTransition(.numericText(value: ready ? item.value : 0))
                        }
                        .font(density.dense ? .title2.bold() : .largeTitle.bold())
                        .fontDesign(.rounded)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.65)
                    Text(item.label)
                        .contentTransition(.numericText())
                        .font(density.dense ? .caption.weight(.medium) : .subheadline.weight(.medium))
                }
                .frame(maxWidth: .infinity, alignment: vertical ? .leading : .center)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(item.text) \(item.label)")
                .modifier(Arrival(ready: ready, delay: 0.19 + Double(index) * 0.04))
                .transition(Theme.change)
            }
        }
    }

    /// Two or more plain bests share one heading; a goal keeps its own words.
    private func awards(_ density: Density) -> some View {
        let bests = recap.awards.filter(\.isBest)
        let grouped = bests.count > (opened?.bestsGrouped == true ? 0 : 1)
        return VStack(alignment: .leading, spacing: density.dense ? 6 : 10) {
            if grouped { bestsList(bests, density).transition(Theme.unfold) }
            ForEach(recap.awards.filter { !grouped || !$0.isBest }, id: \.id) { award in
                HStack(spacing: 12) {
                    Image(systemName: award.icon)
                        .font(density.dense ? .body.bold() : .title2.bold())
                        .foregroundStyle(reward)
                        .accessibilityHidden(true)
                    let layout = largeText || split
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                        : AnyLayout(HStackLayout(spacing: 8))
                    layout {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(award.title).font(.caption.bold()).foregroundStyle(reward)
                            Text(award.name).font(density.name)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Text(award.value).font(density.name.monospacedDigit())
                            .multilineTextAlignment(largeText || split ? .leading : .trailing)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
                .transition(Theme.unfold)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, density.dense ? 8 : 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.accent.opacity(0.14), in: density.dense ? Theme.squircleSmall : Theme.squircle)
        .modifier(Arrival(ready: ready, delay: 0.30))
    }

    /// "5 personal bests", then a line for each.
    private func bestsList(_ bests: [Recap.Award], _ density: Density) -> some View {
        let gap: CGFloat = switch density { case .spacious: 9; case .standard: 7; case .compact: 5; case .tight, .inline: 3 }
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "trophy.fill")
                    .font(density.dense ? .body.bold() : .title3.bold())
                    .accessibilityHidden(true)
                // Only the number and the last letter change: as one text every letter rolled.
                HStack(spacing: 0) {
                    Text("\(bests.count)").monospacedDigit().rolls(bests.count)
                    Text(" personal best")
                    if bests.count != 1 { Text("s").transition(Theme.grow(.leading)) }
                }
                .font(density.dense ? .subheadline.bold() : .headline)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(bests.count == 1 ? "1 personal best" : "\(bests.count) personal bests")
            }
            .foregroundStyle(reward)
            .padding(.vertical, gap)
            .accessibilityAddTraits(.isHeader)
            ForEach(bests, id: \.id) { best in
                Divider().transition(Theme.unfold)
                let layout = largeText || split
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                    : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
                layout {
                    Text(best.name).font(density.name)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(best.value).font(density.name.monospacedDigit())
                        .multilineTextAlignment(largeText || split ? .leading : .trailing)
                }
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, gap)
                .accessibilityElement(children: .combine)
                .transition(Theme.unfold)
            }
        }
    }

    // MARK: Sets

    private func breakdown(_ density: Density, width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(recap.steps.enumerated()), id: \.element.id) { index, step in
                if index > 0 { Divider().transition(Theme.unfold) }
                VStack(alignment: .leading, spacing: 0) {
                    if let lift = step.lift {
                        liftRow(lift, density, width: width - 2 * density.inset)
                            .padding(.vertical, density.rowPadding)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Theme.tile)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(lift.spoken)
                            .modifier(SummarySwipeDelete { onDelete(lift.name) })
                    }
                    ForEach(Array(step.bouts.enumerated()), id: \.offset) { _, bout in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(bout.name).font(.headline)
                            Text(bout.summary).font(.subheadline.monospacedDigit())
                        }
                        .padding(.vertical, density.rowPadding)
                        .accessibilityElement(children: .combine)
                    }
                }
                // One drawing: as the row came to rest, its name alone was drawn at the top of the card for a frame.
                .compositingGroup()
                .modifier(Arrival(ready: ready, delay: 0.32 + Double(min(index, 6)) * 0.026))
                // Deleted: covered from its bottom edge as the card closes over it.
                .transition(Theme.unfold)
            }
        }
        .padding(.horizontal, density.inset)
        .padding(.vertical, density.dense ? 3 : 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.tile, in: Theme.squircle)
        .modifier(Arrival(ready: ready, delay: 0.24))
    }

    /// What the workout didn't get to, and one tap to do it in the next one, that once. Tapped again it is off it.
    private func leftRow(_ left: AppModel.LeftOver, _ density: Density) -> some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            VStack(alignment: .leading, spacing: density.dense ? 0 : 2) {
                Text("Not done").font(density.detail.weight(.medium)).foregroundStyle(Theme.mid)
                Text(left.names).font(density.name).fixedSize(horizontal: false, vertical: true)
                let words = "\(left.added ? "On" : "Add to") \(left.dayName), \(Format.comingDay(left.day))"
                Text(words).font(density.detail.weight(.medium)).fixedSize(horizontal: false, vertical: true)
                    .rolls(words)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: onCarry) {
                // As wide as the longer word, so nothing beside it moves.
                Text("Added").hidden()
                    .overlay { Text(left.added ? "Added" : "Add").fixedSize().rolls(left.added, alignment: .center) }
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 16)
                    .frame(minHeight: Theme.tap)
                    .picked(!left.added, in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.press)
            .accessibilityLabel(left.added ? "Remove from \(left.dayName)" : "Add to \(left.dayName)")
            .accessibilityIdentifier("summary.carry")
        }
        .padding(.horizontal, density.inset)
        .padding(.vertical, density.dense ? 6 : 12)
        .background(Theme.tile, in: Theme.squircle)
        .modifier(Arrival(ready: ready, delay: 0.34))
    }

    /// The name, then the sets as Today's pills: a personal best in orange, what a set gained under its pill.
    private func liftRow(_ lift: Recap.Lift, _ density: Density, width: CGFloat) -> some View {
        // Counted where room is short, unless they are all there is.
        let counted = density.dense && !lift.sets.isEmpty && !lift.warmups.isEmpty
        let inline = density == .inline
        let layout = inline ? AnyLayout(HStackLayout(alignment: .top, spacing: 6))
            : AnyLayout(VStackLayout(alignment: .leading, spacing: density.dense ? 4 : 8))
        let heading = inline ? AnyLayout(VStackLayout(alignment: .leading, spacing: 1))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
        return layout {
            heading {
                liftName(lift).font(density.name)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if counted {
                    Text(lift.warmups.count == 1 ? "1 warm-up" : "\(lift.warmups.count) warm-ups")
                        .font(density.detail).fixedSize()
                }
            }
            // As far down as the words of the first pill.
            .padding(.top, inline ? 2 : 0)
            .frame(width: inline ? floor(width * 0.3) : nil)
            PillFlow(spacing: inline ? 4 : density.dense ? 5 : 6) {
                if !counted {
                    ForEach(lift.warmups.indices, id: \.self) { i in
                        SetPill(text: "W " + Format.short(lift.warmups[i]), dim: true, roomy: false, small: density.dense)
                    }
                }
                ForEach(lift.sets.indices, id: \.self) { i in
                    VStack(spacing: 1) {
                        SetPill(text: Format.short(lift.sets[i]), best: i == lift.bestIndex, roomy: false, small: density.dense)
                        if let gain = lift.gain(i) {
                            Text(gain.text).font(density.detail.weight(.bold).monospacedDigit())
                                .foregroundStyle(reward).fixedSize()
                        }
                    }
                }
            }
        }
    }

    /// The pills are bare numbers: their unit stands once, after the name.
    private func liftName(_ lift: Recap.Lift) -> Text {
        guard (lift.sets + lift.warmups).contains(where: { $0.weight?.value != nil }) else { return Text(lift.name) }
        let unit = Text("\u{2002}\(lift.unit)").font(.caption.weight(.medium)).foregroundStyle(Theme.mid)
        return Text("\(Text(lift.name))\(unit)")
    }
}

// MARK: - Motion

private enum Entrance {
    /// The card starts rising before the two arcs draw.
    static let lead = 0.08
}

private struct Arrival: ViewModifier {
    let ready: Bool
    let delay: Double

    func body(content: Content) -> some View {
        content
            .offset(y: ready ? 0 : 10)
            .opacity(ready ? 1 : 0)
            .animation(.spring(duration: 0.34, bounce: 0.09).delay(Entrance.lead + delay), value: ready)
    }
}

/// Two halves of the plate close around the check. The outer pulse leaves no moving
/// parts behind, so the settled card is the same on replay and with Reduce Motion.
private struct FinishBadge: View {
    let ready: Bool
    let animate: Bool

    var body: some View {
        ZStack {
            if animate {
                // A brief burst at the edge of the plate as the check lands.
                ForEach(0..<10, id: \.self) { index in
                    Capsule()
                        .fill(Theme.accent)
                        .frame(width: 2.5, height: 9)
                        .scaleEffect(y: ready ? 0.5 : 1)
                        .opacity(ready ? 0 : 1)
                        .offset(y: ready ? -68 : -43)
                        .animation(.easeOut(duration: 0.36).delay(Entrance.lead + 0.42), value: ready)
                        .opacity(ready ? 1 : 0)
                        .animation(.easeOut(duration: 0.07).delay(Entrance.lead + 0.37), value: ready)
                        .rotationEffect(.degrees(Double(index) * 36))
                }
            }
            ForEach(0..<2, id: \.self) { side in
                Circle()
                    .trim(from: 0, to: ready ? 0.5 : 0)
                    .stroke(Theme.accent, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                    .rotationEffect(.degrees(side == 0 ? -90 : 90))
                    .padding(4)
                    .animation(.timingCurve(0.30, 0, 0.16, 1, duration: 0.34).delay(Entrance.lead + 0.12), value: ready)
            }
            Circle()
                .fill(Theme.accent)
                .scaleEffect(ready ? 0.78 : 0.5)
                .opacity(ready ? 1 : 0)
                .animation(.spring(duration: 0.36, bounce: 0.28).delay(Entrance.lead + 0.24), value: ready)
            Checkmark()
                .trim(from: 0, to: ready ? 1 : 0)
                .stroke(.black, style: StrokeStyle(lineWidth: 8, lineCap: .round, lineJoin: .round))
                .frame(width: 36, height: 26)
                .animation(.timingCurve(0.40, 0, 0.16, 1, duration: 0.19).delay(Entrance.lead + 0.33), value: ready)
        }
        .frame(width: 100, height: 100)
        .allowsHitTesting(false)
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
    /// Let go early and the row glides back instead of snapping.
    @GestureState(resetTransaction: Transaction(animation: Theme.snappy)) private var offset: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .offset(x: offset)
            .background(alignment: .trailing) {
                Image(systemName: "trash.fill").font(.title2)
                    .foregroundStyle(.white)
                    .fixedSize()
                    // As wide as the row has made room for, less the gap. The tile was drawn whole and squeezed: its icon
                    // came in flat and its corners stretched.
                    .frame(width: max(0, -offset - 14)).frame(maxHeight: .infinity)
                    .background(.red)
                    .clipShape(Theme.squircleSmall)
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
            // Clearly sideways only (four times as far across as down), so scrolling the summary never pulls a row.
            .simultaneousGesture(DragGesture(minimumDistance: 30)
                .updating($offset) { value, offset, _ in
                    let d = value.translation
                    if -d.width > abs(d.height) * 4 { offset = RowPull.place(RowSwipe.follow(d.width), reveal: 78) }
                }
                .onEnded { value in
                    let d = value.translation
                    if d.width < -70, value.velocity.width < 300, -d.width > abs(d.height) * 4 { request() }
                })
            .accessibilityAction(named: "Delete exercise", request)
    }
}
