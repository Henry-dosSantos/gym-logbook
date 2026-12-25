import DossierCore
import SwiftUI
import UIKit

/// After a workout: a short cooldown. Light cardio logs a real bout (it opens the cardio form at 10 minutes);
/// stretching, bands and foam rolling are a guided timer that steps through the moves and logs nothing. Move names
/// only, no form cues. The moves follow the day: a legs or lower day gets lower-body moves, anything else upper.
struct CooldownCard: View {
    @EnvironmentObject private var model: AppModel
    @CloseCard private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var page: Page = .menu

    enum Page: Hashable {
        case menu
        case cardio(String)
        case routine(CooldownKind)
    }

    private var lower: Bool { CooldownKind.isLowerDay(model.today.day) }

    var body: some View {
        ZStack {
            switch page {
            case .menu:
                menu.transition(Theme.slide(.leading))
            case .cardio(let name):
                CardioForm(name: name, standalone: true, startMinutes: 10, last: model.lastBout(name)) { entry in
                    model.logCardio(entry)
                    dismiss()
                }
                .transition(Theme.slide(.trailing))
            case .routine(let kind):
                CooldownRoutine(kind: kind, moves: kind.moves(lower: lower), back: { go(.menu) })
                    .transition(Theme.slide(.trailing))
            }
        }
        .clipped()
        .background(Theme.background)
    }

    private func go(_ next: Page) {
        withAnimation(reduceMotion ? nil : Theme.snappy) { page = next }
    }

    private var menu: some View {
        VStack(alignment: .leading, spacing: Theme.group) {
            Text("Cooldown").font(.title2.bold()).fontDesign(.rounded).accessibilityAddTraits(.isHeader)
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    section("Light cardio")
                    ForEach(["Indoor Walk", "Indoor Cycling", "Indoor Elliptical"], id: \.self) { name in
                        row(name, detail: "10 min, logged", symbol: CardioSymbol.symbol(name)) { go(.cardio(name)) }
                    }
                    section("Guided")
                    ForEach(CooldownKind.allCases) { kind in
                        let moves = kind.moves(lower: lower)
                        row(kind.title, detail: "\(moves.count) moves · \(CooldownKind.minutesText(moves))",
                            symbol: kind.symbol) { go(.routine(kind)) }
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            Button("Close") { dismiss() }
                .accessibilityIdentifier("cooldown.close")
                .buttonStyle(GlassCapsuleStyle(fullWidth: true))
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func section(_ title: String) -> some View {
        Text(title)
            .font(.footnote.weight(.bold))
            .textCase(.uppercase)
            .padding(.top, 8)
            .accessibilityAddTraits(.isHeader)
    }

    private func row(_ title: String, detail: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .font(.body.weight(.semibold))
                    .frame(width: 28)
                    .accessibilityHidden(true)
                Text(title).font(.body.weight(.semibold))
                Spacer(minLength: 8)
                Text(detail).font(.subheadline.weight(.medium))
            }
            .foregroundStyle(Theme.text)
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
            .background(Theme.tile, in: Theme.squircleSmall)
            .contentShape(Theme.squircleSmall)
        }
        .buttonStyle(.fluid)
    }
}

/// One guided move: a name, how long, and whether it is done on each side (the time is per side, with a switch
/// halfway).
struct CooldownMove: Hashable {
    let name: String
    let seconds: Int
    var eachSide = false

    var total: Int { eachSide ? seconds * 2 : seconds }
}

enum CooldownKind: String, CaseIterable, Identifiable, Hashable {
    case stretching, bands, foamRolling

    var id: String { rawValue }

    var title: String {
        switch self {
        case .stretching: return "Stretching"
        case .bands: return "Resistance bands"
        case .foamRolling: return "Foam rolling"
        }
    }

    var symbol: String {
        switch self {
        case .stretching: return "figure.cooldown"
        case .bands: return "figure.strengthtraining.functional"
        case .foamRolling: return "figure.rolling"
        }
    }

    static func isLowerDay(_ day: String?) -> Bool {
        let name = (day ?? "").lowercased()
        return ["leg", "lower", "glute", "squat", "hamstring", "quad"].contains { name.contains($0) }
    }

