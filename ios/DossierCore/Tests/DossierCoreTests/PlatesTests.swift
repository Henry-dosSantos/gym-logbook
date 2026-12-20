import XCTest
@testable import DossierCore

final class PlatesTests: XCTestCase {
    func testPoundsExact() {
        XCTAssertEqual(Plates.load(225, unit: "lb").plates, [45, 45])
        XCTAssertEqual(Plates.load(245, unit: "lb").plates, [45, 45, 10])
        XCTAssertEqual(Plates.load(220, unit: "lb").plates, [45, 35, 5, 2.5])
        XCTAssertEqual(Plates.load(220, unit: "lb").short, 0)
    }

    func testEmptyBarAndUnderBar() {
        XCTAssertEqual(Plates.load(45, unit: "lb").plates, [])
        XCTAssertFalse(Plates.load(45, unit: "lb").underBar)
        let light = Plates.load(30, unit: "lb")
        XCTAssertEqual(light.plates, [])
        XCTAssertTrue(light.underBar)
        XCTAssertEqual(light.short, 0)
    }

    func testRoundsDownWhenNotLoadable() {
        let l = Plates.load(227, unit: "lb")
        XCTAssertEqual(l.plates, [45, 45])
        XCTAssertEqual(l.loaded, 225)
        XCTAssertEqual(l.short, 2)
    }

    func testKilograms() {
        XCTAssertEqual(Plates.load(100, unit: "kg").plates, [25, 15])
        XCTAssertEqual(Plates.load(102.5, unit: "kg").plates, [25, 15, 1.25])
        // 245 lb in kg loads 110 and is 1.13 short.
        let l = Plates.load(245 * 0.45359237, unit: "kg")
        XCTAssertEqual(l.plates, [25, 20])
        XCTAssertEqual(l.loaded, 110)
        XCTAssertEqual(l.short, 1.13, accuracy: 0.0005)
    }

    func testFloatNoise() {
        // 132.277357 is 60 kg typed in lb and back; 60 kg must still be 20 per side.
        XCTAssertEqual(Plates.load(132.277357 * 0.45359237, unit: "kg").plates, [20])
        XCTAssertEqual(Plates.load(135.0000001, unit: "lb").plates, [45])
    }

    func testNonFinite() {
        XCTAssertEqual(Plates.load(.nan, unit: "lb").plates, [])
    }
}
