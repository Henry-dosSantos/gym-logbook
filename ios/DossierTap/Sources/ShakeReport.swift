import DossierCore
import SwiftUI
import UIKit
import CoreMotion
import MessageUI

/// Where "Submit" on the report sheet sends the report.
enum ReportConfig {
    /// The one email address reports go to (Henry, 2026-12-20). Were it empty, Submit would offer Copy only: an email with a blank To line
    /// goes nowhere, and App Review reads that as a broken feature.
    static let recipient = "DossierGymLog@gmail.com"
    static var canEmail: Bool { !recipient.isEmpty }
}

extension Notification.Name {
    /// Posted by `ShakeCapture` after the key window has already been drawn into an image.
    static let dossierShake = Notification.Name("dossierShake")
}

/// Shake detection from the motion sensor. This replaces an earlier UIWindow method swap, which
/// crashed: UIKit forwarded the swapped selector up the responder chain and nothing answered it.
/// The threshold is ours to tune. It is set firm: it takes three hard jolts (2 g or more each) within one second,
/// which is about what a deliberate shake does and more than a bump, a drop on the sofa or a walk does.
/// After a report opens, shakes are ignored for two seconds.
@MainActor
enum ShakeCapture {
    /// The Settings switch. Off stops the sensor too: the privacy policy says motion is watched only while this is on.
    static var enabled = true {
        didSet {
            guard installed else { return }
            if enabled { start() } else { motion.stopDeviceMotionUpdates() }
        }
    }
    /// Peak user acceleration, in g, that counts as one jolt.
    static let threshold = 2.0
    /// Jolts needed inside `window` seconds.
    static let joltsNeeded = 3
    static let window: TimeInterval = 1.0
    /// Seconds after a report opens during which shakes are ignored.
    static let cooldown: TimeInterval = 2.0

    private static let motion = CMMotionManager()
    private static var jolts: [Date] = []
    private static var lastFire = Date.distantPast
    private static var installed = false

    static func install() {
        guard !installed else { return }
        installed = true
        if enabled { start() }
    }

    private static func start() {
        guard motion.isDeviceMotionAvailable, !motion.isDeviceMotionActive else { return }
        motion.deviceMotionUpdateInterval = 1.0 / 50.0
        motion.startDeviceMotionUpdates(to: .main) { data, _ in
            guard let a = data?.userAcceleration else { return }
            let g = (a.x * a.x + a.y * a.y + a.z * a.z).squareRoot()
            MainActor.assumeIsolated { handle(g) }
        }
    }

    private static func handle(_ g: Double) {
        guard enabled, g >= threshold else { return }
        let now = Date()
        guard now.timeIntervalSince(lastFire) > cooldown else { return }
        jolts.append(now)
        jolts.removeAll { now.timeIntervalSince($0) > window }
        guard jolts.count >= joltsNeeded else { return }
        jolts.removeAll()
        lastFire = now
        guard UIApplication.shared.applicationState == .active, let win = keyWindow() else { return }
        let shot = image(of: win)
        NotificationCenter.default.post(name: .dossierShake, object: shot)
    }

    static func keyWindow() -> UIWindow? {
        let windows = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
        return windows.first(where: \.isKeyWindow) ?? windows.first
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

/// What a report starts from: what a shake caught, before the sheet exists, or nothing but the app's state from
/// Settings > Feedback.
struct ShakeDraft: Identifiable {
    let id = UUID()
    /// The screen that was shaken. Nil for a report opened from Settings.
    let image: UIImage?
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
            "Dossier \(version) (\(build))",
            "iOS \(UIDevice.current.systemVersion)",
            "\(UIDevice.current.model) · \(machine())",
            "Screen: \(screen(model: model, route: route))",
            workoutLine(model),
            restLine(model),
            "Time: \(Date().formatted(date: .abbreviated, time: .standard))",
            "",
            "Log, last 10 lines:",
            tail(model.text, 10),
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
        case .workout: return "Workout"
        case .history: return "History"
        case .progress: return "Progress"
        case .settings: return "Settings"
        }
    }

