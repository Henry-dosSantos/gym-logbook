import DossierCore
import DossierStore
import Foundation

/// Automatic iCloud backup of the log, and of the plans, goals and settings that go with it (`SetupBackup`). What is
/// on the phone always wins: this only copies it up, never writes over it, with one exception: a new phone gets the
/// iCloud copy back, with anything logged there meanwhile added to it. `cloudStep` (DossierStore, tested) decides.
///
/// In the app's iCloud Drive folder (iCloud Drive > Dossier in the Files app):
/// - "Dossier log.txt": the latest log, written after each save.
/// - "Backups/Dossier log 2026-12-19.txt": one copy per day, the log as it stood at that day's last save. The newest
///   `keepDays` are kept.
/// - "Dossier setup.json" beside each of those: its plans, goals and settings. Backups made before these existed have
///   the log alone; putting one back leaves the phone's own plans, goals and settings as they are.
///
/// Nothing read from Apple Health goes up (Guideline 5.1.3(ii)): `logForICloud` takes heart rates and the
/// walks added from Apple Watch off the log, and the setup only holds the settings listed in `Prefs` and `DeviceChoices`.
///
/// Needs the iCloud capability (iCloud Documents with a container), which Apple only gives a paid developer team:
/// see the app's entitlements in project.yml. Without it
/// `url(forUbiquityContainerIdentifier:)` returns nil, the status says so, and nothing else changes.
@MainActor
final class CloudSync: ObservableObject {
    static let shared = CloudSync()

    enum Status: Equatable {
        case starting
        case on
        /// The phone is not signed in to iCloud, or iCloud Drive is off for the app.
        case signedOut
        /// This build has no iCloud capability (free Personal Team signing).
        case notInBuild
    }

    /// One day's copy in iCloud.
    struct DailyCopy: Identifiable, Equatable, Sendable {
        let url: URL
        let date: Date
        /// Its plans, goals and settings; nil when the copy is of the log alone.
        let setup: URL?
        var id: URL { url }
    }

    @Published private(set) var status: Status = .starting
    /// When the last backup reached the iCloud folder on this phone (iCloud uploads it from there).
    @Published private(set) var lastBackup = UserDefaults.standard.object(forKey: CloudSync.lastBackupKey) as? Date {
        didSet { UserDefaults.standard.set(lastBackup, forKey: CloudSync.lastBackupKey) }
    }
    private static let lastBackupKey = "icloud.lastBackup"
    /// A new phone's log is in iCloud and still on its way here.
    @Published private(set) var arriving = false
    /// Why nothing is backed up yet on a new phone, for Settings.
    enum Waiting: Equatable {
        /// iCloud hasn't said yet whether it has a log.
        case answer
        /// The old log is here, and is combined with the workout under way once that is finished.
        case finish
    }
    @Published private(set) var waiting: Waiting?
    private let answer = CloudAnswer()
    private var lookingAgain: Task<Void, Never>?
    private var looks = 0
    static var lookEvery = 10.0
    /// Another phone's newer log couldn't be kept in Earlier versions (a full phone), so nothing goes over it until it can.
    private var unkept = false

    nonisolated static let keepDays = 60

    private var folder: URL?
    private var attached = false
    private let pushed = Pushed()
    /// Copies are written one after the other, so an older one never lands on a newer one.
    private var pushing: Task<Void, Never>?
    /// The other phone's log last kept as a snapshot, so a failing upload cannot fill Earlier versions with copies.
    private var lastKeptOther: String?

    private var fileURL: URL? { folder?.appendingPathComponent(logFileName).appendingPathExtension("txt") }
    private var dailyFolder: URL? { folder?.appendingPathComponent("Backups", isDirectory: true) }

