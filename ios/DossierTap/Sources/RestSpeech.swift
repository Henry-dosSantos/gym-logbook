import AVFoundation
import DossierCore
import Foundation
import SwiftUI
import UIKit

/// The spoken cue at the end of a rest: that it is over, then the next set (`AppModel.restSpeech`). The switch and the
/// opening words live in `UserDefaults` (`@AppStorage` in
/// Settings). The log itself stays in files.
enum RestSpeech {
    static let enabledKey = "speakWhenRestEnds"
    static let phraseKey = "restSpeechPhrase"
    static let defaultOpening = "Time's up."
    /// The whole cue before it said the set. Saved as the user's words by a tap on the field, so it counts as the default.
    private static let oldDefault = "Time's up. Next set."
    static let voiceKey = "restSpeechVoice"

    /// How many voices Settings offers (Henry, 2026-12-23: three, no more).
    static let offered = 3

    /// A voice as Settings shows it.
    struct Choice: Identifiable, Equatable, Sendable {
        let id: String
        let label: String
    }

    /// The voices Settings offers, once `load` has looked them up. The first is what speaks until one is picked, and
    /// when the picked one was deleted from the phone.
    @MainActor private(set) static var choices: [Choice] = []
    @MainActor private static var lookup: Task<[Choice], Never>?

    /// The voice to speak with: the picked one, else the first offered. Nil (the phone's own default) only when the
    /// phone has no voice for its language.
    @MainActor static var voice: AVSpeechSynthesisVoice? {
        picked ?? choices.first.flatMap { AVSpeechSynthesisVoice(identifier: $0.id) }
    }

    private static var picked: AVSpeechSynthesisVoice? {
        guard let id = UserDefaults.standard.string(forKey: voiceKey), !id.isEmpty else { return nil }
        return AVSpeechSynthesisVoice(identifier: id)
    }

    /// Looks the voices up ahead of the cue, once.
    @MainActor static func prepare() {
        if UserDefaults.standard.string(forKey: phraseKey) == oldDefault {
            UserDefaults.standard.removeObject(forKey: phraseKey)
        }
        guard choices.isEmpty else { return }
        Task { await load() }
    }

    /// Lists the phone's voices, always off the main thread: iOS can take seconds over it the first time, and the
    /// page being opened froze for as long.
    @MainActor @discardableResult static func load() async -> [Choice] {
        let task = lookup ?? Task.detached(priority: .userInitiated) {
            voices().map { Choice(id: $0.identifier, label: label($0)) }
        }
        lookup = task
        choices = await task.value
        lookup = nil
        return choices
    }

    /// The three most natural voices installed for the phone's language, or as many as it has. One that was picked
    /// before stays among them, so the voice someone is used to never changes by itself.
    private static func voices() -> [AVSpeechSynthesisVoice] {
        let all = installed()
        var out = Array(all.prefix(offered))
        if let picked, all.contains(where: { $0.identifier == picked.identifier }),
           !out.contains(where: { $0.identifier == picked.identifier }) {
            out[out.count - 1] = picked
        }
        return out
    }

    /// Every voice installed for the phone's language, most natural first, each name once. Novelty voices (Bells,
    /// Bubbles and the like) and the robotic Eloquence ones are left out. Better ones are downloaded in iPhone Settings.
    private static func installed() -> [AVSpeechSynthesisVoice] {
        let language = Locale.current.language.languageCode?.identifier ?? "en"
        let region = Locale.current.region?.identifier
        var names = Set<String>()
        return AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language.hasPrefix(language) }
            .filter { !$0.identifier.contains("speech.synthesis.voice") && !$0.identifier.contains("eloquence") }
            .filter { !$0.voiceTraits.contains(.isNoveltyVoice) }
            .sorted { a, b in
                // Quality first (Premium, Enhanced, standard), then the phone's own region (US English before British
                // for a US phone), then name.
                if a.quality != b.quality { return a.quality.rawValue > b.quality.rawValue }
                let ar = region.map { a.language.hasSuffix($0) } ?? false
                let br = region.map { b.language.hasSuffix($0) } ?? false
                if ar != br { return ar }
                return a.name < b.name
            }
            // "Ava (Premium)" and "Ava" are one voice: the better one, which comes first.
            .filter { names.insert(shortName($0)).inserted }
    }

    /// The voice's name without the quality some have in it: "Ava (Premium)" is "Ava".
    private static func shortName(_ voice: AVSpeechSynthesisVoice) -> String {
        voice.name.components(separatedBy: " (").first ?? voice.name
    }

    /// "Ava", "Ava · Premium", "Daniel · UK": what the voice list shows.
    private static func label(_ voice: AVSpeechSynthesisVoice) -> String {
        var parts = [shortName(voice)]
        switch voice.quality {
        case .premium: parts.append("Premium")
        case .enhanced: parts.append("Enhanced")
        default: break
        }
        let region = Locale.current.region?.identifier
        if let r = voice.language.split(separator: "-").last.map(String.init), r != region,
           let name = Locale.current.localizedString(forRegionCode: r) {
            parts.append(r == "GB" ? "UK" : r == "US" ? "US" : name)
        }
        return parts.joined(separator: " · ")
    }

    /// On unless the user has turned it off.
    static var enabled: Bool {
        UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true
    }

    /// The words before the set. An empty field is the default.
    static var opening: String {
        let raw = UserDefaults.standard.string(forKey: phraseKey)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return raw.isEmpty || raw == oldDefault ? defaultOpening : raw
    }
}

