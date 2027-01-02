// Temporary test code, put into the app by cut.py on a GitHub Mac. Never in a build.
import DossierCore
import QuartzCore
import SwiftUI
import UIKit

@_silgen_name("probeTouch") private func probeTouch(_ phase: Int32, _ x: Double, _ y: Double)

@MainActor final class Probe: NSObject {
    static let shared = Probe()
    static var week = CGRect.zero, month = CGRect.zero
    private var on = false, began = 0.0, ticks: [Double] = [], busy: [(Double, Double)] = [], values: [String: [(Double, Double)]] = [:]
    private var woke = 0.0, waiting: [CheckedContinuation<Void, Never>] = []
    private var link: CADisplayLink?
    private var window: UIWindow? { UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.windows.first { $0.isKeyWindow } ?? ($0 as? UIWindowScene)?.windows.first }.first }
    static func note(_ name: String, _ value: Double) { if shared.on { shared.values[name, default: []].append((CACurrentMediaTime(), value)) } }
    static func time<T>(_ name: String, _ work: () -> T) -> T {
        let t = CACurrentMediaTime(); defer { if shared.on { shared.values["ms " + name, default: []].append((t, (CACurrentMediaTime() - t) * 1000)) } }
        return work()
    }
    func start() {
        guard ProcessInfo.processInfo.environment["PROBE"] != nil, link == nil else { return }
        setvbuf(stdout, nil, _IOLBF, 0)
        let link = CADisplayLink(target: self, selector: #selector(tick)); link.add(to: .main, forMode: .common); self.link = link
        let a = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.afterWaiting.rawValue, true, -10_000_000) { _, _ in MainActor.assumeIsolated { self.woke = CACurrentMediaTime() } }
        let b = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.beforeWaiting.rawValue, true, 10_000_000) { _, _ in MainActor.assumeIsolated {
            let now = CACurrentMediaTime(); if self.on, now - self.woke > 0.004 { self.busy.append((self.woke, now)) } } }
        CFRunLoopAddObserver(CFRunLoopGetMain(), a, .commonModes); CFRunLoopAddObserver(CFRunLoopGetMain(), b, .commonModes)
        Task { await run(); exit(0) }
    }
    @objc private func tick() {
        if on { ticks.append(CACurrentMediaTime()); sample() }
        let go = waiting; waiting = []; go.forEach { $0.resume() }
    }
    /// Where Apple's own scroll view has the week.
    private weak var pager: UIScrollView?
    private func sample() { if let pager { values["pager", default: []].append((CACurrentMediaTime(), Double(pager.contentOffset.x / max(1, pager.bounds.width)))) } }
    private func next() async { await withCheckedContinuation { waiting.append($0) } }
    private func wait(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }
    private func record(_ name: String, tail: Double = 0.7, _ work: () async -> Void) async {
        ticks = []; busy = []; values = [:]; began = CACurrentMediaTime(); on = true
        await work(); await wait(tail); on = false
        let gaps = zip(ticks.dropFirst(), ticks).map { $0 - $1 }
        let late = gaps.filter { $0 > 0.025 }
        print("RESULT \(name): frames \(ticks.count), late \(late.count), longest gap \(ms(gaps.max() ?? 0)), lost \(ms(late.reduce(0) { $0 + $1 - 1.0 / 60 })), busy over 12 ms: "
            + busy.filter { $0.1 - $0.0 > 0.012 }.map { "\(ms($0.0 - began))+\(ms($0.1 - $0.0))" }.joined(separator: " "))
        for (key, list) in values.sorted(by: { $0.key < $1.key }) {
            print("  \(key): " + list.map { "\(ms($0.0 - began)):\(String(format: key.hasPrefix("ms") ? "%.1f" : "%.3f", $0.1))" }.joined(separator: " ").prefix(2600))
        }
    }
    private func ms(_ s: Double) -> Int { Int((s * 1000).rounded()) }
    private func shot(_ name: String) {
        guard let window else { return print("no window") }
        let f = UIGraphicsImageRendererFormat(); f.scale = 1
        let image = UIGraphicsImageRenderer(bounds: window.bounds, format: f).image { _ in window.drawHierarchy(in: window.bounds, afterScreenUpdates: false) }
        print("SHOT \(name) \(image.jpegData(compressionQuality: 0.5)!.base64EncodedString())")
    }
    private func tap(_ p: CGPoint) async { probeTouch(0, p.x, p.y); await next(); await next(); await next(); probeTouch(2, p.x, p.y) }
    private func drag(_ a: CGPoint, _ b: CGPoint, _ seconds: Double) async {
        probeTouch(0, a.x, a.y); let t = CACurrentMediaTime()
        while true {
            await next(); let part = min(1, (CACurrentMediaTime() - t) / seconds)
            probeTouch(1, a.x + (b.x - a.x) * part, a.y + (b.y - a.y) * part)
            if part >= 1 { break }
        }
        probeTouch(2, b.x, b.y)
    }
    private func scrolls(_ v: UIView) -> [UIScrollView] { (v as? UIScrollView).map { [$0] } ?? [] + v.subviews.flatMap(scrolls) }
    private func allScrolls(_ v: UIView) -> [UIScrollView] { (v is UIScrollView ? [v as! UIScrollView] : []) + v.subviews.flatMap(allScrolls) }

    private func run() async {
        await wait(3)
        if let scene = window?.windowScene {
            scene.sizeRestrictions?.minimumSize = CGSize(width: 393, height: 820); scene.sizeRestrictions?.maximumSize = CGSize(width: 393, height: 820)
        }
        window?.traitOverrides.horizontalSizeClass = .compact
        await wait(8)
        print("INFO window \(window?.bounds ?? .zero) scale \(window?.screen.scale ?? 0) hz \(window?.screen.maximumFramesPerSecond ?? 0) week \(Self.week) log \(AppModel.shared.history.count)")
        shot("today")
        let w = Self.week
        func day(_ i: Int) -> CGPoint { CGPoint(x: w.minX + w.width * (Double(i) + 0.5) / 7, y: w.midY) }
        await record("nothing", tail: 1) {}
        await record("weekday open") { await tap(day(1)) }
        shot("weekday")
        for i in [2, 3, 4, 5, 6, 0] { await record("weekday \(i)") { await tap(day(i)) } }
        await record("weekdays quickly") { for i in [1, 2, 3, 4, 5, 6] { await tap(day(i)); await wait(0.1) } }
        shot("weekdays")
        await record("weekday close") { await tap(day(6)) }
        await wait(1.5)
        if let root = window { pager = allScrolls(root).first { $0.convert($0.bounds, to: nil).insetBy(dx: -40, dy: -40).contains(w) && $0.bounds.height < 200 } }
        print("INFO pager \(pager.map { "\($0.frame) \($0.contentSize)" } ?? "none")")
        let right = CGPoint(x: w.maxX - 60, y: w.midY), left = CGPoint(x: w.minX + 90, y: w.midY)
        await record("one swipe", tail: 1) { await drag(right, left, 0.12) }
        shot("next week"); await wait(1)
        await record("four quick swipes", tail: 1) { for _ in 0..<4 { await drag(right, left, 0.1); await wait(0.07) } }
        shot("five weeks on"); await wait(1)
        await record("quick back and forth", tail: 1) { for i in 0..<6 { i % 2 == 0 ? await drag(left, right, 0.1) : await drag(right, left, 0.1); await wait(0.07) } }
        await wait(1)
        await record("slow drag", tail: 1) { await drag(right, left, 0.8) }
        pager = nil
        AppRoute.shared.tab = .history
        await wait(3)
        shot("history")
        let m = Self.month; print("INFO month \(m)")
        func cell(_ i: Int) -> CGPoint { CGPoint(x: m.minX + m.width * (Double(i % 7) + 0.5) / 7, y: m.minY + 44 * (Double(i / 7) + 0.5)) }
        // Back to a month full of workouts.
        await tap(CGPoint(x: m.minX + 22, y: m.minY - 42)); await wait(1.5)
        shot("december")
        for (n, way) in [[8, 9, 10, 11], [11, 18, 17, 16], [16, 15, 22, 23], [23, 24, 25, 18], [18, 11, 10, 9]].enumerated() {
            await record("finger over the month \(n)", tail: 0.8) {
                probeTouch(0, cell(way[0]).x, cell(way[0]).y); await wait(0.35)
                for (a, b) in zip(way, way.dropFirst()) {
                    for k in 1...7 { await next(); let p = Double(k) / 7; probeTouch(1, cell(a).x + (cell(b).x - cell(a).x) * p, cell(a).y + (cell(b).y - cell(a).y) * p) }
                }
                Self.note("lift", 1); probeTouch(2, cell(way[3]).x, cell(way[3]).y)
            }
            await wait(0.5)
        }
        shot("slid")
        for i in [15, 16, 17, 18] { await record("day tapped \(i)", tail: 0.8) { await tap(cell(i)) } }
    }
}