    func moves(lower: Bool) -> [CooldownMove] {
        switch (self, lower) {
        case (.stretching, true):
            return [CooldownMove(name: "Standing quad stretch", seconds: 30, eachSide: true),
                    CooldownMove(name: "Hamstring stretch", seconds: 30, eachSide: true),
                    CooldownMove(name: "Hip flexor lunge stretch", seconds: 30, eachSide: true),
                    CooldownMove(name: "Figure-four glute stretch", seconds: 30, eachSide: true),
                    CooldownMove(name: "Calf stretch", seconds: 30, eachSide: true),
                    CooldownMove(name: "Child’s pose", seconds: 45)]
        case (.stretching, false):
            return [CooldownMove(name: "Doorway chest stretch", seconds: 30, eachSide: true),
                    CooldownMove(name: "Cross-body shoulder stretch", seconds: 30, eachSide: true),
                    CooldownMove(name: "Overhead triceps stretch", seconds: 30, eachSide: true),
                    CooldownMove(name: "Lat stretch", seconds: 30, eachSide: true),
                    CooldownMove(name: "Neck side stretch", seconds: 20, eachSide: true),
                    CooldownMove(name: "Child’s pose", seconds: 45)]
        case (.bands, true):
            return [CooldownMove(name: "Banded glute bridge, 15 reps", seconds: 45),
                    CooldownMove(name: "Lateral band walk, 10 steps", seconds: 30, eachSide: true),
                    CooldownMove(name: "Banded clamshell, 12 reps", seconds: 30, eachSide: true),
                    CooldownMove(name: "Band good morning, 12 reps", seconds: 45),
                    CooldownMove(name: "Banded hamstring stretch", seconds: 30, eachSide: true)]
        case (.bands, false):
            return [CooldownMove(name: "Band pull-apart, 15 reps", seconds: 45),
                    CooldownMove(name: "Band face pull, 15 reps", seconds: 45),
                    CooldownMove(name: "Band pass-through, 10 reps", seconds: 40),
                    CooldownMove(name: "Band external rotation, 12 reps", seconds: 30, eachSide: true),
                    CooldownMove(name: "Banded lat stretch", seconds: 30, eachSide: true)]
        case (.foamRolling, true):
            return [CooldownMove(name: "Quads", seconds: 45, eachSide: true),
                    CooldownMove(name: "Hamstrings", seconds: 45, eachSide: true),
                    CooldownMove(name: "Glutes", seconds: 45, eachSide: true),
                    CooldownMove(name: "IT band and outer thigh", seconds: 30, eachSide: true),
                    CooldownMove(name: "Calves", seconds: 30, eachSide: true)]
        case (.foamRolling, false):
            return [CooldownMove(name: "Upper back", seconds: 60),
                    CooldownMove(name: "Lats", seconds: 45, eachSide: true),
                    CooldownMove(name: "Chest against a wall", seconds: 30, eachSide: true),
                    CooldownMove(name: "Rear shoulders", seconds: 30, eachSide: true),
                    CooldownMove(name: "Glutes", seconds: 45, eachSide: true)]
        }
    }

    /// "5 min", rounded to the nearest minute (at least 1).
    static func minutesText(_ moves: [CooldownMove]) -> String {
        let total = moves.reduce(0) { $0 + $1.total }
        return "\(max(1, Int((Double(total) / 60).rounded()))) min"
    }
}

/// The guided timer: the moves listed, then Start runs them one after another with a countdown. Pause, back and
/// skip are always there. The screen stays awake while it runs.
private struct CooldownRoutine: View {
    let kind: CooldownKind
    let moves: [CooldownMove]
    let back: () -> Void
    @CloseCard private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Nil before Start; `moves.count` when done.
    @State private var index: Int?
    @State private var left = 0
    @State private var paused = false
    /// Bumped when back restarts the move in place, so the countdown starts its second over.
    @State private var restart = 0

    @State private var way = PageWay()

