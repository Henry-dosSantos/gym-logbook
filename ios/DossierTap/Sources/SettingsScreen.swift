import DossierCore
import DossierStore
import SwiftUI
import QuickLook
import UIKit
import UniformTypeIdentifiers

/// The few settings there are, and the log itself: export, paste in, read.
struct SettingsScreen: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var importing = false
    @State private var copied = false
    @State private var exportText = ""
    @State private var exportURL: URL?
    @State private var addingDay = false
    @State private var newDay = ""
    /// Units tapped in the picker, waiting for the confirm (switching only relabels the numbers).
    @State private var pendingUnits: String?
    @ObservedObject private var cloud = CloudSync.shared

    private var cloudStatus: String {
        switch cloud.status {
        case .on: return "On"
        case .starting: return "Checking"
        case .unavailable: return "Off"
        }
    }

    /// The app's folder in Files, where the log and the Backups folder are.
    private var folderURL: URL? { model.logURL?.deletingLastPathComponent() }
    /// Browsing that folder (the Files browser, opened right on it), and the file picked there to preview.
    @State private var browsing = false
    @State private var preview: URL?

    var body: some View {
        let rule = globalRule(model.settings, units: model.prefs.units)
        NavigationStack {
            Form {
                Section {
                    Stepper(value: Binding(
                        get: { rule.target },
                        set: { model.updateSettings(setGlobal(model.settings, .target, $0, units: model.prefs.units)) }
                    ), in: 1...30) {
                        LabeledContent("Add weight after", value: "\(jsNumber(rule.target)) reps")
                    }
                    // The same step as the workout's − and +: 5 lb or 2.5 kg.
                    Stepper(value: Binding(
                        get: { rule.increment },
                        set: { model.updateSettings(setGlobal(model.settings, .increment, $0, units: model.prefs.units)) }
                    ), in: model.step...50, step: model.step) {
                        LabeledContent("Add each time", value: "\(jsNumber(rule.increment)) \(model.prefs.units)")
                    }
                } header: {
                    Text("Progression")
                } footer: {
                    Text("When your sets reach \(jsNumber(rule.target)) reps, the next workout adds \(jsNumber(rule.increment)) \(model.prefs.units).")
                }

                Section("Units") {
                    Picker("Units", selection: Binding(get: { model.prefs.units }, set: { pendingUnits = $0 })) {
                        Text("lb").tag("lb")
                        Text("kg").tag("kg")
                    }
                    .pickerStyle(.segmented)
                }

                Section("Appearance") {
                    Picker("Appearance", selection: Binding(get: { model.prefs.appearance },
                                                            set: { model.setAppearance($0) })) {
                        Text("Dark").tag("dark")
                        Text("Light").tag("light")
                        Text("System").tag("system")
                    }
                    .pickerStyle(.segmented)
                }

                sportSection
                splitSections
                restSection

                Section {
                    // One row for the four ways out: share or copy, the log as written or the readable version.
                    Menu {
                        ShareLink(item: model.text, preview: SharePreview("Dossier log")) {
                            Label("Share log", systemImage: "square.and.arrow.up")
                        }
                        Button {
                            UIPasteboard.general.string = model.text
                            copied = true
                        } label: {
                            Label("Copy log", systemImage: "doc.on.doc")
                        }
                        Divider()
                        if let exportURL {
                            ShareLink(item: exportURL) {
                                Label("Share for AI", systemImage: "square.and.arrow.up")
                            }
                        }
                        Button {
                            UIPasteboard.general.string = exportText
                            copied = true
                        } label: {
                            Label("Copy for AI", systemImage: "doc.on.doc")
                        }
                    } label: {
                        Label(copied ? "Copied" : "Export", systemImage: copied ? "checkmark" : "square.and.arrow.up")
                    }
                    Button {
                        importing = true
                    } label: {
                        Label("Import log", systemImage: "square.and.arrow.down")
                    }
                    NavigationLink {
                        LogText(text: model.text)
                    } label: {
                        Label("View log", systemImage: "text.alignleft")
                    }
                } header: {
                    Text("Log")
                }

                Section {
                    // Only when it is on: the iCloud capability needs a paid developer account, so a Personal Team
                    // build never has it, and an "Off" row would only raise the question.
                    if cloud.status == .on {
                        LabeledContent("iCloud Drive", value: cloudStatus)
                    }
                    NavigationLink {
                        SnapshotList()
                    } label: {
                        Label("Snapshots", systemImage: "clock.arrow.circlepath")
                    }
                    Button {
                        browsing = true
                    } label: {
                        Label("Show in Files", systemImage: "folder")
                    }
                    .disabled(folderURL == nil)
                } header: {
                    Text("Backup")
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
            .fileImporter(isPresented: $browsing, allowedContentTypes: [.item], allowsMultipleSelection: false) { result in
                // Picking a file there previews it here (the log, or a snapshot in Backups).
                if case let .success(urls) = result, let url = urls.first { preview = url }
            }
            .fileDialogDefaultDirectory(folderURL)
            .quickLookPreview($preview)
            .sheet(isPresented: $importing) {
                ImportFlow(onCancel: { importing = false }, onImported: { importing = false })
                    .environmentObject(model)
            }
            .sensoryFeedback(.success, trigger: copied) { _, new in new }
            // "Copied" goes back to "Export" after a moment.
            .task(id: copied) {
                guard copied else { return }
                try? await Task.sleep(for: .seconds(2))
                copied = false
            }
            .confirmationDialog(pendingUnits.map { "Switch to \($0)?" } ?? "",
                                isPresented: Binding(get: { pendingUnits != nil }, set: { if !$0 { pendingUnits = nil } }),
                                titleVisibility: .visible) {
                Button("Switch label to \(pendingUnits ?? "")") {
                    if let units = pendingUnits { model.setUnits(units) }
                    pendingUnits = nil
                }
                Button("Cancel", role: .cancel) { pendingUnits = nil }
            } message: {
                Text("Your logged numbers stay as they are; only the label changes, so 225 \(model.prefs.units) shows as 225 \(pendingUnits ?? ""). Use this if the numbers were \(pendingUnits ?? "") all along.")
            }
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
        .presentationSizing(.form)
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

            // Seven glass circles in a row: one container, so they render as one layer.
            GlassEffectContainer(spacing: 6) {
                HStack(spacing: 6) {
                    // In the locale's week order (Monday first where that is the custom).
                    ForEach(0..<7, id: \.self) { i in
                        let weekday = (i + Calendar.current.firstWeekday - 1) % 7 + 1
                        let on = days.contains(weekday)
                        Button {
                            var next = days
                            if on { next.remove(weekday) } else { next.insert(weekday) }
                            withAnimation(Theme.spring) { model.setSportDays(Array(next)) }
                        } label: {
                            Text(Calendar.current.veryShortStandaloneWeekdaySymbols[weekday - 1])
                        }
                        .buttonStyle(DayToggleStyle(selected: on))
                        .frame(maxWidth: .infinity)
                        .accessibilityLabel(Calendar.current.weekdaySymbols[weekday - 1])
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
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
            .foregroundStyle(selected ? Theme.onText : Theme.text)
            // 44 pt tall to tap; as wide as seven fit across the row (up to 44), the glass a circle inside.
            .frame(minWidth: 32, maxWidth: Theme.tap, minHeight: Theme.tap)
            .contentShape(Rectangle())
            .glassEffect(.choice(selected: selected), in: Circle())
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

/// Every snapshot of the log, newest first; tapping one offers to put it back.
private struct SnapshotList: View {
    @EnvironmentObject private var model: AppModel
    @State private var picked: Snapshot?
    @State private var restored = false

    var body: some View {
        let snapshots = model.snapshots
        List {
            if snapshots.isEmpty {
                Text("The first snapshot is saved the first time the log changes on a new day.")
                    .font(.body)
            }
            ForEach(snapshots, id: \.url) { snapshot in
                Button {
                    picked = snapshot
                } label: {
                    HStack {
                        Text(title(snapshot)).font(.body.weight(.semibold))
                        Spacer()
                        Text(detail(snapshot)).font(.body)
                    }
                    .foregroundStyle(Theme.text)
                    .frame(minHeight: Theme.tap)
                }
            }
        }
        .navigationTitle("Snapshots")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(
            "Put this snapshot back?",
            isPresented: Binding(get: { picked != nil }, set: { if !$0 { picked = nil } }),
            titleVisibility: .visible
        ) {
            Button("Restore", role: .destructive) {
                if let picked { model.restore(picked) }
                picked = nil
                restored = true
            }
            Button("Cancel", role: .cancel) { picked = nil }
        } message: {
            Text("Your current log is saved as a snapshot first.")
        }
        .sensoryFeedback(.success, trigger: restored)
    }

    private func title(_ s: Snapshot) -> String {
        s.date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().year())
    }

    private func detail(_ s: Snapshot) -> String {
        switch s.kind {
        case .daily: return "Start of day"
        case .before:
            switch s.reason {
            case "import": return "Before import"
            case "restore": return "Before restore"
            case "icloud": return "Before iCloud copy"
            case "icloud conflict": return "iCloud conflict"
            default: return "Before change"
            }
        }
    }
}
