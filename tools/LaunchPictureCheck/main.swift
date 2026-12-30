// Runs LaunchPicture.swift on a folder of made-up launch pictures, on a Mac and without a simulator:
//   swiftc ios/DossierTap/Sources/LaunchPicture.swift tools/LaunchPictureCheck/main.swift -o /tmp/launch-picture && /tmp/launch-picture
import CoreGraphics
import Foundation
import ImageIO

let folder = FileManager.default.temporaryDirectory.appendingPathComponent("launch-picture-\(UUID().uuidString)")
let inner = folder.appendingPathComponent("downscaled")
try! FileManager.default.createDirectory(at: inner, withIntermediateDirectories: true)
var wrong = 0

func check(_ ok: Bool, _ what: String) {
    print((ok ? "ok    " : "WRONG ") + what)
    if !ok { wrong += 1 }
}

/// A picture as iOS leaves it: one grey, or with `mark` something in it.
func write(_ level: Int, _ type: String, to file: URL, mark: Bool = false) {
    let canvas = CGContext(data: nil, width: 1206, height: 2622, bitsPerComponent: 8, bytesPerRow: 0,
                           space: CGColorSpace(name: CGColorSpace.displayP3)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    canvas.setFillColor(CGColor(srgbRed: CGFloat(level) / 255, green: CGFloat(level) / 255, blue: CGFloat(level) / 255, alpha: 1))
    canvas.fill(CGRect(x: 0, y: 0, width: 1206, height: 2622))
    if mark {
        canvas.setFillColor(CGColor(srgbRed: 1, green: 0.5, blue: 0, alpha: 1))
        canvas.fill(CGRect(x: 200, y: 200, width: 600, height: 900))
    }
    let out = CGImageDestinationCreateWithURL(file as CFURL, type as CFString, 1, nil)
    guard let out else { return check(false, "this Mac writes \(type)") }
    CGImageDestinationAddImage(out, canvas.makeImage()!, nil)
    check(CGImageDestinationFinalize(out), "wrote \(file.lastPathComponent) as \(type)")
}

// What iOS puts in its .ktx launch pictures (read off ones an iOS 27.2 simulator left on a Mac). A real
// org.khronos.ktx written by macOS is faulty: its pixels don't match its header.
let ktx = "com.apple.atx", png = "public.png"
let light = [folder.appendingPathComponent("A@3x.ktx"), inner.appendingPathComponent("B.ktx")]
let dark = [folder.appendingPathComponent("C@3x.ktx"), folder.appendingPathComponent("D@3x.png")]
let other = folder.appendingPathComponent("E.png"), text = folder.appendingPathComponent("F.txt")
write(6, ktx, to: light[0]); write(6, png, to: light[1])
write(0, ktx, to: dark[0]); write(0, png, to: dark[1])
write(0, png, to: other, mark: true)
try! Data("not a picture".utf8).write(to: text)
let otherKTX = folder.appendingPathComponent("G@3x.ktx")
write(0, ktx, to: otherKTX, mark: true)
let otherKTXBefore = try! Data(contentsOf: otherKTX)
let otherBefore = try! Data(contentsOf: other)

func level(_ file: URL) -> Int { LaunchPicture.Picture(file)?.level ?? -1 }

// Every change of look, both ways, and Auto after each.
for look in ["dark", "light", "system", "dark", "system", "light", "dark"] {
    LaunchPicture.paint(folder, look, phoneIsLight: false)
    let onLight = light.map(level), onDark = dark.map(level)
    let white = look == "light"
    check(onLight.allSatisfy { white || look == "system" ? $0 == 244 : $0 == 6 }, "\(look) on a Light iPhone: \(onLight)")
    check(onDark.allSatisfy { white ? $0 == 241 : $0 == 0 }, "\(look) on a Dark iPhone: \(onDark)")
    check(LaunchPicture.paint(folder, look, phoneIsLight: false) == 0, "\(look) again changes nothing")
}

LaunchPicture.paint(folder, "light", phoneIsLight: false)
let kept = LaunchPicture.Picture(light[0])
check(kept?.width == 1206 && kept?.height == 2622, "same size as before")
print("kind after painting a KTX: \(kept?.type as String? ?? "none"), \((try? Data(contentsOf: light[0]).count) ?? 0) bytes")
// iOS draws one again, as after an update.
Thread.sleep(forTimeInterval: 0.05)
write(6, ktx, to: light[0])
check(LaunchPicture.paint(folder, "light", phoneIsLight: false) == 1 && level(light[0]) == 244, "a picture drawn again is painted again")
check(try! Data(contentsOf: other) == otherBefore, "a picture that isn't plain is left alone")
check(try! Data(contentsOf: otherKTX) == otherKTXBefore, "a KTX that isn't plain is left alone")
let shown = (light + dark).map { file in
    CGImageSourceCreateWithURL(file as CFURL, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }.flatMap(LaunchPicture.Picture.drawn)
}
check(shown == [244, 244, 241, 241], "what was painted also draws light gray, over anything: \(shown)")
check(try! String(contentsOf: text, encoding: .utf8) == "not a picture", "another file is left alone")
check(LaunchPicture.paint(folder.appendingPathComponent("missing"), "light", phoneIsLight: true) == 0, "no folder, no harm")

// Pictures from before the two shades, all plain black: Auto takes the look the iPhone has now.
for file in light + dark { write(0, ktx, to: file) }
for phoneIsLight in [true, false, true] {
    LaunchPicture.paint(folder, "system", phoneIsLight: phoneIsLight)
    let levels = (light + dark).map(level)
    check(levels.allSatisfy { phoneIsLight ? $0 >= 241 : $0 == 0 }, "Auto, old pictures, iPhone \(phoneIsLight ? "Light" : "Dark"): \(levels)")
}
LaunchPicture.paint(folder, "dark", phoneIsLight: true)
check((light + dark).map(level).allSatisfy { $0 == 0 }, "old pictures, Dark app on a Light iPhone: black")

// White ones an earlier build painted, in both shades: Auto still knows which is which, and they turn light gray.
for file in light { write(255, ktx, to: file) }
for file in dark { write(252, ktx, to: file) }
LaunchPicture.paint(folder, "system", phoneIsLight: true)
check(light.map(level) == [244, 244] && dark.map(level) == [0, 0], "white pictures from before, Auto: \((light + dark).map(level))")

try? FileManager.default.removeItem(at: folder)
print(wrong == 0 ? "Launch pictures: all right" : "Launch pictures: \(wrong) wrong")
exit(wrong == 0 ? 0 : 1)
