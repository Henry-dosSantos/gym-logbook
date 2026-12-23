import QuartzCore
import UIKit
/// Temporary: how evenly frames come and how busy the main thread is while a card opens.
final class Probe: NSObject {
    static var now: Probe?
    static var counts: [String: Int] = [:]
    private var times: [Double] = [], busy: [Double] = [], from = CACurrentMediaTime(), woke = CACurrentMediaTime()
    private var link: CADisplayLink!, watch: CFRunLoopObserver!
    static func hit(_ name: String) -> Int { counts[name, default: 0] += 1; return 0 }
    private static let notes: FileHandle? = {
        let file = URL.documentsDirectory.appending(path: "notes.txt")
        FileManager.default.createFile(atPath: file.path, contents: nil)
        return try? FileHandle(forWritingTo: file)
    }()
    static func note(_ text: String) {
        notes?.write(Data(String(format: "%.3f ", Date().timeIntervalSince1970).utf8 + Data((text + "\n").utf8)))
    }
    static func start(_ what: String) {
        guard now == nil else { return }
        let probe = Probe(); now = probe; counts = [:]
        probe.link = CADisplayLink(target: probe, selector: #selector(tick)); probe.link.add(to: .main, forMode: .common)
        probe.watch = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity([.afterWaiting, .beforeWaiting]).rawValue, true, 9_999_999) { _, a in
            let t = CACurrentMediaTime()
            if a == .afterWaiting { probe.woke = t } else { probe.busy.append(t - probe.woke) }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), probe.watch, .commonModes)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            probe.link.invalidate(); CFRunLoopRemoveObserver(CFRunLoopGetMain(), probe.watch, .commonModes)
            let gaps = zip(probe.times.dropFirst(), probe.times).map { ($0 - $1) * 1000 }
            let line = String(format: "%@ frames %d longest gap %.0f ms over 25ms %d | main busy %.0f ms, longest %.0f ms | ", what, probe.times.count, gaps.max() ?? 0, gaps.filter { $0 > 25 }.count, probe.busy.reduce(0, +) * 1000, (probe.busy.max() ?? 0) * 1000) + counts.sorted { $0.key < $1.key }.map { "\($0.key) drawn \($0.value)" }.joined(separator: ", ") + "\n"
            let file = URL.documentsDirectory.appending(path: "probe.txt")
            let old = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
            try? (old + line).write(to: file, atomically: true, encoding: .utf8)
            now = nil
        }
    }
    @objc private func tick() { times.append(CACurrentMediaTime()) }
}
