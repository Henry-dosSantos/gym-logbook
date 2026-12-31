import DossierCore
import Foundation
import HealthKit
import SwiftUI

/// A finished workout, as AppModel hands it to Apple Health.
struct FinishedWorkout: Equatable {
    /// Stable per session ("2026-12/19#1"): finishing the same session again replaces its Health workout.
    let id: String
    let start: Date
    let end: Date
    /// The day name, such as "Push". Nil when the entry has none.
    let day: String?
    let setCount: Int
    /// Set when the session was cardio only: Health files it under that activity instead of strength training.
    let cardio: CardioActivity?
    let outdoor: Bool
}

/// Writes each finished workout to Apple Health, and reads the walks, runs and rides an Apple Watch recorded so the
/// Cardio card can offer them, and the heart rate during a class. Three switches in Settings, all off until turned on
/// there (or on the Cardio and class cards), which asks for permission. Health gets the kind of workout, its name, start,
/// end and number of sets. No walk, run or ride goes into the log until Add is tapped; a class's heart rate goes on its
/// line by itself. Nothing read goes to iCloud (`logForICloud`). Settings > Apple Health says exactly this, so change its
/// words with what is done here.
///
/// Health workouts carry a sync identifier, so finishing, resuming and finishing again updates the one workout
/// instead of adding a second. Only workouts finished on this phone with a known start time are written: the log
/// has no clock times, so older workouts are not copied over.
@MainActor
final class HealthSync: ObservableObject {
    static let shared = HealthSync()

    /// The Settings switch. `@AppStorage` so it lives apart from the log file.
    static let enabledKey = "healthSync"

    enum Status: Equatable {
        case off
        case on
        /// The user said no (or later turned it off in the Health app).
        case denied
        /// No Health on this device (iPad without Health, or a restricted phone).
        case unavailable
    }

    @Published private(set) var status: Status = .off
    @Published private(set) var lastSaved: Date?
    @Published private(set) var lastError: String?

    /// The switch for reading. On its own: whether Health really lets the app read, iOS never says.
    static let readsKey = "healthReadsCardio"
    /// What the Watch recorded in the last week, newest first, whether or not it is in the log.
    @Published private(set) var recorded: [RecordedBout] = []
    var reads: Bool { UserDefaults.standard.bool(forKey: Self.readsKey) }

    /// The switch for the heart rate of classes.
    nonisolated static let classesKey = "healthReadsClasses"
    var readsClasses: Bool { UserDefaults.standard.bool(forKey: Self.classesKey) && HKHealthStore.isHealthDataAvailable() }

    private let store = HKHealthStore()
    private var attached = false
    private weak var model: AppModel?
    private var filling = false
    private var fillAgain = false
    private var workoutWatch: HKObserverQuery?

    var enabled: Bool { UserDefaults.standard.bool(forKey: Self.enabledKey) }

    /// Called from the root views' `.task`; safe to call more than once.
    func attach(_ model: AppModel) {
        guard !model.isSample else { return }
        refreshStatus()
        guard !attached else { return }
        attached = true
        // Ahead of the Cardio card, so it opens with them in place.
        self.model = model
        Task {
            await refreshRecorded()
            await fillClasses()
        }
        model.onFinished = { [weak self] workout in
            guard let self, self.enabled else { return }
            Task { await self.save(workout) }
        }
    }

    /// The Settings switch. Turning it on asks for permission the first time.
    func setEnabled(_ on: Bool) async {
        guard on else {
            UserDefaults.standard.set(false, forKey: Self.enabledKey)
            refreshStatus()
            return
        }
        guard HKHealthStore.isHealthDataAvailable() else {
            status = .unavailable
            return
        }
        do {
            try await store.requestAuthorization(toShare: [HKObjectType.workoutType()], read: [])
        } catch {
            lastError = "Health didn’t answer. Turn this off and on to ask again."
        }
        UserDefaults.standard.set(true, forKey: Self.enabledKey)
        refreshStatus()
    }

