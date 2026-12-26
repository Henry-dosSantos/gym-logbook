import DossierCore
import Foundation

/// A note shared into Dossier (Share > Dossier in Apple Notes), on its way from the share card (the DossierShare
/// extension) to the app. The extension cannot reach the log, so it leaves the note in the App Group and the app adds it
/// the next time it is open. Compiled into both.
struct SharedNote: Codable, Equatable {
    /// The note as it was shared. The app reads it again, since only the app knows the unit its log is kept in.
    var text: String
    var shared: Date
    var style: NoteStyle
    /// The day picked on the card, for a note that has no date.
    var day: DayDate?

    /// The workouts in it, as the card showed them.
    func read(storeIn: String? = nil) -> NoteReading {
        readNote(text, shared, style: style, day: day, storeIn: storeIn)
    }

    // MARK: Files

    private static var folder: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: WidgetSnapshot.appGroup)?
            .appendingPathComponent("shared-notes", isDirectory: true)
    }

    func save() throws {
        guard let folder = Self.folder else { throw CocoaError(.fileNoSuchFile) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // The names sort by time, so the notes go in as they were shared.
        let name = String(format: "%015.0f-", shared.timeIntervalSince1970 * 1000) + UUID().uuidString + ".json"
        try JSONEncoder().encode(self).write(to: folder.appendingPathComponent(name), options: .atomic)
    }

    /// The notes not yet in the log, the first shared first.
    static func waiting() -> [(file: URL, note: SharedNote)] {
        guard let folder, let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        else { return [] }
        return files.filter { $0.pathExtension == "json" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
            .compactMap { file in
                guard let data = try? Data(contentsOf: file),
                      let note = try? JSONDecoder().decode(SharedNote.self, from: data) else { return nil }
                return (file, note)
            }
    }
}
