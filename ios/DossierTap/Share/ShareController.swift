import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Dossier in the share sheet: takes the text of what is shared and shows it as a workout (`ShareCard`). Everything is
/// read on the iPhone.
final class ShareController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        let snapshot = WidgetSnapshot.load()
        // The app's own look, dark unless changed in its Settings.
        switch snapshot?.look {
        case "light": overrideUserInterfaceStyle = .light
        case "system": break
        default: overrideUserInterfaceStyle = .dark
        }
        view.backgroundColor = .systemGroupedBackground
        let items = (extensionContext?.inputItems ?? []).compactMap { $0 as? NSExtensionItem }
        let card = ShareCard(units: snapshot?.units ?? (Locale.current.measurementSystem == .us ? "lb" : "kg"),
                             load: { await Self.text(of: items) },
                             close: { [weak self] in self?.close() },
                             done: { [weak self] in self?.extensionContext?.completeRequest(returningItems: nil) })
        let host = UIHostingController(rootView: card)
        host.view.backgroundColor = .clear
        addChild(host)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
        host.didMove(toParent: self)
    }

    private func close() {
        extensionContext?.cancelRequest(withError: CocoaError(.userCancelled))
    }

    // MARK: The text

    /// Apps hand a note over in different ways: as text, as formatted text, or only in the item's own caption. The
    /// longest is the whole note.
    private static func text(of items: [NSExtensionItem]) async -> String {
        var found: [String] = []
        for item in items {
            if let caption = item.attributedContentText?.string { found.append(caption) }
            for provider in item.attachments ?? [] {
                if let text = await text(of: provider) { found.append(text) }
            }
        }
        return found.max { $0.count < $1.count } ?? ""
    }

    private static func text(of provider: NSItemProvider) async -> String? {
        if provider.canLoadObject(ofClass: NSString.self) {
            let plain: String? = await withCheckedContinuation { go in
                _ = provider.loadObject(ofClass: NSString.self) { object, _ in
                    go.resume(returning: (object as? NSString).map { $0 as String })
                }
            }
            if let plain, !plain.isEmpty { return plain }
        }
        let kinds: [(UTType, NSAttributedString.DocumentType)] = [(.plainText, .plain), (.rtf, .rtf), (.html, .html)]
        for (type, document) in kinds where provider.hasItemConformingToTypeIdentifier(type.identifier) {
            let data: Data? = await withCheckedContinuation { go in
                _ = provider.loadDataRepresentation(forTypeIdentifier: type.identifier) { data, _ in go.resume(returning: data) }
            }
            guard let data else { continue }
            if document == .plain {
                if let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .utf16) { return text }
            } else if let text = await formatted(data, document) {
                return text
            }
        }
        return nil
    }

    /// iOS reads a web page's text only on the main thread.
    @MainActor private static func formatted(_ data: Data, _ type: NSAttributedString.DocumentType) -> String? {
        try? NSAttributedString(data: data, options: [.documentType: type, .characterEncoding: String.Encoding.utf8.rawValue],
                                documentAttributes: nil).string
    }
}
