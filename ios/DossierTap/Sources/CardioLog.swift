import DossierCore
import SwiftUI

/// The fields for one cardio bout, as the same big tiles as a set. Time can be typed. Optional fields start empty
/// and are left off the log until they are changed.
struct CardioForm: View {
    let units: String
    var picksType: Bool
    let logged: Bool
    let onLog: (CardioEntry) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var activity: CardioActivity
    @State private var place: CardioPlace
    @State private var minutes: Double
    @State private var incline: Double
    @State private var speed: Double
    @State private var speedMode: String
    @State private var dragAxis: Axis?
    @State private var stepsDragged = 0
    @State private var scrubField: Field?
    @State private var displacement: CGFloat = 0
    @State private var scrubbing = false
    @State private var scrubOrigin: CGPoint?
    @State private var distance: Double
    @State private var pace: Int
    @State private var resistance: Int
    @State private var cadence: Int
    /// Optional fields the user has touched. Required fields are always saved.
    @State private var touched: Set<Field>
    @State private var typing: Field?

    private enum Field: String, Identifiable {
        case minutes, incline, speed, distance, pace, resistance, cadence
        var id: String { rawValue }
    }

    init(name: String, units: String, picksType: Bool, logged: Bool = false, onLog: @escaping (CardioEntry) -> Void) {
        let spec = cardioSpec(name) ?? (.walk, .indoor)
        self.units = units
        self.picksType = picksType
        self.logged = logged
        self.onLog = onLog
        _activity = State(initialValue: spec.activity)
        _place = State(initialValue: spec.place)
        _minutes = State(initialValue: 20)
        _incline = State(initialValue: spec.place == .indoor && (spec.activity == .walk || spec.activity == .jog) ? 1 : 0)
        _speedMode = State(initialValue: UserDefaults.standard.string(forKey: "cardio.speedMode") ?? (units == "kg" ? "km/h" : "mph"))
        _speed = State(initialValue: units == "kg" ? 3 / 1.609344 : 3)
        _distance = State(initialValue: 0)
        _pace = State(initialValue: 120)
        _resistance = State(initialValue: 5)
        _cadence = State(initialValue: 80)
        var start: Set<Field> = [.minutes]
        if spec.activity == .walk || spec.activity == .jog, spec.place == .indoor {
            start.formUnion([.incline, .speed])
        }
        if spec.activity == .row { start.insert(.pace) }
        if spec.activity == .cycling, spec.place == .indoor { start.formUnion([.resistance, .cadence]) }
        if spec.activity == .stairClimber || spec.activity == .elliptical { start.insert(.resistance) }
        _touched = State(initialValue: start)
    }

