import DossierCore
import SwiftUI

// A class's heart rate from the Apple Watch (HealthSync.heart): on the card that logs it, and its zones on Today and in
// History.

enum ClassHeartWords {
    /// What a planned class asks for. With its heart rate on, also what has to happen before it.
    static var plan: String {
        "Log it when class ends: which one, when, how long."
            + (UserDefaults.standard.bool(forKey: HealthSync.classesKey) ? " For your heart rate, start a workout on your Watch before class." : "")
    }
}

/// On the class card: the heart rate at the time and length set over it, what is missing for one, or the offer to turn
/// it on. Nothing on an iPhone without a Watch.
struct ClassHeartTile: View {
    struct Found: Equatable {
        let start: Date
        let minutes: Double
        let heart: ClassHeart
    }

    let start: Date
    let minutes: Double
    @Binding var found: Found?
    @ObservedObject private var health = HealthSync.shared
    @AppStorage(HealthSync.classesKey) private var on = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Looked once, so the card doesn't say there is none before it knows.
    @State private var looked = false

    private struct Asked: Equatable {
        let start: Date
        let minutes: Double
        let on: Bool
    }

    var body: some View {
        VStack(spacing: 0) {
            if on, health.status != .unavailable {
                if let heart = found?.heart {
                    numbers(heart).transition(Theme.unfold)
                } else if looked {
                    note("Your Watch has no workout around this time. Start one on it before class, or there is too little to read. If you only just ended it, log the class: your heart rate is added once it arrives.")
                        .transition(Theme.unfold)
                }
            } else if !on, health.status != .unavailable, WatchLink.shared.isPaired {
                note("See your average, your highest and your time in each zone. Start a workout on your Watch before class, or there is too little to read.", asks: true)
                    .transition(Theme.unfold)
            }
        }
        .animation(reduceMotion ? nil : Theme.snappy, value: on)
        .task(id: Asked(start: start, minutes: minutes, on: on)) {
            guard on else { return }
            // Not at every step of a slider.
            if looked { try? await Task.sleep(for: .milliseconds(350)) }
            guard !Task.isCancelled else { return }
            _ = await health.askAgain(classes: true)
            let heart = await health.heart(start: start, minutes: minutes, on: DayDate(start))
            guard !Task.isCancelled else { return }
            withAnimation(reduceMotion ? nil : Theme.snappy) {
                found = heart.map { Found(start: start, minutes: minutes, heart: $0) }
                looked = true
            }
        }
    }

    private var title: some View {
        Label("Heart rate", systemImage: "heart.fill")
            .font(.footnote.weight(.bold)).textCase(.uppercase)
            .accessibilityAddTraits(.isHeader)
    }

    private func note(_ text: String, asks: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            title
            Text(text).font(.subheadline.weight(.medium)).fixedSize(horizontal: false, vertical: true)
            if asks {
                Button("Turn on") { Task { await health.setReadsClasses(true) } }.buttonStyle(.glassCapsule).felt()
            }
        }
        .modifier(Tile())
    }

    private func numbers(_ heart: ClassHeart) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            title
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 22) { both(heart) }
                VStack(alignment: .leading, spacing: 4) { both(heart) }
            }
            if !heart.zones.isEmpty { HeartZoneBars(zones: heart.zones) }
        }
        .modifier(Tile())
    }

    @ViewBuilder private func both(_ heart: ClassHeart) -> some View {
        number(heart.average, "average")
        number(heart.highest, "highest")
    }

    private func number(_ value: Int, _ word: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Text("\(value)").font(Theme.number(34)).monospacedDigit()
                .contentTransition(.numericText(value: Double(value)))
            Text(word).font(.subheadline.weight(.semibold))
        }
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(word) \(value) beats per minute")
    }

    private struct Tile: ViewModifier {
        func body(content: Content) -> some View {
            content
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.tile, in: Theme.squircle)
        }
    }
}

/// A line for each zone, the lowest first: where it is, a bar as long as the time in it, and that time.
struct HeartZoneBars: View {
    let zones: [HeartZone]
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let most = max(zones.map(\.seconds).max() ?? 0, 1)
        Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 6) {
            ForEach(zones.indices, id: \.self) { i in
                GridRow {
                    Text("Zone \(i + 1)").fontWeight(.semibold).fixedSize()
                    // The largest text leaves no room for these.
                    if !typeSize.isAccessibilitySize {
                        Text(range(i)).foregroundStyle(Theme.mid).fixedSize()
                        bar(Double(zones[i].seconds) / Double(most))
                    }
                    Text(CardioEntry.paceText(zones[i].seconds)).fontWeight(.semibold).fixedSize()
                        .gridColumnAlignment(.trailing)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Zone \(i + 1), \(spoken(i)), \(time(zones[i].seconds))")
            }
        }
        .font(.footnote)
        .monospacedDigit()
        .foregroundStyle(Theme.text)
    }

    private func bar(_ part: Double) -> some View {
        GeometryReader { space in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.text.opacity(0.12))
                if part > 0 { Capsule().fill(Theme.text).frame(width: max(8, space.size.width * part)) }
            }
        }
        .frame(height: 8)
    }

    /// "under 118", "118 to 131", "158 and up".
    private func range(_ i: Int) -> String {
        let next = i + 1 < zones.count ? zones[i + 1].from : nil
        switch (zones[i].from, next) {
        case let (from?, next?): return "\(from) to \(max(from, next - 1))"
        case let (from?, nil): return "\(from) and up"
        case let (nil, next?): return "under \(next)"
        case (nil, nil): return ""
        }
    }

    private func spoken(_ i: Int) -> String { range(i) + " beats per minute" }

    private func time(_ seconds: Int) -> String {
        Duration.seconds(seconds).formatted(.units(allowed: [.minutes, .seconds], width: .wide))
    }
}
