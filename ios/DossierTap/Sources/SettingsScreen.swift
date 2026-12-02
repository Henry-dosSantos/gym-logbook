import DossierCore
import SwiftUI
import UIKit

/// The few settings there are, and the log itself: export, paste in, read.
struct SettingsScreen: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var pasted: String?
    @State private var copied = false
    @State private var copiedForAI = false
    @State private var exportText = ""
    @State private var exportURL: URL?
    @State private var addingDay = false
    @State private var newDay = ""

    var body: some View {
        let rule = globalRule(model.settings)
        NavigationStack {
            Form {
                Section {
                    Stepper(value: Binding(
                        get: { rule.target },
                        set: { model.updateSettings(setGlobal(model.settings, .target, $0)) }
                    ), in: 1...30) {
                        LabeledContent("Reps to move up", value: jsNumber(rule.target))
                    }
                    Stepper(value: Binding(
                        get: { rule.increment },
                        set: { model.updateSettings(setGlobal(model.settings, .increment, $0)) }
                    ), in: 0.5...50, step: 2.5) {
                        LabeledContent("Add", value: "\(jsNumber(rule.increment)) \(model.prefs.units)")
                    }
                } header: {
                    Text("Progression")
                }

                Section("Units") {
                    Picker("Units", selection: Binding(get: { model.prefs.units }, set: { model.setUnits($0) })) {
                        Text("lb").tag("lb")
                        Text("kg").tag("kg")
                    }
                    .pickerStyle(.segmented)
                }

                sportSection
                splitSections
                restSection

                Section {
                    ShareLink(item: model.text, preview: SharePreview("Dossier log")) {
                        Label("Export log", systemImage: "square.and.arrow.up")
                    }
                    Button {
                        UIPasteboard.general.string = model.text
                        copied = true
                    } label: {
                        Label(copied ? "Copied" : "Copy log", systemImage: copied ? "checkmark" : "doc.on.doc")
                    }
                    PasteButton(payloadType: String.self) { strings in
                        let text = strings.joined(separator: "\n")
                        Task { @MainActor in pasted = text }
                    }
                    NavigationLink {
                        LogText(text: model.text)
                    } label: {
                        Label("View log", systemImage: "text.alignleft")
                    }
                    if let exportURL {
                        ShareLink(item: exportURL) {
                            Label("Export for AI", systemImage: "square.and.arrow.up")
                        }
                    }
                    Button {
                        UIPasteboard.general.string = exportText
                        copiedForAI = true
                    } label: {
                        Label(copiedForAI ? "Copied" : "Copy for AI", systemImage: copiedForAI ? "checkmark" : "doc.on.doc")
                    }
                } header: {
                    Text("Log")
                }
            }
            .tint(Theme.text)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark") { dismiss() }
                }
            }
            .confirmationDialog(
                "Replace your log with the pasted text?",
                isPresented: Binding(get: { pasted != nil }, set: { if !$0 { pasted = nil } }),
                titleVisibility: .visible
            ) {
                Button("Replace log", role: .destructive) {
                    if let pasted { model.replaceLog(pasted) }
                    pasted = nil
                }
                Button("Cancel", role: .cancel) { pasted = nil }
            } message: {
                Text("Export your current log first if you want to keep it.")
            }
            .sensoryFeedback(.success, trigger: copied)
            .sensoryFeedback(.success, trigger: copiedForAI)
            .onAppear(perform: prepareExport)
            .onChange(of: model.text) { _, _ in prepareExport() }
            .alert("New day", isPresented: $addingDay) {
                TextField("Name", text: $newDay)
                Button("Add") {
                    let day = newDay.trimmingCharacters(in: .whitespaces)
                    if !day.isEmpty {
                        withAnimation(Theme.spring) { model.setCustomSplit(model.prefs.customSplit + [day]) }
                    }
                    newDay = ""
                }
                Button("Cancel", role: .cancel) { newDay = "" }
            }
        }
    }
}

// MARK: - Sections

