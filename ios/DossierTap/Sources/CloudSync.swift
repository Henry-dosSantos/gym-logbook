import DossierCore
import DossierStore
import Foundation

/// Mirrors the log into the app's iCloud Drive container, so it survives a lost phone and follows the user to a
/// new one. The local file in Documents stays the source of truth; this only copies it up after each save and, when
/// the app comes to the foreground, takes the iCloud copy if another device wrote it more recently (the local log
/// is kept as a snapshot first, so nothing is lost either way).
///
/// Needs the iCloud capability (iCloud Documents, with a container) on the app target, which is set in Xcode under
/// the developer team. Without it `url(forUbiquityContainerIdentifier:)` returns nil and this stays off: the app
/// then relies on the Files folder and the device's own iCloud backup.
@MainActor
final class CloudSync: ObservableObject {
    static let shared = CloudSync()

    enum Status: Equatable {
        case starting, on, unavailable
    }

    @Published private(set) var status: Status = .starting

    private var folder: URL?
    private var attached = false
    private var lastPushed: String?

    private var fileURL: URL? { folder?.appendingPathComponent(logFileName).appendingPathExtension("txt") }

    /// Called from the root views' `.task`; safe to call more than once.
    func attach(_ model: AppModel) async {
        guard !attached else { return }
        attached = true
        // Resolving the container can block (it may set the folder up), so never on the main thread.
        let container = await Task.detached(priority: .utility) {
            FileManager.default.url(forUbiquityContainerIdentifier: nil)
        }.value
        guard let container else {
            status = .unavailable
            return
        }
        let docs = container.appendingPathComponent("Documents", isDirectory: true)
        try? FileManager.default.createDirectory(at: docs, withIntermediateDirectories: true)
        folder = docs
        status = .on
        model.onSaved = { [weak self] text in self?.push(text) }
        model.onWake = { [weak self, weak model] in
            guard let self, let model else { return }
            Task { await self.pull(into: model) }
        }
        await pull(into: model)
    }

    /// Writes the log to iCloud after a local save (skipped when nothing changed since the last push).
    func push(_ text: String) {
        guard let url = fileURL, text != lastPushed else { return }
        lastPushed = text
        Task.detached(priority: .utility) {
            var error: NSError?
            NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: url, options: .forReplacing,
                                                             error: &error) { target in
                try? Data(text.utf8).write(to: target, options: .atomic)
            }
        }
    }

    /// Compares the iCloud copy with the local log and keeps the newer one. Conflicting versions iCloud could not
    /// merge are each saved as a snapshot, then marked resolved.
    func pull(into model: AppModel) async {
        // While the local log has not loaded, its text is not the log: neither copy may replace the other.
        guard let url = fileURL, model.logProblem == nil else { return }
        let localURL = model.logURL
        let result = await Task.detached(priority: .utility) { () -> (text: String?, cloudDate: Date?, localDate: Date?, conflicts: [String]) in
            let fm = FileManager.default
            // Make sure a copy written by another device is (being) downloaded.
            try? fm.startDownloadingUbiquitousItem(at: url)
            var conflicts: [String] = []
            for version in NSFileVersion.unresolvedConflictVersionsOfItem(at: url) ?? [] {
                if let data = try? Data(contentsOf: version.url) {
                    conflicts.append(String(decoding: data, as: UTF8.self))
                }
                version.isResolved = true
            }
            try? NSFileVersion.removeOtherVersionsOfItem(at: url)
            var text: String?
            var error: NSError?
            NSFileCoordinator(filePresenter: nil).coordinate(readingItemAt: url, options: [], error: &error) { source in
                if let data = try? Data(contentsOf: source) { text = String(decoding: data, as: UTF8.self) }
            }
            func modified(_ u: URL?) -> Date? {
                guard let u else { return nil }
                return (try? fm.attributesOfItem(atPath: u.path))?[.modificationDate] as? Date
            }
            return (text, modified(url), modified(localURL), conflicts)
        }.value

        guard model.logProblem == nil else { return }
        for conflict in result.conflicts where conflict != model.text {
            _ = try? model.backups?.snapshotBefore("icloud conflict", conflict, Date())
        }
        guard let cloudText = result.text else {
            // Nothing in iCloud yet: this device seeds it.
            push(model.text)
            return
        }
        // An empty iCloud file never replaces a real log.
        if cloudText.isEmpty {
            push(model.text)
            return
        }
        if cloudText == model.text {
            lastPushed = cloudText
            return
        }
        let cloudIsNewer = (result.cloudDate ?? .distantPast) > (result.localDate ?? .distantPast)
        if cloudIsNewer || model.text.isEmpty {
            if model.adoptFromCloud(cloudText) { lastPushed = cloudText }
        } else {
            push(model.text)
        }
    }
}
