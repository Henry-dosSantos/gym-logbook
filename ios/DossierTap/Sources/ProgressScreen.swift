import Charts
import DossierCore
import SwiftUI

/// Every exercise with its trend, and a chart for each. Black and white.
struct ProgressScreen: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let items = dashboardItems(model.doc, model.settings.aliases)
        NavigationStack {
            List(items, id: \.key) { item in
                NavigationLink(value: item.key) {
                    HStack(spacing: 14) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.name).font(.body.weight(.semibold))
                            Text(item.latestText)
                                .font(.subheadline.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Sparkline(values: item.spark)
                            .frame(width: 84, height: 30)
                    }
                    .padding(.vertical, 4)
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Progress")
            .navigationDestination(for: String.self) { key in
                ExerciseDetail(key: key, name: items.first(where: { $0.key == key })?.name ?? key)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark") { dismiss() }
                }
            }
            .overlay {
                if items.isEmpty {
                    ContentUnavailableView("Nothing yet", systemImage: "chart.line.uptrend.xyaxis",
                                           description: Text("Trends show after two sessions of an exercise."))
                }
            }
        }
    }
}

struct Sparkline: View {
    let values: [Double?]

    var body: some View {
        let points = values.enumerated().compactMap { i, v in v.map { ChartPoint(x: i, y: $0) } }
        Chart(points) { p in
            LineMark(x: .value("Session", p.x), y: .value("Value", p.y))
                .interpolationMethod(.catmullRom)
                .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
                .foregroundStyle(Theme.text)
        }
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartYScale(domain: .automatic(includesZero: false))
        .accessibilityHidden(true)
    }
}

struct ChartPoint: Identifiable {
    let x: Int
    let y: Double
    var id: Int { x }
}

private enum ChartMode: String, CaseIterable, Identifiable {
    case weight = "Weight"
    case reps = "Reps"
    case oneRm = "1RM"
    var id: String { rawValue }
}

struct ExerciseDetail: View {
    let key: String
    let name: String
    @EnvironmentObject private var model: AppModel
    @State private var mode: ChartMode = .weight
    @State private var selected: Int?

    var body: some View {
        let series = exerciseSeries(model.doc, key, model.settings.aliases)
        let points: [ChartPoint] = series.enumerated().compactMap { i, p in
            let v: Double?
            switch mode {
            case .weight: v = p.weight
            case .reps: v = p.reps
            case .oneRm: v = p.oneRm
            }
            return v.map { ChartPoint(x: i, y: $0) }
        }
        let shown = selected.flatMap { s in series.indices.contains(s) ? series[s] : nil } ?? series.last

        List {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text(shown.map { readout($0) } ?? "—")
                        .font(Theme.number(40))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                    Text(shown.map { Format.date($0.date) } ?? "")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                }
                .padding(.top, 6)

                Chart(points) { p in
                    LineMark(x: .value("Session", p.x), y: .value(mode.rawValue, p.y))
                        .interpolationMethod(.monotone)
                        .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                        .foregroundStyle(Theme.text)
                    if p.x == selected {
                        PointMark(x: .value("Session", p.x), y: .value(mode.rawValue, p.y))
                            .symbolSize(90)
                            .foregroundStyle(Theme.text)
                    }
                }
                .chartXAxis(.hidden)
                .chartYScale(domain: .automatic(includesZero: false))
                .chartXSelection(value: $selected)
                .frame(height: 220)
                .padding(.vertical, 8)

                Picker("Show", selection: $mode) {
                    ForEach(ChartMode.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
            } footer: {
                if mode == .oneRm {
                    Text("Estimated one-rep max from the best set of each session (Wathan). Less reliable above 10 reps.")
                }
            }

            Section("Sessions") {
                ForEach(Array(series.enumerated().reversed()), id: \.offset) { _, p in
                    HStack(alignment: .firstTextBaseline) {
                        Text(Format.date(p.date)).foregroundStyle(.secondary)
                        Spacer()
                        Text(p.setsText.replacingOccurrences(of: "/", with: "  "))
                            .font(.subheadline.monospacedDigit())
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(name)
        .navigationBarTitleDisplayMode(.inline)
        .sensoryFeedback(.selection, trigger: selected)
        .animation(Theme.snappy, value: mode)
    }

    private func readout(_ p: SeriesPoint) -> String {
        switch mode {
        case .weight, .reps: return setText(p).isEmpty ? "—" : setText(p)
        case .oneRm: return p.oneRm.map { jsNumber(($0).rounded()) } ?? "—"
        }
    }
}
