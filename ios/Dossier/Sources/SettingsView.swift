import DossierCore
import SwiftUI

// Port of src/ui/settings-view.ts. Progression (the global rule: reps to hit and how much to add), Custom rules
// (one exercise's own rule), and Merged names (spellings that count as one exercise). Every change is saved at
// once through LogModel.updateSettings, which also refreshes the suggestion at the cursor.

private let targetRange = (min: 1.0, max: 20.0, step: 1.0)
private let incrementRange = (min: 2.5, max: 50.0, step: 2.5)

private func lb(_ v: Double) -> String { "\(jsNumber(v)) lb" }

private func restText(_ seconds: Double) -> String {
    let total = Int(seconds.rounded())
    return "\(total / 60):" + String(format: "%02d", total % 60)
}

private enum Route: Hashable {
    case customRules
    case exercise(key: String, name: String)
    case names
    /// A merged-name group: its index in settings.aliases, or nil for a new one not yet saved.
    case group(Int?)
    case addName
}

struct SettingsView: View {
    @EnvironmentObject private var log: LogModel
    @EnvironmentObject private var tutorial: TutorialGate
    @Environment(\.dismiss) private var dismiss
    @AppStorage(WorkoutPrefs.enabledKey) private var lockScreen = true
    @AppStorage(WorkoutPrefs.restKey) private var restSeconds = 90.0
    @State private var path: [Route] = []
    /// The group being edited. A group needs two names to be saved, so a new one lives here until then.
    @State private var draft: [String] = []
    @State private var slot: Int?

    var body: some View {
        NavigationStack(path: $path) {
            root
                .navigationDestination(for: Route.self) { route in
                    switch route {
                    case .customRules: customRules
                    case let .exercise(key, name): exercisePage(key: key, name: name)
                    case .names: names
                    case .group: group
                    case .addName: addName
                    }
                }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Theme.sheet)
    }

    private var settings: Settings { log.settings }

    // MARK: Root

    private var root: some View {
        let rule = globalRule(settings)
        let custom = settings.exercises.count
        let groups = settings.aliases.count
        return SettingsPage(title: "Settings") {
            SectionLabel("Help", first: true)
            NavRow(label: "How Dossier works", value: "") {
                dismiss()
                tutorial.present()
            }

            SectionLabel("Progression")
            StepperRow(label: "Reps to hit", value: rule.target, range: targetRange, format: { jsNumber($0) }) {
                log.updateSettings(setGlobal(settings, .target, $0))
            }
            StepperRow(label: "Add", value: rule.increment, range: incrementRange, format: lb) {
                log.updateSettings(setGlobal(settings, .increment, $0))
            }
            SectionFooter("When set 1 hits \(jsNumber(rule.target)) reps or more at the same weight two sessions in a row, the next suggestion goes up \(lb(rule.increment)).")

            SectionLabel("Exercises")
            NavRow(label: "Custom rules", value: custom > 0 ? "\(custom)" : "") { path.append(.customRules) }
            SectionFooter("Give one exercise its own reps or step.")

            SectionLabel("Names")
            NavRow(label: "Merged names", value: groups > 0 ? "\(groups)" : "") { path.append(.names) }
            SectionFooter("Spellings that count as one exercise, like Bench and Flat bench.")

            SectionLabel("Lock Screen")
            Toggle(isOn: $lockScreen) {
                Text("Workout").font(Theme.monoFont(17))
            }
            .tint(Theme.text)
            .padding(.horizontal, 8)
            .frame(minHeight: 52)
            StepperRow(label: "Rest", value: restSeconds, range: (min: 30, max: 300, step: 15), format: restText) {
                restSeconds = $0
            }
            SectionFooter("Between sets, the Lock Screen counts down. At zero the Island opens.")
        }
        .onChange(of: lockScreen) { _, on in log.syncLiveActivity(allowStart: on) }
        .onChange(of: restSeconds) { _, _ in log.syncLiveActivity() }
    }

    // MARK: Custom rules

    @State private var confirmReset = false

