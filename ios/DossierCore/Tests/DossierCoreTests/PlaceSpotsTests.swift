import XCTest
@testable import DossierCore

final class PlaceSpotsTests: XCTestCase {
    // Made-up spots. 0.001 of a degree of latitude is 111 m.
    private let gym = PlaceSpot(latitude: 10, longitude: 20)
    private func north(_ meters: Double) -> PlaceSpot { PlaceSpot(latitude: 10 + meters / 111_195, longitude: 20) }

    func testDistance() {
        XCTAssertEqual(gym.distance(to: gym), 0)
        XCTAssertEqual(gym.distance(to: north(500)), 500, accuracy: 1)
        // Across the date line.
        XCTAssertEqual(PlaceSpot(latitude: 0, longitude: 179.999).distance(to: PlaceSpot(latitude: 0, longitude: -179.999)),
                       222, accuracy: 1)
    }

    func testTheNearestPlaceInReach() {
        let spots = ["gym": gym, "home": north(3000)]
        XCTAssertEqual(placeHere(spots, north(60), accuracy: 15), "gym")
        XCTAssertEqual(placeHere(spots, north(2950), accuracy: 15), "home")
        XCTAssertNil(placeHere(spots, north(1000), accuracy: 15), "at neither")
        XCTAssertNil(placeHere([:], gym, accuracy: 5))
    }

    func testARoughFixChangesNothing() {
        XCTAssertNil(placeHere(["gym": gym], gym, accuracy: 3000), "Precise Location is off")
        XCTAssertNil(placeHere(["gym": gym], gym, accuracy: -1), "no fix")
        XCTAssertEqual(placeHere(["gym": gym], north(200), accuracy: 80), "gym", "the blur is allowed for")
    }

    func testTwoPlacesNextToEachOther() {
        let spots = ["apartment": gym, "home": north(40)]
        XCTAssertNil(placeHere(spots, north(20), accuracy: 30), "can't be told apart")
        XCTAssertEqual(placeHere(spots, north(0), accuracy: 5), "apartment")
        XCTAssertEqual(placeHere(["gym": gym, "work": north(140)], north(5), accuracy: 30), "gym")
    }
}
