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

@MainActor func apple() {
    func m(_ n: String, _ c: UIListContentConfiguration) {
        let i = c.directionalLayoutMargins
        print("LIST", n, "margins", i.top, i.leading, i.bottom, i.trailing, "image to text", c.imageToTextPadding, "text to value", c.textToSecondaryTextHorizontalPadding, "text to subtitle", c.textToSecondaryTextVerticalPadding, "font", c.textProperties.font.pointSize, c.textProperties.font.fontName, "second", c.secondaryTextProperties.font.pointSize)
        var x = c; x.text = "Row"
        let v = x.makeContentView(); let s = v.systemLayoutSizeFitting(CGSize(width: 370, height: 0), withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel)
        print("  height", s.height)
    }
    m("cell", .cell()); m("valueCell", .valueCell()); m("subtitleCell", .subtitleCell()); m("header", .header()); m("prominent", .prominentInsetGroupedHeader()); m("footer", .footer())
    for (n, size) in [("mini", UIButton.Configuration.Size.mini), ("small", .small), ("medium", .medium), ("large", .large)] {
        for (k, base) in [("filled", UIButton.Configuration.filled()), ("glass", .glass()), ("prominentGlass", .prominentGlass())] {
            var c = base; c.title = "Start"; c.image = UIImage(systemName: "play.fill"); c.buttonSize = size
            let b = UIButton(configuration: c); let s = b.intrinsicContentSize; let i = c.contentInsets
            print("BUTTON", k, n, "size", s.width, s.height, "insets", i.top, i.leading, i.bottom, i.trailing, "image padding", c.imagePadding)
        }
    }
    let sw = UISwitch().intrinsicContentSize, seg = UISegmentedControl(items: ["lb", "kg"]).intrinsicContentSize, st = UIStepper().intrinsicContentSize
    print("SWITCH", sw, "SEGMENTED", seg, "STEPPER", st, "SEARCH", UISearchBar().intrinsicContentSize, "FIELD", UITextField().intrinsicContentSize)
    print("DEVICE", UIDevice.current.userInterfaceIdiom.rawValue, UIDevice.current.systemVersion)
}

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


extension View { @ViewBuilder func digits(_ even: Bool) -> some View { if even { monospacedDigit() } else { self } } }


struct Look { var page: Color, tile: Color, ink: Color, on: Color, mid: Color, line: Color, glass: Color }
let darkLook = Look(page: .black, tile: Color(red: 28/255, green: 28/255, blue: 30/255), ink: .white, on: .black, mid: .white.opacity(0.72), line: .white.opacity(0.15), glass: Color(white: 0.15))
let lightLook = Look(page: Color(red: 242/255, green: 242/255, blue: 247/255), tile: .white, ink: .black, on: .white, mid: .black.opacity(0.72), line: .black.opacity(0.12), glass: .white)
nonisolated(unsafe) var L = darkLook
let greenDay = Color(red: 82/255, green: 172/255, blue: 124/255), blueDay = Color(red: 130/255, green: 208/255, blue: 1), orangeDay = Color(red: 217/255, green: 128/255, blue: 40/255), purpleDay = Color(red: 176/255, green: 140/255, blue: 240/255)

/// The numbers a page is drawn with.
struct Spec {
    var after = false
    var margin: CGFloat { after ? 16 : 20 }
    var inset: CGFloat { after ? 20 : 18 }
}

struct RR: ViewModifier { let r: CGFloat, c: Color
    func body(content: Content) -> some View { content.background(c, in: RoundedRectangle(cornerRadius: r, style: .continuous)) } }
extension View {
    func tiled(_ r: CGFloat = 26, _ c: Color? = nil) -> some View { modifier(RR(r: r, c: c ?? L.tile)) }
    func rounded(_ s: CGFloat, _ w: Font.Weight = .bold) -> some View { font(.system(size: s, weight: w, design: .rounded)) }
}

