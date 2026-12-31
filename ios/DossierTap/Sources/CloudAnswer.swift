import DossierStore
import Foundation

/// Whether iCloud has said what it holds. On a new phone its folder looks empty at first, also when the account has a log.
/// Apple's search (`NSMetadataQuery`) lists what is in iCloud, here or not, and a small file of this phone's, outside
/// what the Files app shows, tells when the account was reached. `cloudAnswered` (DossierStore, tested) decides.
@MainActor
final class CloudAnswer {
    /// The log is in iCloud.
    private(set) var found = false
    /// Called once the search has it.
    var onFound: (() -> Void)?

    private var query: NSMetadataQuery?
    private var observers: [NSObjectProtocol] = []
    private var searched = false
    private var uploaded: Date?
    private var probe: URL?
    private static let probeKey = "icloud.probe"

    /// Starts asking the first time. `log`: where the log is in iCloud's Documents folder.
    func isIn(_ log: URL) async -> Bool {
        #if DEBUG
        // Simulator QA's plain folder has nobody to ask.
        if CommandLine.arguments.contains("-qaCloud") { return true }
        #endif
        search(for: log.lastPathComponent)
        if uploaded == nil {
            // One of its own: another phone's would be uploaded already.
            let name = UserDefaults.standard.string(forKey: Self.probeKey) ?? "Check \(UUID().uuidString).txt"
            UserDefaults.standard.set(name, forKey: Self.probeKey)
            let file = log.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent(name)
            probe = file
            if await Task.detached(priority: .utility, operation: { Self.isUploaded(file) }).value { uploaded = uploaded ?? Date() }
        }
        return cloudAnswered(searched: searched, sinceUpload: uploaded.map { Date().timeIntervalSince($0) })
    }

    /// Not needed any more.
    func finish() {
        query?.stop()
        query = nil
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        found = false
        UserDefaults.standard.removeObject(forKey: Self.probeKey)
        guard let file = probe else { return }
        probe = nil
        Task.detached(priority: .utility) {
            NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: file, options: .forDeleting, error: nil) {
                try? FileManager.default.removeItem(at: $0)
            }
        }
    }

    private func search(for name: String) {
        guard query == nil else { return }
        let query = NSMetadataQuery()
        query.searchScopes = [NSMetadataQueryUbiquitousDocumentsScope]
        query.predicate = NSPredicate(format: "%K == %@", NSMetadataItemFSNameKey, name)
        for event in [Notification.Name.NSMetadataQueryDidFinishGathering, .NSMetadataQueryDidUpdate] {
            observers.append(NotificationCenter.default.addObserver(forName: event, object: query, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.look() }
            })
        }
        self.query = query
        query.start()
    }

    private func look() {
        guard let query else { return }
        searched = true
        let before = found
        found = query.resultCount > 0
        if found, !before { onFound?() }
    }

    /// Writes the file the first time.
    private nonisolated static func isUploaded(_ file: URL) -> Bool {
        if !FileManager.default.fileExists(atPath: file.path) {
            NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: file, options: .forReplacing, error: nil) {
                try? Data("Dossier".utf8).write(to: $0, options: .atomic)
            }
        }
        // A fresh URL: one that was asked before may answer from memory.
        let values = try? URL(fileURLWithPath: file.path).resourceValues(forKeys: [.ubiquitousItemIsUploadedKey])
        return values?.ubiquitousItemIsUploaded == true
    }
}