    /// Called from the root views' `.task`; safe to call more than once.
    func attach(_ model: AppModel) async {
        guard !attached, !model.isSample else { return }
        attached = true
        // Resolving the container can block (it may set the folder up), so never on the main thread.
        let container = await Task.detached(priority: .utility) { Self.container() }.value
        guard let container else {
            status = FileManager.default.ubiquityIdentityToken == nil ? .signedOut : .notInBuild
            return
        }
        let docs = container.appendingPathComponent("Documents", isDirectory: true)
        try? FileManager.default.createDirectory(at: docs.appendingPathComponent("Backups", isDirectory: true),
                                                 withIntermediateDirectories: true)
        folder = docs
        status = .on
        model.onSaved = { [weak self, weak model] log, setup in
            guard let self else { return }
            self.push(log, setup)
            if self.waiting == .finish, let model, !model.sessionActive { Task { await self.check(model) } }
        }
        answer.onFound = { [weak self, weak model] in
            guard let self, let model, !self.joined else { return }
            Task { await self.check(model) }
        }
        model.onWake = { [weak self, weak model] in
            guard let self, let model else { return }
            Task { await self.check(model) }
        }
        await check(model)
    }

    /// The iCloud container; nil without the capability or an account.
    private nonisolated static func container() -> URL? {
        #if DEBUG
        // Simulator QA (tools/BackupQA): a plain folder stands in for iCloud, which a simulator doesn't have.
        if let i = CommandLine.arguments.firstIndex(of: "-qaCloud"), CommandLine.arguments.indices.contains(i + 1) {
            return URL(fileURLWithPath: CommandLine.arguments[i + 1], isDirectory: true)
        }
        #endif
        return FileManager.default.url(forUbiquityContainerIdentifier: nil)
    }

    /// The log iCloud gave back while its plans, goals and settings were missing there (`logFingerprint`).
    private static let bareKey = "icloud.restoredWithoutSetup"
    private var bareLog: String? {
        get { UserDefaults.standard.string(forKey: Self.bareKey) }
        set { UserDefaults.standard.set(newValue, forKey: Self.bareKey) }
    }

    /// This phone has seen what iCloud held once. Until then nothing is written there: a set logged on a new phone
    /// before the old phone's log has downloaded, or before iCloud has even listed it (`CloudAnswer`), would replace it.
    private static let joinedKey = "icloud.joined"
    private var joined: Bool {
        get { UserDefaults.standard.bool(forKey: Self.joinedKey) }
        set { UserDefaults.standard.set(newValue, forKey: Self.joinedKey) }
    }

    /// The log had workouts in it on this phone, and the last of them was deleted or undone here (not lost with a damaged file:
    /// that log comes back from iCloud).
    private static let emptiedKey = "icloud.emptied"
    private var hadWorkouts = false

    /// After every save and check, also while iCloud can't be reached.
    private func noteEmptied(_ log: String) {
        let emptied = log.isEmpty && hadWorkouts
        if !log.isEmpty { hadWorkouts = true }
        guard emptied || !log.isEmpty, emptied != UserDefaults.standard.bool(forKey: Self.emptiedKey) else { return }
        UserDefaults.standard.set(emptied, forKey: Self.emptiedKey)
    }

    /// Backs up after a local save: the latest copy and today's copy, of the log and of the setup that goes with it.
    /// An empty log is never backed up, so it can never replace a real backup. What was read from Apple Health is
    /// taken off first (`logForICloud`), so the copies there carry everything else.
    /// The setup is made, and everything compared and written, off the main thread.
    func push(_ log: String, _ makeSetup: @escaping AppModel.SetupMaker) {
        noteEmptied(log)
        guard joined, !unkept, let url = fileURL, let daily = dailyFolder, !log.isEmpty else { return }
        // The previous phone's setup may still be on its way: not over it (`CloudStep.wait`).
        if let bareLog {
            guard logFingerprint(logForICloud(log)) != bareLog else { return }
            self.bareLog = nil
        }
        let today = Self.day.string(from: Date())
        let before = pushing, pushed = self.pushed
        pushing = Task.detached(priority: .utility) {
            await before?.value
            let text = logForICloud(log)
            // Nothing but walks from the Watch: as good as empty, and never over a real backup.
            guard !text.isEmpty else { return }
            let setup = makeSetup()
            let last = pushed.last
            let newLog = text != last.log
            let newSetup = setup != nil && setup != last.setup
            let newDay = today != last.day
            guard newLog || newSetup else { return }
            let dayURL = daily.appendingPathComponent("\(logFileName) \(today)").appendingPathExtension("txt")
            var wrote = true
            // The setup goes first, so a log that has reached another phone has it there too.
            if let setup, newSetup || newDay {
                if newSetup { wrote = Self.write(setup, to: setupURL(besideLog: url)) }
                wrote = Self.write(setup, to: setupURL(besideLog: dayURL)) && wrote
            }
            if newLog { wrote = Self.write(Data(text.utf8), to: url) && wrote }
            if newLog || newDay { wrote = Self.write(Data(text.utf8), to: dayURL) && wrote }
            Self.prune(daily)
            // After a failure nothing is taken as written, so the next save writes all of it again.
            pushed.last = wrote ? .init(log: text, setup: setup ?? last.setup, day: today) : .init()
            if wrote { await MainActor.run { CloudSync.shared.lastBackup = Date() } }
        }
    }

