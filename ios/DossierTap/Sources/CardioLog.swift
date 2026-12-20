import DossierCore
import SwiftUI

/// The fields for one cardio bout. The exercise was already picked from the list, so the activity and place come
/// from its name. Speed or distance units come from Settings; the one switch here is speed vs pace. Each number has
/// a slider that drags straight away (no hold) and always sits where the number is. Optional fields start empty and
/// are left off the log until they are changed.
struct CardioForm: View {
    let name: String
    /// On its own card: the exercise name as the title, and a Close button.
    var standalone: Bool
    let logged: Bool
    /// The bout is being logged as it ends (Home, the workout screen), so Apple Health's heart rate for the last
    /// `minutes` is this bout's. False when adding to a past day, where the clock times are unknown.
    let liveHeartRate: Bool
    let onLog: (CardioEntry) -> Void
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var health = HealthSync.shared
    /// Average and highest bpm over the bout, read from Health. Nil until read, or when Health had none.
    @State private var heart: (avg: Int, max: Int)?
    @State private var heartRead = false
    @CloseCard private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let activity: CardioActivity
    private let place: CardioPlace
    @State private var minutes: Double = 20
    @State private var incline: Double
    /// In the Settings speed unit (mph or km/h).
    @State private var speed: Double?
    /// Pace mode: seconds per mile, or per kilometre in metric.
    @State private var pace: Double?
    @AppStorage("cardio.rateMode") private var rateMode = "speed"
    @State private var distance: Double = 0
    @State private var rowPace: Double = 120
    @State private var resistance: Double = 5
    @State private var cadence: Double = 80
    /// Optional fields the user has touched. Required fields are always saved.
    @State private var touched: Set<Field>
    @State private var typing: Field?
    @State private var sliding = false
    /// A class's type ("Signature50: Full Body") and, for Pilates, its level. Both start on the last ones logged.
    @State private var classType: String
    @State private var level: String
    @AppStorage private var lastClassType: String
    @AppStorage private var lastLevel: String

    enum Field: String, Identifiable, CaseIterable {
        case minutes, incline, speed, distance, pace, resistance, cadence
        var id: String { rawValue }
    }

    init(name: String, standalone: Bool, logged: Bool = false, liveHeartRate: Bool = true, startMinutes: Double? = nil,
         onLog: @escaping (CardioEntry) -> Void) {
        let spec = cardioSpec(name) ?? (.walk, .indoor)
        self.name = cardioName(spec.activity, spec.place)
        self.standalone = standalone
        self.logged = logged
        self.liveHeartRate = liveHeartRate
        self.onLog = onLog
        activity = spec.activity
        place = spec.place
        let treadmill = spec.place == .indoor && (spec.activity == .walk || spec.activity == .jog)
        _incline = State(initialValue: treadmill ? 1 : 0)
        var start: Set<Field> = [.minutes]
        if treadmill { start.formUnion([.incline, .speed]) }
        if spec.activity == .row { start.insert(.pace) }
        if spec.activity == .cycling, spec.place == .indoor { start.formUnion([.resistance, .cadence]) }
        if spec.activity == .stairClimber || spec.activity == .elliptical { start.insert(.resistance) }
        _touched = State(initialValue: start)
        let typeKey = "class.\(spec.activity.rawValue).type"
        let levelKey = "class.\(spec.activity.rawValue).level"
        _lastClassType = AppStorage(wrappedValue: "", typeKey)
        _lastLevel = AppStorage(wrappedValue: "", levelKey)
        // The last class of this kind, else the one most people take.
        let classes = studioClasses(spec.activity)
        let saved = UserDefaults.standard.string(forKey: typeKey) ?? ""
        let picked = classes.first { $0.name == saved }
            ?? classes.first { $0.name.hasPrefix("Signature50") } ?? classes.first
        _classType = State(initialValue: picked?.name ?? "")
        if let picked, spec.activity.isClass { _minutes = State(initialValue: picked.minutes) }
        if let startMinutes { _minutes = State(initialValue: startMinutes) }
        let savedLevel = UserDefaults.standard.string(forKey: levelKey) ?? ""
        _level = State(initialValue: pilatesLevels.contains(savedLevel) ? savedLevel : pilatesLevels[0])
    }

