import Foundation

// Where the user's places are, so the app can tell which one they are at. Worked out on the phone; no UIKit and no
// location service here, only the arithmetic.

/// Where a place is, as saved with "I'm here now".
public struct PlaceSpot: Codable, Equatable, Sendable {
    public var latitude: Double
    public var longitude: Double

    public init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }

    /// Meters to `other`, along the ground.
    public func distance(to other: PlaceSpot) -> Double {
        let rad = Double.pi / 180
        let lat = (other.latitude - latitude) * rad / 2, long = (other.longitude - longitude) * rad / 2
        let a = sin(lat) * sin(lat) + cos(latitude * rad) * cos(other.latitude * rad) * sin(long) * sin(long)
        return 2 * 6_371_000 * asin(min(1, a.squareRoot()))
    }
}

/// How far from its spot a place still counts: a big gym and its parking lot.
public let placeReach = 150.0

/// The key of the place at `here`, known to within `accuracy` meters. Nil away from all of them, when `here` is known too
/// roughly to say, and when two places are so close together that it can't be told which one it is: the place then
/// stays as it is.
public func placeHere(_ spots: [String: PlaceSpot], _ here: PlaceSpot, accuracy: Double) -> String? {
    guard accuracy >= 0, accuracy <= 200 else { return nil }
    let near = spots.map { (key: $0.key, away: $0.value.distance(to: here)) }
        .filter { $0.away <= placeReach + min(accuracy, 100) }
        .sorted { $0.away != $1.away ? $0.away < $1.away : $0.key < $1.key }
    guard let first = near.first else { return nil }
    if near.count > 1, near[1].away - first.away < min(accuracy, 60) { return nil }
    return first.key
}