    /// What is in iCloud's folder already.
    private final class Pushed: @unchecked Sendable {
        struct Copy {
            var log: String?
            var setup: Data?
            /// The day the last daily copy was written for, so an unchanged log still gets a copy with a new day's
            /// settings.
            var day: String?
        }
        /// The log this phone last put there or took from there (`logFingerprint`), also after the app was closed.
        private static let key = "icloud.pushed"
        private let lock = NSLock()
        private var copy = Copy()
        var last: Copy {
            get { lock.lock(); defer { lock.unlock() }; return copy }
            set {
                lock.lock()
                let same = copy.log == newValue.log
                copy = newValue
                lock.unlock()
                if !same { note(newValue.log) }
            }
        }
        func isOwn(_ log: String?) -> Bool {
            guard let log, let own = UserDefaults.standard.string(forKey: Self.key) else { return false }
            return logFingerprint(log) == own
        }
        private func note(_ log: String?) {
            if let log { UserDefaults.standard.set(logFingerprint(log), forKey: Self.key) }
        }
        func found(_ log: String, _ setup: Data?) {
            lock.lock()
            copy.log = log
            copy.setup = setup
            lock.unlock()
            note(log)
        }
    }

    /// On launch and each return to the foreground. Never replaces a log that has workouts in it (`cloudStep`):
    /// - the local log is empty and iCloud has one (a new phone): iCloud's is put back with its plans, goals and
    ///   settings; if those arrive later, they are put back then, unless something was logged in between;
    /// - iCloud has a different, newer log (another phone wrote it): it is kept as a snapshot in Earlier versions,
    ///   then this phone's log is backed up as usual;
    /// - this phone was used before it first saw iCloud's log: its workouts are added to that log, once none is under way;
    /// - copies iCloud could not merge are each kept as a snapshot.
    func check(_ model: AppModel) async {
        // While the local log has not loaded, its text is not the log: neither copy may replace the other.
        guard let url = fileURL, model.logProblem == nil else { return }
        let localURL = model.logURL
        var answered = true
        if !joined {
            let (there, here) = await Task.detached(priority: .utility) { (Self.isThere(url), Self.isOnThisPhone(url)) }.value
            arriving = (there || answer.found) && !here
            // Asked before the folder is read, so a log listed in between is still seen. Plans, goals and settings that
            // aren't there yet are waited for the same way.
            if !here || !FileManager.default.fileExists(atPath: setupURL(besideLog: url).path) { answered = await answer.isIn(url) }
        }
        let result = await Task.detached(priority: .utility) { () -> (text: String?, there: Bool, setup: Data?, setupThere: Bool, cloudDate: Date?, localDate: Date?, conflicts: [String]) in
            let fm = FileManager.default
            let setupFile = setupURL(besideLog: url)
            try? fm.startDownloadingUbiquitousItem(at: url)
            try? fm.startDownloadingUbiquitousItem(at: setupFile)
            let conflicts = Self.resolveConflicts(url).map { String(decoding: $0, as: UTF8.self) }
            // The setup that lost is in that phone's own daily copies, and there is no log here to keep it with.
            _ = Self.resolveConflicts(setupFile)
            let text = Self.read(url).map { String(decoding: $0, as: UTF8.self) }
            func modified(_ u: URL?) -> Date? {
                guard let u else { return nil }
                return (try? fm.attributesOfItem(atPath: u.path))?[.modificationDate] as? Date
            }
            return (text, Self.isThere(url), Self.read(setupFile), Self.isThere(setupFile), modified(url), modified(localURL), conflicts)
        }.value

        guard model.logProblem == nil else { return }
        // There is a log in iCloud, but it can't be read yet (no connection): looked at again in a moment, and on the next
        // opening.
        let listed = result.there || answer.found
        if !joined, result.text == nil, listed || !answered { return lookAgain(model, arriving: listed, waiting: .answer) }
        // What is in the file: a session only staged on Home is not saved yet, so it is not backed up either.
        let local = model.persistedText
        // What this phone's log looks like in iCloud (see push), so an unchanged log is not mistaken
        // for another phone's.
        let shared = logForICloud(local)
        noteEmptied(local)
        for conflict in result.conflicts where !conflict.isEmpty && conflict != shared {
            _ = try? model.backups?.snapshotBefore("icloud conflict", conflict, Date())
        }
        let first = !joined && !pushed.isOwn(result.text)
        // A log with only walks from the Watch looks empty there. It isn't: iCloud's must not take its place.
        let step = cloudStep(local: shared.isEmpty ? local : shared, cloud: result.text,
                             cloudIsNewer: (result.cloudDate ?? .distantPast) > (result.localDate ?? .distantPast),
                             restoredWithoutSetup: bareLog == logFingerprint(shared),
                             emptiedHere: UserDefaults.standard.bool(forKey: Self.emptiedKey) && pushed.isOwn(result.text),
                             first: first, cloudHasSetup: result.setup != nil)
        if !joined {
            // The sets being logged stay under the thumb: the old log comes in after them.
            if step == .combine || step == .restore, model.sessionActive {
                return lookAgain(model, arriving: false, waiting: .finish)
            }
            // The old weights are in the unit its settings say, so they are not combined without them while they may come.
            if step == .combine, result.setup == nil, result.setupThere || !answered {
                return lookAgain(model, arriving: true, waiting: .answer)
            }
        }
        lookingAgain?.cancel()
        (arriving, waiting, unkept) = (false, nil, false)
        joined = true
        answer.finish()
        switch step {
        case .wait:
            break
        case .restore:
            guard let cloudText = result.text else { return }
            // Set first: putting the log back saves it, and that must not reach iCloud before the setup is here.
            bareLog = result.setup == nil ? logFingerprint(cloudText) : nil
            if model.adoptFromCloud(cloudText, setup: result.setup) {
                pushed.found(cloudText, result.setup)
            } else {
                bareLog = nil
                joined = false
            }
        case .combine:
            guard let cloudText = result.text else { return }
            if model.combineWithCloud(cloudText, setup: result.setup) {
                pushed.found(cloudText, result.setup)
                push(model.persistedText, model.setupMaker())
            } else {
                joined = false
            }
        case .restoreSetup:
            if let setup = result.setup, model.adoptSetupFromCloud(setup) {
                bareLog = nil
                pushed.found(shared, setup)
            }
        case .keepOther:
            // Another phone wrote it. Keep it where Earlier versions can put it back; this phone's log stays.
            if let cloudText = result.text, cloudText != lastKeptOther {
                guard (try? model.backups?.snapshotBefore("icloud other phone", cloudText, setup: result.setup, Date())) != nil else {
                    unkept = true
                    return
                }
                lastKeptOther = cloudText
            }
            push(local, model.setupMaker())
        case .backUp:
            if result.text == shared {
                pushed.found(shared, result.setup)
            }
            push(local, model.setupMaker())
        }
    }

