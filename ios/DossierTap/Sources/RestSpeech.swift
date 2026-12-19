import AVFoundation
import Foundation
import UIKit

/// The spoken cue at the end of a rest. The switch and the phrase live in `UserDefaults` (`@AppStorage` in
/// Settings). The log itself stays in files.
enum RestSpeech {
    static let enabledKey = "speakWhenRestEnds"
    static let phraseKey = "restSpeechPhrase"
    static let defaultPhrase = "Time's up. Next set."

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
        synth.speak(AVSpeechUtterance(string: RestSpeech.phrase))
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
