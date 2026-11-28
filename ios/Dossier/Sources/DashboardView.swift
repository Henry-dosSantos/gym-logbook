import DossierCore
import SwiftUI

// Port of src/ui/dashboard.ts. Dashboard lists every exercise logged at least twice with a small trend line and
// its latest set 1. Tapping one opens two stacked charts per session (set 1 weight, then set 1 reps); drag across
// them to read any session. The toggle switches everything between Weight × reps and an estimated 1RM.

private let formulaText = "Wathan formula: 1RM = 100w ÷ (48.8 + 53.8e^(−0.075r)), w = weight, r = reps"
private let footerText = "From the best set of each session. Less reliable above 10 reps."
private let noEstimateText = "No estimate: this exercise is logged at max or without weights."

private func rounded(_ n: Double?) -> String { n.map { "\(jsRounded($0))" } ?? "–" }

struct DashboardView: View {
    let doc: Doc
    let aliases: [[String]]

    /// Shared by the list and every detail page, as on the web.
    @State private var mode: Mode = .sets
    /// The exercise pages pushed on top of the list, by key.
    @State private var path: [String] = []
    private let items: [DashboardItem]

    init(doc: Doc, aliases: [[String]]) {
        self.doc = doc
        self.aliases = aliases
        items = dashboardItems(doc, aliases)
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if items.isEmpty {
                        Text("No data")
                            .font(Theme.monoFont(15))
                            .foregroundStyle(Theme.secondary)
                            .padding(8)
                    } else {
                        ModeToggle(mode: $mode)
                        if mode == .oneRm { Formula() }
                        ForEach(items, id: \.key) { item in
                            Button { path.append(item.key) } label: { row(item) }
                                .buttonStyle(RowStyle())
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 24)
                .animation(.linear(duration: 0.16), value: mode)
            }
            .dashboardPage(title: "Dashboard")
            .navigationDestination(for: String.self) { key in
                if let item = items.first(where: { $0.key == key }) {
                    ExerciseDetail(doc: doc, aliases: aliases, item: item, mode: $mode)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Theme.sheet)
    }

    private func row(_ item: DashboardItem) -> some View {
        let sets = mode == .sets
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 0) {
                Text(item.name)
                    .font(Theme.monoFont(17))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Text("\(item.sessions) sessions")
                    .font(Theme.monoFont(13))
                    .foregroundStyle(Theme.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Sparkline(values: sets ? item.spark : item.oneRmSpark)
            Text(sets ? item.latestText : rounded(item.oneRmLatest))
                .font(Theme.monoFont(15))
                .lineLimit(1)
                .frame(minWidth: 88, alignment: .trailing)
        }
        .foregroundStyle(Theme.text)
        .padding(.vertical, 6)
        .frame(minHeight: 60)
    }
}

/// One exercise: a big readout of the latest session (or the one under the finger), the charts, Best / Latest /
/// Sessions, and the last eight sessions.
struct ExerciseDetail: View {
    let item: DashboardItem
    @Binding var mode: Mode

    private let series: [SeriesPoint]
    private let weights: [Double?]
    private let reps: [Double?]
    private let oneRms: [Double?]
    private let hasOneRm: Bool

    @State private var scrub: Int?

    init(doc: Doc, aliases: [[String]], item: DashboardItem, mode: Binding<Mode>) {
        self.item = item
        _mode = mode
        series = exerciseSeries(doc, item.key, aliases)
        weights = series.map(\.weight)
        reps = series.map(\.reps)
        oneRms = series.map { $0.oneRm.map { Double(jsRounded($0)) } }
        hasOneRm = oneRms.contains { $0 != nil }
    }

    private struct ChartSpec: Identifiable {
        let id: String
        let label: String?
        let values: [Double?]
        let height: CGFloat
        let stroke: Color
        let lineWidth: CGFloat
    }

