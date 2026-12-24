"""Temporary: a page of widgets inside the app, in every state, and the shared picture written to /tmp (QA only)."""
B = "ios/DossierTap/"
def ed(f, a, b, out=None):
    s = open(B + f).read()
    assert s.count(a) == 1, (f, a)
    open(B + (out or f), "w").write(s.replace(a, b))
ed("Sources/WorkoutPicture.swift", "        return data\n", '        try? data.write(to: URL(fileURLWithPath: "/tmp/dossier-share.png"))\n        return data\n')
ed("Sources/DossierApp.swift", "            AppRoot()\n", """            Group {
                if let page = ProcessInfo.processInfo.environment["QA_WIDGETS"].flatMap(Int.init) { WidgetGallery(page: page) } else { AppRoot() }
            }
""")
ed("LiveWidget/DossierWidgets.swift", "private struct NextWorkoutView", "struct NextWorkoutView", "Sources/QAWidgets.swift")
s = open(B + "Sources/QAWidgets.swift").read()
a = "struct NextWorkoutView: View {\n    @Environment(\\.widgetFamily) private var family\n    let entry: SnapshotEntry\n"
assert s.count(a) == 1
s = s.replace(a, "struct NextWorkoutView: View {\n    let entry: SnapshotEntry\n    let family: WidgetFamily\n")
s = s.replace("NextWorkoutView(entry: entry)", "NextWorkoutView(entry: entry, family: .systemSmall)")
s += """
struct WidgetGallery: View {
    let page: Int
    private var states: [(String, WidgetSnapshot)] {
        var next = WidgetSnapshot.preview
        let cal = Calendar.current
        next.schedule = Dictionary(uniqueKeysWithValues: (0..<8).map { i in
            (WidgetSnapshot.dayKey(cal.date(byAdding: .day, value: i, to: .now)!), ["Push", "Pull", "Rest", "Legs"][i % 4]) })
        var going = next; going.phase = .inWorkout; going.current = "Incline DB Press"; going.exercisesToday = 1
        going.items = Array(next.items.dropFirst()).map { .init(name: $0.name, detail: nil) }
        var done = next; done.phase = .finished; done.exercisesToday = 5; done.workoutDays.append(cal.startOfDay(for: .now))
        done.items = next.items.map { .init(name: $0.name, detail: "3 sets") }
        var long = next; long.day = "Upper Body Pull and Arms"
        long.items = [.init(name: "Single Arm Incline Dumbbell Rear Delt Rows", detail: "112.5s × 12")] + next.items
        return [("next", next), ("going", going), ("done", done), ("long", long)]
    }
    var body: some View {
        GeometryReader { geo in
            let se = geo.size.width < 390
            let small: CGFloat = se ? 148 : 170, wide: CGFloat = se ? 321 : 364, tall: CGFloat = se ? 324 : 382
            ScrollView {
                VStack(spacing: 12) {
                    switch page {
                    case 0: tile(0, .systemSmall, small, small, 1, small, .fullColor); tile(2, .systemMedium, wide, small, nil, 0, .fullColor); tile(0, .systemMedium, wide, small, nil, 0, .fullColor)
                    case 1: tile(2, .systemSmall, small, small, 3, small, .fullColor); tile(1, .systemMedium, wide, small, nil, 0, .fullColor); tile(3, .systemMedium, wide, small, nil, 0, .fullColor)
                    case 2: tile(0, .systemLarge, wide, tall, nil, 0, .fullColor)
                    case 3: tile(3, .systemLarge, wide, tall, nil, 0, .fullColor)
                    default: tile(2, .systemSmall, small, small, 0, small, .accented); tile(2, .systemMedium, wide, small, nil, 0, .accented)
                    }
                }.frame(maxWidth: .infinity)
            }
        }.background(Color.gray)
    }
    private func tile(_ i: Int, _ family: WidgetFamily, _ w: CGFloat, _ h: CGFloat, _ second: Int?, _ w2: CGFloat, _ mode: WidgetRenderingMode) -> some View {
        HStack(spacing: 14) {
            one(i, family, w, h, mode)
            if let second { one(second, family, w2, h, mode) }
        }
    }
    private func one(_ i: Int, _ family: WidgetFamily, _ w: CGFloat, _ h: CGFloat, _ mode: WidgetRenderingMode) -> some View {
        NextWorkoutView(entry: SnapshotEntry(date: .now, snapshot: states[i].1), family: family)
            .environment(\\.widgetFamily, family).environment(\\.widgetRenderingMode, mode)
            .padding(16).frame(width: w, height: h).background(Color(uiColor: .systemBackground)).clipShape(RoundedRectangle(cornerRadius: 24))
    }
}
"""
s = s.replace("\\\\.widget", "\\.widget")
open(B + "Sources/QAWidgets.swift", "w").write(s)
