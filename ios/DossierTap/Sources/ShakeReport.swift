import DossierCore
import SwiftUI
import UIKit

extension Notification.Name {
    /// Posted from `UIWindow.motionEnded` after the key window has already been drawn into an image.
    static let dossierShake = Notification.Name("dossierShake")
}

/// One install of the window shake hook. The screenshot is taken inside `motionEnded`, before SwiftUI
/// presents anything, and handed to the notification as the object.
enum ShakeCapture {
    static var enabled = true
    private static var installed = false

    static func install() {
        guard !installed else { return }
        installed = true
        let cls: AnyClass = UIWindow.self
        let original = #selector(UIWindow.motionEnded(_:with:))
        let hooked = #selector(UIWindow.dossier_motionEnded(_:with:))
        guard let originalMethod = class_getInstanceMethod(cls, original),
              let hookedMethod = class_getInstanceMethod(cls, hooked) else { return }
        let didAdd = class_addMethod(cls, original, method_getImplementation(hookedMethod), method_getTypeEncoding(hookedMethod))
        if didAdd {
            class_replaceMethod(cls, hooked, method_getImplementation(originalMethod), method_getTypeEncoding(originalMethod))
        } else {
            method_exchangeImplementations(originalMethod, hookedMethod)
        }
    }

    /// The app's own window, as it is right now. `afterScreenUpdates` is false so a sheet that has not
    /// appeared yet cannot sneak into the picture.
    static func image(of window: UIWindow) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = window.screen.scale
        let renderer = UIGraphicsImageRenderer(bounds: window.bounds, format: format)
        return renderer.image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: false)
        }
    }
}

extension UIWindow {
    @objc func dossier_motionEnded(_ motion: UIEvent.EventSubtype, with event: UIEvent?) {
        if motion == .motionShake, ShakeCapture.enabled {
            let shot = ShakeCapture.image(of: self)
            NotificationCenter.default.post(name: .dossierShake, object: shot)
        }
        dossier_motionEnded(motion, with: event)
    }
}

/// What a shake caught, before the sheet exists.
struct ShakeDraft: Identifiable {
    let id = UUID()
    let image: UIImage
    let context: String
    let when: Date
}

@MainActor
enum ShakeContext {
    static func describe(model: AppModel, route: AppRoute) -> String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        var lines = [
            "Dossier Tap \(version) (\(build))",
            "iOS \(UIDevice.current.systemVersion)",
            "\(UIDevice.current.model) · \(machine())",
            "Screen: \(screen(model: model, route: route))",
            workoutLine(model),
            restLine(model),
            "Time: \(Date().formatted(date: .abbreviated, time: .standard))",
            "",
            "Log, last 50 lines:",
            tail(model.text, 50),
        ]
        return lines.joined(separator: "\n")
    }

    private static func screen(model: AppModel, route: AppRoute) -> String {
        if model.showWelcome { return "Welcome" }
        if model.showTutorial { return "Tutorial" }
        if model.inWorkout { return "Workout" }
        switch route.tab {
        case .today:
            if model.workoutFinished { return "Today, finished" }
            return model.today.started ? "Today, in progress" : "Today"
        case .history: return "History"
        case .progress: return "Progress"
        }
    }

    private static func workoutLine(_ model: AppModel) -> String {
        guard model.today.started else { return "Workout: none" }
        let day = model.today.day ?? "Workout"
        let exercise = model.current ?? "none"
        let logged = model.currentSets.count
        let next = Format.set(model.draft, units: model.prefs.units)
        return "Workout: \(day) · \(exercise) · \(logged) sets logged · next \(next)"
    }

    private static func restLine(_ model: AppModel) -> String {
        guard model.prefs.restTimer else { return "Rest timer: off" }
        guard let end = model.restEnds, end.timeIntervalSinceNow > 0 else { return "Rest timer: not running" }
        return "Rest timer: \(RestFormat.clock(model.restRemaining)) left"
    }

    private static func tail(_ text: String, _ count: Int) -> String {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        let last = lines.suffix(count)
        return last.isEmpty ? "(empty)" : last.joined(separator: "\n")
    }

    private static func machine() -> String {
        var system = utsname()
        uname(&system)
        return withUnsafePointer(to: &system.machine) {
            $0.withMemoryRebound(to: CChar.self, capacity: 1) { String(cString: $0) }
        }
    }
}

// MARK: - Saved reports

struct SavedReport: Codable, Identifiable, Equatable {
    var id: UUID
    var created: Date
    var note: String
    var context: String

    var title: String { created.formatted(date: .abbreviated, time: .shortened) }
}

@MainActor
final class FeedbackLibrary: ObservableObject {
    static let shared = FeedbackLibrary()
    @Published private(set) var reports: [SavedReport] = []

    private init() { reload() }

    func reload() { reports = (try? loadIndex()) ?? [] }

    func add(image: UIImage, note: String, context: String, when: Date) {
        let report = SavedReport(id: UUID(), created: when, note: note, context: context)
        guard let folder = try? Self.folder() else { return }
        if let data = image.pngData() {
            try? data.write(to: folder.appendingPathComponent(report.id.uuidString).appendingPathExtension("png"),
                            options: .atomic)
        }
        var all = reports
        all.insert(report, at: 0)
        reports = all
        try? write(all)
    }

    func delete(_ id: UUID) {
        guard let folder = try? Self.folder() else { return }
        try? FileManager.default.removeItem(at: folder.appendingPathComponent(id.uuidString).appendingPathExtension("png"))
        reports.removeAll { $0.id == id }
        try? write(reports)
    }