/// A 6.3 inch iPhone (402 x 874): the clock, the page, the tab bar where they stand on Henry's.
struct Phone<C: View>: View {
    var tab = 0
    var five = false
    var names: [(String, String)] { five ? [("house", "Today"), ("dumbbell", "Workout"), ("calendar", "History"), ("chart.xyaxis.line", "Progress"), ("gearshape", "Settings")] : [("house", "Today"), ("calendar", "History"), ("chart.xyaxis.line", "Progress"), ("gearshape", "Settings")] }
    @ViewBuilder let content: C
    var body: some View {
        ZStack(alignment: .top) {
            L.page
            HStack {
                Text("9:41").font(.system(size: 17, weight: .semibold)).padding(.leading, 34)
                Spacer()
                HStack(spacing: 6) { Image(systemName: "cellularbars"); Image(systemName: "wifi"); Image(systemName: "battery.100") }.font(.system(size: 16)).padding(.trailing, 26)
            }.padding(.top, 21)
            content.frame(width: 402, height: 695, alignment: .top).clipped().padding(.top, 62)
            HStack(spacing: 0) {
                ForEach(Array(names.enumerated()), id: \.offset) { i, n in
                    VStack(spacing: 3) { Image(systemName: n.0).font(.system(size: 22, weight: .medium)).frame(height: 26); Text(n.1).font(.system(size: 10, weight: .semibold)) }
                        .frame(maxWidth: .infinity, minHeight: 54).background { if i == tab { Capsule().fill(L.ink.opacity(0.1)) } }
                }
            }.padding(4).frame(width: 360, height: 62).background(L.glass, in: Capsule()).overlay(Capsule().strokeBorder(L.line, lineWidth: 0.7)).padding(.top, 757)
        }
        .foregroundStyle(L.ink).frame(width: 402, height: 874).clipShape(RoundedRectangle(cornerRadius: 54, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 54, style: .continuous).strokeBorder(Color(white: 0.35), lineWidth: 1))
    }
}
struct Phones: View {
    let a: AnyView, b: AnyView
    var body: some View {
        HStack(alignment: .top, spacing: 28) {
            VStack(spacing: 14) { Text("Now").font(.system(size: 24, weight: .semibold)).foregroundStyle(.white.opacity(0.7)); a }
            VStack(spacing: 14) { Text("After").font(.system(size: 24, weight: .semibold)).foregroundStyle(orange); b }
        }.padding(28).background(Color(white: 0.2))
    }
}

struct Solid: View { let t: String, s: String?, h: CGFloat, r: CGFloat
    var body: some View {
        HStack(spacing: 8) { if let s { Image(systemName: s) }; Text(t) }.font(.system(size: 20, weight: .semibold, design: .rounded)).foregroundStyle(L.on)
            .frame(maxWidth: .infinity, minHeight: h).tiled(r, L.ink) } }
struct Glass: View { let t: String, s: String, h: CGFloat, r: CGFloat; var size: CGFloat = 17
    var body: some View {
        HStack(spacing: 8) { Image(systemName: s); Text(t) }.font(.system(size: size, weight: .semibold, design: .rounded))
            .frame(maxWidth: .infinity, minHeight: h).tiled(r, L.glass).overlay(RoundedRectangle(cornerRadius: r, style: .continuous).strokeBorder(L.line, lineWidth: 0.7)) } }
struct Pill: View { let t: String; var planned = false
    var body: some View { Text(t).font(.subheadline.weight(.medium).monospacedDigit()).padding(.horizontal, 12).padding(.vertical, 4)
        .background { if !planned { Capsule().fill(L.ink.opacity(0.1)) } }.overlay { if planned { Capsule().strokeBorder(L.mid, lineWidth: 1) } } } }
struct Line: View { var body: some View { Rectangle().fill(L.line).frame(height: 0.5) } }

struct Week: View {
    let s: Spec; let tall: CGFloat; let today: Int; let done: Bool
    let days: [(String, Int, String, Color, Bool)] = [("S", 13, "Rest", .clear, true), ("M", 14, "Legs", greenDay, true), ("T", 15, "Pull", blueDay, true), ("W", 16, "Shoulders", purpleDay, true), ("T", 17, "Push", orangeDay, true), ("F", 18, "Rest", .clear, true), ("S", 19, "Upper", greenDay, false)]
    var body: some View {
        HStack(spacing: 4) {
            ForEach(days.indices, id: \.self) { i in
                let d = days[i], isToday = i == today
                let ground = isToday ? L.ink : L.tile, ink = isToday ? L.on : L.ink
                VStack(spacing: s.after ? 4 : 5) {
                    Text(d.0).font(.caption.weight(.medium))
                    Text("\(d.1)").font(.body.bold()).fontDesign(.rounded)
                    if d.2 == "Rest" { Text("Rest").foregroundStyle(isToday ? L.on : L.mid).padding(.vertical, 2) }
                    else {
                        let filled = i < today || (isToday && done)
                        Text(i == today ? "Push" : d.2).lineLimit(1).minimumScaleFactor(0.5).fontWidth(s.after ? .condensed : .standard)
                            .foregroundStyle(filled ? .black : i == today ? ink : L.ink)
                            .padding(.horizontal, s.after ? 3 : 5).padding(.vertical, 2).frame(minHeight: s.after ? 18 : nil)
                            .background { if filled { Capsule().fill(i == today ? orangeDay : d.3) } else { Capsule().strokeBorder(i == today ? orangeDay : d.3, lineWidth: 1.5) } }
                            .padding(.horizontal, s.after ? 1 : 2)
                    }
                }
                .font(.caption2.weight(.semibold)).foregroundStyle(ink)
                .frame(maxWidth: .infinity, minHeight: tall).tiled(18, ground)
            }
        }
    }
}