extension SettingsScreen {
    /// The readable Markdown export, written to a temporary file for the share sheet.
    fileprivate func prepareExport() {
        let text = readableExport(model.doc, model.settings, model.now, units: model.prefs.units)
        exportText = text
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Dossier log.md")
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
            exportURL = url
        } catch {
            exportURL = nil
        }
    }

    @ViewBuilder
    fileprivate var sportSection: some View {
        let days = Set(model.prefs.sportDays)
        Section("Other training") {
            TextField("Sport", text: Binding(
                get: { model.prefs.sportName },
                set: { model.setSportName($0) }
            ), prompt: Text("e.g. BJJ, soccer, running"))
            .textInputAutocapitalization(.words)

            HStack(spacing: 6) {
                ForEach(0..<7, id: \.self) { i in
                    let weekday = i + 1
                    let on = days.contains(weekday)
                    Button {
                        var next = days
                        if on { next.remove(weekday) } else { next.insert(weekday) }
                        withAnimation(Theme.spring) { model.setSportDays(Array(next)) }
                    } label: {
                        Text(["S", "M", "T", "W", "T", "F", "S"][i])
                    }
                    .buttonStyle(DayToggleStyle(selected: on))
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel(Calendar.current.weekdaySymbols[i])
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .padding(.vertical, 4)

            VStack(alignment: .leading, spacing: 10) {
                Text("On those days")
                Picker("On those days", selection: Binding(
                    get: { model.prefs.sportEffort },
                    set: { model.setSportEffort($0) }
                )) {
                    Text("Maintain").tag(Effort.maintain)
                    Text("Light").tag(Effort.light)
                }
                .pickerStyle(.segmented)
            }
            .padding(.vertical, 4)
        }
    }

    @ViewBuilder
    fileprivate var splitSections: some View {
        Section("Split") {
            Picker("Split", selection: Binding(
                get: { model.prefs.split },
                set: { model.setSplit($0) }
            )) {
                ForEach(SplitPreset.allCases, id: \.self) { preset in
                    Text(preset.title).tag(preset)
                }
            }
            .pickerStyle(.navigationLink)
        }
        if model.prefs.split == .custom {
            Section("Days") {
                ForEach(Array(model.prefs.customSplit.enumerated()), id: \.offset) { _, day in
                    Text(day)
                }
                .onDelete { offsets in
                    var days = model.prefs.customSplit
                    days.remove(atOffsets: offsets)
                    withAnimation(Theme.spring) { model.setCustomSplit(days) }
                }
                .onMove { from, to in
                    var days = model.prefs.customSplit
                    days.move(fromOffsets: from, toOffset: to)
                    withAnimation(Theme.spring) { model.setCustomSplit(days) }
                }
            }
            .environment(\.editMode, .constant(.active))
            Section {
                Button {
                    addingDay = true
                } label: {
                    Label("Add day", systemImage: "plus")
                }
            }
        }
    }

    @ViewBuilder
    fileprivate var restSection: some View {
        Section("Rest timer") {
            Toggle("Rest timer", isOn: Binding(
                get: { model.prefs.restTimer },
                set: { on in
                    if on { RestNotifications.requestPermission() }
                    withAnimation(Theme.spring) { model.setRestTimer(on) }
                }
            ))
            if model.prefs.restTimer {
                Picker("Rest", selection: Binding(
                    get: { model.prefs.restSeconds },
                    set: { model.setRestSeconds($0) }
                )) {
                    ForEach([60, 90, 120, 150, 180, 240, 300], id: \.self) { seconds in
                        Text(RestFormat.clock(seconds)).tag(seconds)
                    }
                }
            }
        }
    }
}

/// A round weekday toggle: interactive glass when off, tinted solid in the text colour with a black letter when on.
private struct DayToggleStyle: ButtonStyle {
    let selected: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.bold())
            .fontDesign(.rounded)
            .foregroundStyle(selected ? Color.black : Theme.text)
            .frame(width: 40, height: 40)
            .contentShape(Circle())
            .glassEffect(selected ? .regular.tint(Theme.text).interactive() : .regular.interactive(), in: Circle())
    }
}

private struct LogText: View {
    let text: String

    var body: some View {
        ScrollView {
            Text(text.isEmpty ? "Empty" : text)
                .font(.system(.footnote, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
        }
        .defaultScrollAnchor(.bottom)
        .navigationTitle("Log")
        .navigationBarTitleDisplayMode(.inline)
    }
}