/// Speaks when a rest ends while the app is open and on screen. With the phone locked or the app in the
/// background nothing is spoken: the rest notification and the Live Activity cover that, and the app holds no
/// audio session and plays nothing to stay awake. The session is up only for the phrase itself.
/// Playback follows the current route (the phone speaker, AirPods, a car). Music is ducked only while the
/// phrase plays, then handed back.
@MainActor
final class RestSpeaker: NSObject, AVSpeechSynthesizerDelegate {
    static let shared = RestSpeaker()

    /// A rest that ended longer ago than this is not announced (the app was away when it ran out).
    static let latestCue: TimeInterval = 2

    /// Made for the first phrase: iOS loads its voices with it, which held up the first set logged.
    private lazy var synth: AVSpeechSynthesizer = {
        let synth = AVSpeechSynthesizer()
        synth.delegate = self
        spoke = true
        return synth
    }()
    private var spoke = false
    /// A rest is in progress and should be announced when it ends.
    private var armed = false
    /// The next synthesizer callback was caused by us stopping speech, so it must not release the session.
    private var ignoreNextEnd = false

    private override init() { super.init() }

    /// Call when a rest starts. Does nothing when the cue is off.
    func beginRest() {
        guard RestSpeech.enabled else {
            cancel()
            return
        }
        armed = true
        RestSpeech.prepare()
    }

    /// The rest was skipped or turned off. No phrase.
    func cancel() {
        armed = false
        guard spoke, synth.isSpeaking else { return }
        stopSpeech()
        release()
    }

    /// The rest reached zero, `late` seconds ago. Says `line` when the app is on screen and the rest has only
    /// just ended; a rest that ran out while the app was away stays silent when the app comes back.
    func finish(late: TimeInterval = 0, _ line: String) {
        let shouldSpeak = armed && RestSpeech.enabled && late <= Self.latestCue
            && UIApplication.shared.applicationState == .active
        armed = false
        guard shouldSpeak else { return }
        speak(line)
    }

    /// Settings → Test. Says it now, with a made-up set.
    func test() {
        speak(restLine(opening: RestSpeech.opening, exercise: "Bench Press", set: SetInput(weight: .number(225), reps: 5)))
    }

    private func speak(_ line: String) {
        stopSpeech()
        activate()
        let utterance = AVSpeechUtterance(string: line)
        // Set by identifier: iOS 26 ignores the user's Spoken Content pick when an app asks by language.
        if let voice = RestSpeech.voice { utterance.voice = voice }
        synth.speak(utterance)
    }

    // MARK: Session

    /// `.playback` so the cue uses the current output, ducking music only while the phrase plays.
    private func activate() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: [.duckOthers, .mixWithOthers])
        try? session.setActive(true)
    }

    private func release() {
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
    }

    private func stopSpeech() {
        guard spoke, synth.isSpeaking else { return }
        ignoreNextEnd = true
        synth.stopSpeaking(at: .immediate)
    }

    private func utteranceEnded() {
        if ignoreNextEnd {
            ignoreNextEnd = false
            return
        }
        release()
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in self.utteranceEnded() }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor in self.utteranceEnded() }
    }
}

/// Settings → Rest timer → Voice. A row with the current voice; tap to open the three offered as pills. Picking one
/// says the phrase in it right away.
struct RestVoicePicker: View {
    /// Saves the phrase field first, so the sample says what is typed.
    var commit: () -> Void = {}
    @AppStorage(RestSpeech.voiceKey) private var voiceID = ""
    @State private var open = false
    @State private var voices: [RestSpeech.Choice] = []

    /// The one that speaks: the picked voice, or the first when none was picked or it is gone from the phone.
    private var speaking: RestSpeech.Choice? {
        voices.first { $0.id == voiceID } ?? voices.first
    }

    /// Empty while the voices are looked up, so no wrong name shows first.
    private var current: String { speaking?.label ?? "" }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                Haptics.lightTap()
                Task {
                    if voices.isEmpty { voices = await RestSpeech.load() }
                    withAnimation(Theme.snappy) { open.toggle() }
                }
            } label: {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Voice").font(.body.weight(.semibold)).foregroundStyle(Theme.text)
                        SettingBlurb("Who says it. Tap to change.")
                    }
                    Spacer(minLength: 8)
                    Text(open ? "Done" : current)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.text)
                        .rolls(open ? "Done" : current, alignment: .trailing)
                }
                .frame(minHeight: Theme.tap)
                .contentShape(Rectangle())
            }
            .buttonStyle(.press)
            .accessibilityValue(current)
            if open {
                VStack(alignment: .leading, spacing: 10) {
                    PillFlow(spacing: 8) {
                        ForEach(voices) { voice in
                            pill(voice.label, id: voice.id)
                        }
                    }
                    Text("The most natural voices on your \(Device.name). Better ones are free: \(Device.name) Settings > Accessibility > Read & Speak > Voices. Download one and it shows up here.")
                        .font(.footnote)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .transition(Theme.unfold)
            }
        }
        .onAppear { voices = RestSpeech.choices }
        // Again on every visit: a voice may have been downloaded since.
        .task { voices = await RestSpeech.load() }
    }

    private func pill(_ title: String, id: String) -> some View {
        let on = speaking?.id == id
        return Button {
            Haptics.lightTap()
            commit()
            withAnimation(Theme.snappy) { voiceID = id }
            RestSpeaker.shared.test()
        } label: {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .fixedSize()
                .padding(.horizontal, 12)
                .frame(minHeight: Theme.tap)
                .picked(on, in: Capsule(), off: Theme.text.opacity(0.1))
        }
        .buttonStyle(.press)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
