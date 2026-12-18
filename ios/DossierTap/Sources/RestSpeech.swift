import AVFoundation
import Foundation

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

/// Speaks when a rest ends, including with the screen locked. The audio session is up only while a rest is
/// running: a silent player keeps the process awake so the cue is on time, then the session is released.
/// Playback follows the current route (the phone speaker, AirPods, a car). Music is ducked only while the
/// phrase plays, then handed back.
@MainActor
final class RestSpeaker: NSObject, AVSpeechSynthesizerDelegate {
    static let shared = RestSpeaker()

    private let synth = AVSpeechSynthesizer()
    private var engine: AVAudioEngine?
    private var player: AVAudioPlayerNode?
    /// A rest is in progress and this speaker is what is keeping the session up.
    private var holding = false
    /// The next synthesizer callback was caused by us stopping speech, so it must not release the session.
    private var ignoreNextEnd = false
    private var afterSpeech: AfterSpeech = .release

    private enum AfterSpeech {
        case release
        case resumeHold
    }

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
        holding = true
        if synth.isSpeaking {
            // A Test phrase is already going. Keep the session when it ends.
            afterSpeech = .resumeHold
            return
        }
        guard engine == nil else { return }
        activate(duck: false)
        startSilence()
    }

    /// The rest was skipped or turned off. No phrase. The session comes down.
    func cancel() {
        holding = false
        afterSpeech = .release
        stopSpeech()
        release()
    }

    /// The rest reached zero. Say the phrase, then release the session.
    func finish() {
        let shouldSpeak = holding && RestSpeech.enabled
        holding = false
        stopSilence()
        stopSpeech()
        guard shouldSpeak else {
            release()
            return
        }
        afterSpeech = .release
        activate(duck: true)
        synth.speak(AVSpeechUtterance(string: RestSpeech.phrase))
    }

    /// Settings → Test. Says the phrase now. A rest that is still running keeps its session afterwards.
    func test() {
        stopSilence()
        stopSpeech()
        afterSpeech = holding ? .resumeHold : .release
        activate(duck: true)
        synth.speak(AVSpeechUtterance(string: RestSpeech.phrase))
    }

    // MARK: Session

    /// `.playback` so the cue uses the current output. Ducking is only for the phrase itself; the silent
    /// hold mixes, so music is not ducked for the whole rest.
    private func activate(duck: Bool) {
        let session = AVAudioSession.sharedInstance()
        let options: AVAudioSession.CategoryOptions = duck ? [.duckOthers, .mixWithOthers] : [.mixWithOthers]
        try? session.setCategory(.playback, mode: .default, options: options)
        try? session.setActive(true)
    }

    private func release() {
        stopSilence()
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
    }

    private func stopSpeech() {
        guard synth.isSpeaking else { return }
        ignoreNextEnd = true
        synth.stopSpeaking(at: .immediate)
    }

    /// A silent buffer on a running engine. With the audio background mode, this is what keeps the app
    /// awake until the rest ends. It is not audible.
    private func startSilence() {
        // Simulator RemoteIO can abort the process on an audio service timeout.
        // Background audio assertions only need to be held on the device.
        #if !targetEnvironment(simulator)
        stopSilence()
        let engine = AVAudioEngine()
        let node = AVAudioPlayerNode()
        engine.attach(node)
        guard let format = AVAudioFormat(standardFormatWithSampleRate: 22050, channels: 1) else { return }
        engine.connect(node, to: engine.mainMixerNode, format: format)
        // Quiet enough to be inaudible, loud enough that the audio unit stays "playing" in the background.
        engine.mainMixerNode.outputVolume = 0.001
        let frames: AVAudioFrameCount = 2205
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else { return }
        buffer.frameLength = frames
        do {
            try engine.start()
            node.scheduleBuffer(buffer, at: nil, options: .loops)
            node.play()
            self.engine = engine
            self.player = node
        } catch {
            engine.stop()
        }
        #endif
    }

    private func stopSilence() {
        player?.stop()
        engine?.stop()
        player = nil
        engine = nil
    }

    private func utteranceEnded() {
        if ignoreNextEnd {
            ignoreNextEnd = false
            return
        }
        switch afterSpeech {
        case .release:
            release()
        case .resumeHold:
            afterSpeech = .release
            guard holding else {
                release()
                return
            }
            activate(duck: false)
            startSilence()
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in self.utteranceEnded() }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor in self.utteranceEnded() }
    }
}