    private var charts: [ChartSpec] {
        if mode == .oneRm {
            return hasOneRm ? [ChartSpec(id: "1rm", label: nil, values: oneRms, height: 200, stroke: Theme.text, lineWidth: 2)] : []
        }
        var out: [ChartSpec] = []
        if weights.contains(where: { $0 != nil }) {
            out.append(ChartSpec(id: "weight", label: "Weight", values: weights, height: 150, stroke: Theme.text, lineWidth: 2))
        }
        if reps.contains(where: { $0 != nil }) {
            out.append(ChartSpec(id: "reps", label: "Reps", values: reps, height: 90, stroke: Theme.secondary, lineWidth: 1.5))
        }
        return out
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                readout(series[scrub ?? series.count - 1])
                ModeToggle(mode: $mode)
                if mode == .oneRm { Formula() }
                VStack(alignment: .leading, spacing: 0) {
                    chartArea
                    stats
                    Text("Recent")
                        .font(Theme.monoFont(13))
                        .foregroundStyle(Theme.secondary)
                        .padding(EdgeInsets(top: 24, leading: 8, bottom: 4, trailing: 8))
                    recent
                    if mode == .oneRm {
                        Text(footerText)
                            .font(Theme.monoFont(13))
                            .foregroundStyle(Theme.secondary)
                            .padding(EdgeInsets(top: 16, leading: 8, bottom: 0, trailing: 8))
                    }
                }
                .id(mode)
                .transition(.opacity.animation(.linear(duration: 0.16)))
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 24)
        }
        .dashboardPage(title: item.name)
    }

    // MARK: Readout

    private func readout(_ p: SeriesPoint) -> some View {
        let (value, suffix): (String, String) = {
            if mode == .oneRm { return (rounded(p.oneRm), "est. 1RM") }
            if p.weight != nil || p.max {
                return (p.weight.map(jsNumber) ?? "max", p.reps.map { "× \(jsNumber($0))" } ?? "")
            }
            return (p.reps.map(jsNumber) ?? "–", p.reps == nil ? "" : "reps")
        }()
        return VStack(alignment: .leading, spacing: 0) {
            Text(p.date)
                .font(Theme.monoFont(13))
                .foregroundStyle(Theme.secondary)
                .frame(minHeight: 20, alignment: .leading)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(value).font(Theme.monoFont(34, weight: .semibold))
                Text(suffix).font(Theme.monoFont(15)).foregroundStyle(Theme.secondary)
            }
        }
        .foregroundStyle(Theme.text)
        .padding(EdgeInsets(top: 8, leading: 8, bottom: 0, trailing: 8))
        .accessibilityElement(children: .combine)
    }

    // MARK: Charts

    @ViewBuilder private var chartArea: some View {
        let list = charts
        if mode == .oneRm && !hasOneRm {
            Text(noEstimateText)
                .font(Theme.monoFont(15))
                .foregroundStyle(Theme.secondary)
                .frame(minHeight: 168, alignment: .topLeading)
                .padding(EdgeInsets(top: 16, leading: 8, bottom: 0, trailing: 8))
        }
        if !list.isEmpty {
            GeometryReader { geo in
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(list) { spec in
                        if let label = spec.label {
                            Text(label)
                                .font(Theme.monoFont(13))
                                .foregroundStyle(Theme.secondary)
                                .padding(EdgeInsets(top: 4, leading: 8, bottom: 0, trailing: 8))
                        }
                        LineChart(values: spec.values, height: spec.height, stroke: spec.stroke,
                                  lineWidth: spec.lineWidth, scrub: scrub)
                    }
                }
                .contentShape(Rectangle())
                .gesture(scrubbing(width: geo.size.width))
            }
            .frame(height: list.reduce(0) { $0 + $1.height + ($1.label == nil ? 0 : 22) })
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(mode == .oneRm ? "Estimated 1RM chart" : "Weight and reps chart")
            .accessibilityValue("\(series.count) sessions, from \(series[0].date) to \(series[series.count - 1].date)")

            HStack {
                Text(series[0].date)
                Spacer()
                Text(series[series.count - 1].date)
            }
            .font(Theme.monoFont(13))
            .foregroundStyle(Theme.secondary)
            .padding(.horizontal, 8)
        }
    }

    /// Drag across the charts to read any session; letting go goes back to the latest.
    private func scrubbing(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                let i = mode == .oneRm
                    ? slotAt(series.count, width: width, x: value.location.x, present: oneRms.map { $0 != nil })
                    : slotAt(series.count, width: width, x: value.location.x)
                guard i >= 0, i != scrub else { return }
                scrub = i
                Haptics.tap()
            }
            .onEnded { _ in scrub = nil }
    }

    // MARK: Stats and recent sessions

    private var stats: some View {
        let best: (String, String)
        let latest: (String, String)
        if mode == .oneRm {
            let top = firstMax { $0.oneRm.map { Double(jsRounded($0)) } }
            best = (top.map { rounded($0.oneRm) } ?? "–", top?.date ?? "")
            let last = series.last(where: { $0.oneRm != nil })
            latest = (last.map { rounded($0.oneRm) } ?? "–", last?.date ?? "")
        } else {
            let top = firstMax { $0.weight }
            best = (top?.weight.map(jsNumber) ?? "–", top?.date ?? "")
            latest = (item.latestText, series[series.count - 1].date)
        }
        return HStack(alignment: .top, spacing: 0) {
            stat("Best", best.0, best.1)
            stat("Latest", latest.0, latest.1)
            stat("Sessions", "\(series.count)", "")
        }
        .padding(EdgeInsets(top: 16, leading: 8, bottom: 0, trailing: 8))
    }

    private func stat(_ label: String, _ value: String, _ sub: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(label).font(Theme.monoFont(13)).foregroundStyle(Theme.secondary)
            Text(value).font(Theme.monoFont(17)).foregroundStyle(Theme.text)
            Text(sub).font(Theme.monoFont(13)).foregroundStyle(Theme.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    /// The first session with the highest value (the earliest one on a tie).
    private func firstMax(_ value: (SeriesPoint) -> Double?) -> SeriesPoint? {
        var best: SeriesPoint?
        var top = -Double.infinity
        for p in series {
            if let v = value(p), v > top {
                top = v
                best = p
            }
        }
        return best
    }

    private var recent: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(series.suffix(8).reversed().enumerated()), id: \.offset) { _, p in
                HStack(spacing: 0) {
                    Text(p.date)
                        .foregroundStyle(Theme.secondary)
                        .frame(width: 66, alignment: .leading)
                    if mode == .oneRm {
                        Text(rounded(p.oneRm))
                            .frame(width: 66, alignment: .leading)
                        if let from = p.oneRmFrom {
                            Text("from \(jsNumber(from.weight)) × \(jsNumber(from.reps))")
                                .foregroundStyle(Theme.secondary)
                        }
                    } else {
                        Text(p.setsText).truncationMode(.tail)
                    }
                }
                .font(Theme.monoFont(15))
                .foregroundStyle(Theme.text)
                .lineLimit(1)
                .padding(.vertical, 4)
                .padding(.horizontal, 8)
                .accessibilityElement(children: .combine)
            }
        }
    }
}