struct Title: View { let t: String; let s: Spec; var beside: AnyView? = nil
    var body: some View {
        HStack(spacing: 8) {
            // Now: as large as fits, so its size follows the name. After: one size, its first stem over the cards' words.
            Text(t).rounded(s.after ? 44 : 57).lineLimit(1).minimumScaleFactor(0.35)
            Spacer(minLength: 0)
            if let beside { beside }
        }.padding(.leading, s.after ? 1 : 0)
    }
}
struct Tools: View { var body: some View { HStack(spacing: 8) { ForEach(["dumbbell.fill", "gauge.with.needle"], id: \.self) { n in Image(systemName: n).font(.system(size: 17, weight: .semibold)).frame(width: 44, height: 44).background(L.glass, in: Circle()).overlay(Circle().strokeBorder(L.line, lineWidth: 0.7)) } } } }

struct Before: View {
    let s: Spec; let name: String
    let plan: [(String, [String])] = [("Bench", ["185 × 5", "185 × 5", "185 × 5"]), ("Incline Dumbbell Press", ["70 × 8", "70 × 8"]), ("Lateral Raises", ["25 × 12", "25 × 12", "25 × 12"]), ("Triceps Pushdown", ["60 × 10", "60 × 10"])]
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Title(t: name, s: s, beside: AnyView(Tools()))
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: s.after ? .firstTextBaseline : .center) { Text("Plan").font(.headline).fontDesign(.rounded); Spacer(); Text("4 exercises · lb").font(.subheadline.weight(.medium)).foregroundStyle(L.mid) }
                    .padding(.bottom, s.after ? 12 : 10)
                ForEach(plan.indices, id: \.self) { i in
                    Line()
                    HStack(alignment: .firstTextBaseline) { Text(plan[i].0).font(.body.weight(.medium)); Spacer(); Text("\(plan[i].1.count) sets").font(.subheadline).foregroundStyle(L.mid) }
                        .padding(.top, s.after ? 9 : 11)
                    HStack(spacing: 8) { ForEach(plan[i].1.indices, id: \.self) { Pill(t: plan[i].1[$0], planned: true) } }
                        .padding(.top, s.after ? 6 : 7).padding(.bottom, i == plan.count - 1 ? 8 : s.after ? 14 : 12)
                }
            }
            .padding(.horizontal, s.inset).padding(.top, s.after ? 16 : 13).padding(.bottom, s.after ? 12 : 5).tiled().padding(.top, s.after ? 16 : 12)
            Spacer(minLength: 12)
            Week(s: s, tall: 80, today: 4, done: false)
            HStack(spacing: s.after ? 8 : 10) {
                if s.after { Glass(t: "Edit plan", s: "square.and.pencil", h: 48, r: 24); Glass(t: "Log cardio", s: "waveform.path.ecg", h: 48, r: 24) }
                else { ForEach([("Edit plan", "square.and.pencil"), ("Log cardio", "waveform.path.ecg")], id: \.0) { x in HStack(spacing: 9) { Image(systemName: x.1).font(.title3.weight(.medium)); Text(x.0).font(.callout.weight(.semibold)) }.frame(maxWidth: .infinity, minHeight: 48).tiled(18) } }
            }.padding(.top, s.after ? 16 : 14)
            Solid(t: "Start \(name)", s: "play.fill", h: s.after ? 60 : 66, r: 30).padding(.top, s.after ? 8 : 10)
        }.padding(.horizontal, s.margin).padding(.top, 8).padding(.bottom, s.after ? 16 : 10)
    }
}

