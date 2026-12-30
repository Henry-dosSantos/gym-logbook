import Foundation

enum RestStyle: String, CaseIterable, Codable, Sendable {
    case steps, lettering, week
}

/// The end where the head rests.
enum RestPose: String, CaseIterable, Codable, Sendable {
    case left, right
}

/// Each picture has its own drawing: chin, paws, belly and tail were laid on those very letters or day tiles. So a
/// drawing may only stand where it was made to stand. All numbers are in a page 360 wide, with y from the edge the
/// pet lies on: the top of DAY, of the small letters in "Rest day", or of the day tiles.
struct RestScene: Hashable, Codable, Sendable {
    enum Animal: String, Codable, Sendable { case dog, cat }

    let animal: Animal
    let style: RestStyle
    let pose: RestPose

    private init(_ animal: Animal, _ style: RestStyle, _ pose: RestPose) {
        self.animal = animal
        self.style = style
        self.pose = pose
    }

    // An installation with a rotation in progress already has a picture for today.
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        animal = try values.decodeIfPresent(Animal.self, forKey: .animal) ?? .dog
        style = try values.decode(RestStyle.self, forKey: .style)
        pose = try values.decode(RestPose.self, forKey: .pose)
    }

    static let dogs = RestStyle.allCases.flatMap { style in RestPose.allCases.map { RestScene(.dog, style, $0) } }
    static func cat(_ pose: RestPose) -> RestScene { RestScene(.cat, .steps, pose) }

    struct Box: Equatable, Sendable {
        var x, y, width, height: Double
        var maxX: Double { x + width }
    }

    var image: String {
        animal == .cat ? "RestCatLeftSteps" : "RestDog" + pose.rawValue.capitalized + style.rawValue.capitalized
    }
    var mirrored: Bool { animal == .cat && pose == .right }
    var accessibilityDescription: String {
        if animal == .cat { return "A cat asleep on the letters" }
        return style == .week ? "A goldendoodle asleep on the week" : "A goldendoodle asleep on the letters"
    }
    var body: Box { drawing.body }
    /// The dogs have a separate chest overlay. The cat breathes in full-body frames.
    var chest: Box? { drawing.chest }

    /// Where the supporting edge runs in the picture, and how tall the picture is.
    var ledge: Double { style == .steps ? 159 : style == .lettering ? 64 : 0 }
    var height: Double { style == .steps ? 240 : style == .lettering ? 128 : 245 }
    /// How far the Z drifts up. Keep it below REST when the head is under those letters.
    var rise: Double { style == .steps && pose == .left ? 18 : 36 }

    /// The week was drawn with the dog across the last three tiles. When Saturday comes earlier the dog moves over by
    /// whole tiles, so chin, paws and tail still lie on a tile.
    static func shift(saturday: Int, gap: Double) -> Double {
        saturday == 5 ? -(360 + gap) / 7 : 0
    }

    /// Shared with RestInk. The artwork is measured from DAY at a font size of 114.
    struct DayRow {
        let x: Double
        let size: Double

        func cat(mirrored: Bool) -> Box {
            let scale = size / 114
            // The cheek rests on D or the outer arm of Y, the rear paw on A.
            // Row 110 in the 459 × 204 drawing overlaps the cap line by six pixels.
            return Box(x: x + (mirrored ? 92 : 2) * scale, y: -104 / 3.4 * scale,
                       width: 135 * scale, height: 60 * scale)
        }
    }

    static let dayRow = DayRow(x: 130, size: 114)

    private var drawing: (body: Box, chest: Box?) {
        if animal == .cat {
            return (Self.dayRow.cat(mirrored: mirrored), nil)
        }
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

/// One ribcage cycle. The 6 by 6 sheet runs from relaxed to full inspiration.
/// Sample it at 30 Hz, easing in and out with a short pause after each exhale.
enum CatBreath {
    static let side = 6
    static let duration = 4.2
    static let frames: [Int] = {
        let count = Int((duration * 30).rounded())
        return (0..<count).map { i in
            let t = Double(i) / Double(count)
            let phase = t < 0.40 ? t / 0.40 : max(0, (0.94 - t) / 0.54)
            let amount = (1 - cos(.pi * phase)) / 2
            return Int((amount * Double(side * side - 1)).rounded())
        }
    }()
}
