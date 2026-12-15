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
             body: "Dossier reads your history and picks today's workout, with every exercise in order and the weight to start at. Tap Start."),
        Page(mock: .why,
             title: "Log every workout",
             body: "Logging every set is how you know when to add weight. That is how progress gets measured."),
        Page(mock: .set,
             title: "The next set is filled in",
             body: "Weight and reps come from last time, moved up when you earned it. Most sets are one tap on Log set."),
        Page(mock: .adjust,
             title: "Change it in a tap",
             body: "− and + move the weight 5 lb. Tap the weight to type it, or the reps to pick from a wheel."),
        Page(mock: .rest,
             title: "Log it and rest",
             body: "Log set saves it. If the rest timer is on, it starts by itself and buzzes when it's time, even with the screen off."),
        Page(mock: .next,
             title: "On to the next one",
             body: "Swipe the name to the next exercise, and back to the one you just left. The order stays put."),
        Page(mock: .finish,
             title: "Done? Tap here to finish",
             body: "Finish sits at the top right the whole workout. Tap it when you're done and your workout is saved."),
        Page(mock: .summary,
             title: "See what you did",
             body: "You get a summary with any new bests. Every workout lands in History, and Progress charts each lift over time."),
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
    case home, why, set, adjust, rest, next, finish, summary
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
        case .home, .why, .summary:
            EmptyView()
        default:
            HStack {
                Image(systemName: "house")
                    .font(.footnote.weight(.semibold))
                    .frame(width: 30, height: 30)
                    .glassEffect(.regular, in: Circle())
                Spacer()
                Text("Push").font(.subheadline.bold())
                Spacer()
                Label("Finish", systemImage: "flag.checkered")
                    .font(.caption.bold())
                    .foregroundStyle(Theme.onText)
                    .padding(.horizontal, 10)
                    .frame(height: 30)
                    .background(Theme.text, in: Capsule())
                    .overlay {
                        if mock == .finish { TapRing(shape: Capsule()) }
                    }
                    .overlay(alignment: .bottomTrailing) {
                        if mock == .finish {
                            Text("Done? Tap here to finish")
                                .font(.caption.bold())
                                .foregroundStyle(Theme.onText)
                                .fixedSize()
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(Theme.text, in: Capsule())
                                .offset(y: 40)
                        }
                    }
            }
            .padding(.bottom, mock == .finish ? 36 : 0)
        }
    }

    @ViewBuilder
    private var content: some View {
        switch mock {
        case .home:
            Text("Monday").font(.title2.bold()).fontDesign(.rounded)
            HStack(spacing: 6) {
                ForEach(["Push", "Pull", "Legs"], id: \.self) { day in
                    Text(day)
                        .font(.caption.bold())
                        .foregroundStyle(day == "Push" ? Theme.onText : Theme.text)
                        .padding(.horizontal, 12)
                        .frame(height: 28)
                        .background(day == "Push" ? Theme.text : Color(uiColor: .tertiarySystemFill), in: Capsule())
                }
            }
            planRows(["Bench Press  185 lb", "Incline DB Press  65 lb each", "Cable Fly  40 lb"])
            fakeButton("Start Push", primary: true, ring: true)
        case .why:
            RisingLine()
                .frame(height: 120)
                .frame(maxWidth: .infinity)
        case .set, .adjust:
            Text("Bench Press").font(.headline)
            Text("Last time 185 lb for 6 reps").font(.caption.weight(.semibold))
            HStack(spacing: 8) {
                numberTile("190", unit: "LB", ring: mock == .adjust, buttons: mock == .adjust)
                numberTile("6", unit: "REPS", ring: false, buttons: mock == .adjust)
            }
            fakeButton("Log set", primary: true, ring: mock == .set)
        case .rest:
            Text("Bench Press").font(.headline)
            setList(["190 lb for 6 reps"])
            HStack {
                Image(systemName: "timer")
                Text("1:52").monospacedDigit()
            }
            .font(.title.bold())
            .fontDesign(.rounded)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            fakeButton("Log set", primary: true, ring: true)
        case .next:
            Text("Bench Press").font(.headline)
            setList(["190 lb for 6 reps", "190 lb for 6 reps", "190 lb for 5 reps"])
            fakeButton("Next: Incline DB Press", primary: true, ring: true)
        case .finish:
            Text("Cable Fly").font(.headline)
            setList(["40 lb for 12 reps", "40 lb for 12 reps"])
            fakeButton("One more set", primary: false, ring: false)
        case .summary:
            HStack {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.reward)
                Text("Push done").font(.title2.bold()).fontDesign(.rounded)
            }
            Text("3 exercises · 9 sets · 48 min").font(.subheadline.weight(.semibold))
            HStack(spacing: 6) {
                Image(systemName: "arrow.up").foregroundStyle(Theme.reward)
                Text("New best: Bench Press 190 lb for 6 reps").font(.caption.bold())
            }
            fakeButton("Close", primary: false, ring: false)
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

    private func fakeButton(_ title: String, primary: Bool, ring: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return Text(title)
            .font(.subheadline.bold())
            .fontDesign(.rounded)
            .foregroundStyle(primary ? Theme.onText : Theme.text)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(primary ? Theme.text : Color(uiColor: .tertiarySystemFill), in: shape)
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