    private var customRules: some View {
        let list = exerciseList(log.doc, settings.aliases)
        return SettingsPage(title: "Custom rules") {
            SectionFooter("Tap an exercise to give it its own rule.")
            if !settings.exercises.isEmpty {
                if confirmReset {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Reset every custom rule?").font(Theme.monoFont(15))
                        HStack(spacing: 8) {
                            Button("Cancel") { confirmReset = false }.buttonStyle(SettingsButton(accent: false))
                            Button("Reset all") {
                                log.updateSettings(clearAllExerciseRules(settings))
                                confirmReset = false
                                Haptics.tap()
                            }
                            .buttonStyle(SettingsButton(accent: true))
                        }
                    }
                    .padding(8)
                } else {
                    PlainRow(label: "Reset all to default") { confirmReset = true }
                }
            }
            ForEach(list, id: \.key) { item in
                NavRow(label: item.name, value: customText(item.key)) {
                    path.append(.exercise(key: item.key, name: item.name))
                }
            }
        }
        .onDisappear { confirmReset = false }
    }

    private func customText(_ key: String) -> String {
        guard let rule = settings.exercises[key] else { return "" }
        var parts: [String] = []
        if let t = rule.target { parts.append("\(jsNumber(t)) reps") }
        if let i = rule.increment { parts.append("+\(lb(i))") }
        return parts.joined(separator: ", ")
    }

    private func exercisePage(key: String, name: String) -> some View {
        let rule = exerciseRule(settings, key)
        return SettingsPage(title: name) {
            StepperRow(label: "Reps to hit", value: rule.target, range: targetRange, format: { jsNumber($0) }) {
                log.updateSettings(setExerciseRule(settings, key, .target, $0))
            }
            StepperRow(label: "Add", value: rule.increment, range: incrementRange, format: lb) {
                log.updateSettings(setExerciseRule(settings, key, .increment, $0))
            }
            SectionFooter("\(name) goes up \(lb(rule.increment)) after two sessions in a row at \(jsNumber(rule.target)) reps or more.")
            if rule.custom {
                PlainRow(label: "Reset to default") {
                    log.updateSettings(clearExerciseRule(settings, key))
                    Haptics.tap()
                }
            }
        }
    }

    // MARK: Merged names

    private var names: some View {
        SettingsPage(title: "Merged names") {
            PlainRow(label: "New group", symbol: "plus") {
                draft = []
                slot = nil
                path.append(.group(nil))
            }
            ForEach(Array(settings.aliases.enumerated()), id: \.offset) { index, group in
                Button {
                    draft = group
                    slot = index
                    path.append(.group(index))
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(group.first ?? "").font(Theme.monoFont(17))
                            Text(group.dropFirst().joined(separator: ", "))
                                .font(Theme.monoFont(13))
                                .foregroundStyle(Theme.secondary)
                                .lineLimit(2)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").font(.system(size: 13)).foregroundStyle(Theme.secondary)
                    }
                    .multilineTextAlignment(.leading)
                }
                .buttonStyle(SettingsRowStyle())
            }
            SectionFooter("Names in a group share one history and one set of suggestions.")
        }
    }

    private var group: some View {
        SettingsPage(title: draft.first ?? "New group") {
            ForEach(draft, id: \.self) { name in
                HStack {
                    Text(name).font(Theme.monoFont(17))
                    Spacer()
                    Button {
                        draft.removeAll { $0 == name }
                        saveGroup()
                    } label: {
                        Image(systemName: "xmark").font(.system(size: 15)).frame(width: 44, height: 44)
                    }
                    .buttonStyle(PressScale())
                    .accessibilityLabel("Remove \(name)")
                }
                .padding(.leading, 8)
                .frame(minHeight: 52)
            }
            PlainRow(label: "Add name", symbol: "plus") { path.append(.addName) }
            SectionFooter("The first name is the one shown in lists.")
        }
    }

    private var addName: some View {
        let taken = Set((settings.aliases.flatMap { $0 } + draft).map(normName))
        let index = spellingIndex(log.doc, log.doc.entries.count, [])
        let choices = index.recent.compactMap { index.latest[$0] }.filter { !taken.contains(normName($0)) }
        return SettingsPage(title: "Add name") {
            if choices.isEmpty { SectionFooter("No other names.") }
            ForEach(choices, id: \.self) { name in
                PlainRow(label: name) {
                    draft.append(name)
                    saveGroup()
                    path.removeLast()
                }
            }
        }
    }

    /// Writes the draft group into settings: a group with two names or more is saved (in its slot, or appended),
    /// and one that drops below two is removed, as on the web.
    private func saveGroup() {
        var groups = settings.aliases
        if let s = slot, s < groups.count {
            if draft.count >= 2 {
                groups[s] = draft
            } else {
                groups.remove(at: s)
                slot = nil
            }
        } else if draft.count >= 2 {
            groups.append(draft)
            slot = groups.count - 1
        }
        log.updateSettings(setAliasGroups(settings, groups))
    }
}

// MARK: Building blocks

