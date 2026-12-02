import DossierCore
import SwiftUI

/// Before a workout: what the app expects today to be (day, plan, options) and one dominant Start button.
/// After Finish: today's summary and a way back in.
struct HomeView: View {
    @EnvironmentObject private var model: AppModel
    @State private var naming = false
    @State private var newDay = ""
    @State private var showSettings = false

    var body: some View {
        content
            // Start the iCloud Drive mirror (once; it does nothing without the iCloud capability).
            .task { await CloudSync.shared.attach(model) }
    }

    @ViewBuilder
    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.section) {
                if model.today.started {
                    FinishedCard()
                        .padding(.horizontal, Theme.margin)
                } else if let selected = model.selectedChoice {
                    DaySelector(selectedKey: selected.key, naming: $naming)
                    PlanCard(day: selected, items: model.plan(for: selected), units: model.prefs.units)
                        .padding(.horizontal, Theme.margin)
                    OptionsGroup()
                        .padding(.horizontal, Theme.margin)
                }
            }
            .padding(.top, 8)
            .padding(.bottom, Theme.section)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Theme.background)
        .navigationTitle(model.now.formatted(.dateTime.weekday(.wide)))
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Settings", systemImage: "gearshape") { showSettings = true }
            }
        }
        .safeAreaInset(edge: .bottom) { bottomAction }
        .sheet(isPresented: $showSettings) {
            SettingsScreen()
                .environmentObject(model)
        }
        .sensoryFeedback(.impact(weight: .light), trigger: showSettings) { _, new in new }
        .sensoryFeedback(.impact(weight: .light), trigger: model.apartment)
        .animation(Theme.spring, value: model.apartment)
        .alert("New day", isPresented: $naming) {
            TextField("Name", text: $newDay)
            Button("Start") {
                let day = newDay.trimmingCharacters(in: .whitespaces)
                if !day.isEmpty { withAnimation(Theme.spring) { model.start(day) } }
                newDay = ""
            }
            Button("Cancel", role: .cancel) { newDay = "" }
        } message: {
            Text("Upper, Arms, Full body\u{2026}")
        }
    }

    /// The one dominant element: Start (or, after Finish, a quiet Keep going).
    @ViewBuilder
    private var bottomAction: some View {
        Group {
            if model.today.started {
                Button {
                    withAnimation(Theme.spring) { model.resume() }
                } label: {
                    Label("Keep going", systemImage: "arrow.uturn.backward")
                }
                .buttonStyle(GlassSquircleStyle(height: 60, radius: 22))
            } else if let selected = model.selectedChoice {
                Button {
                    withAnimation(Theme.spring) { model.start(selected.name) }
                } label: {
                    Text("Start \(selected.name)")
                }
                .buttonStyle(PrimaryButtonStyle(height: 60, radius: 22))
            }
        }
        .padding(.horizontal, Theme.margin)
        .padding(.bottom, 8)
    }
}

extension Effort {
    var title: String {
        switch self {
        case .full: return "Full"
        case .maintain: return "Maintain"
        case .light: return "Light"
        }
    }
}

// MARK: - Day selector

/// The predicted day first (selected), the other days after it, then "+". Selecting only selects.
private struct DaySelector: View {
    @EnvironmentObject private var model: AppModel
    let selectedKey: String
    @Binding var naming: Bool

    var body: some View {
        ScrollView(.horizontal) {
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    ForEach(model.choices, id: \.key) { choice in
                        Button(choice.name) {
                            withAnimation(Theme.spring) { model.selectDay(choice.key) }
                        }
                        .buttonStyle(DayChipStyle(selected: choice.key == selectedKey))
                        .accessibilityAddTraits(choice.key == selectedKey ? .isSelected : [])
                    }
                    Button {
                        naming = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .buttonStyle(GlassCapsuleStyle())
                    .accessibilityLabel("New day")
                }
            }
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
        .contentMargins(.horizontal, Theme.margin, for: .scrollContent)
        .sensoryFeedback(.selection, trigger: selectedKey)
    }
}

