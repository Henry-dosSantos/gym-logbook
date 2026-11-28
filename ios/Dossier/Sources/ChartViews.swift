import DossierCore
import SwiftUI

// Port of src/ui/chart.ts. The geometry comes from DossierCore's chartGeometry, shared with the web, so a point
// sits in the same place in both apps; these views only draw it.

/// The line through a geometry's points, lifting the pen at each gap (a session with no value).
private func linePath(_ points: [ChartPoint?]) -> Path {
    var path = Path()
    var pen = false
    for point in points {
        guard let p = point else {
            pen = false
            continue
        }
        let at = CGPoint(x: p.x, y: p.y)
        if pen { path.addLine(to: at) } else { path.move(to: at) }
        pen = true
    }
    return path
}

private func dot(_ p: ChartPoint, radius: Double) -> Path {
    Path(ellipseIn: CGRect(x: p.x - radius, y: p.y - radius, width: radius * 2, height: radius * 2))
}

/// JavaScript's Math.round, so the numbers read the same as on the web.
func jsRounded(_ d: Double) -> Int { Int((d + 0.5).rounded(.down)) }

/// The small trend line in each Dashboard row, with a dot on the latest value.
struct Sparkline: View {
    let values: [Double?]

    static let size = CGSize(width: 88, height: 28)

    var body: some View {
        Canvas { context, size in
            let g = chartGeometry(values, size.width, size.height, Pad(top: 3, right: 3, bottom: 3, left: 3))
            context.stroke(linePath(g.points), with: .color(Theme.text),
                           style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
            if let last = g.points.last(where: { $0 != nil }) ?? nil {
                context.fill(dot(last, radius: 2), with: .color(Theme.text))
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .accessibilityHidden(true)
    }
}

/// One of the detail page's charts: the line, a rule and label at the top and bottom values, and either a dot on
/// the latest value or, while scrubbing, a vertical line and a dot at `scrub`.
struct LineChart: View {
    let values: [Double?]
    let height: CGFloat
    let stroke: Color
    let lineWidth: CGFloat
    /// The session being read by the finger, if any.
    let scrub: Int?

    static let pad = Pad(top: 14, right: 48, bottom: 14, left: 8)

    var body: some View {
        Canvas { context, size in
            let pad = Self.pad
            let g = chartGeometry(values, size.width, size.height, pad)
            let plotRight = size.width - pad.right

            if !g.path.isEmpty {
                for v in g.max == g.min ? [g.max] : [g.max, g.min] {
                    guard let i = values.firstIndex(of: v), let p = g.points[i] else { continue }
                    var rule = Path()
                    rule.move(to: CGPoint(x: pad.left, y: p.y))
                    rule.addLine(to: CGPoint(x: plotRight, y: p.y))
                    context.stroke(rule, with: .color(Theme.hairline), lineWidth: 1)
                    context.draw(
                        Text("\(jsRounded(v))").font(Theme.monoFont(13)).foregroundStyle(Theme.secondary),
                        at: CGPoint(x: size.width - 2, y: p.y), anchor: .trailing
                    )
                }
            }

            context.stroke(linePath(g.points), with: .color(stroke),
                           style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))

            if let i = scrub, i >= 0, i < values.count {
                let n = Double(values.count)
                let plotW = size.width - pad.left - pad.right
                let x = n == 1 ? pad.left + plotW / 2 : pad.left + Double(i) * plotW / (n - 1)
                var vline = Path()
                vline.move(to: CGPoint(x: x, y: 0))
                vline.addLine(to: CGPoint(x: x, y: size.height))
                context.stroke(vline, with: .color(Theme.secondary), lineWidth: 1)
                if let p = g.points[i] {
                    context.fill(dot(p, radius: 6.5), with: .color(Theme.sheet))
                    context.fill(dot(p, radius: 5), with: .color(stroke))
                }
            } else if let last = g.points.last(where: { $0 != nil }) ?? nil {
                context.fill(dot(last, radius: 3), with: .color(stroke))
            }
        }
        .frame(height: height)
    }
}

/// Reads a session under the finger without stopping the page from scrolling, which a SwiftUI drag over the charts
/// does. A pan begins only when the finger moves mostly sideways, so an up-or-down drag falls through to the scroll
/// view; holding still for a moment also starts reading (the web reads on touch, which a native scroll view cannot
/// allow). `onMove` gets the x position and the overlay's width; `onEnd` runs when the finger lifts.
struct ScrubOverlay: UIViewRepresentable {
    let onMove: (CGFloat, CGFloat) -> Void
    let onEnd: () -> Void

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.track(_:)))
        pan.delegate = context.coordinator
        let hold = UILongPressGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.track(_:)))
        hold.minimumPressDuration = 0.2
        hold.allowableMovement = .greatestFiniteMagnitude
        hold.delegate = context.coordinator
        view.addGestureRecognizer(pan)
        view.addGestureRecognizer(hold)
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        context.coordinator.parent = self
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var parent: ScrubOverlay

        init(parent: ScrubOverlay) { self.parent = parent }

        @objc func track(_ g: UIGestureRecognizer) {
            guard let view = g.view else { return }
            switch g.state {
            case .began, .changed:
                parent.onMove(g.location(in: view).x, view.bounds.width)
            case .ended, .cancelled, .failed:
                parent.onEnd()
            default:
                break
            }
        }

        func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
            guard let pan = g as? UIPanGestureRecognizer else { return true }
            let v = pan.velocity(in: pan.view)
            return abs(v.x) > abs(v.y)
        }

        // The pan and the hold may run together; the page's own scrolling is never blocked by them.
        func gestureRecognizer(_ g: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            other.view === g.view
        }
    }
}

/// Index of the slot nearest to x in an n-long series laid out across `width`; slots marked absent in `present`
/// are skipped (the web's slotAt).
func slotAt(_ n: Int, width: Double, x: Double, present: [Bool]? = nil) -> Int {
    guard n > 0 else { return -1 }
    let pad = LineChart.pad
    let plotW = width - pad.left - pad.right
    let slots: [ChartPoint?] = (0..<n).map { i in
        if let present, !present[i] { return nil }
        let sx = n == 1 ? pad.left + plotW / 2 : pad.left + Double(i) * plotW / Double(n - 1)
        return ChartPoint(x: sx, y: 0)
    }
    return nearestIndex(slots, x)
}
