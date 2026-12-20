import SwiftUI

/// The first-run walkthrough: one whole workout, start to finish, in short pages. Each page is a small drawing
/// of the real screen with the one thing to tap marked, a title, and a line or two. Skip is on every page. It shows
/// once after the welcome screen and can be replayed from Settings ("How Dossier works").
struct TutorialView: View {
    let onDone: () -> Void

    @State private var page = 0
    @Environment(\.horizontalSizeClass) private var hSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var margin: CGFloat { hSize == .regular ? 32 : 20 }
    private var columnWidth: CGFloat { hSize == .regular ? 560 : .infinity }
    private var last: Bool { page == Self.pages.count - 1 }
    private var motion: Animation? { reduceMotion ? nil : Theme.spring }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("\(page + 1) of \(Self.pages.count)")
                    .font(.subheadline.weight(.semibold))
                    .fontDesign(.rounded)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                Spacer()
                Button("Skip", action: onDone)
                    .buttonStyle(GlassCapsuleStyle())
                    .accessibilityHint("Closes the tutorial")
            }
            .frame(minHeight: Theme.tap)
            .padding(.horizontal, margin)
            .padding(.top, 8)

            TabView(selection: $page) {
                ForEach(Array(Self.pages.enumerated()), id: \.offset) { i, item in
                    TutorialPageView(page: item)
                        .frame(maxWidth: columnWidth)
                        .padding(.horizontal, margin)
                        .tag(i)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))

            dots
                .padding(.bottom, Theme.group)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background)
        .safeAreaInset(edge: .bottom) {
            HStack(spacing: Theme.group) {
                if page > 0 {
                    Button {
                        withAnimation(motion) { page -= 1 }
                    } label: {
                        Image(systemName: "chevron.left")
                    }
                    .buttonStyle(GlassCircleStyle(size: Theme.actionHeight))
                    .accessibilityLabel("Back")
                    .transition(.scale.combined(with: .opacity))
                }
                Button(last ? "Start logging" : "Next") {
                    if last { onDone() } else { withAnimation(motion) { page += 1 } }
                }
                .buttonStyle(.primary)
            }
            .frame(maxWidth: columnWidth)
            .padding(.horizontal, margin)
            .padding(.bottom, 8)
            .animation(motion, value: page)
        }
        .animation(reduceMotion ? nil : Theme.snappy, value: page)
        .sensoryFeedback(.selection, trigger: page)
    }

    private var dots: some View {
        HStack(spacing: 6) {
            ForEach(0..<Self.pages.count, id: \.self) { i in
                Capsule()
                    .fill(Theme.text.opacity(i == page ? 1 : 0.3))
                    .frame(width: i == page ? 18 : 6, height: 6)
            }
        }
        .accessibilityHidden(true)
    }

    // MARK: Pages

    struct Page {
        let mock: TutorialMock
        let title: String
        let body: String
    }

    static let pages: [Page] = [
        Page(mock: .home,
             title: "Your plan is ready",
             body: "Dossier reads your history and picks today's workout, every set and the weight to start at. Tap the name for a different one. Tap Start."),
        Page(mock: .set,
             title: "The next set is filled in",
             body: "Weight and reps come from last time, moved up when you earned it. Most sets are one tap on Log set."),
        Page(mock: .adjust,
             title: "Change it in a tap",
             body: "− and + move the weight 5 lb. Tap the weight to type it, the reps for a wheel. Range is the reps you're aiming for; tap it to change."),
        Page(mock: .warmup,
             title: "Warm up first",
             body: "Tap Warm-up before your first set. Warm-ups show in orange and stay apart from your working sets."),
        Page(mock: .rest,
             title: "Log it and rest",
             body: "The rest timer starts by itself, top left, and buzzes when it's time, even with the screen off."),
        Page(mock: .watch,
             title: "Better with Apple Watch",
             body: "We recommend it. Open Dossier on your watch: it counts down your rest, taps your wrist, then shows the set with big − and + buttons. Log it and keep your phone in your pocket. Pick the layout in Settings > Apple Watch."),
        Page(mock: .next,
             title: "On to the next one",
             body: "Swipe the exercise name for the next one. On Today, hold an exercise to move it, or swipe it left: a short swipe for a note, a long one to delete."),
        Page(mock: .place,
             title: "Gym, Apartment or Home",
             body: "The icon beside the workout name says where you trained. Each place keeps its own weights, so a light day at home never lowers your gym numbers."),
        Page(mock: .finish,
             title: "Done? Tap Finish",
             body: "Finish sits at the top right the whole workout. You see any new bests, and Today shows the workout on one screen. Continue workout reopens it."),
        Page(mock: .history,
             title: "Every workout, by day",
             body: "History is a calendar. Tap a day to see it, then Edit workout to fix a set. Tap a day ahead to plan it. Tap the month to jump back years."),
        Page(mock: .progressList,
             title: "Find any lift",
             body: "Progress lists every exercise. Search, or tap the chips to filter by muscle or equipment. Drag a lift up to pin it. Hold one to Combine two names for the same lift."),
        Page(mock: .progress,
             title: "Read any day",
             body: "Tap a lift for its chart. Slide one finger along it: the dot follows and the top shows that day's best set. Let go and the dot stays. Tap the readout to jump to that workout, outlined in orange below."),
        Page(mock: .chartZoom,
             title: "Zoom and move",
             body: "Pinch to zoom in, or hold one finger still to zoom around it. Drag with two fingers to move along the timeline. The magnifier steps back out, one zoom per tap."),
        Page(mock: .chartRange,
             title: "Pick the time and place",
             body: "Slide the period bar from a month to all time. The workouts under the chart follow it. The filter icon shows Gym, Apartment or Home, alone or together."),
        Page(mock: .importAI,
             title: "Bring your old log",
             body: "Settings, Import: Import with AI is the suggested way. A chatbot converts any log and asks before changing anything. Reply \u{201C}Approve all\u{201D}, then paste its answer back."),
        Page(mock: .settings,
             title: "Make it yours",
             body: "Settings has rep ranges, the rest timer and your schedule. Turn on RPE or 1RM there if you track them. This tour is there too."),
    ]
}