/// A settings page: a scrolling column on the sheet's colour, with its title in the monospaced face.
private struct SettingsPage<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) { content }
                .padding(.horizontal, 12)
                .padding(.bottom, 24)
        }
        .foregroundStyle(Theme.text)
        .background(Theme.sheet)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text(title).font(Theme.monoFont(15, weight: .semibold)).foregroundStyle(Theme.text).lineLimit(1)
            }
        }
        .toolbarBackground(Theme.sheet, for: .navigationBar)
        .tint(Theme.text)
    }
}

private struct SectionLabel: View {
    let text: String
    let first: Bool

    init(_ text: String, first: Bool = false) {
        self.text = text
        self.first = first
    }

    var body: some View {
        Text(text)
            .font(Theme.monoFont(13))
            .foregroundStyle(Theme.secondary)
            .padding(EdgeInsets(top: first ? 8 : 24, leading: 8, bottom: 4, trailing: 8))
            .accessibilityAddTraits(.isHeader)
    }
}

private struct SectionFooter: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(Theme.monoFont(13))
            .foregroundStyle(Theme.secondary)
            .lineSpacing(3)
            .fixedSize(horizontal: false, vertical: true)
            .padding(EdgeInsets(top: 4, leading: 8, bottom: 4, trailing: 8))
    }
}

/// A row that opens another page: the label, a value on the right and a chevron.
private struct NavRow: View {
    let label: String
    let value: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(label).font(Theme.monoFont(17)).lineLimit(2).multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                Text(value).font(Theme.monoFont(15)).foregroundStyle(Theme.secondary).lineLimit(1)
                Image(systemName: "chevron.right").font(.system(size: 13)).foregroundStyle(Theme.secondary)
            }
        }
        .buttonStyle(SettingsRowStyle())
    }
}

/// A row that does something on the spot, optionally with a leading symbol.
private struct PlainRow: View {
    let label: String
    var symbol: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if let symbol { Image(systemName: symbol).font(.system(size: 15)) }
                Text(label).font(Theme.monoFont(17)).lineLimit(2).multilineTextAlignment(.leading)
                Spacer()
            }
        }
        .buttonStyle(SettingsRowStyle())
    }
}

/// A labelled − / + stepper (the web's stepper): a haptic per step, and the ends disabled at the limits.
private struct StepperRow: View {
    let label: String
    let value: Double
    let range: (min: Double, max: Double, step: Double)
    let format: (Double) -> String
    let onChange: (Double) -> Void

    var body: some View {
        HStack(spacing: 12) {
            Text(label).font(Theme.monoFont(17))
            Spacer()
            Text(format(value))
                .font(Theme.monoFont(17))
                .contentTransition(.numericText(value: value))
                .animation(Theme.ease(0.16), value: value)
            HStack(spacing: 0) {
                stepButton("minus", "Decrease", -1, enabled: value > range.min)
                Theme.hairline.frame(width: 1, height: 20)
                stepButton("plus", "Increase", 1, enabled: value < range.max)
            }
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.hairline, lineWidth: 1))
        }
        .padding(.leading, 8)
        .frame(minHeight: 56)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(format(value))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: step(1)
            case .decrement: step(-1)
            @unknown default: break
            }
        }
    }

    private func stepButton(_ symbol: String, _ label: String, _ dir: Double, enabled: Bool) -> some View {
        Button { step(dir) } label: {
            Image(systemName: symbol).font(.system(size: 15)).frame(width: 44, height: 40).contentShape(Rectangle())
        }
        .buttonStyle(PressScale())
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.3)
        .accessibilityLabel(label)
    }

    private func step(_ dir: Double) {
        let next = (min(range.max, max(range.min, value + dir * range.step)) * 100).rounded() / 100
        guard next != value else { return }
        Haptics.tap()
        onChange(next)
    }
}

private struct SettingsRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(Theme.text)
            .padding(.horizontal, 8)
            .frame(minHeight: 52)
            .contentShape(RoundedRectangle(cornerRadius: 10))
            .background(configuration.isPressed ? Theme.pressed : .clear, in: RoundedRectangle(cornerRadius: 10))
    }
}

private struct SettingsButton: ButtonStyle {
    let accent: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.monoFont(15, weight: accent ? .semibold : .regular))
            .foregroundStyle(accent ? Color.black : Theme.text)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(accent ? Theme.text : (configuration.isPressed ? Theme.pressed : .clear),
                        in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(accent ? Theme.text : Theme.hairline, lineWidth: 1))
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
    }
}
