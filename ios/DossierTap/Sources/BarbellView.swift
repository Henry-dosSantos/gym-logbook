import SwiftUI
import UIKit

/// One side, from the collar out. Pass the actual plates, including repeats, in lb or kg.
/// On ProMotion iPhones the host app should set CADisableMinimumFrameDurationOnPhone to YES.
struct BarbellView: View {
    let plates: [Double]
    let unit: String
    let colored: Bool
    let fit: Fit

    enum Fit { case full, short, row }

    init(plates: [Double], unit: String = "lb", colored: Bool = true, fit: Fit = .full) {
        self.plates = plates
        self.unit = unit
        self.colored = colored
        self.fit = fit
    }

    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase
    @ScaledMetric(relativeTo: .body) private var diameter: CGFloat = 116

    var body: some View {
        let height = (diameter * (fit == .full ? 1.2 : fit == .short ? 0.6 : 0.36)).rounded()
        let style = Style(height: height, fit: fit, dark: scheme == .dark, colored: colored,
                          reduceMotion: reduceMotion, active: phase == .active)
        Sleeve(plates: plates, kg: unit == "kg", style: style)
            .frame(maxWidth: .infinity)
            .frame(height: style.labelY + ceil(style.font.lineHeight) + 2)
            .transaction { $0.animation = nil }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(plates.isEmpty ? "Empty bar" : "Each side: \(plates.map(number).joined(separator: " + ")) \(unit)")
    }
}

private func number(_ weight: Double) -> String {
    weight.formatted(.number.grouping(.never).precision(.fractionLength(0...3)))
}

private struct Style: Equatable {
    let height: CGFloat
    let fit: BarbellView.Fit
    let dark, colored, reduceMotion, active: Bool

    var midY: CGFloat { 2 + height / 2 }
    var labelY: CGFloat { 2 + height + (fit == .row ? 4 : 6) }
    var thickness: CGFloat { fit == .full ? 1.2 : fit == .short ? 1 : 0.6 }
    var sleeveDiameter: CGFloat { fit == .row ? 8 : fit == .short ? 12 : 16 }
    var tilt: Bool { active && !reduceMotion }

    @MainActor var font: UIFont {
        let base = UIFont.monospacedDigitSystemFont(ofSize: 15, weight: .bold)
        return UIFont(descriptor: base.fontDescriptor.withDesign(.rounded) ?? base.fontDescriptor, size: 15)
    }
}

private struct PlateID: Hashable {
    let kg: Bool
    let weight: Double
    let copy: Int

    // Unit and occurrence matter. Adding a second 45 must leave the first 45 on the bar.
    static func list(_ weights: [Double], kg: Bool) -> [Self] {
        var counts: [Double: Int] = [:]
        return weights.map { weight in
            let copy = counts[weight, default: 0]
            counts[weight] = copy + 1
            return Self(kg: kg, weight: weight, copy: copy)
        }
    }

    /// Competition colors for kilograms and the nearest equivalents for pounds.
    var profile: (diameter: CGFloat, thickness: CGFloat, rgb: Int) {
        switch (kg, weight) {
        case (false, 45): return (1, 44, 0x2F6BFF)
        case (false, 35): return (0.88, 40, 0xFFCC00)
        case (false, 25): return (0.76, 36, 0x30D158)
        case (false, 10): return (0.62, 30, 0xF2F2F7)
        case (false, 5):  return (0.50, 26, 0xFF453A)
        case (true, 25):  return (1, 44, 0xFF453A)
        case (true, 20):  return (0.94, 42, 0x2F6BFF)
        case (true, 15):  return (0.86, 38, 0xFFCC00)
        case (true, 10):  return (0.74, 34, 0x30D158)
        case (true, 5):   return (0.58, 28, 0xF2F2F7)
        case (true, 2.5): return (0.46, 24, 0xFF453A)
        default:          return (0.40, 21, 0xAEAEB2)
        }
    }
}

// MARK: - Motion along the sleeve

/// All distances are in points, measured to the left edge. Changing direction keeps both x and velocity.
private struct Slide {
    var x: CGFloat
    var target: CGFloat
    var velocity: CGFloat = 0
    var rate: CGFloat = 13
    var leaving = false
    var rebounding = false

    var moving: Bool { x != target || velocity != 0 }