    private var done: Bool { index == moves.count }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.group) {
            HStack {
                Button(action: back) {
                    Label("Cooldown", systemImage: "chevron.left").font(.body.weight(.semibold))
                }
                .buttonStyle(.press)
                .frame(minHeight: Theme.tap)
                Spacer()
            }
            Text(kind.title).font(.title2.bold()).fontDesign(.rounded).accessibilityAddTraits(.isHeader)
            Group {
                if let index, index < moves.count {
                    running(index)
                } else if done {
                    finished
                } else {
                    list
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            // The list, the moves and the end are three pages.
            .turnsPage(way.turned(to: done ? 2 : index == nil ? 0 : 1), way)
            .holdsPages(way, margin: 20)
            .animation(reduceMotion ? nil : Theme.spring, value: index)
            controls
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .task(id: TickID(index: index, restart: restart)) { await tick() }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }

    private var list: some View {
        ScrollView {
            VStack(spacing: 8) {
                ForEach(Array(moves.enumerated()), id: \.offset) { _, move in
                    HStack {
                        Text(move.name).font(.body.weight(.semibold))
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 8)
                        Text(move.eachSide ? "\(move.seconds) s each side" : "\(move.seconds) s")
                            .font(.subheadline.weight(.medium))
                            .monospacedDigit()
                    }
                    .padding(.horizontal, 16)
                    .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                    .background(Theme.tile, in: Theme.squircleSmall)
                }
            }
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private func running(_ index: Int) -> some View {
        let move = moves[index]
        let switched = move.eachSide && left <= move.seconds
        return VStack(spacing: 16) {
            Text("\(index + 1) of \(moves.count)")
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
            Text(move.name)
                .font(.title.bold())
                .fontDesign(.rounded)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .rolls(index, alignment: .center)
            if move.eachSide {
                Text(switched ? "Second side" : "First side")
                    .font(.headline)
                    .rolls(switched, alignment: .center)
                    .animation(reduceMotion ? nil : Theme.snappy, value: switched)
            }
            // The rest timer's ring around the countdown, filling as the move runs (not a stock progress bar).
            ZStack {
                Circle().stroke(Theme.tile, lineWidth: 12)
                Circle()
                    .trim(from: 0, to: Double(move.total - left) / Double(max(move.total, 1)))
                    .stroke(Theme.timer, style: StrokeStyle(lineWidth: 12, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(reduceMotion ? nil : .linear(duration: 1), value: left)
                    .id(index)
                Text(timeText(left))
                    .font(Theme.number(64))
                    .monospacedDigit()
                    .minimumScaleFactor(0.4)
                    .lineLimit(1)
                    .padding(.horizontal, 28)
                    .contentTransition(.numericText(countsDown: true))
                    .animation(reduceMotion ? nil : Theme.snappy, value: left)
            }
            // Smaller where there is no room: on an iPhone SE a move's name on two lines made the page taller than the
            // card, and its grabber went up under the status bar, out of reach.
            .aspectRatio(1, contentMode: .fit)
            .frame(minWidth: 110, maxWidth: 230, minHeight: 110, maxHeight: 230)
            .layoutPriority(-1)
            if index + 1 < moves.count {
                Text("Next: \(moves[index + 1].name)")
                    .font(.subheadline.weight(.semibold))
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 24)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .accessibilityElement(children: .combine)
    }

    private var finished: some View {
        VStack(spacing: 16) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 64, weight: .semibold))
                .foregroundStyle(Theme.reward)
            Text("Cooldown done").font(.title2.bold()).fontDesign(.rounded)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 48)
    }

    @ViewBuilder
    private var controls: some View {
        if let index, index < moves.count {
            HStack(spacing: 10) {
                // Like a music player: back restarts the move once it is a few seconds in (and always on the first
                // move, where it used to sit greyed out and do nothing), otherwise it goes to the move before.
                Button { rewind(index) } label: { Label("Back", systemImage: "backward.fill").labelStyle(.iconOnly) }
                    .accessibilityLabel(restarts(index) ? "Restart move" : "Previous move")
                Button { withAnimation(reduceMotion ? nil : Theme.snappy) { paused.toggle() } } label: {
                    Label(paused ? "Resume" : "Pause", systemImage: paused ? "play.fill" : "pause.fill")
                }
                Button { jump(index + 1) } label: { Label("Skip", systemImage: "forward.fill").labelStyle(.iconOnly) }
                    .accessibilityLabel("Next move")
            }
            .buttonStyle(GlassSquircleStyle(height: 56, radius: 21))
        } else if done {
            Button("Done") { dismiss() }.buttonStyle(.primary)
        } else {
            Button("Start") { jump(0) }.buttonStyle(.primary)
        }
    }

    private func restarts(_ index: Int) -> Bool {
        index == 0 || moves[index].total - left >= 3
    }

    private func rewind(_ index: Int) {
        guard restarts(index) else { return jump(index - 1) }
        paused = false
        withAnimation(reduceMotion ? nil : Theme.snappy) { left = moves[index].total }
        restart += 1
        Haptics.row()
    }

    private func jump(_ next: Int) {
        guard next >= 0 else { return }
        paused = false
        withAnimation(reduceMotion ? nil : Theme.spring) {
            index = min(next, moves.count)
            left = next < moves.count ? moves[next].total : 0
        }
        UIApplication.shared.isIdleTimerDisabled = next < moves.count
        if next >= moves.count { Haptics.success() } else if next > 0 { Haptics.row() }
    }

    private struct TickID: Hashable {
        let index: Int?
        let restart: Int
    }

    /// One second at a time. Restarts with each move or restart (the task is keyed on both).
    private func tick() async {
        guard let index, index < moves.count else { return }
        let move = moves[index]
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled, !paused else { continue }
            left -= 1
            if move.eachSide && left == move.seconds { Haptics.row() }
            if left <= 0 {
                jump(index + 1)
                return
            }
        }
    }

    private func timeText(_ seconds: Int) -> String {
        let s = max(0, seconds)
        return "\(s / 60):" + String(format: "%02d", s % 60)
    }
}

extension View {
    /// Debug builds only: `-qaCooldown` at launch opens the cooldown card over everything, so a UI test can reach
    /// it without logging a workout first.
    @ViewBuilder
    func qaCooldownHook() -> some View {
        #if DEBUG
        modifier(QACooldownHook())
        #else
        self
        #endif
    }
}

#if DEBUG
private struct QACooldownHook: ViewModifier {
    @EnvironmentObject private var model: AppModel
    @State private var open = ProcessInfo.processInfo.arguments.contains("-qaCooldown")

    func body(content: Content) -> some View {
        content.cardCover(isPresented: $open, tall: true) {
            CooldownCard().environmentObject(model)
        }
    }
}
#endif
