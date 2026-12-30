import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// The plain picture iOS shows while the icon opens, in the look picked in Settings.
///
/// iOS shows it before any of the app's code runs and knows only the iPhone's own Light or Dark, so a Light app opened
/// from black. It draws the picture once from the asset LaunchBackground (black either way, so a Dark app never opens
/// from white) and keeps it in the app's Library/SplashBoard. This paints those kept pictures over in the app's look.
///
/// Apple does not document that folder. Where iOS stops using it, or refuses the change, nothing breaks: the app opens
/// from black, as before. The same goes for the first opening after an install or update, when iOS has just drawn it,
/// unless something started the app in the background in between (AppDelegate).
///
/// No UIKit here: tools/LaunchPictureCheck runs this file on a Mac, without a simulator.
enum LaunchPicture {
    /// Off the main thread: reading a picture back takes a few milliseconds.
    private static let queue = DispatchQueue(label: "launch-picture", qos: .utility)
    /// What was read or painted last and when each was written, so an unchanged one is not read again. On `queue`.
    private static var known: [String: (written: Date, picture: Picture)] = [:]
    /// The iPhone itself was in Light when last seen. On `queue`.
    private static var phoneWasLight = false

    private static var folder: URL? {
        guard let id = Bundle.main.bundleIdentifier else { return nil }
        return FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first?
            .appendingPathComponent("SplashBoard/Snapshots/\(id) - {DEFAULT GROUP}", isDirectory: true)
    }

    /// `look`: "dark", "light" or "system", as in `Prefs.appearance`. `phoneIsLight`: the iPhone's own look, nil where
    /// that can't be told (in the background iOS switches it back and forth for its pictures of the app).
    static func follow(_ look: String, phoneIsLight: Bool?) {
        guard let folder else { return }
        queue.async {
            if let phoneIsLight { phoneWasLight = phoneIsLight }
            paint(folder, look, phoneIsLight: phoneWasLight)
        }
    }