    mutating func aim(at stop: CGFloat, order: Int, removing: Bool) {
        guard stop != target || leaving != removing else { return }
        target = stop
        leaving = removing
        rebounding = false
        // All start together. A small difference in approach speed separates successive knocks.
        rate = removing ? 21 : 13 / (1 + 0.18 * CGFloat(min(order, 5)))
    }

    /// A damped spring up to contact, then a much stiffer, short rebound. The stop is the collar
    /// or the preceding plate. A positive return indicates a first impact, never a bounce.
    mutating func advance(_ dt: CGFloat, stop: CGFloat) -> Bool {
        guard moving else { return false }
        let distance = target - x
        let omega: CGFloat = rebounding ? 32 : rate
        let damping: CGFloat = rebounding ? 0.7 : distance > 0 && !leaving ? 1 : 0.42
        velocity += (omega * omega * distance - 2 * omega * damping * velocity) * dt
        let next = x + velocity * dt
        if !leaving, x >= stop, next <= stop, velocity < 0 {
            let hit = !rebounding && velocity < -12
            x = stop
            velocity = hit ? min(190, -velocity * 0.19) : 0
            rebounding = true
            return hit
        }
        x = next
        if abs(target - x) < 0.05 && abs(velocity) < 1 {
            x = target
            velocity = 0
        }
        return false
    }
}

// MARK: - Rendering

/// UIKit owns only the drawing and scroll position. The display link never updates SwiftUI state.
private struct Sleeve: UIViewRepresentable {
    let plates: [Double]
    let kg: Bool
    let style: Style

    func makeUIView(context: Context) -> Rack { Rack(frame: .zero) }

    func updateUIView(_ rack: Rack, context: Context) {
        rack.configure(weights: plates, kg: kg, style: style)
    }

    static func dismantleUIView(_ rack: Rack, coordinator: ()) { rack.stop() }
}

@MainActor
private final class Disc {
    let id: PlateID
    let rubber = UIImageView()
    let label = UILabel()
    var slide: Slide

    init(id: PlateID, x: CGFloat) {
        self.id = id
        slide = Slide(x: x, target: x)
        label.textAlignment = .center
        label.text = number(id.weight)
    }

    func remove() {
        rubber.removeFromSuperview()
        label.removeFromSuperview()
    }
}