/// Weight × reps | 1RM, with a thumb that slides between them.
struct ModeToggle: View {
    @Binding var mode: Mode
    @Namespace private var thumb

    var body: some View {
        HStack(spacing: 0) {
            segment(.sets, "Weight × reps")
            segment(.oneRm, "1RM")
        }
        .padding(2)
        .frame(height: 36)
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.hairline, lineWidth: 1))
        .padding(.vertical, 12)
        .animation(Theme.ease(0.22), value: mode)
    }

    private func segment(_ value: Mode, _ label: String) -> some View {
        Button { mode = value } label: {
            Text(label)
                .font(Theme.monoFont(15))
                .foregroundStyle(mode == value ? Theme.text : Theme.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background {
                    if mode == value {
                        RoundedRectangle(cornerRadius: 8).fill(Theme.pressed)
                            .matchedGeometryEffect(id: "thumb", in: thumb)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(mode == value ? .isSelected : [])
    }
}

private struct Formula: View {
    var body: some View {
        Text(formulaText)
            .font(Theme.monoFont(13))
            .foregroundStyle(Theme.secondary)
            .lineSpacing(3)
            .padding(EdgeInsets(top: 0, leading: 8, bottom: 8, trailing: 8))
    }
}

/// A Dashboard row: no chrome, the pressed grey while held.
private struct RowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, 8)
            .contentShape(RoundedRectangle(cornerRadius: 10))
            .background(configuration.isPressed ? Theme.pressed : .clear, in: RoundedRectangle(cornerRadius: 10))
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.spring(duration: 0.16, bounce: 0.4), value: configuration.isPressed)
    }
}

private extension View {
    /// The sheet's colour behind a page, and its title in the monospaced face.
    func dashboardPage(title: String) -> some View {
        self
            .background(Theme.sheet)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text(title).font(Theme.monoFont(15, weight: .semibold)).foregroundStyle(Theme.text).lineLimit(1)
                }
            }
            .toolbarBackground(Theme.sheet, for: .navigationBar)
            .tint(Theme.text)
    }
}