    private static func workoutLine(_ model: AppModel) -> String {
        guard model.today.started else { return "Workout: none" }
        let day = model.today.day ?? "Workout"
        let exercise = model.current ?? "none"
        let logged = model.currentSets.count
        let next = Format.set(model.displaySet(model.draft), units: model.liftUnit)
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

    func add(image: UIImage?, note: String, context: String, when: Date) {
        let report = SavedReport(id: UUID(), created: when, note: note, context: context)
        guard let folder = try? Self.folder() else { return }
        if let data = image?.pngData() {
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
    @CloseCard private var dismiss
    let draft: ShakeDraft
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var library = FeedbackLibrary.shared
    @State private var note = ""
    @State private var zoom = false
    @State private var sending = false
    @State private var mailing = false
    @State private var savedCopy = false
    @FocusState private var noteFocused: Bool

    private var nothingToSend: Bool { note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Stands still above the rest. In the scroll view, iOS moved it as the keyboard came up: behind Submit
                // when it was last, behind the buttons at the top when it was first.
                TextField(draft.image == nil ? "What went wrong, or what would you like to see?" : "What happened?", text: $note, axis: .vertical)
                    .font(.body.weight(.semibold))
                    .lineLimit(3...6)
                    .focused($noteFocused)
                    .accessibilityIdentifier("report.note")
                    .padding(12)
                    .background(Theme.tile, in: Theme.squircleSmall)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
                ScrollView {
                    VStack(alignment: .leading, spacing: Theme.section) {
                        if let image = draft.image {
                            Button { zoom = true } label: {
                                Image(uiImage: image)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(maxWidth: .infinity)
                                    .frame(maxHeight: 220)
                                    .clipShape(Theme.squircleSmall)
                            }
                            .buttonStyle(.press)
                            .accessibilityLabel("Screenshot")
                            .accessibilityHint("Shows it full size")
                        } else {
                            Text(model.prefs.shakeToReport
                                 ? "No picture this time. Shake on a screen to add one."
                                 : "No picture this time. With Shake to report on, a shake adds one.")
                                .font(.subheadline.weight(.medium))
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }

                        Text(draft.context)
                            .font(.footnote)
                            .foregroundStyle(Theme.mid)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)

                        Label {
                            Text("Your data is private. This report stays on your \(Device.name) until you tap Submit. Nothing is sent by itself: you choose where it goes.")
                        } icon: {
                            Image(systemName: "lock.fill")
                        }
                        .font(.footnote)
                        .foregroundStyle(Theme.text)
                        .frame(maxWidth: .infinity, alignment: .leading)

                        if draft.image != nil {
                            // Always here, so tapping the button at the top moves nothing.
                            Label {
                                Text("Shaking the \(Device.name) opens this page. Turn that off or on with the button at the top, or in Settings, under Feedback.")
                            } icon: {
                                Image(systemName: "iphone.radiowaves.left.and.right")
                            }
                            .font(.footnote)
                            .foregroundStyle(Theme.text)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
                }
                .softEdges()
                if draft.image != nil {
                    Button("Submit") { submit() }
                        .buttonStyle(.primary)
                        .padding(.horizontal, 20)
                        .padding(.bottom, 8)
                }
            }
            .background(Theme.background)
            .pageTitle(draft.image == nil ? "Feedback" : "Report")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark") { dismiss() }
                }
                // For someone who set this off by accident: off in one tap, and back on with the next.
                if draft.image != nil {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button(model.prefs.shakeToReport ? "Turn off shake" : "Turn on shake") {
                            Haptics.lightTap()
                            model.setShakeToReport(!model.prefs.shakeToReport)
                        }
                    }
                } else {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { submit() } label: {
                            // Not to be tapped yet, iOS 27 takes the button's white away: black words on it could not be read.
                            Text("Submit").fontWeight(.bold).foregroundStyle(nothingToSend ? Theme.mid : Theme.onText)
                        }
                        .buttonStyle(.glassProminent)
                        .tint(Theme.text)
                        // Without a picture there is nothing to send before a word is written.
                        .disabled(nothingToSend)
                    }
                }
            }
        }
        .onAppear {
            ShakeCapture.install()
            noteFocused = true
        }
        .cardCover(isPresented: $zoom, tall: true) {
            if let image = draft.image { ScreenshotViewer(image: image) }
        }
        .cardCover(isPresented: $sending) {
            SendReportCard(canEmail: ReportConfig.canEmail && MFMailComposeViewController.canSendMail(),
                           pictured: draft.image != nil, email: {
                sending = false
                if MFMailComposeViewController.canSendMail() {
                    mailing = true
                } else if let url = mailtoURL() {
                    UIApplication.shared.open(url)
                }
            }, copy: {
                UIPasteboard.general.string = shareText
                saveCopy()
                sending = false
            }, cancel: { sending = false })
        }
        .sheet(isPresented: $mailing) {
            MailComposer(recipients: ReportConfig.recipient.isEmpty ? [] : [ReportConfig.recipient],
                         subject: subject, body: shareText, attachment: draft.image?.pngData()) { result in
                mailing = false
                if result == .sent {
                    saveCopy()
                    dismiss()
                }
            }
            .ignoresSafeArea()
        }
    }

    private var subject: String {
        "Dossier report \u{2013} " + draft.when.formatted(date: .abbreviated, time: .omitted)
    }

    /// The app's own card, which then opens Mail. Mail itself has to be the system composer.
    private func submit() {
        noteFocused = false
        sending = true
    }

    private func mailtoURL() -> URL? {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&+=?#")
        func encode(_ text: String) -> String { text.addingPercentEncoding(withAllowedCharacters: allowed) ?? "" }
        let to = encode(ReportConfig.recipient)
        return URL(string: "mailto:\(to)?subject=\(encode(subject))&body=\(encode(shareText))")
    }

    private var shareText: String {
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? draft.context : trimmed + "\n\n" + draft.context
    }

    /// A copy in Settings > Feedback reports, once per report.
    private func saveCopy() {
        guard !savedCopy else { return }
        savedCopy = true
        library.add(image: draft.image, note: note, context: draft.context, when: draft.when)
        Haptics.success()
    }
}

