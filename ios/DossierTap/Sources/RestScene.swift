import Foundation

enum RestStyle: String, CaseIterable, Codable, Sendable {
    case steps, lettering, week
}

/// Which way the dog lies: its head at the left end or at the right end.
enum RestPose: String, CaseIterable, Codable, Sendable {
    case left, right
}

/// One of the six rest day pictures, two for each layout. The dog is already asleep in all of them.
///
/// Each picture has its own drawing: chin, paws, belly and tail were laid on those very letters or day tiles. So a
/// drawing may only stand where it was made to stand. All numbers are in a page 360 wide, with y from the edge the
/// dog lies on: the top of DAY, of the small letters in "Rest day", or of the day tiles.
struct RestScene: Hashable, Codable, Sendable {
    let style: RestStyle
    let pose: RestPose

    static let all = RestStyle.allCases.flatMap { style in RestPose.allCases.map { RestScene(style: style, pose: $0) } }

    struct Box: Equatable, Sendable {
        var x, y, width, height: Double
        var maxX: Double { x + width }
    }

    var image: String { "RestDog" + pose.rawValue.capitalized + style.rawValue.capitalized }
    var dog: Box { drawing.dog }
    /// The part that rises with a breath. It ends well above whatever the dog lies on.
    var chest: Box { drawing.chest }

    /// Where the dog's edge runs in the picture, and how tall the picture is.
    var ledge: Double { style == .steps ? 159 : style == .lettering ? 64 : 0 }
    var height: Double { style == .steps ? 240 : style == .lettering ? 128 : 245 }
    /// How far the Z drifts up. Above this dog's head stands REST, so there it stays below the letters.
    var rise: Double { style == .steps && pose == .left ? 18 : 36 }

    /// The week was drawn with the dog across the last three tiles. When Saturday comes earlier the dog moves over by
    /// whole tiles, so chin, paws and tail still lie on a tile.
    static func shift(saturday: Int, gap: Double) -> Double {
        saturday == 5 ? -(360 + gap) / 7 : 0
    }

    private var drawing: (dog: Box, chest: Box) {
        switch (style, pose) {
        case (.steps, .left): return (Box(x: 153.18, y: -50.88, width: 200.29, height: 85.29),
                                    Box(x: 220.82, y: -40.59, width: 64.12, height: 37.94))
        case (.steps, .right): return (Box(x: 165.82, y: -44.71, width: 192.06, height: 77.65),
                                    Box(x: 222.59, y: -39.71, width: 53.24, height: 37.65))
        case (.lettering, .left): return (Box(x: 8.24, y: -61.18, width: 178.24, height: 67.94),
                                    Box(x: 78.53, y: -47.35, width: 60.29, height: 40.29))
        case (.lettering, .right): return (Box(x: 74.71, y: -63.82, width: 189.41, height: 70),
                                    Box(x: 147.94, y: -46.18, width: 67.35, height: 42.65))
        case (.week, .left): return (Box(x: 216.41, y: -36.18, width: 137.65, height: 42.65),
                                    Box(x: 258.47, y: -32.06, width: 53.24, height: 27.65))
        case (.week, .right): return (Box(x: 232.59, y: -32.35, width: 117.06, height: 38.82),
                                    Box(x: 266.41, y: -27.35, width: 44.41, height: 26.18))
        }
    }
}
