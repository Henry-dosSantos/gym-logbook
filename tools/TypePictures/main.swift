// Temporary: measures how SwiftUI spaces letters, and draws before/after pictures. No simulator.
import SwiftUI
import UIKit

setvbuf(stdout, nil, _IONBF, 0)
let mid = Color.white.opacity(0.72)
let tile = Color(red: 28/255, green: 28/255, blue: 30/255)
let orange = Color(red: 1, green: 159/255, blue: 10/255)

@MainActor func image<V: View>(_ v: V, _ scale: CGFloat) -> CGImage? {
    let r = ImageRenderer(content: v.environment(\.colorScheme, .dark))
    r.scale = scale
    return r.cgImage
}

/// The ink's box in points, for white words on black.
@MainActor func ink<V: View>(_ v: V, scale: CGFloat = 8) -> CGRect {
    guard let cg = image(v.foregroundStyle(.white).padding(10).background(.black), scale) else { return .null }
    let w = cg.width, h = cg.height
    var px = [UInt8](repeating: 0, count: w * h)
    let c = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)!
    c.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
    var a = w, b = -1, t = h, d = -1
    for y in 0..<h { for x in 0..<w where px[y * w + x] > 127 { a = min(a, x); b = max(b, x); t = min(t, y); d = max(d, y) } }
    return CGRect(x: CGFloat(a) / scale, y: CGFloat(t) / scale, width: CGFloat(b - a + 1) / scale, height: CGFloat(d - t + 1) / scale)
}
func f(_ x: CGFloat) -> String { String(format: "%.3f", Double(x)) }

@MainActor func measure() {
    for (n, s) in [("largeTitle", UIFont.TextStyle.largeTitle), ("headline", .headline), ("body", .body), ("subheadline", .subheadline), ("footnote", .footnote), ("caption1", .caption1), ("caption2", .caption2)] {
        let u = UIFont.preferredFont(forTextStyle: s); print("STYLE", n, u.pointSize, f(u.lineHeight), u.fontName)
    }
    let word = "HHHHHHHHHHHHHHHHHHHH"
    for design in [Font.Design.default, .rounded] {
        // Shrunk to fit, against the same words set at the size they came out at.
        for (size, room) in [(34.0, 260.0), (34.0, 200.0), (28.0, 200.0), (17.0, 160.0)] as [(CGFloat, CGFloat)] {
            let font = Font.system(size: size, weight: .bold, design: design)
            let full = ink(Text(word).font(font).fixedSize())
            let shrunk = ink(Text(word).font(font).lineLimit(1).minimumScaleFactor(0.2).frame(width: room))
            let now = size * shrunk.height / full.height
            let real = ink(Text(word).font(.system(size: now, weight: .bold, design: design)).fixedSize())
            print("SHRINK", design, size, "to", f(now), "width", f(shrunk.width), "| set at that size", f(real.width), "| as a picture", f(full.width * now / size), "heights", f(shrunk.height), f(real.height))
        }
        let plain = ink(Text(word).font(.system(size: 17, design: design)).fixedSize()).width
        let zero = ink(Text(word).font(.system(size: 17, design: design)).tracking(0).fixedSize()).width
        let more = ink(Text(word).font(.system(size: 17, design: design)).tracking(0.6).fixedSize()).width
        print("TRACKING", design, "none", f(plain), "zero", f(zero), "0.6", f(more), "19 x 0.6 =", 19 * 0.6)
    }
    let two = "H\nH"
    for (n, v) in [("footnote", AnyView(Text(two).font(.footnote))), ("footnote tight", AnyView(Text(two).font(.footnote.leading(.tight)))),
                   ("largeTitle rounded", AnyView(Text(two).font(.largeTitle.bold()).fontDesign(.rounded))),
                   ("largeTitle rounded tight", AnyView(Text(two).font(.largeTitle.bold().leading(.tight)).fontDesign(.rounded)))] {
        let one = ink(AnyView(Text("H").font(n.hasPrefix("foot") ? .footnote : .largeTitle.bold()).fontDesign(n.hasPrefix("foot") ? .default : .rounded)))
        print("PITCH", n, f(ink(v).height - one.height))
    }
    for name in ["Shoulders", "Push", "Pull", "Upper"] {
        let v = Text(name).font(.system(size: 11, weight: .semibold))
        print("CHIP", name, f(ink(v.fixedSize()).width), "condensed", f(ink(v.fontWidth(.condensed).fixedSize()).width), "compressed", f(ink(v.fontWidth(.compressed).fixedSize()).width))
    }
}