    /// While the app is open: every ten seconds for five minutes, then every minute.
    private func lookAgain(_ model: AppModel, arriving: Bool, waiting: Waiting) {
        lookingAgain?.cancel()
        looks += 1
        let often = looks <= 30
        self.arriving = arriving && often
        self.waiting = waiting
        lookingAgain = Task { [weak self, weak model] in
            do { try await Task.sleep(for: .seconds(often ? Self.lookEvery : 60)) } catch { return }
            guard let self, let model, !self.joined else { return }
            await self.check(model)
        }
    }

    /// The daily copies in iCloud, newest first, including ones not yet downloaded to this phone.
    func dailyCopies() async -> [DailyCopy] {
        guard let daily = dailyFolder else { return [] }
        return await Task.detached(priority: .userInitiated) { Self.list(daily) }.value
    }

    /// A daily copy's log and setup, downloaded first if they are only in iCloud. Nil when either could not be read:
    /// the log is never put back alone without saying so.
    func read(_ copy: DailyCopy) async -> (log: String, setup: Data?)? {
        await Task.detached(priority: .userInitiated) {
            for file in [copy.url, copy.setup] {
                if let file { try? FileManager.default.startDownloadingUbiquitousItem(at: file) }
            }
            guard let log = Self.read(copy.url) else { return nil }
            let setup = copy.setup.flatMap { Self.read($0) }
            guard copy.setup == nil || setup != nil else { return nil }
            return (String(decoding: log, as: UTF8.self), setup)
        }.value
    }