struct During: View {
    let s: Spec
    let left = [("Incline Dumbbell Press", "1 set left"), ("Lateral Raises", "3 × 12"), ("Triceps Pushdown", "2 × 10"), ("Cable Flies", "3 × 12")]
    func tile(_ a: String, _ v: String, _ u: String, _ d: String) -> some View {
        VStack(alignment: .leading, spacing: s.after ? 2 : 4) {
            Text(a).font(.subheadline.weight(.medium)).foregroundStyle(L.mid)
            HStack(alignment: .firstTextBaseline, spacing: 0) { Text(v).rounded(44); Text(u).font(.system(.title2, design: .rounded).weight(.semibold)).foregroundStyle(L.mid) }
            Text(d).font(.footnote.weight(.medium)).foregroundStyle(L.mid)
        }.padding(.horizontal, s.inset).padding(.vertical, s.after ? 16 : 15).frame(maxWidth: .infinity, alignment: .leading).tiled(s.after ? 26 : 22)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) { Title(t: "Push", s: s); Text("Thu, Dec 17").font(.subheadline.weight(.semibold)).foregroundStyle(L.mid) }
            Text("In progress · started 6:10 PM").font(.subheadline.weight(.medium)).padding(.top, s.after ? 0 : 4)
            HStack(spacing: s.after ? 8 : 10) { tile("Time", "42", " min", "since 6:10 PM"); tile("Sets", "7", " of 14", "50% done") }.padding(.top, s.after ? 16 : 20)
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: s.after ? .firstTextBaseline : .center) { Text("Still to do").font(.headline); Spacer(); Text("9 sets").font(.subheadline.weight(.medium)).foregroundStyle(L.mid) }.frame(minHeight: s.after ? 52 : 44)
                ForEach(left.indices, id: \.self) { i in
                    Line()
                    HStack(spacing: 8) {
                        if i == 0 { Circle().fill(orange).frame(width: 8, height: 8) }
                        Text(left[i].0).font(.body.weight(.medium)); Spacer()
                        if i == 0 { Text(left[i].1).font(.subheadline).foregroundStyle(L.mid) }
                        else { Text(left[i].1).font(.subheadline.weight(.medium)).monospacedDigit().foregroundStyle(L.mid).padding(.horizontal, s.after ? 12 : 9).padding(.vertical, s.after ? 4 : 3).overlay(Capsule().strokeBorder(L.mid, lineWidth: 1)) }
                    }.frame(minHeight: s.after ? 52 : 46)
                }
            }.padding(.horizontal, s.inset).padding(.top, s.after ? 0 : 4).padding(.bottom, s.after ? 0 : 6).tiled().padding(.top, s.after ? 16 : 14)
            Spacer(minLength: 0)
            Week(s: s, tall: 80, today: 4, done: false)
            Solid(t: "Back to workout", s: "play.fill", h: s.after ? 60 : 68, r: 30).padding(.top, s.after ? 16 : 14)
        }.padding(.horizontal, s.margin).padding(.top, s.after ? 8 : 10).padding(.bottom, s.after ? 16 : 10)
    }
}

struct Finished: View {
    let s: Spec
    let done: [(String, [String])] = [("Bench", ["185 × 5", "185 × 5", "190 × 4"]), ("Incline Dumbbell Press", ["70 × 8", "70 × 9"]), ("Lateral Raises", ["25 × 12", "25 × 11", "25 × 11"]), ("Triceps Pushdown", ["60 × 11"])]
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Title(t: "Push", s: s)
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: s.after ? .firstTextBaseline : .center) {
                    HStack(spacing: 8) { Image(systemName: "checkmark.circle.fill"); Text("Completed") }.font(.title3.bold()).foregroundStyle(orange)
                    Spacer(); Text("4 exercises · lb").font(.subheadline.weight(.medium)).foregroundStyle(L.mid)
                }.frame(minHeight: s.after ? 52 : 44)
                ForEach(done.indices, id: \.self) { i in
                    Line()
                    HStack(alignment: .firstTextBaseline) { Text(done[i].0).font(.body.weight(.medium)); Spacer(); Text("\(done[i].1.count) \(done[i].1.count == 1 ? "set" : "sets")").font(.subheadline).foregroundStyle(L.mid) }.padding(.top, s.after ? 8 : 9)
                    HStack(spacing: 8) { ForEach(done[i].1.indices, id: \.self) { Pill(t: done[i].1[$0]) } }
                        .padding(.top, 6).padding(.bottom, i == done.count - 1 ? (s.after ? 20 : 9) : s.after ? 13 : 9)
                }
            }.padding(.horizontal, s.inset).padding(.top, s.after ? 0 : 4).padding(.bottom, s.after ? 0 : 2).tiled().padding(.top, s.after ? 12 : 14)
            Spacer(minLength: 14)
            Week(s: s, tall: 80, today: 4, done: true)
            Solid(t: "Continue workout", s: "play.fill", h: s.after ? 60 : 56, r: s.after ? 30 : 21).padding(.top, s.after ? 16 : 14)
            HStack(spacing: s.after ? 8 : 10) { Glass(t: "New workout", s: "plus", h: s.after ? 48 : 46, r: s.after ? 24 : 18); Glass(t: "Log cardio", s: "waveform.path.ecg", h: s.after ? 48 : 46, r: s.after ? 24 : 18) }.padding(.top, s.after ? 8 : 10)
        }.padding(.horizontal, s.margin).padding(.top, 8).padding(.bottom, s.after ? 16 : 12)
    }
}