    func image(_ id: UUID) -> UIImage? {
        guard let folder = try? Self.folder() else { return nil }
        let url = folder.appendingPathComponent(id.uuidString).appendingPathExtension("png")
        guard let data = try? Data(contentsOf: url) else { return nil }
        return UIImage(data: data)
    }

    func reportText(_ report: SavedReport) -> String {
        var parts = [report.context]
        let note = report.note.trimmingCharacters(in: .whitespacesAndNewlines)
        if !note.isEmpty { parts.append("Note:\n\(note)") }
        return parts.joined(separator: "\n\n")
    }

    private func loadIndex() throws -> [SavedReport] {
        let url = try Self.folder().appendingPathComponent("index.json")
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        return try JSONDecoder().decode([SavedReport].self, from: Data(contentsOf: url))
    }

    private func write(_ reports: [SavedReport]) throws {
        let data = try JSONEncoder().encode(reports)
        try data.write(to: Self.folder().appendingPathComponent("index.json"), options: .atomic)
    }

    private static func folder() throws -> URL {
        let base = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                appropriateFor: nil, create: true)
        let dir = base.appendingPathComponent("Dossier/feedback", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
}

// MARK: - Composer

struct ShakeReportSheet: View {
    @Environment(\.dismiss) private var dismiss
    let draft: ShakeDraft
    @ObservedObject private var library = FeedbackLibrary.shared
    @State private var note = ""
    @State private var zoom = false
    @State private var sharing = false
    @FocusState private var noteFocused: Bool

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.section) {
                    Button { zoom = true } label: {
                        Image(uiImage: draft.image)
                            .resizable()
                            .scaledToFit()
                            .frame(maxWidth: .infinity)
                            .frame(maxHeight: 220)
                            .clipShape(Theme.squircleSmall)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Screenshot")
                    .accessibilityHint("Shows it full size")

                    Text(draft.context)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)

                    TextField("What happened?", text: $note, axis: .vertical)
                        .font(.body.weight(.semibold))
                        .lineLimit(3...8)
                        .focused($noteFocused)
                        .padding(12)
                        .background(Theme.tile, in: Theme.squircleSmall)
                }
                .padding(20)
            }
            .background(Theme.background)
            .navigationTitle("Report")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
            .safeAreaInset(edge: .bottom) {
                HStack(spacing: Theme.group) {
                    Button("Share") { sharing = true }
                        .buttonStyle(.glassCapsule)
                    Button("Save") { save() }
                        .buttonStyle(.primary)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 8)
            }
        }
        .onAppear {
            ShakeCapture.install()
            noteFocused = true
        }
        .fullScreenCover(isPresented: $zoom) {
            ScreenshotViewer(image: draft.image)
        }
        .sheet(isPresented: $sharing) {
            ActivitySheet(items: shareItems(image: draft.image, text: shareText))
        }
    }

    private var shareText: String {
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? draft.context : draft.context + "\n\nNote:\n" + trimmed
    }

    private func save() {
        library.add(image: draft.image, note: note, context: draft.context, when: draft.when)
        Haptics.success()
        dismiss()
    }
}

struct FeedbackList: View {
    @ObservedObject private var library = FeedbackLibrary.shared

    var body: some View {
        Group {
            if library.reports.isEmpty {
                Text("Nothing saved yet. Shake the phone to write one.")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(20)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: Theme.group) {
                        ForEach(library.reports) { report in
                            NavigationLink {
                                FeedbackDetail(report: report)
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(report.title)
                                        .font(.headline)
                                    Text(report.note.isEmpty ? "No note" : report.note)
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(2)
                                }
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                .padding(16)
                                .background(Theme.tile, in: Theme.squircle)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(20)
                }
            }
        }
        .background(Theme.background)
        .navigationTitle("Feedback reports")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { library.reload() }
    }
}

private struct FeedbackDetail: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var library = FeedbackLibrary.shared
    let report: SavedReport
    @State private var zoom = false
    @State private var sharing = false
    @State private var confirming = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.section) {
                if let image = library.image(report.id) {
                    Button { zoom = true } label: {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                            .frame(maxWidth: .infinity)
                            .frame(maxHeight: 220)
                            .clipShape(Theme.squircleSmall)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Screenshot")
                }
                if !report.note.isEmpty {
                    Text(report.note)
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                Text(report.context)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                HStack(spacing: Theme.group) {
                    Button("Share") { sharing = true }
                        .buttonStyle(.glassCapsule)
                    Button("Delete", role: .destructive) { confirming = true }
                        .buttonStyle(.glassCapsule)
                }
            }
            .padding(20)
        }
        .background(Theme.background)
        .navigationTitle(report.title)
        .navigationBarTitleDisplayMode(.inline)
        .fullScreenCover(isPresented: $zoom) {
            if let image = library.image(report.id) { ScreenshotViewer(image: image) }
        }
        .sheet(isPresented: $sharing) {
            ActivitySheet(items: shareItems(image: library.image(report.id), text: library.reportText(report)))
        }
        .confirmationDialog("Delete this report?", isPresented: $confirming, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                library.delete(report.id)
                dismiss()
            }
            Button("Cancel", role: .cancel) {}
        }
    }
}

private struct ScreenshotViewer: View {
    @Environment(\.dismiss) private var dismiss
    let image: UIImage

    var body: some View {
        NavigationStack {
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Theme.background)
                .navigationTitle("Screenshot")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close") { dismiss() }
                    }
                }
        }
    }
}

private func shareItems(image: UIImage?, text: String) -> [Any] {
    var items: [Any] = [text]
    if let image { items.insert(image, at: 0) }
    return items
}

private struct ActivitySheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
