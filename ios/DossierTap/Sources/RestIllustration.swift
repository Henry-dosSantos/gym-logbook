import CoreText
import SwiftUI
import UIKit

/// The pet asleep on the title or on the week. Letters, shadow and pet share one set of coordinates, so they stay
/// together at every size.
struct RestIllustration: UIViewRepresentable {
    enum Part { case whole, title, pet }

    let scene: RestScene
    let active: Bool
    var part = Part.whole
    /// Where Saturday stands in the week, and the gap between two tiles in points.
    var saturday = 6
    var gap = 4.0
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.scenePhase) private var phase
    @Environment(\.colorScheme) private var scheme

    func makeUIView(context: Context) -> RestCanvas { RestCanvas() }
    func updateUIView(_ view: RestCanvas, context: Context) {
        view.show(.init(scene: scene, part: part, saturday: saturday, gap: gap, still: reduced),
                  ink: scheme == .dark ? .white : .black, active: active && phase == .active)
    }
    static func dismantleUIView(_ view: RestCanvas, coordinator: ()) { view.clear() }
}

private enum RestInk {
    /// The letters' own outlines, holes included, standing on their measured cap lines. No line spacing comes into it.
    static func letters(_ scene: RestScene) -> CGPath {
        let result = CGMutablePath()
        let font = UIFont.systemFont(ofSize: 1000, weight: .heavy) as CTFont
        func row(_ text: String, _ starts: [CGFloat], _ x: CGFloat, _ y: CGFloat, _ size: CGFloat) {
            for (code, start) in zip(text.utf16, starts) {
                var code = code
                var glyph = CGGlyph()
                guard CTFontGetGlyphsForCharacters(font, &code, &glyph, 1),
                      let outline = CTFontCreatePathForGlyph(font, glyph, nil) else { continue }
                let k = size / 1000
                let sy = 705 * k / CTFontGetCapHeight(font)
                result.addPath(outline, transform: CGAffineTransform(a: k, b: 0, c: 0, d: -sy,
                               tx: x + k * start, ty: y + 705 * k))
            }
        }
        switch scene.style {
        case .steps:
            row("REST", [0,662,1246,1878], 0, 0, 100)
            let day = RestScene.dayRow
            row("DAY", [0,677,1296], day.x, scene.ledge, day.size)
        case .lettering:
            // The dog lies on the small letters; the capital its chin lies on is 15.18 taller.
            row("Rest day", [0,662,1230,1760,2130,2350,2950,3520], 0, scene.ledge - 15.18, 360 / 4.103)
        case .week:
            row("Rest", [0,662,1230,1760], 0, 0, 144)
            row("day", [0,600,1170], 0, 112, 144)
        }
        return result
    }

    static func tiles(gap: CGFloat, radius: CGFloat) -> CGPath {
        let path = CGMutablePath()
        let width = (360 - 6 * gap) / 7
        for i in 0..<7 {
            path.addRoundedRect(in: CGRect(x: CGFloat(i) * (width + gap), y: 0, width: width, height: 68),
                                cornerWidth: radius, cornerHeight: radius)
        }
        return path
    }
}

final class RestCanvas: UIView {
    struct Look: Equatable {
        let scene: RestScene
        let part: RestIllustration.Part
        let saturday: Int
        let gap: Double
        let still: Bool
    }

