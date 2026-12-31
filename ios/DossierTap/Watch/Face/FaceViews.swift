// Compiled into the widget extension, and into the Debug watch app for the pictures tools/WatchQA takes.
#if DEBUG || WATCH_FACE
import DossierLink
import SwiftUI

/// Orange of the phone's rest timer (LivePalette.timer).
private let orange = Color(red: 1, green: 159 / 255, blue: 10 / 255)

/// The logo: the white half plate with its hub ring, the bands of design/app-icon/AppIcon-4B.svg filling the height.
private struct Mark: View {
    var body: some View {
        GeometryReader { room in
            // 340 units of its 1024 are the plate's radius; it is half as wide as it is tall.
            let unit = min(room.size.height / 680, room.size.width / 340)
            let hub = CGPoint(x: room.size.width / 2 - 170 * unit, y: room.size.height / 2)
            ForEach([44...110, 126...254, 270...340] as [ClosedRange<CGFloat>], id: \.self) { band in
                Path { path in
                    path.addArc(center: hub, radius: (band.lowerBound + band.upperBound) / 2 * unit,
                                startAngle: .degrees(-90), endAngle: .degrees(90), clockwise: false)
                }
                .stroke(.white, lineWidth: (band.upperBound - band.lowerBound) * unit)
            }
        }
    }
}

/// The countdown's digits. A line as wide as the time needs, not as wide as there is.
private struct Countdown: View {
    let glance: WatchGlance

    var body: some View {
        if let end = glance.end, end > glance.date { Text(timerInterval: glance.date...end, countsDown: true).monospacedDigit() }
    }
}

/// The wide one: a line saying what it is, the workout or exercise, and a line about it.
struct RectangleFace: View {
    let glance: WatchGlance

    var body: some View {
        // The smallest watch gives two lines of a name and the line under it less height than they ask for.
        ViewThatFits(in: .vertical) {
            // A rest is watched for its time: the largest there is room for.
            if glance.kind == .rest {
                lines(spacing: 0, long: .footnote.weight(.semibold), under: .caption, time: 26)
                lines(spacing: 0, long: .footnote.weight(.semibold), under: .caption, time: 20)
            }
            lines(spacing: 1, long: .footnote.weight(.semibold), under: .caption).padding(.vertical, 4)
            lines(spacing: 0, long: .system(size: 11, weight: .semibold), under: .system(size: 12))
            lines(spacing: 0, long: .system(size: 10, weight: .semibold), under: .system(size: 11))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func lines(spacing: CGFloat, long: Font, under: Font, time: CGFloat? = nil) -> some View {
        VStack(alignment: .leading, spacing: spacing) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(glance.label.uppercased())
                if glance.kind == .rest {
                    Countdown(glance: glance).font(.system(size: time ?? 11, weight: .bold, design: .rounded))
                }
            }
            .font(.system(.caption2, design: .rounded, weight: .bold))
            .foregroundStyle(orange)
            .widgetAccentable()
            // A long exercise name takes two smaller lines, never a cut one.
            ViewThatFits(in: .horizontal) {
                Text(glance.title).font(.headline).lineLimit(1).fixedSize()
                Text(glance.title).font(long).lineLimit(2).minimumScaleFactor(0.7).fixedSize(horizontal: false, vertical: true)
            }
            if !glance.detail.isEmpty {
                ViewThatFits(in: .horizontal) {
                    Text(glance.detail).lineLimit(1).fixedSize()
                    Text(glance.detail).font(.system(size: 11)).lineLimit(1).fixedSize()
                    Text(glance.brief ?? glance.detail).lineLimit(1).minimumScaleFactor(0.5)
                }
                .font(under.monospacedDigit())
                .foregroundStyle(.white.opacity(0.72))
            }
        }
    }
}

/// The round one: the rest's ring, the set's number, a check once it is done, else the logo.
struct CircleFace: View {
    let glance: WatchGlance