    /// Every kept picture in `folder`, painted for `look`. Returns how many changed.
    @discardableResult
    static func paint(_ folder: URL, _ look: String, phoneIsLight: Bool) -> Int {
        let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.isRegularFileKey])?
            .compactMap { $0 as? URL } ?? []
        var pictures: [(file: URL, picture: Picture)] = []
        for file in files where (try? file.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true {
            guard let written = date(of: file) else { continue }
            if let same = known[file.path], same.written == written {
                pictures.append((file, same.picture))
            } else if let picture = autoreleasepool(invoking: { Picture(file) }) {
                known[file.path] = (written, picture)
                pictures.append((file, picture))
            }
        }
        // Up to build 43 the asset was one black, and iOS can keep those pictures through an update. For Auto all of them
        // then take the look the iPhone has now.
        let unmarked = look == "system" && !pictures.contains { $0.picture.lightPhone }
        var changed = 0
        for (file, picture) in pictures {
            let level = Self.level(unmarked ? (phoneIsLight ? "light" : "dark") : look, lightPhone: picture.lightPhone)
            guard picture.level != level else { continue }
            autoreleasepool {
                guard let data = picture.painted(level), (try? data.write(to: file, options: .atomic)) != nil,
                      let written = date(of: file), let painted = Picture(file) else { return }
                known[file.path] = (written, painted)
                changed += 1
            }
        }
        return changed
    }

    private static func date(of file: URL) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date
    }

    /// The grey of a picture, 0 to 255. iOS keeps one picture for a Light iPhone and one for a Dark one, under names that
    /// don't say which, and Auto needs to know. So each has a shade of its own, too close for the eye: the asset gives a
    /// Light iPhone 6 and a Dark one 0, and what is painted here keeps them apart too. Light is the page's own gray
    /// (`Theme.background`, #F2F2F7); up to build 44 it was white, 255 and 252.
    static func level(_ look: String, lightPhone: Bool) -> Int {
        let light = look == "light" || (look == "system" && lightPhone)
        return light ? (lightPhone ? 244 : 241) : (lightPhone ? 6 : 0)
    }

    /// One kept picture. Nil for anything that isn't one plain near-black or near-white, which is left alone.
    struct Picture {
        let level: Int
        let width: Int, height: Int
        let type: CFString

        var lightPhone: Bool { level < 128 ? level >= 3 : level >= 254 || (243...248).contains(level) }

        init?(_ file: URL) {
            guard let source = CGImageSourceCreateWithURL(file as CFURL, nil) else { return nil }
            self.init(source)
        }

        init?(_ source: CGImageSource) {
            guard let type = CGImageSourceGetType(source), let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
                  let level = Self.level(of: image) else { return nil }
            (self.level, width, height, self.type) = (level, image.width, image.height, type)
        }

        /// The same size and kind of file in another grey; a PNG where the kind can't be written, or reads or draws wrong.
        func painted(_ level: Int) -> Data? {
            guard let canvas = Self.canvas(width, height) else { return nil }
            canvas.setFillColor(red: CGFloat(level) / 255, green: CGFloat(level) / 255, blue: CGFloat(level) / 255, alpha: 1)
            canvas.fill(CGRect(x: 0, y: 0, width: width, height: height))
            guard let image = canvas.makeImage() else { return nil }
            for kind in [type, UTType.png.identifier as CFString] {
                let data = NSMutableData()
                guard let file = CGImageDestinationCreateWithData(data, kind, 1, nil) else { continue }
                CGImageDestinationAddImage(file, image, nil)
                guard CGImageDestinationFinalize(file), let source = CGImageSourceCreateWithData(data as CFData, nil),
                      let back = Picture(source), back.level == level, back.width == width, back.height == height,
                      let shown = CGImageSourceCreateImageAtIndex(source, 0, nil), Self.drawn(shown) == level
                else { continue }
                return data as Data
            }
            return nil
        }

        /// The one grey the picture is filled with, read from its own pixels where they are plain bytes, as in the ones iOS
        /// makes. Otherwise as drawn.
        private static func level(of image: CGImage) -> Int? {
            let alpha = image.alphaInfo, order = image.bitmapInfo.intersection(.byteOrderMask)
            let parts = image.bitsPerPixel / 8
            guard image.bitsPerComponent == 8, !image.bitmapInfo.contains(.floatComponents), alpha != .alphaOnly,
                  parts == 4 ? order == .byteOrder32Little || order == .byteOrder32Big || order == []
                             : (parts == 1 || parts == 3) && order == [] && alpha == .none
            else { return drawn(image) }
            var colors = Array(0..<parts)
            if parts == 4 {
                guard alpha != .none else { return drawn(image) }
                let first = alpha == .first || alpha == .premultipliedFirst || alpha == .noneSkipFirst
                colors.remove(at: first == (order == .byteOrder32Little) ? 3 : 0)
            }
            guard let data = image.dataProvider?.data as Data?,
                  data.count >= (image.height - 1) * image.bytesPerRow + image.width * parts else { return nil }
            return data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) -> Int? in
                plain(image.width, image.height, colors) { x, y, part in Int(bytes[y * image.bytesPerRow + x * parts + part] as UInt8) }
            }
        }

        /// The grey it shows as. Drawn over black and over white: one that lets either through isn't a plain picture.
        static func drawn(_ image: CGImage) -> Int? {
            let side = 24
            let levels = [CGFloat(0), 1].map { under -> Int? in
                guard let canvas = canvas(side, side) else { return nil }
                let whole = CGRect(x: 0, y: 0, width: side, height: side)
                canvas.setFillColor(red: under, green: under, blue: under, alpha: 1)
                canvas.fill(whole)
                canvas.draw(image, in: whole)
                guard let bytes = canvas.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
                return plain(side, side, [0, 1, 2]) { x, y, part in Int(bytes[y * canvas.bytesPerRow + x * 4 + part]) }
            }
            return levels[0] == levels[1] ? levels[0] : nil
        }

        /// The grey at points all over a picture, if they agree and it is near black or near white.
        private static func plain(_ width: Int, _ height: Int, _ parts: [Int], _ grey: (Int, Int, Int) -> Int) -> Int? {
            let points = 24
            var low = 255, high = 0
            for row in 0..<points {
                for column in 0..<points {
                    for part in parts {
                        let value = grey(column * (width - 1) / (points - 1), row * (height - 1) / (points - 1), part)
                        (low, high) = (min(low, value), max(high, value))
                    }
                }
            }
            return high - low <= 1 && (high <= 12 || low >= 238) ? high : nil
        }

        /// With alpha, so that what is painted is written as solid: a skipped byte can be read back as see-through.
        private static func canvas(_ width: Int, _ height: Int) -> CGContext? {
            guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
            return CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        }
    }
}