private final class Rack: UIScrollView {
    private let steel = UIImageView()
    private let stack = UIView()
    private let impact = UIImpactFeedbackGenerator(style: .light)
    private var discs: [Disc] = []
    private var artwork: [Double: UIImage] = [:]
    private var link: CADisplayLink?
    private var lastFrame: CFTimeInterval = 0
    private var lastTap: CFTimeInterval = 0
    private var awaitingHit = false
    private var style: Style?
    private var weights: [Double] = []
    private var kg = false
    private var laidOutWidth: CGFloat = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentInsetAdjustmentBehavior = .never
        showsHorizontalScrollIndicator = false
        showsVerticalScrollIndicator = false
        addSubview(steel)
        addSubview(stack)
    }

    required init?(coder: NSCoder) { fatalError("Use init(frame:)") }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil {
            stop()
            laidOutWidth = 0
        } else {
            setNeedsLayout()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if bounds.width > 0, bounds.width != laidOutWidth, let style {
            place(style, animated: false)
        }
    }

    func configure(weights: [Double], kg: Bool, style: Style) {
        let restyle = self.style != style || self.kg != kg
        let changed = weights != self.weights || (!weights.isEmpty && self.kg != kg)
        guard restyle || changed else { return }
        let live = laidOutWidth > 0 && window != nil && style.active && changed
        if restyle { artwork.removeAll() }
        self.weights = weights
        self.kg = kg
        self.style = style
        guard bounds.width > 0 else {
            laidOutWidth = 0
            stop()
            return
        }

        stack.layer.removeAnimation(forKey: "load")
        if live && style.reduceMotion {
            let fade = CATransition()
            fade.type = .fade
            fade.duration = 0.18
            stack.layer.add(fade, forKey: "load")
            tap()
        }
        place(style, animated: live && !style.reduceMotion)
    }

    private func place(_ style: Style, animated: Bool) {
        if bounds.width != laidOutWidth { artwork.removeAll() }
        laidOutWidth = bounds.width
        // Use the viewport, never the plate count, to size the sleeve. Typing can't move the collar.
        let collar: CGFloat = style.fit == .row ? 25 : min(72, max(38, (bounds.width * 0.16).rounded()))
        let thickness = min(style.thickness, max(0.76, (bounds.width - collar - 30) / 246))
        var x = collar
        var old = Dictionary(uniqueKeysWithValues: discs.map { ($0.id, $0) })
        let ids = PlateID.list(weights, kg: kg)
        let replacing = animated && !Set(ids).isSuperset(of: old.keys)
        var entry = bounds.maxX + (replacing ? bounds.width * 0.55 : 2)
        var arrivals = 0
        let font = style.font
        discs.removeAll(keepingCapacity: true)

        for id in ids {
            let existing = old.removeValue(forKey: id)
            let disc = existing ?? Disc(id: id, x: animated ? max(entry, x + 64) : x)
            let newArrival = existing == nil || disc.slide.leaving
            let label = disc.label
            label.font = font
            label.textColor = style.dark ? .white : .black
            let width = max(ceil(label.intrinsicContentSize.width) + 7, (id.profile.thickness * thickness).rounded())
            let size = CGSize(width: width, height: (id.profile.diameter * style.height).rounded())
            // Labels describe the latest load immediately. They never cross, travel or bounce.
            label.frame = CGRect(x: x, y: style.labelY, width: width, height: ceil(font.lineHeight))
            if label.superview == nil { addSubview(label) }

            if artwork[id.weight] == nil {
                artwork[id.weight] = Finish.rubber(id, size: size, style: style)
            }
            let view = disc.rubber
            if view.image !== artwork[id.weight] {
                view.image = artwork[id.weight]
                view.bounds.size = size
                Finish.reflection(on: view, moving: style.tilt)
            }
            if view.superview == nil { stack.addSubview(view) }

            if animated {
                disc.slide.aim(at: x, order: arrivals, removing: false)
                if newArrival {
                    entry += width + 1
                    arrivals += 1
                }
            } else {
                disc.slide = Slide(x: x, target: x)
            }
            view.center = CGPoint(x: disc.slide.x + width / 2, y: style.midY)
            discs.append(disc)
            x += width + 1
        }

        let width = max(bounds.width, x + (style.fit == .row ? 14 : 29))
        contentSize = CGSize(width: width, height: bounds.height)
        if contentOffset.x > width - bounds.width { contentOffset.x = width - bounds.width }
        stack.frame = CGRect(origin: .zero, size: contentSize)
        let diameter = style.sleeveDiameter
        let bar = CGRect(x: 0, y: style.midY - diameter, width: width, height: 2 * diameter)
        if steel.frame != bar || steel.image == nil || !animated {
            steel.frame = bar
            steel.image = Finish.bar(size: bar.size, collar: collar, style: style)
            Finish.reflection(on: steel, moving: style.tilt, sleeveStart: collar)
        }

        for disc in old.values {
            disc.label.removeFromSuperview()
            guard animated, disc.slide.x < bounds.maxX else {
                disc.remove()
                continue
            }
            if !disc.slide.leaving {
                let exit = disc.slide.x + max(120, bounds.width * 1.4)
                disc.slide.aim(at: exit, order: 0, removing: true)
            }
            stack.bringSubviewToFront(disc.rubber)
            discs.append(disc)
        }

        guard animated else { stop(); return }
        awaitingHit = arrivals > 0
        if awaitingHit { impact.prepare() } else { tap() }
        if link == nil {
            let display = CADisplayLink(target: self, selector: #selector(tick(_:)))
            let hz = Float(min(120, window?.windowScene?.screen.maximumFramesPerSecond ?? 60))
            display.preferredFrameRateRange = CAFrameRateRange(minimum: hz, maximum: hz, preferred: hz)
            display.add(to: .main, forMode: .common)
            link = display
        }
    }

    func stop() {
        link?.invalidate()
        link = nil
        lastFrame = 0
        awaitingHit = false
    }

    private func tap() {
        awaitingHit = false
        let now = CACurrentMediaTime()
        guard now - lastTap > 0.09 else { return }
        lastTap = now
        impact.impactOccurred(intensity: 0.55)
    }

    @objc private func tick(_ display: CADisplayLink) {
        let previous = lastFrame == 0 ? display.timestamp : lastFrame
        let elapsed = min(1.0 / 24, max(0, display.targetTimestamp - previous))
        lastFrame = display.targetTimestamp
        // Small integration steps keep the same contact at 60 and 120 Hz, including after a dropped frame.
        let steps = max(1, Int(ceil(elapsed * 240)))
        let dt = CGFloat(elapsed) / CGFloat(steps)
        var hit = false
        for _ in 0..<steps {
            var edge: CGFloat = 0
            for disc in discs where !disc.slide.leaving {
                // A plate added inside a retained outer one passes in front of it until it seats.
                let stop = edge <= disc.slide.x ? max(edge, disc.slide.target) : disc.slide.target
                if disc.slide.advance(dt, stop: stop) { hit = true }
                edge = disc.slide.x + disc.rubber.bounds.width + 1
            }
            for disc in discs where disc.slide.leaving {
                _ = disc.slide.advance(dt, stop: 0)
            }
        }
        if hit && awaitingHit { tap() }
        for disc in discs {
            let center = disc.slide.x + disc.rubber.bounds.width / 2
            if disc.rubber.center.x != center { disc.rubber.center.x = center }
        }
        discs.removeAll { disc in
            guard disc.slide.leaving && (disc.slide.x >= bounds.maxX || !disc.slide.moving) else { return false }
            disc.remove()
            return true
        }
        if !discs.contains(where: { $0.slide.moving }) { stop() }
    }
}