struct SettingsPage: View {
    let s: Spec
    func sw(_ t: String, _ e: String, _ on: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Text(t).font(s.after ? .body.weight(.medium) : .body.weight(.semibold)); Spacer()
                Capsule().fill(on ? L.ink : L.ink.opacity(0.28)).frame(width: s.after ? 63 : 52, height: s.after ? 28 : 32).overlay(alignment: on ? .trailing : .leading) {
                    if s.after { Capsule().fill(on ? L.on : .white).frame(width: 37, height: 24).padding(2) } else { Circle().fill(on ? L.on : .white).padding(3) } }
            }.frame(minHeight: s.after ? 52 : 44).padding(.vertical, s.after ? 0 : 4).padding(.leading, s.after ? 20 : 16).padding(.trailing, s.after ? 18 : 16).tiled()
            Text(e).font(s.after ? .footnote.leading(.tight) : .footnote).foregroundStyle(L.mid).fixedSize(horizontal: false, vertical: true).padding(.horizontal, s.after ? 20 : 16)
        }
    }
    func pick(_ t: String, _ e: String, _ n: [String]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(t).font(.headline).padding(.horizontal, s.after ? 20 : 4)
            HStack(spacing: 8) { ForEach(n.indices, id: \.self) { i in Text(n[i]).font(.subheadline.weight(.semibold)).foregroundStyle(i == 0 ? L.on : L.ink).frame(maxWidth: .infinity, minHeight: 44).background(i == 0 ? L.ink : L.ink.opacity(0.12), in: Capsule()) } }
                .padding(s.after ? 4 : 16).background(L.tile, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            Text(e).font(s.after ? .footnote.leading(.tight) : .footnote).foregroundStyle(L.mid).fixedSize(horizontal: false, vertical: true).padding(.horizontal, s.after ? 20 : 16)
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: s.after ? 28 : 24) {
            sw("Rest timer", "Starts by itself when you log a set, and counts down so you know when to go again.", true)
            sw("Notify when rest ends", "A notification with your next set when you are out of the app or the screen is off.", true)
            sw("Tap at ten seconds", "One light tap ten seconds before the rest ends, on your iPhone with Dossier on screen and on your Apple Watch.", false)
            pick("Weight", "Shows every weight in the unit you pick.", ["Pounds", "Kilograms"])
            pick("Cardio speed", "The speed and pace shown for cardio.", ["mph", "km/h"])
        }.padding(.horizontal, s.margin).padding(.top, 60)
        .overlay(alignment: .top) { Text("Rest timer").font(.headline).frame(height: 44) }
        .overlay(alignment: .topLeading) { Image(systemName: "chevron.left").font(.system(size: 20, weight: .semibold)).frame(width: 44, height: 44).background(L.glass, in: Circle()).padding(.leading, s.margin) }
    }
}

