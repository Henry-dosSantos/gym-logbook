import CoreText
import DossierCore
import SwiftUI
import UIKit

/// One point space for the ink, contact masks and joint animation. Scaling the
/// parent on a fold keeps all three registered, even between display frames.
struct RestIllustration: UIViewRepresentable {
    let motion: RestMotion
    let day: DayDate
    let active: Bool
    var titleOnly = false
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.scenePhase) private var phase
    @Environment(\.colorScheme) private var scheme

    func makeUIView(context: Context) -> RestCanvas { RestCanvas() }
    func updateUIView(_ view: RestCanvas, context: Context) {
        view.configure(motion, day: day, titleOnly: titleOnly, ink: scheme == .dark ? .white : .black,
                       active: active && phase == .active, reduced: reduced)
    }
    static func dismantleUIView(_ view: RestCanvas, coordinator: ()) { view.stop() }
}

private enum RestInk {
    /// Scan across the width of each weight-bearing pad once. A counter
    /// or a space cannot count as support. Coordinates are in the same
    /// y-down space as the layer that actually draws the type.
    static func fitted(_ motion: RestMotion, to path: CGPath?) -> RestMotion {
        guard let path else { return motion }
        var fitted = motion
        func surface(_ x: Double, near y: Double) -> Double {
            for step in -36...20 {
                let height = y + Double(step) / 2
                for dx in [0.0, -2, 2, -4, 4] {
                    if path.contains(CGPoint(x: x + dx, y: height)) { return height }
                }
            }
            return y
        }
        for station in motion.stations where station >= 0 {
            let x = Double(motion.left ? 360 - station : station)
            fitted.stationHeights[station] = surface(x, near: motion.top)
        }
        for (i, target) in motion.landing.enumerated() {
            let x = motion.screen(.init(target, 0)).x
            fitted.touchdown[i] = surface(x, near: motion.floor)
        }
        return fitted
    }

    /// Use the actual glyph paths, including counters. Place the rows on their
    /// measured cap lines. Don't use font leading or the Text view's frame.
    static func path(_ style: RestStyle) -> CGPath {
        let result = CGMutablePath()
        let font = UIFont.systemFont(ofSize: 1000, weight: .heavy) as CTFont
        func row(_ text: String, _ starts: [CGFloat], _ x: CGFloat, _ y: CGFloat, _ size: CGFloat) {
            for (code, start) in zip(text.utf16, starts) {
                var code = code
                var glyph = CGGlyph()
                guard CTFontGetGlyphsForCharacters(font, &code, &glyph, 1),
                      let outline = CTFontCreatePathForGlyph(font, glyph, nil) else { continue }
                let k = size / 1000
                let cap = CTFontGetCapHeight(font)
                let sy = 705 * k / cap
                result.addPath(outline, transform: CGAffineTransform(a: k, b: 0, c: 0, d: -sy,
                               tx: x + k * start, ty: y + 705 * k))
            }
        }
        switch style {
        case .steps:
            row("REST", [0,662,1246,1878], 0,126,100)
            row("DAY", [0,677,1296], 130,285,114)
        case .lettering:
            row("Rest day", [0,662,1230,1760,2130,2350,2950,3520], 0,150.82,360 / 4.103)
        case .week:
            row("Rest", [0,662,1230,1760], 0,0,144)
            row("day", [0,600,1170], 0,112,144)
        }
        return result
    }
}