// MARK: - Materials

/// Bake the static shading once per size. Only the small specular band responds to tilt.
/// UIKit drives the motion effects, so the view never starts a Core Motion session.
@MainActor
private enum Finish {
    static func reflection(on surface: UIImageView, moving: Bool, sleeveStart: CGFloat = 0) {
        surface.subviews.forEach { $0.removeFromSuperview() }
        guard moving else { return }
        let w = surface.bounds.width, h = surface.bounds.height
        let steel = sleeveStart > 0
        let band = UIView(frame: steel
            ? CGRect(x: sleeveStart, y: h * 0.36, width: max(0, w - sleeveStart - 8), height: h * 0.17)
            : CGRect(x: w * 0.09, y: h * 0.16, width: w * 0.82, height: h * 0.34))
        let glow = CAGradientLayer()
        glow.frame = band.bounds
        let stops: [CGFloat] = steel ? [0, 0.42, 0] : [0.14, 0.08, 0]
        glow.colors = stops.map { UIColor(white: 1, alpha: $0).cgColor }
        if !steel {
            glow.type = .radial
            glow.startPoint = CGPoint(x: 0.5, y: 0.5)
            glow.endPoint = CGPoint(x: 1, y: 1)
            let roll = UIInterpolatingMotionEffect(keyPath: "center.x", type: .tiltAlongHorizontalAxis)
            roll.minimumRelativeValue = -w * 0.08
            roll.maximumRelativeValue = w * 0.08
            band.addMotionEffect(roll)
        }
        band.layer.addSublayer(glow)
        surface.addSubview(band)

        let tilt = UIInterpolatingMotionEffect(keyPath: "center.y", type: .tiltAlongVerticalAxis)
        tilt.minimumRelativeValue = -h * 0.09
        tilt.maximumRelativeValue = h * 0.09
        band.addMotionEffect(tilt)
    }

    // A small, fixed rubber grain tile. It travels with the plate and never shimmers between frames.
    private static let grain = UIGraphicsImageRenderer(size: CGSize(width: 24, height: 24)).image { image in
        let c = image.cgContext
        var seed: UInt32 = 93
        for i in 0..<480 {
            seed = 1664525 &* seed &+ 1013904223
            let x = CGFloat(seed >> 16) * 24 / 65536
            let y = CGFloat(seed & 0xffff) * 24 / 65536
            c.setFillColor(UIColor(white: i.isMultiple(of: 2) ? 0 : 1, alpha: 0.075).cgColor)
            c.fill(CGRect(x: x, y: y, width: 0.52, height: 0.52))
        }
    }

    static func rubber(_ id: PlateID, size: CGSize, style: Style) -> UIImage {
        let plain = id.weight >= 10 ? (style.dark ? 0xE5E5EA : 0xC7C7CC) : 0x939399
        let rgb = style.colored ? id.profile.rgb : plain
        let w = size.width, h = size.height
        return UIGraphicsImageRenderer(size: size).image { image in
            let c = image.cgContext
            let rect = CGRect(origin: .zero, size: size)
            let rim = UIBezierPath(roundedRect: rect, cornerRadius: min(w * 0.21, h * 0.23))
            rim.addClip()
            UIColor(red: CGFloat(rgb >> 16) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
                    blue: CGFloat(rgb & 255) / 255, alpha: 1).setFill()
            c.fill(rect)

            // Broad diffuse reflection around the cylinder and a darker return under the lower lip.
            shade(c, rect, [(0, -0.18), (0.025, 0.22), (0.09, 0.05), (0.25, 0.12), (0.46, 0),
                            (0.72, -0.14), (0.91, -0.36), (0.98, -0.17), (1, -0.44)])
            // Rolled rubber shoulders, with a narrow recessed mould line inside each one.
            shade(c, rect, [(0, -0.56), (0.045, -0.13), (0.09, 0.14), (0.135, 0), (0.155, -0.13),
                            (0.18, 0.06), (0.32, 0), (0.79, -0.05), (0.83, -0.17), (0.86, 0.06),
                            (0.93, -0.09), (1, -0.52)], across: true)
            grain.drawAsPattern(in: rect)
            UIColor.black.withAlphaComponent(0.32).setStroke()
            rim.lineWidth = 1.4
            rim.stroke()
        }
    }

