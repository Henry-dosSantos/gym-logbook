import AVFoundation
import Foundation
import SwiftUI
import UIKit

/// The spoken cue at the end of a rest. The switch and the phrase live in `UserDefaults` (`@AppStorage` in
/// Settings). The log itself stays in files.
enum RestSpeech {
    static let enabledKey = "speakWhenRestEnds"
    static let phraseKey = "restSpeechPhrase"
    static let defaultPhrase = "Time's up. Next set."
    static let voiceKey = "restSpeechVoice"

    /// The picked voice, or nil for the phone's own default. A voice that was deleted from the phone falls back to
    /// the default too.
    static var voice: AVSpeechSynthesisVoice? {
        guard let id = UserDefaults.standard.string(forKey: voiceKey), !id.isEmpty else { return nil }
        return AVSpeechSynthesisVoice(identifier: id)
    }

    /// The voices installed for the phone's language, best quality first. Novelty voices (Bells, Bubbles and the
    /// like) and the robotic Eloquence ones are left out. More natural ones are downloaded in iPhone Settings.
    static func voices() -> [AVSpeechSynthesisVoice] {
        let language = Locale.current.language.languageCode?.identifier ?? "en"
        let region = Locale.current.region?.identifier
        return AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language.hasPrefix(language) }
            .filter { !$0.identifier.contains("speech.synthesis.voice") && !$0.identifier.contains("eloquence") }
            .filter { !$0.voiceTraits.contains(.isNoveltyVoice) }
            .sorted { a, b in
                // The phone's own region first (US English before British for a US phone), then quality, then name.
                let ar = region.map { a.language.hasSuffix($0) } ?? false
                let br = region.map { b.language.hasSuffix($0) } ?? false
                if ar != br { return ar }
                if a.quality != b.quality { return a.quality.rawValue > b.quality.rawValue }
                return a.name < b.name
            }
    }

    /// "Ava", "Ava · Premium", "Daniel · UK": what the voice list shows.
    static func label(_ voice: AVSpeechSynthesisVoice) -> String {
        var parts = [voice.name]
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

    /// The phrase to say. An empty field is the default.
    static var phrase: String {
        let raw = UserDefaults.standard.string(forKey: phraseKey)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return raw.isEmpty ? defaultPhrase : raw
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

    private let synth = AVSpeechSynthesizer()
    /// A rest is in progress and should be announced when it ends.
    private var armed = false
    /// The next synthesizer callback was caused by us stopping speech, so it must not release the session.
    private var ignoreNextEnd = false

    private override init() {
        super.init()
        synth.delegate = self
    }

    /// Call when a rest starts. Does nothing when the cue is off.
    func beginRest() {
        guard RestSpeech.enabled else {
            cancel()
            return
        }
        armed = true
    }

    /// The rest was skipped or turned off. No phrase.
    func cancel() {
        armed = false
        guard synth.isSpeaking else { return }
        stopSpeech()
        release()
    }

    /// The rest reached zero, `late` seconds ago. Says the phrase when the app is on screen and the rest has only
    /// just ended; a rest that ran out while the app was away stays silent when the app comes back.
    func finish(late: TimeInterval = 0) {
        let shouldSpeak = armed && RestSpeech.enabled && late <= Self.latestCue
            && UIApplication.shared.applicationState == .active
        armed = false
        guard shouldSpeak else { return }
        speak()
    }

    /// Settings → Test. Says the phrase now.
    func test() {
        speak()
    }

    private func speak() {
        stopSpeech()
        activate()
        let utterance = AVSpeechUtterance(string: RestSpeech.phrase)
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
        guard synth.isSpeaking else { return }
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

/// Settings → Rest timer → Voice. A row with the current voice; tap to open the list of the phone's voices as
/// pills. Picking one says the phrase in it right away.
struct RestVoicePicker: View {
    /// Saves the phrase field first, so the sample says what is typed.
    var commit: () -> Void = {}
    @AppStorage(RestSpeech.voiceKey) private var voiceID = ""
    @State private var open = false
    @State private var voices: [AVSpeechSynthesisVoice] = []

    private var current: String {
        voices.first { $0.identifier == voiceID }.map(RestSpeech.label) ?? "\(Device.name) default"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                Haptics.lightTap()
                if voices.isEmpty { voices = RestSpeech.voices() }
                withAnimation(Theme.snappy) { open.toggle() }
            } label: {
                HStack(spacing: 12) {
                    Text("Voice").foregroundStyle(Theme.text)
                    Spacer(minLength: 8)
                    Text(open ? "Done" : current)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.text)
                        .contentTransition(.opacity)
                }
                .frame(minHeight: Theme.tap)
                .contentShape(Rectangle())
            }
            .buttonStyle(.press)
            .accessibilityValue(current)
            if open {
                VStack(alignment: .leading, spacing: 10) {
                    PillFlow(spacing: 8) {
                        pill("\(Device.name) default", id: "")
                        ForEach(voices, id: \.identifier) { voice in
                            pill(RestSpeech.label(voice), id: voice.identifier)
                        }
                    }
                    Text("More natural voices: \(Device.name) Settings > Accessibility > Spoken Content > Voices. Download one, then come back here.")
                        .font(.footnote)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .transition(Theme.transition(.opacity.combined(with: .move(edge: .top))))
            }
        }
        .onAppear { voices = RestSpeech.voices() }
    }

    private func pill(_ title: String, id: String) -> some View {
        let on = voiceID == id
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
                .foregroundStyle(on ? Theme.onText : Theme.text)
                .background(on ? Theme.text : Theme.text.opacity(0.1), in: Capsule())
        }
        .buttonStyle(.press)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
