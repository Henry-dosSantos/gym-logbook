import Foundation

enum RestStyle: String, CaseIterable, Codable, Sendable {
    case steps, lettering, week
}

/// How the dog lies: tail hanging down, tail around its side, or curled up.
enum RestPose: String, CaseIterable, Codable, Sendable {
    case tail, side, curl
}

/// One of the nine rest day pictures. The dog is already asleep in all of them.
///
/// Every pose has its own drawing for every layout: its fur, paws and chin were fitted to those letters or day tiles.
/// So a drawing may only stand where it was made to stand. All numbers are in a page 360 wide, with y from the edge
/// the dog lies on: the top of DAY, of the small letters in "Rest day", or of the day tiles.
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
    var facesLeft: Bool { style == .lettering }

    /// The week was drawn with a paw in the gap before the last tile. When Saturday comes earlier the dog moves over by
    /// whole tiles, so the paw, belly and tail still meet the gaps.
    static func shift(saturday: Int, gap: Double) -> Double {
        saturday == 5 ? -(360 + gap) / 7 : 0
    }

    private var drawing: (dog: Box, chest: Box) {
        switch (pose, style) {
        case (.tail, .steps): return (Box(x: 127.24, y: -50.53, width: 221.76, height: 85.88),
                                Box(x: 204.88, y: -49.94, width: 81.47, height: 54.71))
        case (.side, .steps): return (Box(x: 118.71, y: -53.35, width: 190, height: 85),
                                Box(x: 187.82, y: -52.18, width: 66.47, height: 44.71))
        case (.curl, .steps): return (Box(x: 138.18, y: -56.12, width: 160.29, height: 87.65),
                                Box(x: 199.65, y: -55.53, width: 44.71, height: 40.88))
        case (.tail, .lettering): return (Box(x: 4.06, y: -58.41, width: 209.12, height: 90.88),
                                Box(x: 63.18, y: -54.88, width: 76.76, height: 55))
        case (.side, .lettering): return (Box(x: 3.41, y: -61.88, width: 188.82, height: 85.29),
                                Box(x: 57.53, y: -59.82, width: 65.88, height: 52.35))
        case (.curl, .lettering): return (Box(x: 14.65, y: -60.94, width: 151.76, height: 83.53),
                                Box(x: 65.82, y: -55.94, width: 42.35, height: 40.29))
        case (.tail, .week): return (Box(x: 197.06, y: -37.71, width: 165.59, height: 64.12),
                                Box(x: 255, y: -37.12, width: 60.59, height: 36.76))
        case (.side, .week): return (Box(x: 199.71, y: -44.53, width: 158.53, height: 70.88),
                                Box(x: 257.35, y: -43.65, width: 55.29, height: 34.71))
        case (.curl, .week): return (Box(x: 217.71, y: -41.94, width: 120, height: 67.65),
                                Box(x: 263.88, y: -41.35, width: 33.24, height: 29.71))
        }
    }
}