    static func bar(size: CGSize, collar: CGFloat, style: Style) -> UIImage {
        let diameter = style.sleeveDiameter
        let lip: CGFloat = style.fit == .row ? 8 : 14
        return UIGraphicsImageRenderer(size: size).image { image in
            let c = image.cgContext
            func cylinder(_ x: CGFloat, _ width: CGFloat, _ height: CGFloat) {
                let rect = CGRect(x: x, y: (size.height - height) / 2, width: width, height: height)
                c.saveGState()
                UIBezierPath(roundedRect: rect, cornerRadius: min(2, width / 3)).addClip()
                UIColor(red: 0.61, green: 0.65, blue: 0.71, alpha: 1).setFill()
                c.fill(rect)
                shade(c, rect, [(0, -0.47), (0.07, 0.26), (0.19, -0.09), (0.32, 0.95),
                                (0.43, 0.37), (0.58, -0.14), (0.74, -0.62), (0.91, -0.19), (1, -0.53)])
                let bevel = min(0.18, 2 / width)
                shade(c, rect, [(0, -0.54), (bevel, 0.22), (2 * bevel, 0),
                                (1 - 2 * bevel, 0), (1 - bevel, 0.24), (1, -0.58)], across: true)
                c.restoreGState()
            }
            let end = size.width - 3
            cylinder(0, collar, diameter * 0.62)
            cylinder(collar - 2, end - collar, diameter)
            // Lathe marks, the retaining ring at the tip and the two steps of the collar.
            c.setFillColor(UIColor.black.withAlphaComponent(0.15).cgColor)
            for x in stride(from: collar + 2, to: end - 9, by: 2) {
                c.fill(CGRect(x: x, y: (size.height - diameter) / 2, width: 0.5, height: diameter))
            }
            cylinder(end - 8, 2, diameter)
            cylinder(end - 5, 5, diameter)
            cylinder(collar - lip - 3, 5, diameter * 1.4)
            cylinder(collar - lip, lip, diameter * 2)
        }
    }

    /// Positive stops reflect light, negative ones shade the base material.
    private static func shade(_ context: CGContext, _ rect: CGRect, _ stops: [(CGFloat, CGFloat)], across: Bool = false) {
        let colors = stops.map { UIColor(white: $0.1 > 0 ? 1 : 0, alpha: abs($0.1)).cgColor }
        guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                        colors: colors as CFArray, locations: stops.map(\.0)) else { return }
        let end = across ? CGPoint(x: rect.maxX, y: rect.minY) : CGPoint(x: rect.minX, y: rect.maxY)
        context.drawLinearGradient(gradient, start: rect.origin, end: end, options: [])
    }
}

#Preview("Load one side") {
    @Previewable @State var count = 5.0
    @Previewable @State var kg = false
    let sizes = kg ? [25.0, 20, 15, 10, 5, 2.5, 1.25] : [45.0, 45, 35, 25, 10, 5, 2.5]
    let plates = Array(sizes.prefix(Int(count)))

    VStack(spacing: 24) {
        BarbellView(plates: plates, unit: kg ? "kg" : "lb")
            .padding()
            .background(.black, in: RoundedRectangle(cornerRadius: 26))
            .environment(\.colorScheme, .dark)
        BarbellView(plates: plates, unit: kg ? "kg" : "lb", colored: false)
            .padding()
            .background(.white, in: RoundedRectangle(cornerRadius: 26))
            .environment(\.colorScheme, .light)
        Slider(value: $count, in: 0...7, step: 1) { Text("Plates per side") }
        Toggle("Kilograms", isOn: $kg)
    }
    .padding()
}
