import Foundation

/// What the Log set control says under its name, written by the app into the App Group container. Apart from
/// `WidgetSnapshot`: it changes with every tap on the weight, and the widgets don't show it.
struct LogSetState: Codable, Equatable {
    /// The set it would log: "Chin ups, 180 × 4". Nil with no workout going.
    var line: String?

    static let kind = "DossierLogSet"

    private static var url: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: WidgetSnapshot.appGroup)?
            .appendingPathComponent("log-set.json")
    }

    static func load() -> LogSetState? {
        guard let url, let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(LogSetState.self, from: data)
    }

    func save() -> Bool {
        guard let url = Self.url, let data = try? JSONEncoder().encode(self) else { return false }
        return (try? data.write(to: url, options: .atomic)) != nil
    }
}
