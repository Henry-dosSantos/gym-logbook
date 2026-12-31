import Foundation

// iCloud Drive as far as `CloudSync` knows it. Every file is on this machine and nothing ever conflicts.

final class NSFileCoordinator {
    struct WritingOptions { static let forReplacing = Self(), forDeleting = Self() }
    struct ReadingOptions: ExpressibleByArrayLiteral { init(arrayLiteral _: Never...) {} }

    init(filePresenter _: AnyObject?) {}

    func coordinate(writingItemAt url: URL, options _: WritingOptions, error _: UnsafeMutablePointer<NSError?>?,
                    byAccessor write: (URL) -> Void) { write(url) }
    func coordinate(readingItemAt url: URL, options _: ReadingOptions, error _: UnsafeMutablePointer<NSError?>?,
                    byAccessor read: (URL) -> Void) { read(url) }
}

final class NSFileVersion {
    let url: URL
    var isResolved = false
    private init(_ url: URL) { self.url = url }
    static func unresolvedConflictVersionsOfItem(at _: URL) -> [NSFileVersion]? { nil }
    static func removeOtherVersionsOfItem(at _: URL) throws {}
}

extension FileManager {
    var ubiquityIdentityToken: String? { nil }
    /// A folder beside the check's own files.
    func url(forUbiquityContainerIdentifier _: String?) -> URL? {
        ProcessInfo.processInfo.environment["ICLOUD"].map { URL(fileURLWithPath: $0, isDirectory: true) }
    }
    func startDownloadingUbiquitousItem(at _: URL) throws {}
}

/// The app's own asks Apple's search and waits for an upload. Here iCloud answers at once, unless a check keeps it silent.
@MainActor
final class CloudAnswer {
    static var silent = false
    var found: Bool { false }
    var onFound: (() -> Void)?
    func isIn(_: URL) async -> Bool { !Self.silent }
    func finish() {}
}
