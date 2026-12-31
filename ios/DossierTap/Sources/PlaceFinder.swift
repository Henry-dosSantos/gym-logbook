import CoreLocation
import DossierCore
import DossierStore
import SwiftUI
import UIKit

// The place switches by itself (Henry's pick 14, 2026-12-25). Where the user is, is asked of the phone once each time
// the app is opened, compared on the phone with the spots saved in Settings > Places, and forgotten. The spots are in
// a file of their own on this iPhone: not in the settings, which go to iCloud, and in no backup or problem report.

/// Knows where the user's places are, and puts Today on the one they are at.
@MainActor @Observable final class PlaceFinder {
    static let shared = PlaceFinder()

    private struct Saved: Codable, Equatable {
        var on = false
        /// By `Place.key`.
        var spots: [String: PlaceSpot] = [:]
        /// The place picked last, and the day (`TodayState.date`): one picked by hand since is left alone.
        var pickedOn: String?
        var picked: Place?
    }

    /// Why a spot could not be saved.
    enum Trouble: Equatable { case denied, rough, lost }

    private var saved = Saved() { didSet { if saved != oldValue { save() } } }
    private(set) var status = CLAuthorizationStatus.notDetermined
    /// The place being saved just now.
    private(set) var finding: Place?
    private(set) var trouble: Trouble?
    @ObservationIgnored private let store = try? TextStore.applicationSupport()
    /// Made once it is needed (`connect`): most people never turn this on, and it holds up the app's opening.
    @ObservationIgnored private lazy var locator = Locator()
    /// Since the app was opened.
    @ObservationIgnored private var askedAgain = false
    private static let file = "place-spots"

    private init() {
        if let found = store?.loadJSON(Self.file, as: Saved.self).value { saved = found }
        if saved.on { connect() }
    }

    private func connect() {
        status = locator.manager.authorizationStatus
        locator.changed = { [weak self] in
            self?.status = $0
            if self?.trouble == .denied, $0 != .denied { self?.trouble = nil }
        }
    }

    private func save() {
        guard let store else { return }
        do {
            try store.saveJSON(Self.file, saved)
            // Each save makes the file anew, so it is said each time.
            var url = store.url(for: Self.file, ext: "json")
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try url.setResourceValues(values)
        } catch { StorageProblem.saveFailed("where your places are", error) }
    }

    // MARK: Settings

    var isOn: Bool { saved.on }
    var isAllowed: Bool { status == .authorizedWhenInUse || status == .authorizedAlways }
    var isDenied: Bool { status == .denied || status == .restricted }
    func isSet(_ place: Place) -> Bool { saved.spots[place.key] != nil }

    func turn(_ on: Bool) {
        saved.on = on
        trouble = nil
        if on { connect() }
        // Apple's own question, the first time.
        if on, status == .notDetermined { locator.manager.requestWhenInUseAuthorization() }
    }

    /// Saves where the phone is now as where `place` is.
    func set(_ place: Place) async {
        guard finding == nil else { return }
        finding = place
        trouble = nil
        defer { finding = nil }
        guard await allowed() else { return trouble = .denied }
        guard locator.manager.accuracyAuthorization == .fullAccuracy else { return trouble = .rough }
        guard let here = await locator.find(kCLLocationAccuracyNearestTenMeters, newerThan: 20),
              here.horizontalAccuracy >= 0, here.horizontalAccuracy <= 100 else { return trouble = .lost }
        saved.spots[place.key] = PlaceSpot(here)
    }

