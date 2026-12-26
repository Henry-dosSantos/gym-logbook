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

    // MARK: Opening the app

    /// Puts Today on the place the phone is at. Never during a workout, and never over a place picked by hand that day.
    func look(_ model: AppModel) {
        guard isOn, isAllowed, !saved.spots.isEmpty, wants(model) else { return }
        Task {
            guard let here = await locator.find(kCLLocationAccuracyHundredMeters, newerThan: 120) else { return }
            // Not over the opening, or with a card up: Today changes in view, at rest.
            await LaunchGate.calm()
            guard wants(model), !CardStack.isUp else { return }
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

/// "Switch by itself", and where each place is.
struct PlaceSwitchCard: View {
    @EnvironmentObject private var model: AppModel
    @State private var moving: Place?
    /// The place whose button was tapped last: what went wrong is said there.
    @State private var asked: Place?
    private var finder: PlaceFinder { .shared }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Theme.group) {
                icon("location")
                SettingToggle("Switch by itself", "Where you are never leaves this iPhone.",
                              isOn: Binding(get: { finder.isOn }, set: { on in
                                  withAnimation(Theme.spring) { finder.turn(on) }
                              }))
            }
            if finder.isOn {
                VStack(alignment: .leading, spacing: 0) {
                    if finder.isDenied {
                        Divider()
                        denied
                    } else {
                        ForEach(model.places) { place in
                            Divider()
                            row(place)
                        }
                        Divider()
                        SettingBlurb("Tap \u{201C}I\u{2019}m here now\u{201D} once at each place. Dossier then looks where you are when you open it before a workout. A place you pick yourself stays for the day.")
                            .padding(.vertical, 12)
                    }
                }
                .transition(Theme.unfold)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.tile, in: Theme.squircle)
        .unfolds(in: Theme.squircle)
        .animation(Theme.spring, value: finder.trouble)
        .animation(Theme.spring, value: finder.isDenied)
        .cardCover(item: $moving) { place in
            ClosesCard { dismiss in
                ConfirmCard(title: "Move \(place.title) to where you are now?", confirmTitle: "I\u{2019}m here now",
                            confirm: { dismiss { save(place) } }, cancel: { dismiss() })
            }
        }
    }

    private func icon(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.body.weight(.semibold))
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            .frame(width: 28)
            .accessibilityHidden(true)
    }

    private func save(_ place: Place) { Task { await finder.set(place) } }

    private func row(_ place: Place) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            // A long name, or large text, takes the line for itself.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Theme.group) {
                    icon(place.symbol)
                    name(place).fixedSize()
                    Spacer(minLength: 8)
                    button(place)
                }
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: Theme.group) {
                        icon(place.symbol)
                        name(place)
                    }
                    button(place)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if finder.isSet(place), let twin = finder.twin(of: place, in: model.places) {
                Text("\(twin.title) is saved at the same spot, so Dossier can\u{2019}t tell the two apart.")
                    .font(.footnote.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
                    .transition(Theme.unfold)
            }
            if asked == place, let trouble = finder.trouble, trouble != .denied {
                VStack(alignment: .leading, spacing: 8) {
                    Text(trouble == .rough
                         ? "Precise Location is off for Dossier, and the rough one covers miles. Turn it on in the iPhone\u{2019}s Settings."
                         : "The iPhone couldn\u{2019}t say where you are. Try again, outside or near a window.")
                        .font(.footnote.weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true)
                    if trouble == .rough { settingsButton }
                }
                .transition(Theme.unfold)
            }
        }
        .padding(.vertical, 10)
    }

    private func name(_ place: Place) -> some View {
        let state = finder.finding == place ? "Finding you" : finder.isSet(place) ? "Set" : "Not set"
        return VStack(alignment: .leading, spacing: 2) {
            Text(place.title).font(.body.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
            Text(state).font(.footnote).foregroundStyle(Theme.mid).rolls(state)
        }
        .accessibilityElement(children: .combine)
    }

    private func button(_ place: Place) -> some View {
        let isSet = finder.isSet(place)
        return Button(isSet ? "Change" : "I\u{2019}m here now") {
            asked = place
            if isSet { moving = place } else { save(place) }
        }
        .buttonStyle(.glassCapsule)
        .fixedSize()
        .disabled(finder.finding != nil)
        .accessibilityLabel(isSet ? "Change where \(place.title) is" : "I\u{2019}m at \(place.title) now")
    }

    private var denied: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Dossier may not see where you are. Allow Location while using the app in the iPhone\u{2019}s Settings.")
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
            settingsButton
        }
        .padding(.vertical, 12)
    }

    private var settingsButton: some View {
        Button("Open iPhone Settings") {
            if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
        }
        .buttonStyle(.glassCapsule)
    }
}