    private var metric: Bool { model.speedUnit == "km/h" }
    private var paceMode: Bool { rateMode == "pace" }
    private var distanceUnit: String { metric ? "km" : "mi" }
    private var speedValue: Double { speed ?? (metric ? 5 : 3) }
    /// Seconds per mile or km, worked out from the speed until pace is set itself.
    private var paceValue: Double { pace ?? (3600 / max(speedValue, 0.5) / 5).rounded() * 5 }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.group) {
            if standalone {
                Text(name)
                    .font(.title2.bold())
                    .fontDesign(.rounded)
                    .accessibilityAddTraits(.isHeader)
            }
            if shown.contains(.speed) {
                ChoiceBar(options: [(model.speedUnit, "speed"), (model.paceUnit, "pace")],
                          selection: Binding(get: { rateMode }, set: switchRate))
            }
            if standalone {
                ScrollView {
                    VStack(spacing: Theme.group) {
                        if activity.isClass { classPickers }
                        ForEach(shown) { field in tile(field) }
                        if showsHeart { heartTile }
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
                .scrollDisabled(sliding)
            } else {
                if activity.isClass { classPickers }
                ForEach(shown) { field in tile(field) }
                if showsHeart { heartTile }
            }
            Button(logged ? "Log another" : "Log") {
                if activity.isClass {
                    lastClassType = classType
                    if activity == .pilates { lastLevel = level }
                }
                onLog(entry)
            }
                .buttonStyle(.primary)
                .disabled(minutes < 1)
            if standalone {
                Button("Close") { dismiss() }
                    .buttonStyle(GlassCapsuleStyle(fullWidth: true))
            }
        }
        .padding(standalone ? 20 : 0)
        .frame(maxWidth: .infinity, maxHeight: standalone ? .infinity : nil, alignment: .topLeading)
        .background(standalone ? Theme.background : Color.clear)
        .animation(reduceMotion ? nil : Theme.snappy, value: rateMode)
        .cardCover(item: $typing) { field in
            typeCard(field)
        }
        // Read again whenever the length changes (after the slider settles), so the window matches the bout.
        .task(id: showsHeart ? minutes : -1) {
            guard showsHeart else { return }
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            await readHeart()
        }
    }

    // MARK: Heart rate

    private var showsHeart: Bool { liveHeartRate && health.heartRateOn }

    /// The bout ended about now and lasted `minutes`; two minutes either side catches a late or early watch sample.
    private func readHeart() async {
        let end = Date().addingTimeInterval(120)
        let start = end.addingTimeInterval(-(minutes * 60 + 240))
        let found = await health.heartRate(from: start, to: end)
        withAnimation(reduceMotion ? nil : Theme.snappy) {
            heart = found
            heartRead = true
        }
    }

    private var heartTile: some View {
        HStack(spacing: 12) {
            Image(systemName: "heart.fill")
                .font(.title3.weight(.semibold))
                .frame(width: Theme.tap, height: Theme.tap)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Heart rate")
                    .font(.footnote.weight(.bold))
                    .textCase(.uppercase)
                if let heart {
                    HStack(alignment: .firstTextBaseline, spacing: 14) {
                        heartNumber(heart.avg, "avg")
                        heartNumber(heart.max, "max")
                    }
                } else {
                    Text(heartRead ? "None from your watch in the last \(jsNumber(minutes)) min" : "Reading…")
                        .font(.subheadline.weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
            Button {
                Task { await readHeart() }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.body.weight(.semibold))
                    .frame(width: Theme.tap, height: Theme.tap)
                    .background(Theme.text.opacity(0.08), in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.press)
            .accessibilityLabel("Read heart rate again")
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.tile, in: Theme.squircle)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Heart rate")
        .accessibilityValue(heart.map { "\($0.avg) average, \($0.max) highest, beats per minute" } ?? "None found")
    }

    private func heartNumber(_ value: Int, _ word: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text("\(value)")
                .font(Theme.number(32))
                .monospacedDigit()
                .contentTransition(.numericText(value: Double(value)))
            Text("bpm \(word)").font(.subheadline.weight(.semibold))
        }
        .lineLimit(1)
    }

    /// Speed and pace are one number shown two ways: switching converts, so the slider stays put in meaning.
    private func switchRate(_ mode: String) {
        guard mode != rateMode else { return }
        if mode == "pace" {
            pace = paceValue
        } else if let pace {
            speed = ((3600 / max(pace, 60)) * 10).rounded() / 10
        }
        rateMode = mode
    }

    // MARK: Classes

    /// The class's type as a grid of tiles (format above its focus), then the level for Pilates.
    @ViewBuilder private var classPickers: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Class").font(.footnote.weight(.bold)).textCase(.uppercase).foregroundStyle(Theme.mid)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                ForEach(studioClasses(activity), id: \.name) { item in classTile(item) }
            }
        }
        if activity == .pilates {
            VStack(alignment: .leading, spacing: 8) {
                Text("Level").font(.footnote.weight(.bold)).textCase(.uppercase).foregroundStyle(Theme.mid)
                ChoiceBar(options: pilatesLevels.map { ($0 == pilatesLevels[0] ? "All" : $0, $0) }, selection: $level)
                    .accessibilityLabel("Level")
            }
        }
    }

    private func classTile(_ item: StudioClass) -> some View {
        let on = item.name == classType
        let parts = item.name.components(separatedBy: ": ")
        return Button {
            withAnimation(reduceMotion ? nil : Theme.snappy) {
                classType = item.name
                minutes = item.minutes
            }
        } label: {
            VStack(alignment: .leading, spacing: 1) {
                Text(parts[0]).font(.subheadline.weight(.bold)).fontDesign(.rounded)
                if parts.count > 1 {
                    Text(parts[1]).font(.caption.weight(.medium)).opacity(0.78)
                }
            }
            .lineLimit(2)
            .minimumScaleFactor(0.85)
            .multilineTextAlignment(.leading)
            .foregroundStyle(on ? Theme.onText : Theme.text)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
            .background(on ? Theme.accent : Theme.tile, in: Theme.squircleSmall)
            .contentShape(Theme.squircleSmall)
        }
        .buttonStyle(.fluid)
        .accessibilityLabel(item.name)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private var shown: [Field] {
        switch activity {
        case .walk, .jog:
            return place == .indoor ? [.incline, .speed, .minutes] : [.speed, .distance, .minutes]
        case .row:
            return [.pace, .distance, .minutes]
        case .cycling:
            return place == .indoor ? [.resistance, .cadence, .minutes] : [.speed, .distance, .minutes]
        case .stairClimber, .elliptical:
            return [.resistance, .minutes]
        case .other:
            return [.distance, .minutes]
        case .solidCore, .pilates:
            return [.minutes]
        }
    }

    private func tile(_ field: Field) -> some View {
        let empty = !touched.contains(field) && isOptional(field)
        let spec = range(field)
        return VStack(spacing: 4) {
            HStack(spacing: 8) {
                stepButton("minus") { step(field, by: -1) }
                VStack(spacing: 1) {
                    Text(label(field))
                        .font(.footnote.weight(.bold))
                        .textCase(.uppercase)
                    Text(empty ? "–" : valueText(field))
                        .font(Theme.number(40))
                        .monospacedDigit()
                        .contentTransition(.numericText(value: value(field)))
                        .lineLimit(1).minimumScaleFactor(0.55)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .contentShape(Rectangle())
                        .onTapGesture { if field == .minutes || field == .pace || (field == .speed && paceMode) { typing = field } }
                }
                stepButton("plus") { step(field, by: 1) }
            }
            CardioSlider(value: Binding(get: { value(field) }, set: { set(field, $0) }),
                         range: spec.bounds, step: spec.step, empty: empty, sliding: $sliding)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 12)
        .padding(.top, 9)
        .padding(.bottom, 4)
        .frame(maxWidth: .infinity)
        .background(Theme.tile, in: Theme.squircle)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(label(field))
        .accessibilityValue(empty ? "Not set" : valueText(field))
        .accessibilityAdjustableAction { direction in
            step(field, by: direction == .increment ? 1 : -1)
        }
    }

    private func stepButton(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .frame(width: Theme.tap, height: Theme.tap)
                .background(Theme.text.opacity(0.08), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.press)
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
        case .solidCore, .pilates: return false
        }
    }

    private func label(_ field: Field) -> String {
        switch field {
        case .minutes: return "Minutes"
        case .incline: return "Incline %"
        case .speed: return paceMode ? model.paceUnit : model.speedUnit
        case .distance: return distanceUnit
        case .pace: return "500 m pace"
        case .resistance: return activity == .stairClimber ? "Level" : "Resistance"
        case .cadence: return "Cadence"
        }
    }

    /// The slider's whole range is the field's whole range, so the thumb always matches the number.
    private func range(_ field: Field) -> (bounds: ClosedRange<Double>, step: Double) {
        switch field {
        case .minutes: return (1...180, 1)
        case .incline: return (0...20, 0.5)
        case .speed:
            if paceMode { return metric ? (180...1200, 5) : (300...1800, 5) }
            return metric ? (1...20, 0.1) : (0.5...12, 0.1)
        case .distance: return metric ? (0...40, 0.1) : (0...25, 0.1)
        case .pace: return (60...240, 1)
        case .resistance: return (1...30, 1)
        case .cadence: return (20...160, 1)
        }
    }

    private func value(_ field: Field) -> Double {
        switch field {
        case .minutes: return minutes
        case .incline: return incline
        case .speed: return paceMode ? paceValue : speedValue
        case .distance: return distance
        case .pace: return rowPace
        case .resistance: return resistance
        case .cadence: return cadence
        }
    }

    private func set(_ field: Field, _ raw: Double) {
        let spec = range(field)
        let v = min(spec.bounds.upperBound, max(spec.bounds.lowerBound, (raw / spec.step).rounded() * spec.step))
        let clean = (v * 10).rounded() / 10
        touched.insert(field)
        switch field {
        case .minutes: minutes = clean
        case .incline: incline = clean
        case .speed: if paceMode { pace = v.rounded() } else { speed = clean }
        case .distance: distance = clean
        case .pace: rowPace = v.rounded()
        case .resistance: resistance = v.rounded()
        case .cadence: cadence = v.rounded()
        }
    }

    private func step(_ field: Field, by direction: Double) {
        withAnimation(reduceMotion ? nil : Theme.quick) {
            set(field, value(field) + direction * range(field).step)
        }
    }

    private func valueText(_ field: Field) -> String {
        switch field {
        case .speed: return paceMode ? CardioEntry.paceText(Int(paceValue)) : jsNumber(speedValue)
        case .pace: return CardioEntry.paceText(Int(rowPace))
        case .resistance, .cadence: return "\(Int(value(field)))"
        default: return jsNumber(value(field))
        }
    }

    private var entry: CardioEntry {
        func keep(_ field: Field) -> Bool { shown.contains(field) && (touched.contains(field) || !isOptional(field)) }
        let rate = keep(.speed)
        return CardioEntry(
            activity: activity, place: place, minutes: minutes,
            incline: keep(.incline) ? incline : nil,
            speed: rate && !paceMode ? speedValue : nil,
            speedUnit: rate && !paceMode ? model.speedUnit : nil,
            milePaceSeconds: rate && paceMode && !metric ? Int(paceValue) : nil,
            distance: keep(.distance) && distance > 0 ? distance : nil,
            distanceUnit: keep(.distance) && distance > 0 ? distanceUnit : nil,
            paceSeconds: keep(.pace) ? Int(rowPace) : nil,
            resistance: keep(.resistance) ? Int(resistance) : nil,
            cadence: keep(.cadence) ? Int(cadence) : nil,
            kmPaceSeconds: rate && paceMode && metric ? Int(paceValue) : nil,
            classType: activity.isClass && !classType.isEmpty ? classType : nil,
            level: activity == .pilates ? level : nil,
            avgHeartRate: showsHeart ? heart?.avg : nil,
            maxHeartRate: showsHeart ? heart?.max : nil
        )
    }

    private func typeCard(_ field: Field) -> some View {
        TypeValueCard(title: label(field), text: valueText(field)) { raw in
            if field == .minutes {
                if let n = Double(raw), n > 0 { set(.minutes, n) }
            } else if let seconds = CardioForm.parsePace(raw, max: field == .pace ? 600 : 3600) {
                set(field, Double(seconds))
            }
            typing = nil
        } cancel: { typing = nil }
    }

    static func parsePace(_ text: String, max limit: Int = 600) -> Int? {
        let parts = text.split(separator: ":").map(String.init)
        if parts.count == 2, let m = Int(parts[0]), let s = Int(parts[1]), s < 60 {
            return min(limit, max(0, m * 60 + s))
        }
        if let seconds = Int(text) { return min(limit, max(0, seconds)) }
        return nil
    }
}