    private func allowed() async -> Bool {
        if status == .notDetermined {
            locator.manager.requestWhenInUseAuthorization()
            // Until the question is answered.
            while status == .notDetermined, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(200)) }
        }
        return isAllowed
    }

    /// Another place saved so close to `place` that the phone can't tell them apart.
    func twin(of place: Place, in places: [Place]) -> Place? {
        guard let spot = saved.spots[place.key] else { return nil }
        return places.first { $0 != place && (saved.spots[$0.key].map { spot.distance(to: $0) < 60 } ?? false) }
    }

    /// A renamed place is still where it was.
    func rename(_ old: Place, to new: Place) {
        guard old != new, let spot = saved.spots.removeValue(forKey: old.key) else { return }
        saved.spots[new.key] = spot
    }

    /// Nothing is kept about where `place` is.
    func forget(_ place: Place) {
        guard saved.spots[place.key] != nil else { return }
        saved.spots[place.key] = nil
    }

    // MARK: Opening the app

    /// Puts Today on the place the phone is at. Never during a workout, and never over a place picked by hand that day.
    func look(_ model: AppModel) {
        guard isOn, !saved.spots.isEmpty, wants(model) else { return }
        // "Allow Once" ends with the app: iOS wants to be asked again the next time, or the switch did nothing from then on.
        if status == .notDetermined, !askedAgain {
            askedAgain = true
            Task {
                await LaunchGate.calm()
                if wants(model), await allowed() { look(model) }
            }
            return
        }
        guard isAllowed else { return }
        Task {
            guard let here = await locator.find(kCLLocationAccuracyHundredMeters, newerThan: 120) else { return }
            // Not over the opening, or with a card up: Today changes in view, at rest.
            await LaunchGate.calm()
            guard wants(model), !CardStack.isUp, !model.route.isPlanOpen(on: .today) else { return }
            let spots = saved.spots.filter { spot in model.places.contains { $0.key == spot.key } }
            guard let key = placeHere(spots, PlaceSpot(here), accuracy: here.horizontalAccuracy),
                  let place = model.places.first(where: { $0.key == key }), place != model.place else { return }
            withAnimation(Theme.spring) { model.setPlace(place) }
            saved.pickedOn = model.today.date
            saved.picked = place
        }
    }

    private func wants(_ model: AppModel) -> Bool {
        guard !model.isSample, Walkthrough.shared.sample == nil, !model.showWelcome, model.logProblem == nil,
              !model.today.started, !model.sessionActive else { return false }
        let byHand = model.prefs.apartmentDate == model.today.date
            && !(saved.pickedOn == model.today.date && saved.picked == model.prefs.placeChoice)
        return !byHand
    }
}

private extension PlaceSpot {
    init(_ location: CLLocation) {
        self.init(latitude: location.coordinate.latitude, longitude: location.coordinate.longitude)
    }
}

/// Apple's location service, asked for one place at a time.
@MainActor private final class Locator: NSObject, CLLocationManagerDelegate {
    let manager = CLLocationManager()
    var changed: ((CLAuthorizationStatus) -> Void)?
    private var waiting: [CheckedContinuation<CLLocation?, Never>] = []

    override init() {
        super.init()
        manager.delegate = self
    }

    /// Where the phone is; nil when it can't say within about ten seconds.
    func find(_ accuracy: CLLocationAccuracy, newerThan seconds: TimeInterval) async -> CLLocation? {
        if let known = manager.location, -known.timestamp.timeIntervalSinceNow < seconds, known.horizontalAccuracy >= 0,
           known.horizontalAccuracy <= max(accuracy, 30) { return known }
        return await withCheckedContinuation { go in
            waiting.append(go)
            manager.desiredAccuracy = accuracy
            manager.requestLocation()
        }
    }

    private func answer(_ location: CLLocation?) {
        let asked = waiting
        waiting = []
        asked.forEach { $0.resume(returning: location) }
    }

    // Called on the main thread, where the manager was made.
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let last = locations.last
        MainActor.assumeIsolated { answer(last) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        MainActor.assumeIsolated { answer(nil) }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        MainActor.assumeIsolated { changed?(status) }
    }
}

// MARK: - Settings > Places

/// "Switch by itself", and what happens with the location. Where each place is, is on its own row (`PlacesList`).
struct PlaceSwitchCard: View {
    private var finder: PlaceFinder { .shared }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SettingsCard(rows: true) {
                HStack(spacing: Theme.group) {
                    Image(systemName: "location")
                        .font(.body.weight(.semibold))
                        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                        .frame(width: 28)
                        .accessibilityHidden(true)
                    SettingSwitch("Switch by itself", isOn: Binding(get: { finder.isOn }, set: { on in
                        withAnimation(Theme.spring) { finder.turn(on) }
                    }))
                }
                if finder.isOn, finder.isDenied {
                    VStack(alignment: .leading, spacing: 0) {
                        Divider()
                        PermissionNote("Dossier may not see where you are. Allow Location while using the app in the iPhone\u{2019}s Settings.")
                    }
                    .transition(Theme.unfold)
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                SettingBlurb("Chooses your place when you open Dossier before a workout.")
                if finder.isOn, !finder.isDenied {
                    SettingBlurb("Tap \u{201C}I\u{2019}m here now\u{201D} once at each place.").transition(Theme.unfold)
                }
                // True as written: see the top of this file, and `look`. Change it with what is done here.
                PrivacyNote("Dossier looks where you are only when you open it before a workout or tap \u{201C}I\u{2019}m here now\u{201D}. It never saves where you go, never tracks you and never sends your location to anyone. The spots you save stay on this iPhone, out of every backup. A workout only gets the place\u{2019}s name, like Home.")
                    .padding(.top, 4)
            }
            .padding(.horizontal, Theme.inset)
        }
        .animation(Theme.spring, value: finder.isDenied)
    }
}

/// Opens Dossier's page in the iPhone's own Settings.
struct PhoneSettingsButton: View {
    var body: some View {
        Button("Open iPhone Settings") {
            if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
        }
        .buttonStyle(.glassCapsule)
    }
}