/// A day capsule: interactive glass; the selected one is tinted solid with a black label.
private struct DayChipStyle: ButtonStyle {
    let selected: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .fontDesign(.rounded)
            .foregroundStyle(selected ? Color.black : Theme.text)
            .lineLimit(1)
            .padding(.horizontal, 18)
            .frame(minHeight: Theme.tap)
            .contentShape(Capsule())
            .glassEffect(selected ? .regular.tint(Theme.text).interactive() : .regular.interactive(), in: Capsule())
    }
}

// MARK: - Plan

/// "Reads your mind": the day and where, how many exercises, and the first set of each, as the app predicts them.
private struct PlanCard: View {
    @EnvironmentObject private var model: AppModel
    let day: DayChoice
    let items: [PlanItem]
    let units: String

    private let shown = AppModel.planShown

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.group) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(day.name)
                        .font(.title2.bold())
                        .fontDesign(.rounded)
                        .lineLimit(1)
                    if !items.isEmpty {
                        Text(items.count == 1 ? "1 exercise" : "\(items.count) exercises")
                            .font(.headline)
                    }
                }
                Spacer(minLength: 8)
                placeButton
            }
            if items.isEmpty {
                Text("Pick exercises as you go")
                    .font(.body.weight(.semibold))
            } else {
                ForEach(items.prefix(shown)) { item in
                    HStack(alignment: .firstTextBaseline, spacing: Theme.group) {
                        Text(item.name)
                            .font(.body.weight(.semibold))
                            .lineLimit(1)
                        Spacer(minLength: 8)
                        if let set = item.set, let weight = Format.weight(set, units: units) {
                            Text(weight)
                                .font(.body)
                                .monospacedDigit()
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                                .layoutPriority(1)
                        }
                    }
                    .transition(.opacity)
                    // "Rows, 185 lb".
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(planLabel(item))
                }
                if items.count > shown {
                    Text("\(items.count - shown) more")
                        .font(.body.weight(.semibold))
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.tile, in: Theme.squircle)
        .animation(Theme.spring, value: items.map(\.name))
    }

    private func planLabel(_ item: PlanItem) -> String {
        guard let set = item.set, let weight = Format.weight(set, units: units) else { return item.name }
        return "\(item.name), \(weight)"
    }

    /// Where you train today: it changes the plan, so it lives here. Tap to switch.
    private var placeButton: some View {
        Button {
            withAnimation(Theme.spring) { model.setApartment(!model.apartment) }
        } label: {
            if model.apartment {
                Label("Apartment", systemImage: "house.fill")
            } else {
                Label("Gym", systemImage: "dumbbell.fill")
            }
        }
        .buttonStyle(GlassCapsuleStyle())
        .accessibilityLabel(model.apartment ? "Place: Apartment" : "Place: Gym")
        .accessibilityHint("Switches between the gym and the apartment gym")
    }
}

// MARK: - Options

/// Effort as a native segmented picker, straight under the plan card: a box around one control only adds clutter.
private struct OptionsGroup: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.group) {
            // Only when the app chose the mode for you (a long break, a sport day): that is why it differs.
            if let reason = model.effortReason {
                Text(reason)
                    .font(.subheadline.weight(.semibold))
                    .transition(.opacity)
            }
            Picker("Effort", selection: Binding(
                get: { model.effort },
                set: { new in withAnimation(Theme.spring) { model.chooseEffort(new) } }
            )) {
                ForEach(Effort.allCases, id: \.self) { effort in
                    Text(effort.title).tag(effort)
                }
            }
            .pickerStyle(.segmented)
            .frame(minHeight: Theme.tap)
            .sensoryFeedback(.selection, trigger: model.effort)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(Theme.spring, value: model.effortReason)
    }
}

// MARK: - Finished

