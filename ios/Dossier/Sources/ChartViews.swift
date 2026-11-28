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
