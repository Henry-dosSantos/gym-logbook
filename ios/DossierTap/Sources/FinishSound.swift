import AVFoundation
import UIKit

/// The quiet sound as the summary's check lands (Settings > Today's workout > Sound after Finish). The files in
/// Resources/Sounds are drawn by design/finish-sound/make_sounds.py.
///
/// `.ambient` is Apple's category for a sound that isn't essential: the silent switch silences it, and music from another
/// app goes on under it at its own volume. System Sound Services would be shorter, but Apple says those play on the phone's
/// own speaker whatever is connected, and someone training with AirPods in should not have it heard by the whole gym.
enum FinishSound {
    /// The audio session answers from another process and can take a while: never on the main thread, where the card is
    /// rising. One queue, so a play waits for its `prepare`.
    private static let queue = DispatchQueue(label: "dossier.finish-sound", qos: .userInitiated)
    /// The one last asked for. Used on `queue` only.
    nonisolated(unsafe) private static var player: AVAudioPlayer?
    nonisolated(unsafe) private static var loaded = FinishChoice.silent

    /// Reads the file ahead, so the sound is on time with the check.
    static func prepare(_ sound: FinishChoice) {
        queue.async { _ = ready(sound) }
    }

    /// Plays it, unless the app has left the screen meanwhile. One still playing stops.
    @MainActor static func play(_ sound: FinishChoice) {
        guard UIApplication.shared.applicationState == .active else { return }
        queue.async {
            player?.stop()
            guard let next = ready(sound) else { return }
            next.currentTime = 0
            next.play()
        }
    }

    /// The player, or nil when there is none to play or it can't be played as it should. The category is set each time: the
    /// rest's voice leaves its own behind, which silent mode doesn't silence. Never `prepareToPlay` before that: with iOS's
    /// own category it stops the music.
    private static func ready(_ sound: FinishChoice) -> AVAudioPlayer? {
        guard sound != .silent else { return nil }
        do { try AVAudioSession.sharedInstance().setCategory(.ambient) } catch { return nil }
        if player == nil || loaded != sound {
            loaded = sound
            player = Bundle.main.url(forResource: sound.rawValue, withExtension: "wav").flatMap { try? AVAudioPlayer(contentsOf: $0) }
        }
        return player
    }
}
