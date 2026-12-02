import DossierCore
import SwiftUI
import UIKit

/// The few settings there are, and the log itself: export, paste in, read.
struct SettingsScreen: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var pasted: String?
    @State private var copied = false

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
                } footer: {
                    Text("When set 1 hits this many reps two sessions in a row, the next session starts heavier.")
                }

                Section("Units") {
                    Picker("Units", selection: Binding(get: { model.prefs.units }, set: { model.setUnits($0) })) {
                        Text("lb").tag("lb")
                        Text("kg").tag("kg")
                    }
                    .pickerStyle(.segmented)
                }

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
                } header: {
                    Text("Log")
                } footer: {
                    Text("Your log is plain text that stays on this iPhone. Paste a log from the Dossier web app to bring your history over.")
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
        }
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