    // Keep one speed in miles per hour while switching display modes.
    private var shownSpeed: Double { speedMode == "km/h" ? speed * 1.609344 : speed }
    private var mileSeconds: Int { Int((3600 / max(speed, 0.1)).rounded()) }
    private var speedUnit: String { speedMode == "min/mi" ? "mph" : speedMode }
    private var distanceUnit: String { units == "kg" ? "km" : "mi" }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.group) {
            if picksType {
                Text("Cardio")
                    .font(.title2.bold())
                    .fontDesign(.rounded)
                typeRow
                placeRow
            }
            if shown.contains(.speed) {
                ChoiceBar(options: [("mph", "mph"), ("km/h", "km/h"), ("min/mi", "min/mi")],
                          selection: $speedMode)
                    .onChange(of: speedMode) { _, mode in
                        UserDefaults.standard.set(mode, forKey: "cardio.speedMode")
                        if mode == "min/mi" && speed == 0 { speed = 3 }
                    }
            }
            if picksType {
                ScrollView {
                    VStack(spacing: Theme.group) { ForEach(shown) { field in tile(field) } }
                }
                .scrollBounceBehavior(.basedOnSize)
                .scrollDisabled(scrubbing)
            } else {
                ForEach(shown) { field in tile(field) }
            }
            Button(logged ? "Log another" : "Log") { onLog(entry) }
                .buttonStyle(.primary)
                .disabled(minutes < 1)
            if picksType {
                Button("Close") { dismiss() }
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: Theme.tap)
            }
        }
        .padding(picksType ? 20 : 0)
        .frame(maxWidth: .infinity, maxHeight: picksType ? .infinity : nil, alignment: .topLeading)
        .background(picksType ? Theme.background : Color.clear)
        .cardCover(item: $typing) { field in
            typeCard(field)
        }
    }

    private var typeRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(CardioActivity.allCases, id: \.self) { item in
                    Button(item.title) {
                        activity = item
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(item == activity ? Theme.onText : Theme.text)
                    .padding(.horizontal, 14)
                    .frame(minHeight: Theme.tap)
                    .glassEffect(.choice(selected: item == activity), in: Capsule())
                }
            }
        }
    }

    private var placeRow: some View {
        HStack(spacing: 8) {
            ForEach(CardioPlace.allCases, id: \.self) { item in
                Button(item.title) { place = item }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(item == place ? Theme.onText : Theme.text)
                    .frame(maxWidth: .infinity, minHeight: Theme.tap)
                    .glassEffect(.choice(selected: item == place), in: Capsule())
            }
        }
    }

    private var shown: [Field] {
        switch activity {
        case .walk, .jog:
            return place == .indoor ? [.incline, .speed, .minutes] : [.incline, .speed, .distance, .minutes]
        case .row:
            return [.pace, .distance, .minutes]
        case .cycling:
            return place == .indoor ? [.resistance, .cadence, .minutes] : [.resistance, .speed, .distance, .minutes]
        case .stairClimber, .elliptical:
            return [.resistance, .minutes]
        case .other:
            return [.distance, .minutes]
        }
    }

    private func tile(_ field: Field) -> some View {
        let optional = !touched.contains(field) && isOptional(field)
        let adjustable = field == .minutes || field == .speed || field == .incline
        return HStack(spacing: 8) {
            stepButton("minus") { change(field, by: -1) }
                .background(Theme.text.opacity(0.08), in: Circle())
            VStack(spacing: 1) {
                Text(label(field))
                    .font(.footnote.weight(.bold))
                    .textCase(.uppercase)
                Text(optional ? "–" : valueText(field))
                    .font(Theme.number(40))
                    .monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.55)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .contentShape(Rectangle())
                    .onTapGesture { if field == .minutes || field == .pace { typing = field } }
            }
            stepButton("plus") { change(field, by: 1) }
                .background(Theme.text.opacity(0.08), in: Circle())
            if adjustable {
                CardioRail(active: scrubField == field, displacement: scrubField == field ? displacement : 0)
                    .padding(.leading, 6)
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, minHeight: 98)
        .background(Theme.tile, in: Theme.squircle)
        .contentShape(Rectangle())
        // Same hold-then-drag ownership as every number in the app (HoldToDrag): moving before the hold scrolls,
        // a still hold locks this tile until release. Horizontal or vertical, locked on the first 12 pt.
        .gesture(HoldToDrag(coordinateSpace: .global, began: { point in
            scrubOrigin = point
            scrubField = field
            scrubbing = true
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }, changed: { point in
            guard let origin = scrubOrigin else { return }
            let t = CGSize(width: point.x - origin.x, height: point.y - origin.y)
            // Lock on the first step. A diagonal drift must not reverse all prior ticks.
            guard max(abs(t.width), abs(t.height)) >= 12 || dragAxis != nil else { return }
            let axis = dragAxis ?? (abs(t.width) > abs(t.height) ? .horizontal : .vertical)
            dragAxis = axis
            let offset = axis == .horizontal ? t.width : -t.height
            displacement = offset
            let ticks = Int(offset / 12)
            guard ticks != stepsDragged else { return }
            let direction = ticks > stepsDragged ? 1.0 : -1.0
            for _ in 0..<abs(ticks - stepsDragged) {
                let prior = valueText(field)
                change(field, by: direction)
                if prior != valueText(field) { Haptics.row() }
            }
            stepsDragged = ticks
        }, ended: { _ in endScrub() }))
    }

    private func endScrub() {
        scrubbing = false
        scrubOrigin = nil
        dragAxis = nil
        scrubField = nil
        displacement = 0
        stepsDragged = 0
    }

    private func stepButton(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .frame(width: Theme.tap, height: Theme.tap)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .holdToRepeat(action)
        .accessibilityLabel(symbol == "plus" ? "More" : "Less")
    }

    private func isOptional(_ field: Field) -> Bool {
        switch activity {
        case .walk, .jog: return place == .outdoor && field != .minutes
        case .row: return field == .distance
        case .cycling: return place == .outdoor && field != .minutes
        case .stairClimber, .elliptical: return false
        case .other: return field == .distance
        }
    }

    private func label(_ field: Field) -> String {
        switch field {
        case .minutes: return "Minutes"
        case .incline: return "Incline %"
        case .speed: return speedMode
        case .distance: return distanceUnit
        case .pace: return "500 m pace"
        case .resistance: return activity == .stairClimber ? "Level" : "Resistance"
        case .cadence: return "Cadence"
        }
    }

    private func valueText(_ field: Field) -> String {
        switch field {
        case .minutes: return jsNumber(minutes)
        case .incline: return jsNumber(incline)
        case .speed: return speedMode == "min/mi" ? CardioEntry.paceText(mileSeconds) : jsNumber((shownSpeed * 10).rounded() / 10)
        case .distance: return jsNumber(distance)
        case .pace: return CardioEntry.paceText(pace)
        case .resistance: return "\(resistance)"
        case .cadence: return "\(cadence)"
        }
    }

    private func change(_ field: Field, by direction: Double) {
        touched.insert(field)
        switch field {
        case .minutes: minutes = min(300, max(1, minutes + direction))
        case .incline: incline = min(40, max(0, incline + direction * 0.5))
        case .speed:
            if speedMode == "min/mi" {
                speed = 3600 / Double(max(90, min(36000, mileSeconds + Int(direction) * 5)))
            } else {
                let next = max(0, ((shownSpeed + direction * 0.1) * 10).rounded() / 10)
                speed = min(40, speedMode == "km/h" ? next / 1.609344 : next)
            }
        case .distance: distance = min(200, max(0, ((distance + direction * 0.1) * 10).rounded() / 10))
        case .pace: pace = min(600, max(60, pace + Int(direction) * 5))
        case .resistance: resistance = min(30, max(1, resistance + Int(direction)))
        case .cadence: cadence = min(200, max(20, cadence + Int(direction)))
        }
    }

    private var entry: CardioEntry {
        func keep(_ field: Field) -> Bool { touched.contains(field) || !isOptional(field) }
        return CardioEntry(
            activity: activity, place: place, minutes: minutes,
            incline: keep(.incline) && shown.contains(.incline) ? incline : nil,
            speed: keep(.speed) && shown.contains(.speed) && speedMode != "min/mi" ? (shownSpeed * 10).rounded() / 10 : nil,
            speedUnit: keep(.speed) && shown.contains(.speed) && speedMode != "min/mi" ? speedUnit : nil,
            milePaceSeconds: keep(.speed) && shown.contains(.speed) && speedMode == "min/mi" ? mileSeconds : nil,
            distance: keep(.distance) && shown.contains(.distance) && distance > 0 ? distance : nil,
            distanceUnit: keep(.distance) && shown.contains(.distance) && distance > 0 ? distanceUnit : nil,
            paceSeconds: keep(.pace) && shown.contains(.pace) ? pace : nil,
            resistance: keep(.resistance) && shown.contains(.resistance) ? resistance : nil,
            cadence: keep(.cadence) && shown.contains(.cadence) ? cadence : nil
        )
    }

    private func typeCard(_ field: Field) -> some View {
        TypeValueCard(title: label(field), text: field == .pace ? CardioEntry.paceText(pace) : jsNumber(minutes)) { raw in
            if field == .pace {
                pace = CardioForm.parsePace(raw) ?? pace
            } else if let n = Double(raw), n > 0 {
                minutes = min(300, n)
            }
            touched.insert(field)
            typing = nil
        } cancel: { typing = nil }
    }

    static func parsePace(_ text: String) -> Int? {
        let parts = text.split(separator: ":").map(String.init)
        if parts.count == 2, let m = Int(parts[0]), let s = Int(parts[1]), s < 60 {
            return min(600, max(0, m * 60 + s))
        }
        if let seconds = Int(text) { return min(600, max(0, seconds)) }
        return nil
    }
}