    var body: some View {
        ZStack {
            switch glance.kind {
            case .rest:
                if let end = glance.end, end > glance.date {
                    // The ring runs over the whole rest, also when the face was drawn part of the way through.
                    let start = min(glance.date, end.addingTimeInterval(-max(glance.total, 1)))
                    ProgressView(timerInterval: start...end, countsDown: true) { EmptyView() } currentValueLabel: {
                        Countdown(glance: glance)
                            // Four digits stood on the ring in the size three have room for.
                            .font(end.timeIntervalSince(glance.date) >= 600 ? .system(size: 10, weight: .bold, design: .rounded)
                                  : .system(.footnote, design: .rounded, weight: .bold))
                            .multilineTextAlignment(.center)
                            .minimumScaleFactor(0.5)
                            .lineLimit(1)
                    }
                    .progressViewStyle(.circular)
                    .tint(orange)
                    .widgetAccentable()
                }
            case .done:
                Circle().fill(orange).widgetAccentable()
                Image(systemName: "checkmark").font(.title3.bold()).foregroundStyle(.black)
            case .set where glance.number != nil:
                Circle().fill(.white.opacity(0.14))
                VStack(spacing: -2) {
                    Text(glance.label.hasPrefix("Warm") ? "W" : "SET").font(.system(size: 11, weight: .bold, design: .rounded))
                        .foregroundStyle(orange).widgetAccentable()
                    Text("\(glance.number ?? 0)").font(.system(.title3, design: .rounded, weight: .bold)).monospacedDigit()
                }
            default:
                Circle().fill(.white.opacity(0.14))
                Mark().padding(8)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([glance.label, glance.title, glance.detail].filter { !$0.isEmpty }.joined(separator: ", "))
    }
}

/// One line of text over or beside the time.
struct LineFace: View {
    let glance: WatchGlance

    var body: some View {
        switch glance.kind {
        case .rest:
            if let end = glance.end, end > glance.date {
                Text("Rest \(Text(timerInterval: glance.date...end, countsDown: true)) \(glance.title)")
            }
        case .set: Text("\(glance.title) \(glance.number == nil ? "" : glance.label)")
        case .done: Text("\(glance.title) completed")
        case .off: Text(glance.title)
        case .workout: Text("Today: \(glance.title)")
        case .unknown: Text("Dossier")
        }
    }
}
#endif

#if DEBUG && !WATCH_FACE
import WatchKit

/// Every state at about the size a watch face gives it, for pictures: "face", "face,long", "face,two".
struct FaceSamples: View {
    var body: some View {
        let name = ProcessInfo.processInfo.environment["WATCH_QA"] ?? ""
        let long = name.contains("long"), now = Date()
        let lift = long ? "Single Arm Cable Lateral Raises" : "Bench"
        let all: [WatchGlance] = [
            WatchGlance(date: now, kind: .workout, label: "Today", title: long ? "Shoulders and Arms" : "Push",
                        detail: "Bench, Incline DB and 2 more", brief: "4 exercises"),
            WatchGlance(date: now, kind: .rest, label: "Rest", title: lift, detail: "Set 2 \u{00B7} 275 \u{00D7} 5",
                        end: now.addingTimeInterval(long ? 615 : 72), total: long ? 720 : 120),
            WatchGlance(date: now, kind: .set, label: "Set 2 of 4", title: lift, detail: "275 \u{00D7} 5", number: 2),
            WatchGlance(date: now, kind: .done, label: "Completed", title: long ? "Shoulders and Arms" : "Push",
                        detail: "4 exercises, 9 sets"),
        ]
        let two = Array(name.contains("two") ? all.suffix(2) : all.prefix(2))
        let width = WKInterfaceDevice.current().screenBounds.width
        VStack(spacing: 5) {
            HStack(spacing: 8) { ForEach(all.indices, id: \.self) { CircleFace(glance: all[$0]).frame(width: width * 0.21, height: width * 0.21) } }
            ForEach(two.indices, id: \.self) { i in
                RectangleFace(glance: two[i])
                    .padding(.horizontal, 6)
                    .frame(width: width * 0.88, height: width * 0.36)
                    .background(Color(white: 0.11), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea()
    }
}
#endif