struct Lift: View {
    let s: Spec
    func big(_ u: String, _ n: String) -> some View {
        VStack(spacing: 6) {
            Text(u).font(.footnote.weight(.bold)).frame(minHeight: 44).padding(.top, 4)
            Text(n).rounded(61).digits(!s.after).frame(height: 76)
            HStack(spacing: 8) { ForEach(["minus", "plus"], id: \.self) { Image(systemName: $0).font(.headline).frame(maxWidth: .infinity, minHeight: 58).tiled(24, L.ink.opacity(0.1)) } }.padding([.horizontal, .bottom], 10)
        }.frame(maxWidth: .infinity).tiled(36)
    }
    @ViewBuilder var name: some View {
        let t = Text("Incline Dumbbell Bench Press").font(.largeTitle.bold()).fontDesign(.rounded).fixedSize(horizontal: false, vertical: true)
        if s.after, #available(iOS 26, macCatalyst 26, *) { t.lineHeight(.multiple(factor: 1.05)) } else { t }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center) { name; Spacer(minLength: 0); HStack(spacing: 4) { ForEach(["function", "chart.xyaxis.line"], id: \.self) { Image(systemName: $0).font(.system(size: 15, weight: .semibold)).frame(width: 40, height: 40).background(L.tile, in: Circle()) } } }
            Text("Exercise 2 of 4").font(.subheadline).foregroundStyle(L.mid).padding(.top, s.after ? 8 : 4)
            HStack(spacing: s.after ? 8 : 12) { big("lb", "115"); big("REPS", "11") }.padding(.top, 16)
            HStack { ForEach([("Best at 115", "115 × 10"), ("Range", "8–12"), ("Est. 1RM", "157 lb")], id: \.0) { x in VStack(spacing: 2) { Text(x.0).font(.footnote).foregroundStyle(L.mid); Text(x.1).font(.subheadline.weight(.semibold)).digits(!s.after).padding(.horizontal, 12).padding(.vertical, 4).background { if x.0 == "Range" { Capsule().fill(L.ink.opacity(0.1)) } } }.frame(maxWidth: .infinity) } }.padding(.vertical, s.after ? 16 : 12)
            Solid(t: "Log set", s: nil, h: 60, r: s.after ? 30 : 22)
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) { Text("Dec 11, 2026").font(.headline); Spacer(); Text("Push · lb").font(.subheadline).foregroundStyle(L.mid) }
                HStack(spacing: s.after ? 8 : 6) { ForEach(["115 × 11", "115 × 10", "111 × 11"], id: \.self) { Text($0).font(.subheadline.weight(.medium)).digits(!s.after).padding(.horizontal, 12).padding(.vertical, 4).background(L.ink.opacity(0.1), in: Capsule()) } }
            }.padding(.horizontal, s.inset).padding(.vertical, 16).tiled().padding(.top, s.after ? 16 : 12)
        }.padding(.horizontal, s.margin).padding(.top, 60)
        .overlay(alignment: .top) {
            HStack(spacing: 8) {
                HStack(spacing: 6) { Image(systemName: "timer"); Text("1:24").monospacedDigit() }.font(.system(size: 17, weight: .semibold)).padding(.horizontal, 14).frame(height: 44).background(L.glass, in: Capsule())
                Spacer()
                Text("Finish").font(.system(size: 17, weight: .semibold)).padding(.horizontal, 16).frame(height: 44).background(L.glass, in: Capsule())
            }.padding(.horizontal, 16)
        }
    }
}