/// The system mail composer (To, subject, body and the screenshot already filled in).
private struct MailComposer: UIViewControllerRepresentable {
    let recipients: [String]
    let subject: String
    let body: String
    let attachment: Data?
    let onFinish: (MFMailComposeResult) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }

    func makeUIViewController(context: Context) -> MFMailComposeViewController {
        let mail = MFMailComposeViewController()
        mail.mailComposeDelegate = context.coordinator
        mail.setToRecipients(recipients)
        mail.setSubject(subject)
        mail.setMessageBody(body, isHTML: false)
        if let attachment { mail.addAttachmentData(attachment, mimeType: "image/png", fileName: "screenshot.png") }
        return mail
    }

    func updateUIViewController(_ controller: MFMailComposeViewController, context: Context) {}

    final class Coordinator: NSObject, MFMailComposeViewControllerDelegate {
        let onFinish: (MFMailComposeResult) -> Void
        init(onFinish: @escaping (MFMailComposeResult) -> Void) { self.onFinish = onFinish }

        func mailComposeController(_ controller: MFMailComposeViewController,
                                   didFinishWith result: MFMailComposeResult, error: Error?) {
            onFinish(result)
        }
    }
}

struct FeedbackList: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var library = FeedbackLibrary.shared

    var body: some View {
        Group {
            if library.reports.isEmpty {
                Text("Nothing saved yet. Write one with Send feedback\(model.prefs.shakeToReport ? ", or shake the phone on any screen" : "").")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Theme.mid)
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
                                        .foregroundStyle(Theme.mid)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                .padding(16)
                                .background(Theme.tile, in: Theme.squircle)
                            }
                            .buttonStyle(.tile(Theme.squircle))
                        }
                    }
                    .padding(20)
                }
            }
        }
        .background(Theme.background)
        .pageTitle("Feedback reports")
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
                    .buttonStyle(.press)
                    .accessibilityLabel("Screenshot")
                }
                if !report.note.isEmpty {
                    Text(report.note)
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                Text(report.context)
                    .font(.footnote)
                    .foregroundStyle(Theme.mid)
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
        .pageTitle(report.title)
        .cardCover(isPresented: $zoom, tall: true) {
            if let image = library.image(report.id) { ScreenshotViewer(image: image) }
        }
        .cardCover(isPresented: $sharing) {
            SendReportCard(canEmail: false, email: {}, copy: {
                UIPasteboard.general.string = library.reportText(report)
                sharing = false
            }, cancel: { sharing = false })
        }
        .cardCover(isPresented: $confirming) {
            ConfirmCard(title: "Delete this report?", confirmTitle: "Delete report", confirm: {
                confirming = false
                library.delete(report.id)
                dismiss()
            }, cancel: { confirming = false })
        }
    }
}

private struct ScreenshotViewer: View {
    @CloseCard private var dismiss
    let image: UIImage

    var body: some View {
        VStack(spacing: 0) {
            CardBar(title: "Screenshot", close: { dismiss() })
                .padding(.horizontal, 20)
                .padding(.top, 20)
                .padding(.bottom, 8)
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background, in: RoundedRectangle(cornerRadius: 36, style: .continuous))
        .padding(8)
    }
}

/// Leads into Mail or copies the report. The system share sheet is not used.
private struct SendReportCard: View {
    let canEmail: Bool
    var pictured = false
    let email: () -> Void
    let copy: () -> Void
    let cancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Send this report")
                .font(.title2.bold())
                .fontDesign(.rounded)
            Text(canEmail
                 ? "Email opens the \(Device.name) mail composer\(pictured ? ", with the screenshot attached" : "")."
                 : "Copy the note, then paste it into a message.")
                .font(.body)
                .foregroundStyle(Theme.mid)
                .fixedSize(horizontal: false, vertical: true)
            if canEmail {
                Button("Email", action: email)
                    .buttonStyle(.primary)
                Button("Copy", action: copy)
                    .buttonStyle(.glassCapsule)
            } else {
                Button("Copy", action: copy)
                    .buttonStyle(.primary)
            }
            Button(action: cancel) {
                Text("Cancel")
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: Theme.tap)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.press)
        }
        .padding(20)
        .padding(.top, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface()
    }
}