struct Pair<A: View, B: View>: View {
    var width: CGFloat = 393
    let a: A, b: B
    init(width: CGFloat = 393, @ViewBuilder a: () -> A, @ViewBuilder b: () -> B) { self.width = width; self.a = a(); self.b = b() }
    var body: some View {
        HStack(alignment: .top, spacing: 24) { side("Now", a); side("After", b) }
            .padding(24).background(Color(white: 0.17)).foregroundStyle(.white)
    }
    func side<V: View>(_ t: String, _ v: V) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(t).font(.title3.weight(.semibold)).foregroundStyle(t == "Now" ? .white.opacity(0.7) : orange)
            v.padding(20).frame(width: width, alignment: .topLeading).background(.black, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        }
    }
}

struct Switch: View {
    let title: String; var on = true
    var body: some View {
        HStack(spacing: 12) {
            Text(title).font(.body.weight(.semibold)).frame(maxWidth: .infinity, alignment: .leading)
            Capsule().fill(on ? .white : Color(white: 0.28)).frame(width: 52, height: 32)
                .overlay(alignment: on ? .trailing : .leading) { Circle().fill(on ? .black : .white).padding(3) }
        }.frame(minHeight: 44)
    }
}
struct Card<C: View>: View {
    var title: String?; let explain: String; var tight = false; var inset: CGFloat = 4; var vertical: CGFloat = 4
    @ViewBuilder let content: C
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title { Text(title).font(.headline).padding(.horizontal, inset) }
            VStack(alignment: .leading, spacing: 0) { content }
                .padding(.horizontal, 16).padding(.vertical, vertical).frame(maxWidth: .infinity, alignment: .leading)
                .background(tile, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            Text(explain).font(tight ? .footnote.leading(.tight) : .footnote).foregroundStyle(mid)
                .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 16)
        }
    }
}
struct RestPage: View {
    let tight: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            Card(explain: "Starts by itself when you log a set, and counts down so you know when to go again.", tight: tight) { Switch(title: "Rest timer") }
            Card(explain: "A notification with your next set when you are out of the app or the screen is off.", tight: tight) { Switch(title: "Notify when rest ends") }
            Card(explain: "One light tap ten seconds before the rest ends, on your iPhone with Dossier on screen and on your Apple Watch.", tight: tight) { Switch(title: "Tap at ten seconds") }
        }
    }
}
struct Choices: View {
    let names: [String]; let picked: Int
    var body: some View {
        HStack(spacing: 8) {
            ForEach(names.indices, id: \.self) { i in
                Text(names[i]).font(.subheadline.weight(.semibold)).foregroundStyle(i == picked ? .black : .white)
                    .frame(maxWidth: .infinity, minHeight: 44).background(i == picked ? .white : Color(white: 0.2), in: Capsule())
            }
        }
    }
}
struct TitledPage: View {
    let inset: CGFloat
    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            Card(title: "Weight", explain: "Your log keeps every number as you typed it.", inset: inset, vertical: 16) { Choices(names: ["Pounds", "Kilograms"], picked: 0) }
            Card(title: "Speed", explain: "For the treadmill, the bike and runs outside.", inset: inset, vertical: 16) { Choices(names: ["mph", "km/h"], picked: 0) }
        }
    }
}
struct NamePage: View {
    let factor: CGFloat?
    var body: some View {
        VStack(alignment: .leading, spacing: 28) { name("Incline Dumbbell Bench Press"); name("Single Arm Cable Lateral Raises") }
    }
    @ViewBuilder func name(_ s: String) -> some View {
        let t = Text(s).font(.largeTitle.bold()).fontDesign(.rounded).fixedSize(horizontal: false, vertical: true)
        if let factor {
            if #available(iOS 26, macCatalyst 26, *) { t.lineHeight(.multiple(factor: factor)) } else { t }
        } else { t }
    }
}
extension View { @ViewBuilder func digits(_ even: Bool) -> some View { if even { monospacedDigit() } else { self } } }
struct NumbersPage: View {
    let even: Bool
    let weeks = [("Dec 11, 2026", ["115 × 11", "115 × 10", "111 × 11"]), ("Dec 4, 2026", ["110 × 11", "110 × 11", "110 × 10"])]
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) { big("111", "lb"); big("11", "REPS") }
            ForEach(weeks, id: \.0) { w in
                VStack(alignment: .leading, spacing: 10) {
                    Text(w.0).font(.headline)
                    HStack(spacing: 6) {
                        ForEach(w.1.indices, id: \.self) { i in
                            Text(w.1[i]).font(.subheadline.weight(.medium)).digits(even)
                                .padding(.horizontal, 12).padding(.vertical, 4).background(.white.opacity(0.1), in: Capsule())
                        }
                    }
                }.padding(.horizontal, 18).padding(.vertical, 16).frame(maxWidth: .infinity, alignment: .leading)
                    .background(tile, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            }
        }
    }
    func big(_ n: String, _ u: String) -> some View {
        VStack(spacing: 6) {
            Text(u).font(.footnote.weight(.bold))
            Text(n).font(.system(size: 80, weight: .bold, design: .rounded)).digits(even).frame(height: 84)
        }.padding(.vertical, 12).frame(maxWidth: .infinity).background(tile, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
    }
}
struct WeekPage: View {
    let condensed: Bool
    let days: [(String, Int, String, Color)] = [("S", 13, "Rest", .clear), ("M", 14, "Push", .blue), ("T", 15, "Pull", .red), ("W", 16, "Shoulders", .purple), ("T", 17, "Legs", .green), ("F", 18, "Upper", .orange), ("S", 19, "Rest", .clear)]
    var body: some View {
        HStack(spacing: 6) {
            ForEach(days.indices, id: \.self) { i in
                let d = days[i]
                VStack(spacing: 5) {
                    Text(d.0).font(.caption.weight(.medium))
                    Text("\(d.1)").font(.body.bold()).fontDesign(.rounded)
                    if d.2 == "Rest" {
                        Text("Rest").foregroundStyle(mid).padding(.vertical, 2).font(.caption2.weight(.semibold)).fontWidth(condensed ? .condensed : .standard)
                    } else {
                        Text(d.2).lineLimit(1).minimumScaleFactor(0.5).font(.caption2.weight(.semibold)).fontWidth(condensed ? .condensed : .standard)
                            .padding(.horizontal, condensed ? 3 : 5).padding(.vertical, 2)
                            .background(d.3.opacity(0.85), in: Capsule()).padding(.horizontal, condensed ? 0 : 2)
                    }
                }.frame(maxWidth: .infinity, minHeight: 80).background(tile, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
        }
    }
}

@MainActor func save<V: View>(_ name: String, _ v: V) {
    guard let cg = image(v, 2), let png = UIImage(cgImage: cg).pngData() else { print("NO PICTURE", name); return }
    print("PNGBEGIN \(name)")
    let s = png.base64EncodedString()
    var i = s.startIndex
    while i < s.endIndex { let e = s.index(i, offsetBy: 4000, limitedBy: s.endIndex) ?? s.endIndex; print("PNG:" + s[i..<e]); i = e }
    print("PNGEND \(name)")
}

@MainActor func run() {
    measure()
    save("A-descriptions", Pair { RestPage(tight: false) } b: { RestPage(tight: true) })
    save("B-long-names", Pair { NamePage(factor: nil) } b: { NamePage(factor: 1.05) })
    save("C-digits", Pair { NumbersPage(even: true) } b: { NumbersPage(even: false) })
    save("D-titles", Pair { TitledPage(inset: 4) } b: { TitledPage(inset: 16) })
    save("E-week", Pair { WeekPage(condensed: false) } b: { WeekPage(condensed: true) })
}
MainActor.assumeIsolated { run() }
exit(0)