private struct TutorialPageView: View {
    let page: TutorialView.Page

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.section) {
            Spacer(minLength: 0)
            TutorialMockView(mock: page.mock)
                .frame(maxWidth: .infinity)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 8) {
                Text(page.title)
                    .font(.largeTitle.bold())
                    .fontDesign(.rounded)
                    .fixedSize(horizontal: false, vertical: true)
                Text(page.body)
                    .font(.title3.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Spacer(minLength: 0)
        }
    }
}

// MARK: - Drawings

/// Which screen a tutorial page draws.
enum TutorialMock {
    case home, set, adjust, warmup, rest, next, place, finish, history, progressList, progress, chartZoom, chartRange
    case importAI, watch, settings
}

/// A small drawing of a real screen, built from the app's own pieces (tiles, glass buttons) so it looks like the app.
/// Nothing in it is tappable; the "tap here" ring marks the one control the page is about.
private struct TutorialMockView: View {
    let mock: TutorialMock

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            topBar
            content
        }
        .padding(16)
        .frame(maxWidth: 360)
        .background(Theme.tile, in: Theme.squircleLarge)
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private var topBar: some View {
        switch mock {
        case .set, .adjust, .warmup, .rest, .place, .finish:
            // The logging screen's top bar: date (or the rest timer) left, the workout and its place, Note, Finish.
            HStack(spacing: 6) {
                if mock == .rest {
                    Label("1:52", systemImage: "timer")
                        .font(.caption.bold())
                        .monospacedDigit()
                        .foregroundStyle(Theme.onText)
                        .padding(.horizontal, 8)
                        .frame(height: 28)
                        .background(Theme.warmup, in: Capsule())
                        .overlay { TapRing(shape: Capsule()) }
                } else {
                    Text("Mon, Dec 15").font(.caption.weight(.semibold)).foregroundStyle(Theme.mid)
                }
                Spacer(minLength: 4)
                Text("Push").font(.subheadline.bold())
                Image(systemName: "dumbbell")
                    .font(.caption2.weight(.semibold))
                    .frame(width: 24, height: 24)
                    .overlay { Circle().strokeBorder(Theme.text.opacity(0.35), lineWidth: 1) }
                    .overlay { if mock == .place { TapRing(shape: Circle()) } }
                Spacer(minLength: 4)
                Label("Finish", systemImage: "flag.checkered")
                    .font(.caption.bold())
                    .foregroundStyle(Theme.onText)
                    .padding(.horizontal, 10)
                    .frame(height: 28)
                    .background(Theme.text, in: Capsule())
                    .overlay { if mock == .finish { TapRing(shape: Capsule()) } }
            }
            .padding(.bottom, 2)
        default:
            EmptyView()
        }
    }

    @ViewBuilder
    private var content: some View {
        switch mock {
        case .home:
            Text("Today").font(.title2.bold()).fontDesign(.rounded)
            Text("Push").font(.title.bold()).fontDesign(.rounded)
            planRows(["Bench Press   Top · 190 lb", "Incline DB Press   60 lb each", "Cable Fly   40 lb"])
            fakeButton("Start Push", primary: true, ring: true)
        case .set, .adjust:
            Text("Bench Press").font(.headline)
            HStack {
                Text("Set 2 · to beat 185 × 6").font(.caption.weight(.semibold)).foregroundStyle(Theme.mid)
                Spacer()
                Text("Range 6–8")
                    .font(.caption.bold())
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .overlay { if mock == .adjust { TapRing(shape: Capsule()) } }
            }
            HStack(spacing: 8) {
                numberTile("190", unit: "LB", ring: mock == .adjust, buttons: mock == .adjust)
                numberTile("6", unit: "REPS", ring: false, buttons: mock == .adjust)
            }
            fakeButton("Log set", primary: true, ring: mock == .set)
        case .warmup:
            HStack(spacing: 0) {
                Text("WARM UP - ").foregroundStyle(Theme.warmup)
                Text("Bench Press")
            }
            .font(.headline)
            HStack(spacing: 8) {
                numberTile("95", unit: "LB", ring: false, buttons: false)
                numberTile("10", unit: "REPS", ring: false, buttons: false)
            }
            fakeButton("Log warm-up", primary: true, ring: false, tint: Theme.warmup)
            HStack(spacing: 6) {
                Image(systemName: "flame")
                Text("Warm-up")
            }
            .font(.caption.bold())
            .foregroundStyle(Theme.warmup)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .overlay { TapRing(shape: Capsule()) }
        case .rest:
            Text("Bench Press").font(.headline)
            setList(["190 lb for 6 reps", "190 lb for 6 reps"])
            fakeButton("Log set", primary: true, ring: false)
        case .next:
            // Today's list mid-workout: one row lifted to move, one swiped left to its note and delete.
            Text("Today").font(.title2.bold()).fontDesign(.rounded)
            listRow("Bench Press", "3 sets", lifted: true)
            HStack(spacing: 0) {
                listRow("Incline DB Press", "2 sets", lifted: false)
                    .offset(x: -40)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .clipped()
                Image(systemName: "square.and.pencil")
                    .font(.caption.bold())
                    .frame(width: 40, height: 40)
                    .glassEffect(.regular, in: Circle())
            }
            listRow("Cable Fly", "—", lifted: false)
        case .place:
            HStack(spacing: 6) {
                placeChip("Gym", "dumbbell", on: false)
                placeChip("Apartment", "building.2", on: false)
                placeChip("Home", "house", on: true)
            }
            .frame(maxWidth: .infinity)
            Text("Bench Press").font(.headline)
            Text("Set 1 · to beat 60 × 12 at home").font(.caption.weight(.semibold)).foregroundStyle(Theme.mid)
        case .finish:
            // What Today shows once the workout is finished: the sets in a line, Continue to go back in.
            HStack {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.success)
                Text("Push done").font(.headline)
            }
            HStack(spacing: 6) {
                Image(systemName: "arrow.up").foregroundStyle(Theme.success)
                Text("New best: Bench Press 190 × 6").font(.caption.bold())
            }
            VStack(alignment: .leading, spacing: 6) {
                pillRow("Bench Press", ["190 × 6", "190 × 6", "190 × 5"])
                pillRow("Cable Fly", ["40 × 12", "40 × 12"])
            }
            fakeButton("Continue workout", primary: true, ring: false)
        case .history:
            HStack {
                Text("December").font(.headline).padding(.horizontal, 6).overlay { TapRing(shape: Capsule()) }
                Spacer()
            }
            MiniCalendar()
            pillRow("Mon, Dec 15 · Push", ["190 × 6", "190 × 6", "190 × 5"])
        case .progressList:
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").font(.caption.bold())
                Text("Search").font(.caption.bold())
                Spacer()
            }
            .padding(.horizontal, 12)
            .frame(height: 32)
            .background(Theme.background, in: Capsule())
            HStack(spacing: 6) {
                chip("Chest", on: true)
                chip("Back", on: false)
                chip("Barbell", on: false)
            }
            listRow("Bench Press", "↑ 15 lb since Sep", lifted: true)
            listRow("Incline DB Press", "Holding steady", lifted: false)
            listRow("Cable Fly", "↑ 10 lb since Sep", lifted: false)
        case .progress:
            chartHeader("Dec 12 · 190 × 6", ring: true)
            ZStack {
                RisingLine()
                // The dot under the finger, part way along.
                GeometryReader { geo in
                    Circle()
                        .fill(Theme.accent)
                        .frame(width: 14, height: 14)
                        .position(x: geo.size.width * 0.5, y: geo.size.height * 0.46)
                    Image(systemName: "hand.point.up.left.fill")
                        .font(.title2)
                        .position(x: geo.size.width * 0.5 + 10, y: geo.size.height * 0.46 + 34)
                }
            }
            .frame(height: 110)
            .frame(maxWidth: .infinity)
            pillRow("Dec 12", ["190 × 6", "185 × 6", "185 × 5"])
                .padding(8)
                .overlay { RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.accent, lineWidth: 2) }
        case .chartZoom:
            chartHeader("Oct 1 – Dec 12", ring: false, zoomOut: true)
            ZStack {
                RisingLine()
                HStack(spacing: 18) {
                    Image(systemName: "hand.point.up.fill")
                    Image(systemName: "hand.point.up.fill")
                }
                .font(.title2)
                Image(systemName: "arrow.left.and.right")
                    .font(.caption.bold())
                    .offset(y: 30)
            }
            .frame(height: 110)
            .frame(maxWidth: .infinity)
        case .chartRange:
            HStack {
                Text("Bench Press").font(.headline)
                Spacer()
                Image(systemName: "line.3.horizontal.decrease")
                    .font(.caption.bold())
                    .frame(width: 30, height: 30)
                    .glassEffect(.regular, in: Circle())
                    .overlay { TapRing(shape: Circle()) }
            }
            HStack(spacing: 6) {
                placeChip("Gym", "dumbbell", on: true, ring: false)
                placeChip("Home", "house", on: false, ring: false)
            }
            RisingLine()
                .frame(height: 70)
                .frame(maxWidth: .infinity)
            HStack(spacing: 4) {
                ForEach(["1M", "3M", "6M", "1Y", "All"], id: \.self) { label in
                    Text(label)
                        .font(.caption2.bold())
                        .foregroundStyle(label == "6M" ? Theme.onText : Theme.text)
                        .frame(maxWidth: .infinity, minHeight: 26)
                        .background(label == "6M" ? Theme.text : Color.clear, in: Capsule())
                }
            }
            .padding(3)
            .background(Theme.background, in: Capsule())
            .overlay { TapRing(shape: Capsule()) }
        case .importAI:
            Text("Import your log").font(.headline)
            importChoice("Import with AI", "sparkles", suggested: true)
            importChoice("Import a file", "doc", suggested: false)
            fakeButton("Continue", primary: true, ring: false)
        case .watch:
            // The watch app's logging screen as it comes: one number at a time.
            WatchLayoutPreview(layout: WatchLayout.one, width: 150)
                .frame(maxWidth: .infinity)
        case .settings:
            settingRow("Rep ranges", value: "6–8")
            settingRow("Rest timer", value: "2:00")
            // Both start off; the ring marks where to turn them on.
            settingRow("RPE", toggle: true)
            settingRow("1RM", toggle: true)
        }
    }

    private func planRows(_ rows: [String]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(rows, id: \.self) { Text($0).font(.caption.weight(.semibold)) }
        }
        .padding(.vertical, 4)
    }

    private func setList(_ sets: [String]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(sets.enumerated()), id: \.offset) { i, s in
                Text("\(i + 1)   \(s)").font(.caption.weight(.semibold))
            }
        }
    }

    private func listRow(_ name: String, _ detail: String, lifted: Bool) -> some View {
        HStack {
            Text(name).font(.caption.bold())
            Spacer()
            Text(detail).font(.caption.weight(.semibold)).foregroundStyle(Theme.mid)
        }
        .padding(.horizontal, 12)
        .frame(height: 40)
        .background(Theme.background, in: Theme.squircleSmall)
        .scaleEffect(lifted ? 1.03 : 1)
        .shadow(color: .black.opacity(lifted ? 0.35 : 0), radius: 8, y: 4)
    }

    private func chartHeader(_ readout: String, ring: Bool, zoomOut: Bool = false) -> some View {
        HStack {
            Text("Bench Press").font(.headline)
            Spacer()
            Text(readout)
                .font(.caption.bold())
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .overlay { if ring { TapRing(shape: Capsule()) } }
            if zoomOut {
                Image(systemName: "minus.magnifyingglass")
                    .font(.caption.bold())
                    .frame(width: 30, height: 30)
                    .glassEffect(.regular, in: Circle())
                    .overlay { TapRing(shape: Circle()) }
            }
        }
    }

    private func chip(_ title: String, on: Bool) -> some View {
        Text(title)
            .font(.caption.bold())
            .foregroundStyle(on ? Theme.onText : Theme.text)
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background(on ? Theme.text : Theme.background, in: Capsule())
    }

    private func importChoice(_ title: String, _ symbol: String, suggested: Bool) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).font(.subheadline.weight(.semibold)).frame(width: 22)
            Text(title).font(.subheadline.bold())
            if suggested { SuggestedTag() }
            Spacer(minLength: 4)
            Image(systemName: suggested ? "checkmark.circle.fill" : "circle")
        }
        .foregroundStyle(suggested ? Theme.onText : Theme.text)
        .padding(.horizontal, 12)
        .frame(height: 48)
        .background(suggested ? Theme.text : Theme.background, in: Theme.squircleSmall)
        .overlay { if suggested { Theme.squircleSmall.strokeBorder(Theme.accent, lineWidth: 3) } }
    }

    private func placeChip(_ title: String, _ symbol: String, on: Bool, ring: Bool? = nil) -> some View {
        Label(title, systemImage: symbol)
            .font(.caption.bold())
            .foregroundStyle(on ? Theme.onText : Theme.text)
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background(on ? Theme.text : Color.clear, in: Capsule())
            .glassEffect(.regular, in: Capsule())
            .overlay { if ring ?? on { TapRing(shape: Capsule()) } }
    }

    private func pillRow(_ name: String, _ sets: [String]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(name).font(.caption.bold())
            HStack(spacing: 4) {
                ForEach(Array(sets.enumerated()), id: \.offset) { _, set in
                    Text(set)
                        .font(.caption2.bold())
                        .monospacedDigit()
                        .padding(.horizontal, 7)
                        .padding(.vertical, 4)
                        .background(Theme.background, in: Capsule())
                }
            }
        }
    }

    @ViewBuilder
    private func settingRow(_ title: String, value: String? = nil, toggle: Bool = false) -> some View {
        HStack {
            Text(title).font(.caption.bold())
            Spacer()
            if let value {
                Text(value).font(.caption.weight(.semibold)).foregroundStyle(Theme.mid).monospacedDigit()
            }
            if toggle {
                Capsule()
                    .fill(Color(uiColor: .tertiarySystemFill))
                    .frame(width: 36, height: 22)
                    .overlay(alignment: .leading) { Circle().fill(Theme.text).padding(3) }
                    .overlay { TapRing(shape: Capsule()) }
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 40)
        .background(Theme.background, in: Theme.squircleSmall)
    }

    private func numberTile(_ value: String, unit: String, ring: Bool, buttons: Bool) -> some View {
        VStack(spacing: 4) {
            Text(value).font(Theme.number(34))
            Text(unit).font(.caption2.bold())
            if buttons {
                HStack(spacing: 8) {
                    Image(systemName: "minus").frame(width: 30, height: 30).glassEffect(.regular, in: Circle())
                    Image(systemName: "plus").frame(width: 30, height: 30).glassEffect(.regular, in: Circle())
                }
                .font(.caption.bold())
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(Theme.background, in: Theme.squircleSmall)
        .overlay { if ring { TapRing(shape: Theme.squircleSmall) } }
    }

    private func fakeButton(_ title: String, primary: Bool, ring: Bool, tint: Color = Theme.text) -> some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return Text(title)
            .font(.subheadline.bold())
            .fontDesign(.rounded)
            .foregroundStyle(primary ? Theme.onText : Theme.text)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(primary ? tint : Color(uiColor: .tertiarySystemFill), in: shape)
            .overlay { if ring { TapRing(shape: shape) } }
            .padding(.top, 4)
    }
}

/// A line that rises as the page appears. Reduce Motion shows it already drawn.
private struct RisingLine: View {
    @State private var drawn = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            Path { path in
                path.move(to: CGPoint(x: 0, y: h * 0.82))
                path.addLine(to: CGPoint(x: w * 0.25, y: h * 0.68))
                path.addLine(to: CGPoint(x: w * 0.5, y: h * 0.46))
                path.addLine(to: CGPoint(x: w * 0.75, y: h * 0.3))
                path.addLine(to: CGPoint(x: w, y: h * 0.12))
            }
            .trim(from: 0, to: drawn ? 1 : 0)
            .stroke(Theme.text, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
        }
        .onAppear {
            if reduceMotion {
                drawn = true
                return
            }
            withAnimation(.easeOut(duration: 1.1)) { drawn = true }
        }
        .accessibilityHidden(true)
    }
}

