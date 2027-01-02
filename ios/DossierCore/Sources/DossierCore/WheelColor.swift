import Foundation

/// A color as the wheel in Settings has it: the hue goes around, the saturation from the white middle to the rim, and the
/// brightness is the slider under it. Each from 0 to 1. Saved as one number, 0xRRGGBB.
public struct WheelColor: Equatable, Sendable {
    public var hue: Double
    public var saturation: Double
    public var brightness: Double

    public init(hue: Double, saturation: Double, brightness: Double) {
        self.hue = hue
        self.saturation = saturation
        self.brightness = brightness
    }

    public init(hex: Int) {
        let r = Double((hex >> 16) & 0xFF) / 255, g = Double((hex >> 8) & 0xFF) / 255, b = Double(hex & 0xFF) / 255
        let high = max(r, g, b), spread = high - min(r, g, b)
        var sixth = 0.0
        if spread > 0 {
            if high == r { sixth = (g - b) / spread } else if high == g { sixth = (b - r) / spread + 2 } else { sixth = (r - g) / spread + 4 }
        }
        self.init(hue: (sixth < 0 ? sixth + 6 : sixth) / 6, saturation: high > 0 ? spread / high : 0, brightness: high)
    }

    public var hex: Int {
        func part(_ n: Double) -> Int {
            let k = (n + hue * 6).truncatingRemainder(dividingBy: 6)
            let value = brightness * (1 - saturation * max(0, min(k, 4 - k, 1)))
            return Int((min(1, max(0, value)) * 255).rounded())
        }
        return part(5) << 16 | part(3) << 8 | part(1)
    }

    /// Where it is on a wheel, from the middle, with the rim 1 away. Red is at the right, and y goes down.
    public var spot: (x: Double, y: Double) {
        (cos(hue * 2 * .pi) * saturation, sin(hue * 2 * .pi) * saturation)
    }

    /// The color under a finger there; past the rim, the one on the rim. Right in the middle the hue stays as it was.
    public mutating func move(toX x: Double, y: Double) {
        let far = (x * x + y * y).squareRoot()
        saturation = min(1, far)
        guard far > 0.001 else { return }
        let turn = atan2(y, x) / (2 * .pi)
        hue = turn < 0 ? turn + 1 : turn
    }
}