    func refreshStatus() {
        guard HKHealthStore.isHealthDataAvailable() else { status = .unavailable; return }
        guard enabled else { status = .off; return }
        switch store.authorizationStatus(for: HKObjectType.workoutType()) {
        case .sharingAuthorized: status = .on
        case .sharingDenied: status = .denied
        default: status = .off
        }
    }

    /// On an iPhone set up from a backup the switches come over and Apple's permissions may not: nothing was read or written
    /// from then on, and nothing said so. A card that reads asks once it stands. True when it did.
    func askAgain(classes: Bool = false) async -> Bool {
        let types = classes ? Self.classTypes : Self.cardioTypes
        guard classes ? readsClasses : reads, HKHealthStore.isHealthDataAvailable(), Walkthrough.shared.sample == nil,
              (try? await store.statusForAuthorizationRequest(toShare: [], read: types)) == .shouldRequest else { return false }
        await Unsaved.settled()
        guard !Task.isCancelled else { return false }
        try? await store.requestAuthorization(toShare: [], read: types)
        return true
    }

    private static let cardioTypes: Set<HKObjectType> = [HKObjectType.workoutType(), HKQuantityType(.distanceWalkingRunning),
                                                         HKQuantityType(.distanceCycling), HKQuantityType(.distanceRowing)]
    private static let classTypes: Set<HKObjectType> = [HKObjectType.workoutType(), HKQuantityType(.heartRate)]

    /// Turning it on asks for permission the first time.
    func setReads(_ on: Bool) async {
        if on {
            guard HKHealthStore.isHealthDataAvailable() else {
                status = .unavailable
                return
            }
            do {
                try await store.requestAuthorization(toShare: [], read: Self.cardioTypes)
            } catch {
                lastError = "Health didn’t answer. Turn this on again to ask once more."
                return
            }
            lastError = nil
        }
        UserDefaults.standard.set(on, forKey: Self.readsKey)
        await refreshRecorded()
    }

