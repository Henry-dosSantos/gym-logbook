@testable import DossierCore
import XCTest

final class WheelColorTests: XCTestCase {
    /// Opened on a saved color and closed with Done untouched, the card must not change it.
    func testEveryColorComesBackTheSame() {
        for hex in stride(from: 0, through: 0xFFFFFF, by: 97) { XCTAssertEqual(WheelColor(hex: hex).hex, hex) }
        for hex in [0, 0xFFFFFF, 0xFF0000, 0x00FF00, 0x0000FF, 0xFF00FF, 0xFFFF00, 0x00FFFF, 0x808080] {
            XCTAssertEqual(WheelColor(hex: hex).hex, hex)
        }
    }

    func testTheWheel() {
        var color = WheelColor(hex: 0xFF0000)
        color.move(toX: 1, y: 0)
        XCTAssertEqual(color.hex, 0xFF0000)
        color.move(toX: cos(2 * .pi / 3), y: sin(2 * .pi / 3))
        XCTAssertEqual(color.hex, 0x00FF00)
        color.move(toX: 5 * cos(-2 * .pi / 3), y: 5 * sin(-2 * .pi / 3))
        XCTAssertEqual(color.hex, 0x0000FF, "past the rim is the rim")
        let blue = color.hue
        color.move(toX: 0, y: 0)
        XCTAssertEqual(color.hex, 0xFFFFFF)
        XCTAssertEqual(color.hue, blue)
        color.brightness = 0
        XCTAssertEqual(color.hex, 0)
    }

    func testTheHandleStandsUnderTheFinger() {
        for turn in 0..<24 {
            let x = 0.7 * cos(Double(turn) * .pi / 12), y = 0.7 * sin(Double(turn) * .pi / 12)
            var color = WheelColor(hue: 0.3, saturation: 0.2, brightness: 0.9)
            color.move(toX: x, y: y)
            XCTAssertEqual(color.spot.x, x, accuracy: 1e-9)
            XCTAssertEqual(color.spot.y, y, accuracy: 1e-9)
        }
    }
}