    private let board = CALayer()
    private let letters = CAShapeLayer()
    private let pet = CALayer()
    private let shade = CALayer()
    private let edge = CAShapeLayer()
    private weak var cue: CATextLayer?
    private var look: Look?
    private var drawn: CGFloat = 0

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let k = bounds.width / 360
        board.position = CGPoint(x: 0, y: look?.part == .pet ? bounds.height : 0)
        board.setAffineTransform(CGAffineTransform(scaleX: k, y: k))
        shade.rasterizationScale = max(1, k) * traitCollection.displayScale
        if look?.part == .pet, k > 0, k != drawn { place(k) }
        CATransaction.commit()
    }

    func show(_ new: Look, ink: UIColor, active: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        if board.superlayer == nil {
            isUserInteractionEnabled = false
            for layer in [board, letters, pet, shade] { layer.anchorPoint = .zero }
            layer.addSublayer(board)
            board.addSublayer(letters)
            board.addSublayer(pet)
        }
        if look != new {
            clear()
            look = new
            letters.path = new.part == .pet ? nil : RestInk.letters(new.scene)
            if new.part != .title { draw(new) }
            setNeedsLayout()
        }
        letters.fillColor = ink.cgColor
        cue?.foregroundColor = ink.cgColor
        run(active)
    }

    func clear() {
        pet.sublayers = nil
        shade.sublayers = nil
        pet.speed = 1
        pet.timeOffset = 0
        pet.beginTime = 0
        look = nil
        drawn = 0
    }

    /// Holds a breath where it is while the page is out of sight, and goes on from there.
    private func run(_ active: Bool) {
        if active, pet.speed == 0 {
            let paused = pet.timeOffset
            pet.speed = 1
            pet.timeOffset = 0
            pet.beginTime = 0
            pet.beginTime = pet.convertTime(CACurrentMediaTime(), from: nil) - paused
        } else if !active, pet.speed != 0 {
            let now = pet.convertTime(CACurrentMediaTime(), from: nil)
            pet.speed = 0
            pet.timeOffset = now
        }
    }

    private func draw(_ look: Look) {
        let scene = look.scene
        func add(_ image: CGImage?, _ box: RestScene.Box, to parent: CALayer) -> CALayer {
            let layer = CALayer()
            layer.contents = image
            layer.minificationFilter = .trilinear
            if scene.mirrored { layer.setAffineTransform(CGAffineTransform(scaleX: -1, y: 1)) }
            // It hangs from its lower edge, so a breath only ever lifts what is above.
            layer.anchorPoint = CGPoint(x: 0.5, y: 1)
            layer.bounds.size = CGSize(width: box.width, height: box.height)
            layer.position = CGPoint(x: box.x + box.width / 2, y: scene.ledge + box.y + box.height)
            parent.addSublayer(layer)
            return layer
        }
        // The shadow falls on the letters or tiles alone, never on the page behind them.
        var under = scene.body
        under.x -= 12
        under.y -= 12
        under.width += 24
        under.height += 24
        _ = add(UIImage(named: scene.image + "Shade")?.cgImage, under, to: shade)
        edge.path = letters.path
        shade.mask = edge
        shade.shouldRasterize = true
        shade.bounds.size = CGSize(width: 360, height: scene.height)
        pet.addSublayer(shade)
        let motion = look.still ? nil : UIImage(named: scene.image + "Breath")?.cgImage
        if scene.animal == .cat, let motion {
            breatheCat(add(motion, scene.body, to: pet))
        } else {
            _ = add(UIImage(named: scene.image)?.cgImage, scene.body, to: pet)
            if let motion, let chest = scene.chest { breathe(add(motion, chest, to: pet)) }
        }
        if !look.still { exhale(scene) }
    }

    /// On the week: the shadow's edge follows the tiles' corners, which keep their size when the page is wider.
    private func place(_ k: CGFloat) {
        guard let look else { return }
        drawn = k
        let gap = look.gap / k
        let shift = RestScene.shift(saturday: look.saturday, gap: gap)
        pet.position.x = shift
        edge.path = RestInk.tiles(gap: gap, radius: Theme.radiusSmall / k)
        edge.position.x = -shift
    }

    /// Keep the paw contact and silhouette in one layer, even when mirrored.
    /// Changing the source rectangle lets Core Animation run without a display link.
    private func breatheCat(_ cat: CALayer) {
        let side = CatBreath.side
        let unit = 1 / CGFloat(side)
        cat.contentsRect = CGRect(x: 0, y: 0, width: unit, height: unit)
        let cycle = CAKeyframeAnimation(keyPath: "contentsRect")
        cycle.calculationMode = .discrete
        cycle.values = CatBreath.frames.map { frame in
            NSValue(cgRect: CGRect(x: CGFloat(frame % side) * unit, y: CGFloat(frame / side) * unit,
                                   width: unit, height: unit))
        }
        cycle.duration = CatBreath.duration
        cycle.repeatCount = .infinity
        cat.add(cycle, forKey: "breath")
    }

    private func breathe(_ chest: CALayer) {
        let breath = CAKeyframeAnimation(keyPath: "transform.scale.y")
        breath.values = [1, 1.022, 1]
        breath.keyTimes = [0, 0.42, 1]
        breath.timingFunctions = Array(repeating: CAMediaTimingFunction(name: .easeInEaseOut), count: 2)
        breath.duration = 4.2
        breath.repeatCount = .infinity
        breath.isRemovedOnCompletion = false
        chest.add(breath, forKey: "breath")
    }

    /// A small Z that grows, drifts up and shrinks away.
    private func exhale(_ scene: RestScene) {
        let z = CATextLayer()
        cue = z
        z.contentsScale = 3
        z.string = "Z"
        z.font = UIFont.systemFont(ofSize: 15, weight: .semibold)
        z.fontSize = 15
        z.alignmentMode = .center
        z.bounds.size = CGSize(width: 18, height: 21)
        z.transform = CATransform3DMakeScale(0, 0, 1)
        pet.addSublayer(z)
        let rise = CAKeyframeAnimation(keyPath: "transform")
        rise.values = [0.0, 0.22, 0.75, 1].map { u -> NSValue in
            let inset = scene.animal == .cat ? 24 * scene.body.width / 135 : 24
            let x = (scene.pose == .left ? scene.body.x + inset : scene.body.maxX - inset) + 6 * sin(u * 4)
            let y = scene.ledge + scene.body.y - 6 - scene.rise * u
            let size = min(1, min(u, 1 - u) * 5)
            return NSValue(caTransform3D: CATransform3DMakeAffineTransform(
                CGAffineTransform(translationX: x, y: y).scaledBy(x: size, y: size)))
        }
        rise.keyTimes = [0, 0.22, 0.75, 1]
        rise.duration = 2.25
        let cycle = CAAnimationGroup()
        cycle.animations = [rise]
        cycle.duration = 8.4
        cycle.beginTime = pet.convertTime(CACurrentMediaTime(), from: nil) + 1.8
        cycle.repeatCount = .infinity
        cycle.isRemovedOnCompletion = false
        z.add(cycle, forKey: "exhale")
    }
}