    /// Reads the last week again: on launch, on coming back to the app and as the Cardio card opens.
    func refreshRecorded() async {
        guard reads, HKHealthStore.isHealthDataAvailable() else {
            if !recorded.isEmpty { recorded = [] }
            return
        }
        let since = Calendar.current.date(byAdding: .day, value: -7, to: .now) ?? .now
        let query = HKSampleQueryDescriptor(
            predicates: [.workout(HKQuery.predicateForSamples(withStart: since, end: nil))],
            sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)], limit: 60)
        // A locked iPhone keeps Health shut: what was read before stays.
        guard let found = try? await query.result(for: store) else { return }
        let bouts = found.compactMap(Self.bout)
        if bouts != recorded { recorded = bouts }
    }

    /// Nil for anything but cardio recorded on an Apple Watch: not what this app or another one on the iPhone wrote.
    private nonisolated static func bout(_ workout: HKWorkout) -> RecordedBout? {
        guard workout.sourceRevision.productType?.hasPrefix("Watch") == true, workout.duration >= 60 else { return nil }
        // `outdoor`: where it was done when the Watch doesn't say.
        let kind: (activity: CardioActivity, distance: HKQuantityTypeIdentifier?, outdoor: Bool)
        switch workout.workoutActivityType {
        case .walking, .hiking: kind = (.walk, .distanceWalkingRunning, true)
        case .running: kind = (.jog, .distanceWalkingRunning, true)
        case .cycling: kind = (.cycling, .distanceCycling, true)
        case .rowing: kind = (.row, .distanceRowing, false)
        case .stairClimbing, .stairs: kind = (.stairClimber, nil, false)
        case .elliptical: kind = (.elliptical, nil, false)
        case .mixedCardio: kind = (.other, nil, false)
        default: return nil
        }
        let indoor = workout.metadata?[HKMetadataKeyIndoorWorkout] as? Bool ?? !kind.outdoor
        let meters = kind.distance.flatMap { workout.statistics(for: HKQuantityType($0))?.sumQuantity()?.doubleValue(for: .meter()) }
        return RecordedBout(id: workout.uuid.uuidString, start: workout.startDate, activity: kind.activity,
                            place: indoor ? .indoor : .outdoor, minutes: workout.duration / 60, meters: meters)
    }

    // MARK: Heart rate of a class

    private static let heartType = HKQuantityType(.heartRate)
    private static let bpm = HKUnit.count().unitDivided(by: .minute())

    /// Turning it on asks for permission the first time, then fills in every class in the log that Health still knows.
    func setReadsClasses(_ on: Bool) async {
        if on {
            guard HKHealthStore.isHealthDataAvailable() else {
                status = .unavailable
                return
            }
            do {
                try await store.requestAuthorization(toShare: [], read: Self.classTypes)
            } catch {
                lastError = "Health didn’t answer. Turn this on again to ask once more."
                return
            }
            lastError = nil
        }
        UserDefaults.standard.set(on, forKey: Self.classesKey)
        guard on else { return stopWatching() }
        await fillClasses(days: nil)
    }

    /// A class is often logged before its workout has come over from the Watch: this hears of it while the app is open.
    private func watchForWorkouts() {
        guard readsClasses, workoutWatch == nil else { return }
        let query = HKObserverQuery(sampleType: .workoutType(), predicate: nil) { _, done, error in
            done()
            // iOS has stopped it: a new one starts the next time classes are looked at.
            let failed = error != nil
            Task { @MainActor in
                if failed { HealthSync.shared.stopWatching() } else { await HealthSync.shared.fillClasses() }
            }
        }
        workoutWatch = query
        store.execute(query)
    }

    private func stopWatching() {
        if let workoutWatch { store.stop(workoutWatch) }
        workoutWatch = nil
    }

    /// Puts the heart rate on the classes that have none yet: of the last week, or of the whole log with `days` nil.
    func fillClasses(days: Int? = 7) async {
        guard readsClasses, let model else { return }
        watchForWorkouts()
        // A workout that comes over while it runs: looked at once more.
        guard !filling else { fillAgain = true; return }
        filling = true
        defer { filling = false }
        repeat {
            fillAgain = false
            for one in model.classesToRead(days: days) {
                guard let heart = await heart(start: one.start, minutes: one.bout.minutes, on: one.day), readsClasses else { continue }
                model.addHeart(heart, to: one)
            }
        } while fillAgain
    }

    /// The heart rate of a class from the workout the Watch recorded during it. Nil without one: outside a workout the
    /// Watch measures only every few minutes, too little for an average or zones.
    func heart(start: Date?, minutes: Double, on day: DayDate) async -> ClassHeart? {
        guard readsClasses else { return nil }
        // The whole day around it, and the night after.
        let around = start ?? day.date()
        let near = HKQuery.predicateForSamples(withStart: around.addingTimeInterval(-15 * 3600), end: around.addingTimeInterval(15 * 3600))
        let query = HKSampleQueryDescriptor(predicates: [.workout(near)], sortDescriptors: [SortDescriptor(\.startDate)])
        guard let found = try? await query.result(for: store) else { return nil }
        let recorded = found.filter { workout in
            guard workout.sourceRevision.productType?.hasPrefix("Watch") == true else { return false }
            switch workout.workoutActivityType {
            // Never the way there or back.
            case .walking, .running, .cycling, .hiking: return false
            default: return true
            }
        }
        let picked = recording(of: recorded.map { workout in
            ClassRecording(id: workout.uuid.uuidString, start: workout.startDate, end: workout.endDate,
                           studio: [.pilates, .coreTraining, .barre].contains(workout.workoutActivityType))
        }, start: start, minutes: minutes, on: day)
        guard let picked, let workout = recorded.first(where: { $0.uuid.uuidString == picked.id }) else { return nil }
        return await heart(of: workout)
    }

    private func heart(of workout: HKWorkout) async -> ClassHeart? {
        let during = HKQuery.predicateForSamples(withStart: workout.startDate, end: workout.endDate)
        var numbers = workout.statistics(for: Self.heartType)
        // Another app's workout may not carry them.
        if numbers?.averageQuantity() == nil {
            numbers = try? await HKStatisticsQueryDescriptor(predicate: .quantitySample(type: Self.heartType, predicate: during),
                                                             options: [.discreteAverage, .discreteMax]).result(for: store)
        }
        guard let average = numbers?.averageQuantity()?.doubleValue(for: Self.bpm),
              let highest = numbers?.maximumQuantity()?.doubleValue(for: Self.bpm) else { return nil }
        return ClassHeart(average: Int(average.rounded()), highest: Int(highest.rounded()), zones: await zones(of: workout, during))
    }

    /// Apple's own zones for this person, the ones the Watch and Fitness show, which iOS 27 hands over. On an older iOS,
    /// or without a date of birth in Health, there are none.
    private func zones(of workout: HKWorkout, _ during: NSPredicate) async -> [HeartZone] {
        guard #available(iOS 27, *) else { return [] }
        if let group = workout.zoneGroupsByType?[Self.heartType], !group.zoneDurations.isEmpty {
            return zip(group.configuration.zones, group.zoneDurations).enumerated().map { index, zone in
                HeartZone(from: index == 0 ? nil : zone.0.minimum.map { Int($0.doubleValue(for: Self.bpm).rounded()) },
                          seconds: Int(zone.1.duration.rounded()))
            }
        }
        // A Watch on an older system leaves them off the workout: counted here from its readings.
        guard let mine = try? await store.preferredWorkoutZoneConfiguration(for: Self.heartType) else { return [] }
        let lows = mine.zones.dropFirst().compactMap { $0.minimum?.doubleValue(for: Self.bpm) }
        guard !lows.isEmpty, lows.count == mine.zones.count - 1 else { return [] }
        var readings: [(at: Date, bpm: Double)] = []
        let series = HKQuantitySeriesSampleQueryDescriptor(predicate: .quantitySample(type: Self.heartType, predicate: during),
                                                           options: .orderByQuantitySampleStartDate)
        do {
            for try await one in series.results(for: store) {
                readings.append((one.dateInterval.start, one.quantity.doubleValue(for: Self.bpm)))
            }
        } catch { return [] }
        return heartZones(readings.sorted { $0.at < $1.at }, lows: lows, until: workout.endDate)
    }

    private func save(_ workout: FinishedWorkout) async {
        // The switch came over with a backup and the permission did not (`askAgain`).
        if HKHealthStore.isHealthDataAvailable(), store.authorizationStatus(for: HKObjectType.workoutType()) == .notDetermined {
            try? await store.requestAuthorization(toShare: [HKObjectType.workoutType()], read: [])
        }
        refreshStatus()
        guard status == .on else { return }
        let config = HKWorkoutConfiguration()
        config.activityType = Self.activityType(workout.cardio)
        config.locationType = workout.outdoor ? .outdoor : .indoor
        let builder = HKWorkoutBuilder(healthStore: store, configuration: config, device: .local())
        var metadata: [String: Any] = [
            HKMetadataKeySyncIdentifier: "dossier.\(workout.id)",
            // Higher each time, so a later finish of the same session replaces the earlier one.
            HKMetadataKeySyncVersion: Int(Date().timeIntervalSince1970),
            HKMetadataKeyIndoorWorkout: !workout.outdoor,
        ]
        if let day = workout.day, !day.isEmpty { metadata["DossierDay"] = day }
        if workout.setCount > 0 { metadata["DossierSets"] = workout.setCount }
        do {
            try await builder.beginCollection(at: workout.start)
            try await builder.addMetadata(metadata)
            try await builder.endCollection(at: workout.end)
            _ = try await builder.finishWorkout()
            lastSaved = Date()
            lastError = nil
        } catch {
            builder.discardWorkout()
            lastError = "Your last workout wasn’t saved to Health. It is still in your log."
        }
    }

    private static func activityType(_ cardio: CardioActivity?) -> HKWorkoutActivityType {
        switch cardio {
        case nil: return .traditionalStrengthTraining
        case .walk: return .walking
        case .jog: return .running
        case .row: return .rowing
        case .cycling: return .cycling
        case .stairClimber: return .stairClimbing
        case .elliptical: return .elliptical
        // By name, so studio classes (Pilates, Solid Core) map once the log has them.
        case let other?:
            switch other.rawValue {
            case "pilates": return .pilates
            case "solidCore": return .coreTraining
            default: return .mixedCardio
            }
        }
    }
}