struct Spark: View { let v: [CGFloat]
    var body: some View { GeometryReader { g in
        let pts = v.indices.map { CGPoint(x: g.size.width * CGFloat($0) / CGFloat(v.count - 1), y: g.size.height * (1 - v[$0])) }
        Path { $0.addLines(pts) }.stroke(L.ink, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        Circle().fill(orange).frame(width: 7, height: 7).position(pts.last!)
    } } }

struct ProgressPage: View {
    let s: Spec
    func round(_ n: String) -> some View { Image(systemName: n).font(.system(size: 17, weight: .semibold)).frame(width: 44, height: 44).background(L.tile, in: Circle()) }
    func goal(_ n: String, _ g: String, _ now: String, _ pace: String, _ at: CGFloat) -> some View {
        VStack(spacing: s.after ? 12 : 10) {
            HStack(alignment: .firstTextBaseline) { Text(n).font(.body.weight(.semibold)); Spacer(); Text(g).font(.subheadline.weight(.semibold)) }
            GeometryReader { p in ZStack(alignment: .leading) { Capsule().fill(L.ink.opacity(0.15)).frame(height: 3); Capsule().fill(L.ink).frame(width: p.size.width * at, height: 3); Circle().fill(orange).frame(width: 14, height: 14).offset(x: p.size.width * at - 7) }.frame(height: 14) }.frame(height: 14)
            HStack(alignment: .firstTextBaseline) { Text(now).font(.subheadline.weight(.medium)); Spacer(); Text(pace).font(.subheadline).foregroundStyle(L.mid) }
        }.padding(.vertical, s.after ? 16 : 13)
    }
    func pin(_ n: String, _ l: String, _ v: [CGFloat]) -> some View {
        VStack(alignment: .leading, spacing: s.after ? 4 : 6) {
            Text(n).font(.subheadline.bold()); Text(l).font(s.after ? .footnote : .caption).foregroundStyle(L.mid); Spacer(minLength: 0); Spark(v: v).frame(height: 36)
        }.frame(maxWidth: .infinity, minHeight: 96, alignment: .topLeading).padding(s.after ? 16 : 13).tiled(s.after ? 26 : 18)
    }
    var body: some View {
        let head: CGFloat = s.after ? 20 : 0
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) { Text("Progress").rounded(34).padding(.leading, 0); Spacer(); round("plus.forwardslash.minus"); round("pin") }
            HStack(spacing: 8) {
                HStack(spacing: 8) { Image(systemName: "magnifyingglass"); Text("Search exercises").foregroundStyle(L.mid); Spacer() }.font(.body).padding(.horizontal, s.after ? 20 : 14).frame(height: s.after ? 44 : 46).background(L.tile, in: Capsule())
                HStack(spacing: 8) { Image(systemName: "slider.horizontal.3"); Text("Filters") }.font(.subheadline.weight(.semibold)).padding(.horizontal, 16).frame(height: s.after ? 44 : 46).background(L.tile, in: Capsule())
            }.padding(.top, s.after ? 16 : 14)
            Text("Goals").font(.headline).padding(.leading, head).padding(.top, s.after ? 24 : 16).padding(.bottom, s.after ? 8 : 12)
            VStack(spacing: 0) { goal("Bench", "245 lb × 1", "205 × 4 now", "On pace", 0.45); Line(); goal("Chin Ups", "90 lb × 1", "70 × 3 now", "On pace", 0.6) }.padding(.horizontal, s.after ? 20 : 16).tiled()
            Label("Pinned", systemImage: "pin.fill").font(.headline).padding(.leading, head).padding(.top, s.after ? 24 : 16).padding(.bottom, s.after ? 8 : 12)
            HStack(spacing: s.after ? 8 : 10) { pin("Squat", "245 lb for 5 reps", [0.2, 0.35, 0.3, 0.5, 0.6, 0.55, 0.8]); pin("Lat Pulldown", "140 lb for 10 reps", [0.3, 0.2, 0.45, 0.4, 0.65, 0.7, 0.75]) }
            HStack(alignment: .firstTextBaseline) { Text("By muscle group").font(.headline); Spacer(); Text("24 exercises").font(.subheadline).foregroundStyle(L.mid) }.padding(.horizontal, head).padding(.top, s.after ? 24 : 18).padding(.bottom, s.after ? 8 : 10)
            HStack { Text("Chest").font(.body.weight(.semibold)); Spacer(); Text("6").font(.subheadline).foregroundStyle(L.mid); Image(systemName: "chevron.down").font(.footnote.bold()).foregroundStyle(L.mid) }.padding(.horizontal, s.after ? 20 : 16).frame(height: 52).tiled()
        }.padding(.horizontal, s.margin).padding(.top, 8)
    }
}