/// The pulsing "tap here" ring around the control a page is about.
private struct TapRing<S: Shape>: View {
    let shape: S
    @State private var on = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        shape
            .stroke(Theme.text, lineWidth: 3)
            .padding(-5)
            .opacity(on ? 1 : 0.35)
            .onAppear {
                guard !reduceMotion else { on = true; return }
                withAnimation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true)) { on = true }
            }
    }
}

/// A month of days, a few done (solid) and one planned (dashed), for the History page.
private struct MiniCalendar: View {
    private static let done: Set<Int> = [1, 3, 5, 8, 10, 12, 15]
    private static let planned = 17

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 4) {
            ForEach(1...21, id: \.self) { day in
                Text("\(day)")
                    .font(.caption2.bold())
                    .monospacedDigit()
                    .foregroundStyle(Self.done.contains(day) ? Theme.onText : Theme.text)
                    .frame(maxWidth: .infinity, minHeight: 22)
                    .background(Self.done.contains(day) ? Theme.text : Color.clear, in: Circle())
                    .overlay {
                        if day == Self.planned {
                            Circle().strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [3, 2]))
                        }
                        if day == 15 { TapRing(shape: Circle()) }
                    }
            }
        }
    }
}

/// The watch screen we recommend: the rest timer on top, then big − and + for weight and reps and one Log button.
private struct WatchMock: View {
    var body: some View {
        VStack(spacing: 6) {
            Text("1:12")
                .font(Theme.number(22))
                .foregroundStyle(Theme.timer)
                .monospacedDigit()
            row("190", "LB")
            row("6", "REPS")
            Text("Log")
                .font(.subheadline.bold())
                .foregroundStyle(.black)
                .frame(maxWidth: .infinity, minHeight: 30)
                .background(Theme.text, in: Capsule())
        }
        .padding(12)
        .frame(width: 150, height: 184)
        .background(.black, in: RoundedRectangle(cornerRadius: 38, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 38, style: .continuous).strokeBorder(Theme.mid, lineWidth: 4) }
        .environment(\.colorScheme, .dark)
    }

    private func row(_ value: String, _ unit: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "minus")
                .font(.subheadline.bold())
                .frame(width: 32, height: 32)
                .background(Color.white.opacity(0.2), in: Circle())
            VStack(spacing: 0) {
                Text(value).font(Theme.number(20))
                Text(unit).font(.system(size: 8, weight: .bold))
            }
            .frame(maxWidth: .infinity)
            Image(systemName: "plus")
                .font(.subheadline.bold())
                .frame(width: 32, height: 32)
                .background(Color.white.opacity(0.2), in: Circle())
        }
        .foregroundStyle(.white)
    }
}