final class RestCanvas: UIView {
    private let board = CALayer()
    private let letters = CAShapeLayer()
    private let dog = CALayer()
    private var rig: RestMotion?
    private var date: DayDate?
    private var still = false
    private var started = false
    private var preparation: Task<Void, Never>?
    private var week = false
    private weak var cue: CATextLayer?

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let k = bounds.width / 360
        // Include the rotated head at the crest of each leap.
        let headroom: CGFloat = rig?.steps == true ? 37 : rig?.left == true ? 10 : 0
        board.position = CGPoint(x: 0, y: week ? bounds.height : headroom * k)
        board.setAffineTransform(CGAffineTransform(scaleX: k, y: k))
        CATransaction.commit()
    }

    func configure(_ motion: RestMotion, day: DayDate, titleOnly: Bool, ink: UIColor, active: Bool, reduced: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        if board.superlayer == nil {
            isUserInteractionEnabled = false
            layer.addSublayer(board)
            letters.anchorPoint = .zero
            letters.bounds.size = CGSize(width: 360, height: 375)
            board.addSublayer(letters)
            board.addSublayer(dog)
        }
        let reset = rig != motion || date != day || still != reduced
        if reset {
            stop()
            week = motion.style == .week && !titleOnly
            rig = motion
            date = day
            still = reduced
            letters.path = week ? nil : RestInk.path(motion.style)
            setNeedsLayout()
        }
        letters.fillColor = ink.cgColor
        guard !titleOnly else { return }
        cue?.foregroundColor = ink.cgColor
        guard active else {
            if dog.speed != 0 {
                let now = dog.convertTime(CACurrentMediaTime(), from: nil)
                dog.speed = 0
                dog.timeOffset = now
            }
            return
        }
        if dog.speed == 0 {
            let paused = dog.timeOffset
            dog.speed = 1
            dog.timeOffset = 0
            dog.beginTime = 0
            dog.beginTime = dog.convertTime(CACurrentMediaTime(), from: nil) - paused
        }
        guard !started else { return }
        started = true
        let motion = RestInk.fitted(motion, to: letters.path)
        let enter = RestDayRotation.enter(on: day, reduced: reduced)
        if !enter {
            install([motion.frame(at: RestMotion.duration)], motion)
            return
        }
        preparation = Task { [weak self] in
            let frames = await Task.detached(priority: .userInitiated) {
                (0...Int(RestMotion.duration * 120)).map { motion.frame(at: Double($0) / 120) }
            }.value
            guard let self, !Task.isCancelled else { return }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            self.install(frames, motion)
            CATransaction.commit()
        }
    }

    func stop() {
        preparation?.cancel()
        preparation = nil
        dog.sublayers = nil
        dog.speed = 1
        dog.timeOffset = 0
        dog.beginTime = 0
        started = false
    }

    // Anchors in the cropped assets, measured in source pixels at each socket.
    private static let anchors: [String: [CGFloat]] = [
        "Tail": [94, 93],
        "Coat": [50, 64],
        "Thigh": [45, 42],
        "Shin": [56, 28],
        "Hock": [18, 18],
        "Hind": [21, 24],
        "Arm": [72, 25],
        "Wrist": [50, 29],
        "Paw": [16, 16],
        "Head": [32, 66],
        "Ear": [33, 18],
        "StepRibs": [430, 274],
        "StepFold": [232, 116],
        "StepTrain": [123, 42],
        "StepDrape": [143, 47],
        "StepFace": [93, 93],
        "StepFlop": [88, 42],
        "StepNose": [34, 27],
        "CurlRibs": [517, 315],
        "CurlFold": [234, 113],
        "CurlTrain": [135, 51],
        "CurlDrape": [148, 53],
        "CurlFace": [91, 95],
        "CurlFlop": [103, 31],
        "CurlNose": [35, 32],
    ]

    private typealias Piece = RestMotion.Piece

    private func matrix(_ piece: Piece) -> CATransform3D {
        let t = CGAffineTransform(translationX: piece.p.x, y: piece.p.y)
            .rotated(by: piece.angle).scaledBy(x: piece.sx, y: piece.sy)
        return CATransform3DMakeAffineTransform(t)
    }

    /// Tracks can begin or end at a drawing change. Outside the track the
    /// layer has zero area. There is no interpolation between drawings.
    private func install(_ frames: [[Piece]], _ motion: RestMotion) {
        let count = frames.count - 1
        let start = dog.convertTime(CACurrentMediaTime(), from: nil) + 0.08
        let asleep = start + Double(count) / 120
        let flat = CATransform3DMakeScale(0, 0, 1)
        var tracks = [String: [Piece]]()
        var first = [String: Int]()
        for (i, frame) in frames.enumerated() {
            for part in frame {
                if first[part.layer] == nil { first[part.layer] = i }
                tracks[part.layer, default: []].append(part)
            }
        }
        contacts(motion, at: asleep, entered: count > 0)
        // Back to front, including both sides of each drawing change.
        let order = ["0Thigh","0Shin","0Hock","0Hind","2Arm","2Wrist","2Paw","Tail","Coat","Ribs",
                     "1Thigh","1Shin","1Hock","1Hind","Fold","Train","3Arm","3Wrist","3Paw","Drape",
                     "Head","Ear","Face","Flop","Nose"]
        for key in order {
            guard let track = tracks[key], let offset = first[key], let part = track.last,
                  let anchor = Self.anchors[part.image], let image = UIImage(named: "Rest" + part.image)?.cgImage else { continue }
            let layer = CALayer()
            layer.contents = image
            layer.bounds.size = CGSize(width: CGFloat(image.width), height: CGFloat(image.height))
            layer.anchorPoint = CGPoint(x: anchor[0] / CGFloat(image.width), y: anchor[1] / CGFloat(image.height))
            layer.minificationFilter = .trilinear
            let stays = offset + track.count == frames.count
            layer.transform = stays ? matrix(part) : flat
            dog.addSublayer(layer)
            if count > 0 {
                let animation = CAKeyframeAnimation(keyPath: "transform")
                var values = track.map { NSValue(caTransform3D: matrix($0)) }
                if offset > 0 { values.insert(NSValue(caTransform3D: flat), at: 0) }
                values.append(NSValue(caTransform3D: layer.transform))
                animation.values = values
                animation.calculationMode = .discrete
                animation.duration = Double(values.count - 1) / 120
                animation.beginTime = start + Double(max(0,offset - 1)) / 120
                animation.fillMode = .backwards
                animation.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
                layer.add(animation, forKey: "entry")
            }
            guard !still, stays else { continue }
            switch key {
            case "Ribs": idle(layer, part, motion, at: asleep, seconds: 4.2)
            case "Flop": idle(layer, part, motion, at: asleep, seconds: .random(in: 13...21))
            case "Train": idle(layer, part, motion, at: asleep, seconds: .random(in: 19...29))
            case "Nose": idle(layer, part, motion, at: asleep, seconds: .random(in: 9...15))
            default: break
            }
        }
        if !still { exhale(motion, at: asleep) }
    }

    private func idle(_ layer: CALayer, _ part: Piece, _ motion: RestMotion, at time: Double, seconds: Double) {
        let ribs = part.layer == "Ribs"
        let animation = CAKeyframeAnimation(keyPath: "transform")
        let phases: [Double] = ribs ? [0,1,0] : [0,0,1,-0.28,0]
        animation.values = phases.map { v -> NSValue in
            let pose = motion.frame(at: RestMotion.duration, breath: v, tail: v, ear: v, nose: v)
            return NSValue(caTransform3D: matrix(pose.first { $0.layer == part.layer } ?? part))
        }
        let times = ribs ? [0,0.42,1] : [0,1-0.48/seconds,1-0.32/seconds,1-0.16/seconds,1]
        animation.keyTimes = times.map { NSNumber(value: $0) }
        animation.timingFunctions = Array(repeating: CAMediaTimingFunction(name: .easeInEaseOut), count: times.count - 1)
        animation.duration = seconds
        animation.beginTime = time
        animation.repeatCount = .infinity
        layer.add(animation, forKey: "rest")
    }

    private func exhale(_ motion: RestMotion, at time: Double) {
        let z = CATextLayer()
        cue = z
        z.contentsScale = 3
        z.string = "Z"
        z.font = UIFont.systemFont(ofSize: 15, weight: .semibold)
        z.fontSize = 15
        z.foregroundColor = letters.fillColor
        z.alignmentMode = .center
        z.bounds.size = CGSize(width: 18, height: 21)
        z.transform = CATransform3DMakeScale(0,0,1)
        dog.addSublayer(z)
        let animation = CAKeyframeAnimation(keyPath: "transform")
        animation.values = [0.0,0.22,0.75,1].map { u -> NSValue in
            let x = (motion.left ? 34.0 : 330) + 6 * sin(u * 4)
            let y = motion.floor - (motion.left ? 78 : 60) - 40 * u
            let size = min(1, min(u,1-u) * 5)
            let transform = CGAffineTransform(translationX: x, y: y).scaledBy(x: size, y: size)
            return NSValue(caTransform3D: CATransform3DMakeAffineTransform(transform))
        }
        animation.keyTimes = [0,0.22,0.75,1]
        let cycle = CAAnimationGroup()
        animation.duration = 2.25
        cycle.animations = [animation]
        cycle.duration = 8.4
        cycle.beginTime = time + 1.8
        cycle.repeatCount = .infinity
        z.add(cycle, forKey: "exhale")
    }

    private func contacts(_ motion: RestMotion, at time: Double, entered: Bool) {
        let mask = CAShapeLayer()
        if week {
            let path = CGMutablePath()
            let gap = motion.tileGap
            let width = (360 - 6 * gap) / 7
            for i in 0..<7 {
                let rect = CGRect(x: Double(i) * (width + gap), y: 0, width: width, height: 68)
                path.addRoundedRect(in: rect, cornerWidth: 4.5 * gap, cornerHeight: 4.5 * gap)
            }
            mask.path = path
        } else { mask.path = letters.path }
        let shade = CAShapeLayer()
        let box = CGRect(x: 0, y: motion.floor - 20, width: 360, height: 34)
        shade.bounds = box
        shade.position = CGPoint(x: box.midX, y: box.midY)
        mask.bounds = box
        mask.position = shade.position
        let path = CGMutablePath()
        let contacts: [(Double,Double,Double)]
        switch motion.style {
        case .steps: contacts = [(133,285,48),(234,285,24),(331,285,14)]
        case .lettering: contacts = [(6,151,34),(69,166,100)]
        case .week: contacts = [(motion.origin + 8,0,360 - motion.origin - 16)]
        }
        for (x,y,w) in contacts {
            path.addEllipse(in: CGRect(x: x, y: y - 1, width: w, height: 3.1))
        }
        shade.path = path
        shade.fillColor = UIColor(white: 0.46, alpha: 1).cgColor
        shade.mask = mask
        dog.addSublayer(shade)
        if entered {
            let press = CABasicAnimation(keyPath: "transform.scale.y")
            press.fromValue = 0
            press.toValue = 1
            press.beginTime = time - 0.45
            press.duration = 0.22
            press.fillMode = .backwards
            shade.add(press, forKey: "pressure")
        }
    }
}