/// A slider that moves the moment the finger does: the drag is relative (grab anywhere, no jump), a tap jumps to
/// the spot, and the thumb is always drawn at the value, so it never stops short of the number. A light tick on
/// every step.
private struct CardioSlider: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    var empty = false
    @Binding var sliding: Bool
    @State private var start: Double?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            let width = max(1, geo.size.width - 24)
            let span = range.upperBound - range.lowerBound
            let fraction = empty ? 0 : min(1, max(0, (value - range.lowerBound) / span))
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.text.opacity(0.14)).frame(height: 6)
                    .padding(.horizontal, 12)
                Capsule().fill(Theme.text.opacity(empty ? 0 : 0.9))
                    .frame(width: width * fraction, height: 6)
                    .padding(.leading, 12)
                Circle().fill(Color.white)
                    .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
                    .frame(width: start == nil ? 24 : 30, height: start == nil ? 24 : 30)
                    .frame(width: 24, height: 24)
                    .offset(x: width * fraction)
                    .opacity(empty ? 0.5 : 1)
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .contentShape(Rectangle())
            .highPriorityGesture(DragGesture(minimumDistance: 0, coordinateSpace: .local)
                .onChanged { drag in
                    if start == nil {
                        withAnimation(reduceMotion ? nil : Theme.quick) { start = empty ? range.lowerBound : value }
                        sliding = true
                    }
                    guard let start, abs(drag.translation.width) > 0.5 else { return }
                    value = start + Double(drag.translation.width / width) * span
                }
                .onEnded { drag in
                    // A tap (no travel) jumps the thumb to where it landed.
                    if abs(drag.translation.width) < 3 {
                        let target = range.lowerBound + Double((drag.location.x - 12) / width) * span
                        withAnimation(reduceMotion ? nil : Theme.snappy) { value = target }
                    }
                    withAnimation(reduceMotion ? nil : Theme.quick) { start = nil }
                    sliding = false
                })
        }
        .frame(height: Theme.tap)
        .reservesHorizontalDrag()
        .sensoryFeedback(.selection, trigger: (value / step).rounded())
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
                .buttonStyle(GlassCapsuleStyle(fullWidth: true))
        }
        .padding(20)
        .padding(.top, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface()
    }
}