/// Shown after Finish: what today added up to.
private struct FinishedCard: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.group) {
            HStack(spacing: Theme.group) {
                // Matches the finish reward: a small green disc with a white check.
                Circle()
                    .fill(Theme.reward)
                    .frame(width: 28, height: 28)
                    .overlay {
                        Image(systemName: "checkmark")
                            .font(.footnote.weight(.heavy))
                            .foregroundStyle(.white)
                    }
                    .accessibilityHidden(true)
                Text(model.today.day ?? "Workout")
                    .font(.title2.bold())
                    .fontDesign(.rounded)
            }
            Text("\(countText(model.today.exercises.count, "exercise")) \u{00B7} \(countText(model.today.setCount, "set"))")
                .font(.headline)
            ForEach(model.today.exercises, id: \.key) { ex in
                HStack(alignment: .firstTextBaseline) {
                    Text(ex.name).font(.body.weight(.semibold))
                    Spacer(minLength: 8)
                    Text(Format.setCount(ex.sets.count))
                        .font(.body)
                        .monospacedDigit()
                        .lineLimit(1)
                }
            }
            if let note = model.note {
                Text(note)
                    .font(.body)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.tile, in: Theme.squircle)
        // One element: "Push, done. 5 exercises, 17 sets. Bench 4 sets. ..."
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(summaryLabel)
    }

    private var summaryLabel: String {
        var parts = ["\(model.today.day ?? "Workout"), done",
                     "\(countText(model.today.exercises.count, "exercise")), \(countText(model.today.setCount, "set"))"]
        parts += model.today.exercises.map { "\($0.name), \(Format.setCount($0.sets.count))" }
        if let note = model.note { parts.append("Note: \(note)") }
        return parts.joined(separator: ". ")
    }

    private func countText(_ n: Int, _ word: String) -> String { n == 1 ? "1 \(word)" : "\(n) \(word)s" }
}

struct Stat: View {
    let value: String
    let label: String
    /// The number behind `value`, so digits roll in the right direction.
    var number: Double?

    private var transition: ContentTransition {
        number.map { ContentTransition.numericText(value: $0) } ?? .numericText()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value)
                .font(.largeTitle.bold())
                .fontDesign(.rounded)
                .monospacedDigit()
                .contentTransition(transition)
            Text(label)
                .font(.footnote.weight(.semibold))
        }
    }
}

enum Format {
    /// "11/28" -> "Nov 28".
    static func date(_ md: String) -> String {
        let parts = md.split(separator: "/").compactMap { Int($0) }
        guard parts.count == 2, (1...12).contains(parts[0]) else { return md }
        return Calendar.current.shortMonthSymbols[parts[0] - 1] + " \(parts[1])"
    }

    static func weight(_ w: Weight?) -> String {
        switch w {
        case nil: return "BW"
        case .max: return "Max"
        case let .number(n): return jsNumber(n)
        }
    }

    /// "290 lb for 4 reps", "60 lb each for 10 reps", "Max for 6 reps", "10 reps", "315 lb for 1 rep".
    static func set(_ s: SetInput, units: String = "lb") -> String {
        let reps = s.reps == 1 ? "1 rep" : "\(s.reps) reps"
        switch s.weight {
        case nil: return reps
        case .max: return "Max for \(reps)"
        case let .number(n): return "\(jsNumber(n)) \(units)\(s.pair ? " each" : "") for \(reps)"
        }
    }

    /// Only the weight a set starts at, for Home: "185 lb", "35 lb each" for a pair, "Max"; nil for bodyweight.
    static func weight(_ s: SetInput, units: String = "lb") -> String? {
        switch s.weight {
        case nil: return nil
        case .max: return "Max"
        case let .number(n): return "\(jsNumber(n)) \(units)\(s.pair ? " each" : "")"
        }
    }

    private static let monthNames = ["January", "February", "March", "April", "May", "June", "July", "August",
                                     "September", "October", "November", "December"]

    /// "Dec 2" -> "December 2", for VoiceOver. Anything else comes back as it was.
    static func spokenDate(_ short: String) -> String {
        let parts = short.split(separator: " ", maxSplits: 1).map(String.init)
        guard parts.count == 2,
              let month = monthNames.first(where: { $0.lowercased().hasPrefix(parts[0].lowercased()) && parts[0].count == 3 })
        else { return short }
        return "\(month) \(parts[1])"
    }

    /// "↑ 18 since Sep" -> "up 18 since Sep", for VoiceOver.
    static func spokenChange(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{2191} ", with: "up ").replacingOccurrences(of: "\u{2193} ", with: "down ")
    }

    /// "3 sets".
    static func setCount(_ n: Int) -> String { n == 1 ? "1 set" : "\(n) sets" }
}