struct HistoryPage: View {
    let s: Spec
    let done: [(String, [String])] = [("Squat", ["245 × 5", "245 × 5", "245 × 4"]), ("Leg Press", ["360 × 10", "360 × 9"]), ("Calf Raises", ["180 × 12"])]
    let marks: [Int: Color] = [1: orangeDay, 2: blueDay, 4: greenDay, 7: orangeDay, 8: blueDay, 10: greenDay, 11: orangeDay, 14: greenDay, 15: blueDay, 16: orangeDay]
    var calendar: some View {
        VStack(spacing: 2) {
            HStack { Image(systemName: "chevron.left").frame(width: 44, height: 44); Spacer(); HStack(spacing: 6) { Text("December 2026"); Image(systemName: "chevron.down").font(.footnote.bold()) }; Spacer(); Image(systemName: "chevron.right").frame(width: 44, height: 44) }.font(.headline)
            HStack(spacing: 4) { ForEach(["S", "M", "T", "W", "T", "F", "S"].indices, id: \.self) { Text(["S", "M", "T", "W", "T", "F", "S"][$0]).font(.footnote.weight(.bold)).frame(maxWidth: .infinity) } }
            ForEach(0..<5, id: \.self) { w in
                HStack(spacing: 4) { ForEach(0..<7, id: \.self) { d in
                    let n = w * 7 + d - 1
                    ZStack { if n >= 1 && n <= 31 {
                        if let c = marks[n] { Circle().fill(c).frame(width: 36, height: 36) }
                        if n == 14 { Circle().strokeBorder(L.ink, lineWidth: 2.5).frame(width: 43, height: 43) }
                        Text("\(n)").font(.body.weight(.semibold)).fontDesign(.rounded).foregroundStyle(marks[n] != nil ? .black : L.mid)
                    } }.frame(maxWidth: .infinity).frame(height: 44)
                } }
            }
        }.padding(.horizontal, 10).padding(.vertical, 8).tiled()
    }
    var rows: some View {
        ForEach(done.indices, id: \.self) { i in
            Line()
            HStack(alignment: .firstTextBaseline) { Text(done[i].0).font(s.after ? .body.weight(.medium) : .body.weight(.semibold)); Spacer(); Text("\(done[i].1.count) \(done[i].1.count == 1 ? "set" : "sets")").font(.subheadline).foregroundStyle(L.mid) }.padding(.top, s.after ? 8 : 12)
            HStack(spacing: s.after ? 8 : 7) { ForEach(done[i].1.indices, id: \.self) { Pill(t: done[i].1[$0]) } }.padding(.top, s.after ? 6 : 8).padding(.bottom, s.after ? 13 : 12)
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("History").rounded(34)
            calendar.padding(.top, s.after ? 16 : 14)
            if s.after {
                HStack(alignment: .firstTextBaseline) { Text("Monday, Dec 14").font(.headline); Spacer(); Text("Completed").font(.subheadline).foregroundStyle(L.mid) }.padding(.horizontal, 20).padding(.top, 24).padding(.bottom, 8)
                VStack(alignment: .leading, spacing: 0) {
                    Text("Legs").font(.title2.bold()).fontDesign(.rounded).frame(minHeight: 52)
                    rows
                }.padding(.horizontal, 20).tiled()
            } else {
                Text("Monday, Dec 14").font(.subheadline.weight(.medium)).foregroundStyle(L.mid).padding(.top, 18)
                HStack(alignment: .lastTextBaseline) { Text("Legs").font(.title2.bold()).fontDesign(.rounded); Spacer(); Text("Completed").font(.subheadline).foregroundStyle(L.mid) }.padding(.top, 8).padding(.bottom, 6)
                rows
            }
        }.padding(.horizontal, s.margin).padding(.top, 8)
    }
}

@MainActor func save<V: View>(_ name: String, _ v: V, light: Bool = false) {
    let r = ImageRenderer(content: v.environment(\.colorScheme, light ? .light : .dark)); r.scale = 2
    guard let cg = r.cgImage, let png = UIImage(cgImage: cg).pngData() else { print("NO PICTURE", name); return }
    print("PNGBEGIN \(name)")
    let s = png.base64EncodedString()
    var i = s.startIndex
    while i < s.endIndex { let e = s.index(i, offsetBy: 4000, limitedBy: s.endIndex) ?? s.endIndex; print("PNG:" + s[i..<e]); i = e }
    print("PNGEND \(name)")
}

@MainActor func run() {
    // apple(); measure(): measured already
    let now = Spec(), after = Spec(after: true)
    func two<V: View>(_ name: String, tab: Int = 0, five: Bool = false, _ v: (Spec) -> V) {
        save(name, Phones(a: AnyView(Phone(tab: tab, five: five) { v(now) }), b: AnyView(Phone(tab: tab, five: five) { v(after) })))
    }
    two("1-today-before") { Before(s: $0, name: "Push") }
    two("1b-today-long-name") { Before(s: $0, name: "Shoulders") }
    two("2-today-during", five: true) { During(s: $0) }
    two("3-today-finished") { Finished(s: $0) }
    two("4-logging", tab: 1, five: true) { Lift(s: $0) }
    two("6-history", tab: 1) { HistoryPage(s: $0) }
    two("7-progress", tab: 2) { ProgressPage(s: $0) }
    two("5-settings", tab: 3) { SettingsPage(s: $0) }
    L = lightLook
    save("1c-today-light", Phones(a: AnyView(Phone { Before(s: now, name: "Push") }), b: AnyView(Phone { Before(s: after, name: "Push") })), light: true)
}
MainActor.assumeIsolated { run() }
exit(0)