/// Log cardio from Home: your three most recent first, then the rest grouped Indoor and Outdoor. A pick shows the
/// bout's numbers on the same card. No second card slides up.
struct CardioCard: View {
    let onLog: (CardioEntry) -> Void
    @EnvironmentObject private var model: AppModel
    @CloseCard private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pick: String?

    /// The three cardio bouts you logged most recently, newest first. Classes are logged from their own workout
    /// name, not from this list.
    private var recent: [String] {
        var seen = Set<String>()
        var out: [String] = []
        for day in model.history.reversed().prefix(120) {
            for bout in model.cardio(on: day.entry) where !bout.activity.isClass && seen.insert(bout.name).inserted {
                out.append(bout.name)
                if out.count == 3 { return out }
            }
        }
        return out
    }

    /// The rest of the catalog where it was done, Indoor or Outdoor, in catalog order.
    private func others(_ place: CardioPlace, skipping shown: [String]) -> [String] {
        let skip = Set(shown.map(normName))
        return cardioCatalog.filter { name in
            cardioSpec(name)?.place == place && !skip.contains(normName(name))
        }
    }

    var body: some View {
        ZStack {
            if let pick {
                CardioForm(name: pick, standalone: true, onLog: onLog)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            } else {
                list.transition(.move(edge: .leading).combined(with: .opacity))
            }
        }
        .animation(reduceMotion ? nil : Theme.snappy, value: pick)
        .background(Theme.background)
    }