/// A number typed on the app's own card.
private struct TypeValueCard: View {
    let title: String
    @State private var text: String
    let save: (String) -> Void
    let cancel: () -> Void

    init(title: String, text: String, save: @escaping (String) -> Void, cancel: @escaping () -> Void) {
        self.title = title
        _text = State(initialValue: text)
        self.save = save
        self.cancel = cancel
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.title2.bold())
                .fontDesign(.rounded)
            TextField(title, text: $text)
                .font(.title.weight(.semibold))
                .fontDesign(.rounded)
                .keyboardType(.numbersAndPunctuation)
                .padding(16)
                .background(Theme.tile, in: Theme.squircleSmall)
            Button("Save") { save(text) }
                .buttonStyle(.primary)
            Button("Cancel", action: cancel)
                .font(.body.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: Theme.tap)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.background, in: RoundedRectangle(cornerRadius: 36, style: .continuous))
        .padding(.horizontal, 8)
        .padding(.bottom, 8)
    }
}

/// Position describes this drag only. The center is the value at touch-down, independent of the machine.
private struct CardioRail: View {
    let active: Bool
    let displacement: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let travel = 33 * tanh(displacement / 56)
        ZStack {
            Capsule().fill(Theme.text.opacity(0.2)).frame(width: 3, height: 70)
            ForEach(-4...4, id: \.self) { tick in
                Capsule().fill(Theme.text.opacity(tick == 0 ? 0.85 : 0.4))
                    .frame(width: tick == 0 ? 14 : 8, height: 1.5)
                    .offset(y: CGFloat(tick) * 8.5)
            }
            Capsule().fill(Theme.text).frame(width: 4, height: max(1, abs(travel)))
                .offset(y: -travel / 2)
            Circle().fill(Theme.text).frame(width: active ? 20 : 12)
                .offset(y: -travel)
        }
        .frame(width: 24, height: 78)
        .animation(active || reduceMotion ? nil : .smooth(duration: 0.18), value: active)
    }
}
