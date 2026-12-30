import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass
import os

// On an iPhone with a 120 Hz screen SwiftUI's own animations ran at 60: opening Filters took 3 to 5 ms a frame and still
// showed a new one only every 16.7 ms, while the same page moved at up to 120 under a finger (recorded on an iPhone 16
// Pro, builds 35 and 36). The system picks the rate, and nothing in SwiftUI can ask for another. So the app asks, from
// the moment a finger comes down until what it set off has come to rest, and at no other time: it costs battery.
//
// The screen's rate is half of it. SwiftUI draws its own animations at a rate of its own, lower as a movement slows down,
// however fast the screen goes: cards still missed a step by half a frame there with the screen asked for 120 (recorded December 26, 2026).
// `KeepsFullRate` asks SwiftUI, in every hosted page, for as long.
// Low Power Mode, Limit Frame Rate and a hot phone still hold it at 60.

/// Watches every touch in a window. It never takes one: taps, holds and scrolls go on as without it.
@MainActor final class FullRate: UIGestureRecognizer, UIGestureRecognizerDelegate {
    /// The longest movement a tap sets off, with what the tap itself takes.
    private static let rest: TimeInterval = 1

    /// When a finger last came down or was lifted, in system uptime.
    private(set) static var lastTouch: TimeInterval = 0

    /// Seen in Instruments beside the frames: whether a movement at 60 was still asked for at 120, or had been given up.
    private static let marks = OSSignposter(subsystem: "DossierTap", category: .pointsOfInterest)

    private var link: UIUpdateLink?
    /// Frames in a row that came late, and when the last one came.
    private var late = 0
    private var last: TimeInterval = 0
    private var off: DispatchWorkItem?

    static func install(in window: UIWindow) {
        guard window.gestureRecognizers?.contains(where: { $0 is FullRate }) != true else { return }
        let watcher = FullRate(target: nil, action: nil)
        watcher.cancelsTouchesInView = false
        watcher.delaysTouchesBegan = false
        watcher.delaysTouchesEnded = false
        watcher.delegate = watcher
        window.addGestureRecognizer(watcher)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        Self.lastTouch = ProcessInfo.processInfo.systemUptime
        off?.cancel()
        off = nil
        if link == nil, let scene = view?.window?.windowScene ?? (view as? UIWindow)?.windowScene {
            let link = UIUpdateLink(windowScene: scene) { [weak self] _, info in self?.count(info.modelTime) }
            link.requiresContinuousUpdates = true
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
            self.link = link
        }
        link?.isEnabled = true
        late = 0
        last = 0
        FullRatePace.shared.set(true)
        Self.marks.emitEvent("120 asked for")
    }

    /// Where 120 can't be had (Low Power Mode, a hot phone, a page with too much to draw), an even 60 looks better than
    /// some frames early and some late: SwiftUI has its own way again until the next touch.
    private func count(_ time: TimeInterval) {
        defer { last = time }
        guard last > 0 else { return }
        FrameNotes.step(time - last, at: time)
        late = time - last > 0.0145 ? late + 1 : 0
        if late == 4 {
            FullRatePace.shared.set(false)
            Self.marks.emitEvent("120 given up: 4 late frames")
            FrameNotes.gaveUp(at: time)
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) { lifted(event) }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { lifted(event) }

    private func lifted(_ event: UIEvent) {
        let down = event.touches(for: self)?.contains { $0.phase != .ended && $0.phase != .cancelled } ?? false
        if !down { state = .failed }
    }

    override func reset() {
        super.reset()
        Self.lastTouch = ProcessInfo.processInfo.systemUptime
        off?.cancel()
        let off = DispatchWorkItem { [weak self] in
            self?.link?.isEnabled = false
            FullRatePace.shared.set(false)
            Self.marks.emitEvent("120 over")
        }
        self.off = off
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.rest, execute: off)
    }

    override func canPrevent(_ other: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by other: UIGestureRecognizer) -> Bool { false }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
}

/// How evenly the screen went on after Log set and Undo, for a shake report: Instruments can't open a TestFlight copy.
/// These are the screen's own steps, not SwiftUI's drawing. Kept in memory only, the last ten.
@MainActor enum FrameNotes {
    private struct Note {
        let name: String
        let when = Date()
        let start = CACurrentMediaTime()
        var full = 0, half = 0, slower = 0
        var longest: TimeInterval = 0
        /// Seconds after the tap when `FullRate` stopped asking SwiftUI for 120.
        var gaveUp: TimeInterval?
    }

    /// The movement a tap sets off, with what the tap itself takes.
    private static let length: TimeInterval = 1
    private static var notes: [Note] = []

    static func begin(_ name: String) {
        notes = notes.suffix(9) + [Note(name: name)]
    }

    fileprivate static func step(_ time: TimeInterval, at now: TimeInterval) {
        guard let i = notes.indices.last, now > notes[i].start, now - notes[i].start < length else { return }
        switch time {
        case ..<0.0125: notes[i].full += 1
        case ..<0.0205: notes[i].half += 1
        default: notes[i].slower += 1
        }
        notes[i].longest = max(notes[i].longest, time)
    }

    fileprivate static func gaveUp(at now: TimeInterval) {
        guard let i = notes.indices.last, now > notes[i].start, now - notes[i].start < length else { return }
        notes[i].gaveUp = now - notes[i].start
    }

    /// Nil before the first Log set or Undo.
    static var report: String? {
        guard !notes.isEmpty else { return nil }
        let heat = switch ProcessInfo.processInfo.thermalState {
        case .nominal: "cool"
        case .fair: "warm"
        case .serious: "hot"
        case .critical: "very hot"
        @unknown default: "unknown"
        }
        let power = ProcessInfo.processInfo.isLowPowerModeEnabled ? "on" : "off"
        let lines = notes.map { note in
            let time = note.when.formatted(date: .omitted, time: .standard)
            let left = note.gaveUp.map { ", 120 given up after \(Int($0 * 1000)) ms" } ?? ""
            return "\(note.name) \(time): \(note.full) steps at 120, \(note.half) at 60, \(note.slower) slower, longest \(Int(note.longest * 1000)) ms\(left)"
        }
        return (["Frames, 1 second after each tap (Low Power Mode \(power), phone \(heat)):"] + lines).joined(separator: "\n")
    }
}

/// Whether SwiftUI is asked for every frame now.
@MainActor @Observable final class FullRatePace {
    static let shared = FullRatePace()
    private(set) var on = false

    fileprivate func set(_ now: Bool) {
        guard on != now else { return }
        withTransaction(Transaction(animation: nil)) { on = now }
    }
}

/// Behind everything in a page, once for each `UIHostingController` and each card. A `TimelineView` is the one thing
/// SwiftUI lets an app ask for a rate with, and what else moves in the same page is drawn along with it. It shows nothing
/// and stands still when nobody touches the screen.
struct KeepsFullRate: View {
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 120, paused: !FullRatePace.shared.on)) { _ in
            Color.clear
        }
        .frame(width: 1, height: 1)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