    private var list: some View {
        let recent = self.recent
        return VStack(alignment: .leading, spacing: Theme.group) {
            Text("Cardio").font(.title2.bold()).fontDesign(.rounded).accessibilityAddTraits(.isHeader)
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.section) {
                    group("Recent", recent, fullName: true)
                    group("Indoor", others(.indoor, skipping: recent), fullName: false)
                    group("Outdoor", others(.outdoor, skipping: recent), fullName: false)
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            Button("Close") { dismiss() }
                .buttonStyle(GlassCapsuleStyle(fullWidth: true))
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// A titled group of rows. Under Indoor or Outdoor a row reads just the activity ("Walk"); under Recent it
    /// keeps the full name ("Outdoor Walk").
    @ViewBuilder
    private func group(_ title: String, _ names: [String], fullName: Bool) -> some View {
        if !names.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text(title).font(.headline).accessibilityAddTraits(.isHeader)
                ForEach(names, id: \.self) { name in
                    Button { pick = name } label: {
                        HStack {
                            Text(fullName ? name : (cardioSpec(name)?.activity.title ?? name))
                                .font(.body.weight(.semibold))
                            Spacer()
                        }
                        .foregroundStyle(Theme.text)
                        .padding(.horizontal, 16)
                        .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                        .background(Theme.tile, in: Theme.squircleSmall)
                        .contentShape(Theme.squircleSmall)
                    }
                    .buttonStyle(.fluid)
                    .accessibilityLabel(name)
                }
            }
        }
    }
}
