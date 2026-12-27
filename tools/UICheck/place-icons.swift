// The icons a place can have (PlaceIcons.swift), looked up in this Mac's own SF Symbols: Apple's name for each exists, and
// it fits the place button on Today and beside the workout's name, which cut a wider one off.
//
//     swift tools/UICheck/place-icons.swift [PICTURE.png]      from the repository's top folder; also draws them all
import AppKit

let file = "ios/DossierCore/Sources/DossierCore/PlaceIcons.swift"
let icons = try String(contentsOfFile: file, encoding: .utf8).split(separator: "\n").compactMap { line -> String? in
    let parts = line.trimmingCharacters(in: .whitespaces).split(separator: "|")
    return line.hasPrefix("    ") && parts.count == 3 && !line.contains("//") ? String(parts[0]) : nil
}
var problems = 0
var drawn: [(String, NSImage)] = []
for name in icons {
    guard let plain = NSImage(systemSymbolName: name, accessibilityDescription: nil) else {
        print("NO SUCH ICON \(name)"); problems += 1; continue
    }
    // Type at its usual size: 17 pt in 26 on Today, 15 pt in 22 beside the workout's name.
    for (size, room) in [(17.0, 26.0), (15.0, 22.0)] {
        let image = plain.withSymbolConfiguration(.init(pointSize: size, weight: .semibold))!
        if image.size.width > room + 1 || image.size.height > room + 1 {
            print("TOO WIDE \(name): \(image.size) at \(size) pt in \(room)"); problems += 1
        }
    }
    drawn.append((name, plain.withSymbolConfiguration(.init(pointSize: 34, weight: .semibold))!))
}
if CommandLine.arguments.count > 1 {
    let side = 72, columns = 14, rows = (drawn.count + columns - 1) / columns
    let page = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side * columns, pixelsHigh: side * rows, bitsPerSample: 8,
                                samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: page)
    NSColor.white.setFill()
    NSRect(x: 0, y: 0, width: side * columns, height: side * rows).fill()
    for (i, (_, image)) in drawn.enumerated() {
        let x = Double(i % columns * side + side / 2), y = Double((rows - 1 - i / columns) * side + side / 2)
        image.draw(in: NSRect(x: x - image.size.width / 2, y: y - image.size.height / 2, width: image.size.width, height: image.size.height))
    }
    try page.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
}
print("\(icons.count) place icons, \(problems) problem(s)")
exit(problems == 0 ? 0 : 1)