    // MARK: Files (off the main thread)

    /// In iCloud's folder, here or not. One that is only in iCloud can show as ".Dossier log.txt.icloud".
    private nonisolated static func isThere(_ url: URL) -> Bool {
        let waiting = url.deletingLastPathComponent().appendingPathComponent(".\(url.lastPathComponent).icloud")
        return FileManager.default.fileExists(atPath: url.path) || FileManager.default.fileExists(atPath: waiting.path)
    }

    /// False for a file that is only in iCloud: opening it would download it first.
    nonisolated static func isOnThisPhone(_ url: URL) -> Bool {
        guard FileManager.default.fileExists(atPath: url.path) else { return false }
        let status = try? url.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey]).ubiquitousItemDownloadingStatus
        return status != .notDownloaded
    }

    private nonisolated static let day: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    /// The contents of every version iCloud could not merge, which are then settled in favor of the current one.
    private nonisolated static func resolveConflicts(_ url: URL) -> [Data] {
        var out: [Data] = []
        for version in NSFileVersion.unresolvedConflictVersionsOfItem(at: url) ?? [] {
            if let data = try? Data(contentsOf: version.url) { out.append(data) }
            version.isResolved = true
        }
        try? NSFileVersion.removeOtherVersionsOfItem(at: url)
        return out
    }

    private nonisolated static func write(_ data: Data, to url: URL) -> Bool {
        var ok = false
        var error: NSError?
        NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: url, options: .forReplacing,
                                                         error: &error) { target in
            ok = (try? data.write(to: target, options: .atomic)) != nil
        }
        return ok && error == nil
    }

    /// A coordinated read waits for iCloud to download the file.
    private nonisolated static func read(_ url: URL) -> Data? {
        var data: Data?
        var error: NSError?
        NSFileCoordinator(filePresenter: nil).coordinate(readingItemAt: url, options: [], error: &error) { source in
            data = try? Data(contentsOf: source)
        }
        return data
    }

    /// Daily copies by name. A copy not yet downloaded shows as ".Dossier log 2026-12-19.txt.icloud".
    private nonisolated static func list(_ folder: URL) -> [DailyCopy] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        let names = Set(files.map { file -> String in
            let name = file.lastPathComponent
            guard name.hasPrefix("."), name.hasSuffix(".icloud") else { return name }
            return String(name.dropFirst().dropLast(".icloud".count))
        })
        let prefix = logFileName + " "
        var out: [DailyCopy] = []
        for name in names {
            guard name.hasPrefix(prefix), name.hasSuffix(".txt") else { continue }
            let stamp = String(name.dropFirst(prefix.count).dropLast(".txt".count))
            guard let date = day.date(from: stamp) else { continue }
            let real = folder.appendingPathComponent(name)
            let setup = setupURL(besideLog: real)
            out.append(DailyCopy(url: real, date: date, setup: names.contains(setup.lastPathComponent) ? setup : nil))
        }
        return out.sorted { $0.date > $1.date }
    }

    private nonisolated static func prune(_ folder: URL) {
        for old in list(folder).dropFirst(keepDays).flatMap({ [$0.url, $0.setup].compactMap { $0 } }) {
            var error: NSError?
            NSFileCoordinator(filePresenter: nil).coordinate(writingItemAt: old, options: .forDeleting,
                                                             error: &error) { target in
                try? FileManager.default.removeItem(at: target)
            }
        }
    }
}
