import DossierCore
import SwiftUI

/// The bout before this one, in the units on now.
struct LastBout {
    let date: DayDate
    let today: Bool
    let entry: CardioEntry

    /// "Last time, Dec 19: Incline 3% · 3.4 mph · 30 min", or without the day where that is too wide.
    func line(dated: Bool) -> String {
        let day = today ? "today" : date.date().formatted(.dateTime.month(.abbreviated).day())
        return "Last time\(dated ? ", " + day : ""): \(entry.summary)"
    }
}

/// The fields for one cardio bout. The exercise was already picked from the list, so the activity and place come
/// from its name. Speed or distance units come from Settings; the one switch here is speed vs pace. Each number has
/// a slider that drags straight away (no hold) and always sits where the number is. Optional fields start empty and
/// are left off the log until they are changed.
struct CardioForm: View {
    let name: String
    /// The card's title when it differs from the activity: a class shows the user's own name ("Solid Core").
    let title: String?
    /// A class logged right after it happened: shows its start time, and Cooldown (when on) beside Log class.
    let onCooldown: ((CardioEntry) -> Void)?
    /// On its own card: the exercise name as the title, and a Close button.
    var standalone: Bool
    let logged: Bool
    /// A short phone (iPhone SE): lower tiles, so all of them and Log stand above the tab bar.
    let tight: Bool
    /// During a workout: the exercise after this one, for the round skip button beside Log. Nil on the last.
    let skipTo: String?
    let onSkip: () -> Void
    /// During a workout with nothing left to log: Finish is the main button, and Log another a smaller one under it.
    let onFinish: (() -> Void)?
    let onLog: (CardioEntry) -> Void
    /// What this cardio was last time: the form opens on it, and once a number is moved, orange marks where it was.
    /// Kept as it was when the form opened, so logging this bout doesn't move the marks.
    @State private var last: LastBout?
    /// False where the page already says it, beside the name.
    let saysLast: Bool
    /// The bout is happening now, so the form has its timer. Not for a past day, nor a class logged afterwards.
    let timed: Bool
    private let clock = CardioClock.shared
    @EnvironmentObject private var model: AppModel
    @CloseCard private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The user's own word for a sport ("BJJ"), which has nothing but its minutes.
    private let sport: String?
    private let activity: CardioActivity
    private let place: CardioPlace
    @State private var minutes: Double = 20
    @State private var incline: Double
    /// In the Settings speed unit (mph or km/h).
    @State private var speed: Double?
    /// Pace mode: seconds per mile, or per kilometre in metric.
    @State private var pace: Double?
    @AppStorage("cardio.rateMode") private var rateMode = "speed"
    @State private var distance: Double
    @State private var rowPace: Double
    @State private var resistance: Double
    @State private var cadence: Double
    /// Optional fields the user has touched. Required fields are always saved.
    @State private var touched: Set<Field>
    /// Numbers past the end of their slider, as they came in or were typed: it reaches that far, so + never cuts them.
    @State private var reach: [Field: Double]
    @State private var typing: Field?
    @State private var sliding = false
    /// A class's type ("S 50 · Full body") and, for Pilates, its level. Both start on the last ones logged.
    @State private var classType: String
    @State private var level: String
    @AppStorage private var lastClassType: String
    @AppStorage private var lastLevel: String

    /// When the class began, in minutes after midnight (5-minute steps).
    @State private var startClock: Double
    @State private var types: [StudioClass]
    @State private var addingType = false
    @State private var renaming: StudioClass?
    @State private var typedName = ""
    /// Its heart rate from the Watch, and the time and length it was read for.
    @State private var heart: ClassHeartTile.Found?
    /// Where this form stands, and the numbers it opened with, for what comes back after iOS closed the app.
    private let host: KeptCardio.Host
    private let session: String?
    @State private var opened: KeptCardio.Numbers

    enum Field: String, Identifiable, CaseIterable {
        case start, minutes, incline, speed, distance, pace, resistance, cadence
        var id: String { rawValue }
    }

    init(name: String, title: String? = nil, standalone: Bool, logged: Bool = false, tight: Bool = false,
         skipTo: String? = nil, onSkip: @escaping () -> Void = {}, onFinish: (() -> Void)? = nil, startMinutes: Double? = nil,
         last: LastBout? = nil, timed: Bool = false, saysLast: Bool = true,
         host: KeptCardio.Host = .card, session: String? = nil, onCooldown: ((CardioEntry) -> Void)? = nil, onLog: @escaping (CardioEntry) -> Void) {
        let spec = cardioSpec(name) ?? (.other, .indoor)
        // Not a sport of the log yet the first time.
        let sport = isSport(name) || cardioSpec(name) == nil ? name : nil
        self.sport = sport
        self.name = sport ?? cardioName(spec.activity, spec.place)
        self.title = title
        self.onCooldown = onCooldown
        self.standalone = standalone
        self.logged = logged
        self.tight = tight
        self.skipTo = skipTo
        self.onSkip = onSkip
        self.onFinish = onFinish
        self.onLog = onLog
        activity = spec.activity
        place = spec.place
        let treadmill = spec.place == .indoor && (spec.activity == .walk || spec.activity == .jog)
        _last = State(initialValue: last)
        self.saysLast = saysLast
        self.timed = timed
        self.host = host
        self.session = session
        let before = last?.entry
        var start: Set<Field> = [.minutes]
        if treadmill { start.formUnion([.incline, .speed]) }
        if spec.activity == .row { start.insert(.pace) }
        if spec.activity == .cycling, spec.place == .indoor { start.formUnion([.resistance, .cadence]) }
        if spec.activity == .stairClimber || spec.activity == .elliptical { start.insert(.resistance) }
        // What was logged last time is on again; what was left off stays off.
        if let before {
            if Self.speed(before) != nil { start.insert(.speed) }
            if before.distance != nil { start.insert(.distance) }
        }
        let typeKey = "class.\(spec.activity.rawValue).type"
        let levelKey = "class.\(spec.activity.rawValue).level"
        _lastClassType = AppStorage(wrappedValue: "", typeKey)
        _lastLevel = AppStorage(wrappedValue: "", levelKey)
        // The last class of this kind, else the one most people take.
        let classes = ClassTypes.list(spec.activity)
        _types = State(initialValue: classes)
        let saved = UserDefaults.standard.string(forKey: typeKey) ?? ""
        let picked = classes.first { $0.name == saved }
            ?? classes.first { $0.name.hasPrefix("S 50") } ?? classes.first
        var length: Double = before?.minutes ?? (sport == nil ? 20 : 60)
        if let picked, spec.activity.isClass { length = picked.minutes }
        if let startMinutes { length = startMinutes }
        let savedLevel = UserDefaults.standard.string(forKey: levelKey) ?? ""
        let speed = before.flatMap(Self.speed)
        let opened = KeptCardio.Numbers(
            minutes: length, incline: before?.incline ?? (treadmill ? 1 : 0), distance: before?.distance ?? 0,
            rowPace: before?.paceSeconds.map(Double.init) ?? 120, resistance: before?.resistance.map(Double.init) ?? 5,
            cadence: before?.cadence.map(Double.init) ?? 80, startClock: CardioForm.startGuess(minutes: length),
            speed: speed, pace: before.flatMap(Self.pace), touched: start.map(\.rawValue).sorted(),
            reach: Self.named([.minutes: length, .distance: before?.distance ?? 0, .speed: speed ?? 0]),
            classType: picked?.name ?? "", level: pilatesLevels.contains(savedLevel) ? savedLevel : pilatesLevels[0])
        _opened = State(initialValue: opened)
        // As it was left when iOS closed the app, if it was this one.
        var now = opened
        if let kept = Unsaved.value(.cardio, as: KeptCardio.self), kept.host == host, kept.session == session, kept.name == self.name {
            now = kept.numbers
            // The list of classes was changed since.
            if !classes.contains(where: { $0.name == now.classType }) { now.classType = opened.classType }
        }
        _minutes = State(initialValue: now.minutes)
        _incline = State(initialValue: now.incline)
        _distance = State(initialValue: now.distance)
        _rowPace = State(initialValue: now.rowPace)
        _resistance = State(initialValue: now.resistance)
        _cadence = State(initialValue: now.cadence)
        _startClock = State(initialValue: now.startClock)
        _speed = State(initialValue: now.speed)
        _pace = State(initialValue: now.pace)
        _touched = State(initialValue: Set(now.touched.compactMap(Field.init)))
        _reach = State(initialValue: Dictionary(uniqueKeysWithValues: now.reach.compactMap { name, top in
            Field(rawValue: name).map { ($0, top) }
        }))
        _classType = State(initialValue: now.classType)
        _level = State(initialValue: now.level)
    }

    private static func named(_ reach: [Field: Double]) -> [String: Double] {
        Dictionary(uniqueKeysWithValues: reach.map { ($0.rawValue, $1) })
    }

    /// The numbers on the form while they aren't the ones it opened with.
    private var kept: KeptCardio? {
        let now = KeptCardio.Numbers(minutes: minutes, incline: incline, distance: distance, rowPace: rowPace,
                                     resistance: resistance, cadence: cadence, startClock: startClock, speed: speed, pace: pace,
                                     touched: touched.map(\.rawValue).sorted(), reach: Self.named(reach), classType: classType,
                                     level: level)
        // With a number being typed over it the form is needed too.
        guard now != opened || typing != nil else { return nil }
        return KeptCardio(host: host, session: session, name: name, numbers: now)
    }

    /// A bout's speed in its own unit, worked out from its pace when that is what was logged; and the other way round.
    private static func speed(_ bout: CardioEntry) -> Double? {
        bout.speed ?? (bout.kmPaceSeconds ?? bout.milePaceSeconds).map { (36000 / Double(max($0, 60))).rounded() / 10 }
    }

    private static func pace(_ bout: CardioEntry) -> Double? {
        (bout.kmPaceSeconds ?? bout.milePaceSeconds).map(Double.init)
            ?? bout.speed.map { (3600 / max($0, 0.5) / 5).rounded() * 5 }
    }

    /// What a field was last time. Nil when it wasn't logged.
    private func before(_ field: Field) -> Double? {
        guard let bout = last?.entry else { return nil }
        switch field {
        case .start: return nil
        case .minutes: return bout.minutes
        case .incline: return bout.incline
        case .speed: return paceMode ? Self.pace(bout) : Self.speed(bout)
        case .distance: return bout.distance
        case .pace: return bout.paceSeconds.map(Double.init)
        case .resistance: return bout.resistance.map(Double.init)
        case .cadence: return bout.cadence.map(Double.init)
        }
    }

    @ViewBuilder private var lastLine: some View {
        if saysLast, let last {
            ViewThatFits(in: .horizontal) {
                Text(last.line(dated: true)).lineLimit(1)
                Text(last.line(dated: false)).fixedSize(horizontal: false, vertical: true)
            }
            .font(.subheadline.weight(.medium))
            .monospacedDigit()
            .foregroundStyle(Theme.mid)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var metric: Bool { model.speedUnit == "km/h" }
    private var paceMode: Bool { rateMode == "pace" }
    private var distanceUnit: String { metric ? "km" : "mi" }
    private var speedValue: Double { speed ?? (metric ? 5 : 3) }
    /// Seconds per mile or km, worked out from the speed until pace is set itself.
    private var paceValue: Double { pace ?? (3600 / max(speedValue, 0.5) / 5).rounded() * 5 }

    private var timing: Bool { timed && clock.isTiming(name) }
    /// One timer at a time: another exercise's is still going.
    private var canTime: Bool { timed && !activity.isClass && clock.run == nil }

    var body: some View {
        ZStack(alignment: .top) {
            if timing {
                AnyView(CardioTimerPage(name: title ?? name, standalone: standalone, tight: tight, skipTo: skipTo,
                                        onSkip: onSkip, onClose: { dismiss() }, onFinish: {
                    // As counted, also past the slider's end.
                    minutes = clock.finish()
                    reach[.minutes] = max(reach[.minutes] ?? 0, minutes)
                }))
                .transition(Theme.over).zIndex(1)
            } else {
                form.transition(Theme.under)
            }
        }
        // The two pass each other inside the card, or from edge to edge of the workout's page.
        .clipShape(Rectangle().inset(by: standalone ? 0 : -Theme.margin))
        .animation(reduceMotion ? nil : Theme.snappy, value: timing)
        .sensoryFeedback(.impact(weight: .medium), trigger: timing)
        .keepsUnsaved(.cardio, stays: host == .workout, kept)
        .task {
            // The number that was being typed.
            guard let about = Unsaved.value(.number, as: KeptNumber.self)?.about,
                  let field = Field.allCases.first(where: { numberName($0) == about }) else { return }
            await Unsaved.settled()
            if !Task.isCancelled, typing == nil, !timing { typing = field }
        }
    }

    private func numberName(_ field: Field) -> String { "\(name).\(field.rawValue)" }

    private func log() {
        rememberClass()
        onLog(entry)
    }

    private func timerButton(_ size: CGFloat) -> some View {
        Button { clock.start(name) } label: {
            Image(systemName: "stopwatch").font(.title3.weight(.semibold))
        }
        .buttonStyle(GlassCircleStyle(size: size))
        .accessibilityLabel("Start timer")
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: tight ? 8 : Theme.group) {
            if standalone {
                CardBar(title: title ?? name, close: { dismiss() })
                lastLine
            } else if !tight {
                lastLine
            }
            if shown.contains(.speed) {
                ChoiceBar(options: [(model.speedUnit, "speed"), (model.paceUnit, "pace")],
                          selection: Binding(get: { rateMode }, set: switchRate))
                    .transition(Theme.unfold)
            }
            if standalone {
                ScrollView {
                    VStack(spacing: Theme.group) {
                        if activity.isClass { classPickers }
                        ForEach(shown) { field in tile(field).transition(Theme.unfold) }
                        // A class just taken, never one put on a past day.
                        if activity.isClass, onCooldown != nil, !model.isSample {
                            ClassHeartTile(start: began, minutes: minutes, found: $heart)
                        }
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
                .scrollDisabled(sliding)
            } else {
                if activity.isClass { classPickers }
                ForEach(shown) { field in tile(field).transition(Theme.unfold) }
            }
            HStack(spacing: 10) {
                if let onCooldown, model.prefs.cooldownButton {
                    Button {
                        rememberClass()
                        onCooldown(entry)
                    } label: {
                        Label("Cooldown", systemImage: "figure.cooldown").padding(.horizontal, 4)
                    }
                    .buttonStyle(GlassSquircleStyle(height: Theme.actionHeight, radius: Theme.radiusButton))
                    .fixedSize(horizontal: true, vertical: false)
                    .accessibilityHint("Logs the class, then opens a cooldown")
                    .disabled(minutes < 1)
                }
                // During a workout beside Log: under it there is no room on a small iPhone.
                if canTime, !standalone, onFinish == nil {
                    timerButton(Theme.actionHeight)
                    .transition(Theme.grow(.leading))
                }
                Button(onFinish != nil ? "Finish workout" : logged ? "Log another" : activity.isClass ? "Log class" : "Log") {
                    if let onFinish { onFinish() } else { log() }
                }
                .buttonStyle(.primary).felt()
                .disabled(minutes < 1 && onFinish == nil)
                .coachMark(.logClass, radius: Theme.radiusButton)
                if let skipTo {
                    SkipExerciseButton(next: skipTo, action: onSkip)
                        .transition(Theme.grow(.trailing))
                }
            }
            if onFinish != nil {
                HStack(spacing: Theme.near) {
                    if canTime { timerButton(Theme.secondHeight) }
                    Button("Log another", action: log)
                        .buttonStyle(.second).felt()
                        .disabled(minutes < 1)
                }
                .transition(Theme.unfold)
            }
            if canTime, standalone {
                Button { clock.start(name) } label: { Label("Start now", systemImage: "stopwatch") }
                    .buttonStyle(.glassSquircle)
                    .accessibilityHint("Starts a timer that fills in the minutes")
            }
            // Under Log on a short phone, which has no height to spare above it.
            if tight, !standalone { lastLine }
        }
        .padding(standalone ? 20 : 0)
        .frame(maxWidth: .infinity, maxHeight: standalone ? .infinity : nil, alignment: .topLeading)
        .background(standalone ? Theme.background : Color.clear)
        .animation(reduceMotion ? nil : Theme.snappy, value: rateMode)
        .cardCover(item: $typing) { field in
            typeCard(field)
        }
    }

    /// Speed and pace are one number shown two ways: switching converts, so the slider stays put in meaning.
    private func switchRate(_ mode: String) {
        guard mode != rateMode else { return }
        if mode == "pace" { pace = paceValue }
        rateMode = mode
    }

    // MARK: Classes

    private func rememberClass() {
        guard activity.isClass, !model.isSample else { return }
        lastClassType = classType
        if activity == .pilates { lastLevel = level }
    }

    /// A class logged right after it ended: it began its length ago, on a 5-minute mark.
    static func startGuess(minutes: Double, now: Date = Date()) -> Double {
        let c = Calendar.log.dateComponents([.hour, .minute], from: now)
        let clock = Double((c.hour ?? 0) * 60 + (c.minute ?? 0)) - minutes
        let day = 24.0 * 60
        return ((clock.truncatingRemainder(dividingBy: day) + day).truncatingRemainder(dividingBy: day) / 5).rounded(.down) * 5
    }

    /// "6:05 PM" for minutes after midnight.
    static func clockText(_ clock: Double) -> String {
        let total = Int(clock)
        let date = Calendar.log.date(bySettingHour: total / 60, minute: total % 60, second: 0, of: Date()) ?? Date()
        return date.formatted(date: .omitted, time: .shortened)
    }

    /// "18:05", as the class line stores it.
    static func clockLog(_ clock: Double) -> String {
        let total = Int(clock)
        return String(format: "%02d:%02d", total / 60, total % 60)
    }

    /// The class's type as a grid of tiles (format above its focus), then the level for Pilates.
    @ViewBuilder private var classPickers: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("Class").font(.footnote.weight(.bold)).textCase(.uppercase).foregroundStyle(Theme.mid)
                Spacer(minLength: 0)
                // Holding a class does the same.
                if let item = types.first(where: { $0.name == classType }) {
                    Button {
                        typedName = item.name
                        renaming = item
                    } label: {
                        Text("Rename").font(.subheadline.weight(.semibold))
                            .frame(minWidth: Theme.tap, minHeight: Theme.tap, alignment: .trailing)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.press)
                    .padding(.vertical, -12)
                    .accessibilityLabel("Rename \(item.name)")
                }
            }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                ForEach(types, id: \.name) { item in classTile(item) }
                addTypeTile
            }
            .animation(reduceMotion ? nil : Theme.snappy, value: types)
            .cardCover(isPresented: $addingType) {
                PromptCard(title: "Add class", message: "Type it the way your studio names it.",
                           placeholder: "Class name", text: $typedName, actionTitle: "Add", action: {
                    let new = ClassTypes.add(typedName, minutes: minutes, to: activity)
                    if let new {
                        withAnimation(reduceMotion ? nil : Theme.snappy) {
                            types = ClassTypes.list(activity)
                            pickType(new)
                        }
                    }
                    addingType = false
                }, cancel: { addingType = false })
            }
            .cardCover(item: $renaming) { item in
                PromptCard(title: "Rename class", message: "\(item.name) · \(jsNumber(item.minutes)) min",
                           placeholder: "Class name", text: $typedName, actionTitle: "Rename", action: {
                    if let new = ClassTypes.rename(item, to: typedName, in: activity) {
                        withAnimation(reduceMotion ? nil : Theme.snappy) {
                            types = ClassTypes.list(activity)
                            if classType == item.name { classType = new.name }
                        }
                    }
                    renaming = nil
                }, cancel: { renaming = nil })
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
        // "F 50 · Core + obliques + upper" (or a studio's own "Focus50: Core"): the code over what it works.
        let parts = item.name.components(separatedBy: item.name.contains(" · ") ? " · " : ": ")
        let shown = ClassTypes.display(item)
        return Button {
            // Let go after the hold that opened Rename: that picks nothing, and leaves the minutes alone.
            guard renaming == nil else { return }
            pickType(item)
        } label: {
            VStack(alignment: .leading, spacing: 1) {
                Text(parts.count > 1 ? parts[0] : shown.name).font(.subheadline.weight(.bold)).fontDesign(.rounded)
                Text(parts.count > 1 ? parts[1] : shown.length).font(.caption.weight(.medium))
            }
            .lineLimit(2)
            .minimumScaleFactor(0.85)
            .multilineTextAlignment(.leading)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
            .picked(on, in: Theme.squircleSmall, off: Theme.tile, fill: Theme.accent, ink: Theme.onAccent)
            .contentShape(Theme.squircleSmall)
        }
        .buttonStyle(.tile(Theme.squircleSmall, felt: true))
        .simultaneousGesture(LongPressGesture(minimumDuration: 0.45).onEnded { _ in
            typedName = item.name
            renaming = item
        })
        .sensoryFeedback(.impact(weight: .medium), trigger: renaming?.name) { _, new in new != nil }
        .accessibilityLabel(item.name)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityAction(named: "Rename") { typedName = item.name; renaming = item }
    }

    private func pickType(_ item: StudioClass) {
        withAnimation(reduceMotion ? nil : Theme.snappy) {
            classType = item.name
            minutes = item.minutes
            if !touched.contains(.start) { startClock = CardioForm.startGuess(minutes: item.minutes) }
        }
    }

    /// Add a class type in the studio's own words; it is kept for next time.
    private var addTypeTile: some View {
        Button {
            typedName = ""
            addingType = true
        } label: {
            Label("Add class", systemImage: "plus")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(Theme.text)
                .frame(maxWidth: .infinity, minHeight: 56)
                .overlay(Theme.squircleSmall.strokeBorder(Theme.mid, style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
                .contentShape(Theme.squircleSmall)
        }
        .buttonStyle(.press)
    }

    private var shown: [Field] {
        if sport != nil { return [.minutes] }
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
            return onCooldown != nil ? [.start, .minutes] : [.minutes]
        }
    }

    private func tile(_ field: Field) -> some View {
        let empty = !touched.contains(field) && isOptional(field)
        let spec = range(field)
        // The slider's reach is taller than what it draws: on a short phone its clear edges go under the number.
        return VStack(spacing: tight ? -8 : 4) {
            HStack(spacing: 8) {
                stepButton("minus") { step(field, by: -1) }
                VStack(spacing: tight ? 0 : 1) {
                    Text(label(field))
                        .font(.footnote.weight(.bold))
                        .textCase(.uppercase)
                    Text(empty ? "–" : valueText(field))
                        .font(Theme.number(tight ? 30 : 40))
                        .monospacedDigit()
                        .contentTransition(.numericText(value: value(field)))
                        .lineLimit(1).minimumScaleFactor(0.55)
                        .frame(maxWidth: .infinity, minHeight: tight ? 36 : 48)
                        .contentShape(Rectangle())
                        .onTapGesture { if typable(field) { typing = field } }
                }
                stepButton("plus") { step(field, by: 1) }
            }
            CardioSlider(value: Binding(get: { value(field) }, set: { set(field, $0) }),
                         range: spec.bounds, step: spec.step, empty: empty, mark: before(field), sliding: $sliding)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 12)
        .padding(.top, tight ? 5 : 9)
        .padding(.bottom, tight ? -4 : 4)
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
        // The slider under it ticks with the value.
        .holdToRepeat(haptic: false, action)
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

    private func typable(_ field: Field) -> Bool {
        switch field {
        case .minutes, .speed, .distance, .pace: return true
        case .start, .incline, .resistance, .cadence: return false
        }
    }

    private func label(_ field: Field) -> String {
        switch field {
        case .start: return "Started"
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
        let usual = usualRange(field)
        return (usual.bounds.lowerBound...max(usual.bounds.upperBound, reach[field] ?? 0), usual.step)
    }

    private func usualRange(_ field: Field) -> (bounds: ClosedRange<Double>, step: Double) {
        // A bike goes faster and further than anyone on foot.
        if activity == .cycling, place == .outdoor {
            switch field {
            case .speed:
                if paceMode { return metric ? (60...1200, 5) : (90...1800, 5) }
                return metric ? (1...60, 0.1) : (0.5...40, 0.1)
            case .distance: return metric ? (0...100, 0.1) : (0...60, 0.1)
            default: break
            }
        }
        switch field {
        case .start: return (0...1435, 5)
        case .minutes: return (1...180, 1)
        case .incline: return (0...20, 0.5)
        case .speed:
            if paceMode { return metric ? (180...1200, 5) : (300...1800, 5) }
            return metric ? (1...20, 0.1) : (0.5...12, 0.1)
        case .distance: return metric ? (0...40, 0.1) : (0...25, 0.1)
        case .pace: return (60...240, 1)
        // Many bikes count to 100.
        case .resistance: return (1...(activity == .cycling ? 100 : 30), 1)
        case .cadence: return (20...160, 1)
        }
    }

    private func value(_ field: Field) -> Double {
        switch field {
        case .start: return startClock
        case .minutes: return minutes
        case .incline: return incline
        case .speed: return paceMode ? paceValue : speedValue
        case .distance: return distance
        case .pace: return rowPace
        case .resistance: return resistance
        case .cadence: return cadence
        }
    }

    /// `typed`: to the hundredth, as 5 km is 3.11 mi, where the slider and its buttons go by tenths.
    private func set(_ field: Field, _ raw: Double, typed: Bool = false) {
        let spec = range(field), step = typed ? 0.01 : spec.step
        let v = min(spec.bounds.upperBound, max(spec.bounds.lowerBound, (raw / step).rounded() * step))
        let clean = (v * 100).rounded() / 100
        touched.insert(field)
        switch field {
        case .start: startClock = v.rounded()
        case .minutes: minutes = clean
        case .incline: incline = clean
        case .speed:
            // The other one follows, or a switch between them brought back the number from before.
            if paceMode {
                pace = v.rounded()
                speed = (36000 / max(v, 60)).rounded() / 10
            } else {
                speed = clean
                pace = nil
            }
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
        case .start: return CardioForm.clockText(startClock)
        default: return jsNumber(value(field))
        }
    }

    private var entry: CardioEntry {
        func keep(_ field: Field) -> Bool { shown.contains(field) && (touched.contains(field) || !isOptional(field)) }
        let rate = keep(.speed)
        let bout = CardioEntry(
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
            startTime: activity.isClass && shown.contains(.start) ? CardioForm.clockLog(startClock) : nil,
            sport: sport
        )
        // Read for another time or length: left out, and filled in once this is logged.
        return heart.flatMap { $0.start == began && $0.minutes == minutes ? bout.with($0.heart) : nil } ?? bout
    }

    /// When the class began. A time still to come today was yesterday's: logged after midnight.
    private var began: Date {
        let calendar = Calendar.log, now = Date()
        let today = calendar.date(bySettingHour: Int(startClock) / 60, minute: Int(startClock) % 60, second: 0, of: now) ?? now
        return today <= now ? today : calendar.date(byAdding: .day, value: -1, to: today) ?? today
    }

    private func typeCard(_ field: Field) -> some View {
        let paces = field == .pace || (field == .speed && paceMode)
        // Nothing there yet: Done with nothing typed leaves it so.
        let empty = !touched.contains(field) && isOptional(field)
        let title = switch field {
        case .distance: "Distance (\(distanceUnit))"
        case .speed: (paceMode ? "Pace" : "Speed") + " (\(label(field)))"
        default: label(field)
        }
        // Minutes up to a day.
        let most: Double = field == .minutes ? 1440 : field == .distance ? 999 : 99
        let slowest = field == .pace ? 600 : 3600
        return TypeValueCard(title: title, start: empty ? "" : valueText(field), mark: paces ? .colon : .point,
                             keptAs: numberName(field), usable: { raw in
            if paces { return CardioEntry.typedPace(raw, most: slowest) != nil }
            return Double(raw).map { $0 <= most && ($0 > 0 || field == .distance) } ?? false
        }) { raw in
            if paces {
                if let seconds = CardioEntry.typedPace(raw, most: slowest) {
                    withAnimation(Theme.quick) { set(field, Double(seconds)) }
                }
            } else if let n = Double(raw), n.isFinite, n > 0 || (n == 0 && field == .distance) {
                withAnimation(Theme.quick) {
                    // No further than last time's mark needs, so a slip typed over again leaves the slider as it was.
                    reach[field] = max(before(field) ?? 0, min(n, most))
                    set(field, n, typed: field != .minutes)
                }
            }
            typing = nil
        } cancel: { typing = nil }
    }
}

/// A slider that follows a finger going sideways: the drag is relative (grab anywhere, no jump), a tap jumps to
/// the spot, and the thumb is always drawn at the value, so it never stops short of the number. A light tick on
/// every step.
struct CardioSlider: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    var empty = false
    /// Where it was last time, marked in orange once the value has left it.
    var mark: Double?
    @Binding var sliding: Bool
    @State private var start: Double?
    /// How far across the finger was when the slider took it: the value goes on from there, with no jump.
    @State private var grip: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            let width = max(1, geo.size.width - 24)
            let span = range.upperBound - range.lowerBound
            let fraction = empty ? 0 : min(1, max(0, (value - range.lowerBound) / span))
            let marked = mark.map { min(1, max(0, ($0 - range.lowerBound) / span)) }
            let moved = mark.map { abs($0 - value) >= step * 0.75 } ?? false
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.text.opacity(0.14)).frame(height: 6)
                    .padding(.horizontal, 12)
                Capsule().fill(Theme.text.opacity(empty ? 0 : 0.9))
                    .frame(width: width * fraction, height: 6)
                    .padding(.leading, 12)
                // Under the thumb until that has moved off it.
                ZStack {
                    if let marked, moved {
                        Capsule().fill(Theme.accent).frame(width: 5, height: 18)
                            .transition(Theme.grow())
                            .offset(x: 9.5 + width * marked)
                    }
                }
                .frame(width: 5, height: 18)
                .animation(reduceMotion ? nil : Theme.snappy, value: moved)
                Circle().fill(Color.white)
                    .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
                    .frame(width: start == nil ? 24 : 30, height: start == nil ? 24 : 30)
                    .frame(width: 24, height: 24)
                    .offset(x: width * fraction)
                    .opacity(empty ? 0.5 : 1)
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .contentShape(Rectangle())
            // A tap jumps the thumb to where it landed. A drag up or down that starts here scrolls the card.
            .onTapGesture { point in
                let target = range.lowerBound + Double(min(1, max(0, (point.x - 12) / width))) * span
                withAnimation(reduceMotion ? nil : Theme.snappy) { value = target }
            }
            .gesture(SidewaysScrub { _, across in
                if start == nil {
                    withAnimation(reduceMotion ? nil : Theme.quick) { start = empty ? range.lowerBound : value }
                    grip = across
                    sliding = true
                }
                guard let start else { return }
                value = start + Double((across - grip) / width) * span
            } ended: { _ in
                withAnimation(reduceMotion ? nil : Theme.quick) { start = nil }
                sliding = false
            })
        }
        .frame(height: Theme.tap)
        .reservesHorizontalDrag()
        .sensoryFeedback(.selection, trigger: (value / step).rounded())
    }
}

/// A number typed on the app's own card, the same card as a set's weight: it opens on the number pad with the number
/// highlighted, and the first key replaces it.
struct TypeValueCard: View {
    let title: String
    /// Minutes have a point, a pace its colon.
    let mark: NumberEntry.Key
    let usable: (String) -> Bool
    let save: (String) -> Void
    let cancel: () -> Void
    /// What the number is, for one still being typed to come back after iOS closed the app.
    private let keptAs: String
    @State private var entry: NumberEntry

    init(title: String, start: String, mark: NumberEntry.Key, keptAs: String, usable: @escaping (String) -> Bool,
         save: @escaping (String) -> Void, cancel: @escaping () -> Void) {
        self.keptAs = keptAs
        self.title = title
        self.mark = mark
        self.usable = usable
        self.save = save
        self.cancel = cancel
        let kept = Unsaved.value(.number, as: KeptNumber.self)
        _entry = State(initialValue: kept?.about == keptAs ? NumberEntry(start, typed: kept?.text ?? start) : NumberEntry(start))
    }

    var body: some View {
        SheetCard(title: title, padUp: true, onCancel: cancel, onConfirm: { save(entry.text) }) {
            NumberField(label: title, entry: entry, size: 56)
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
                .background(Theme.tile, in: Theme.squircleSmall)
                .contentShape(Theme.squircleSmall)
                .onTapGesture { entry.select() }
        } pad: {
            NumberPad(entry: $entry, mark: mark, confirm: .init(title: "Done", ok: NumberField.takes(entry, usable), action: { save(entry.text) }))
        }
        .keepsUnsaved(.number, entry.text == entry.start ? nil : KeptNumber(about: keptAs, text: entry.text))
    }
}

/// Log cardio from Home: the training from Settings and your three most recent first, then the rest grouped Indoor and
/// Outdoor, and planks and holds. A pick shows its numbers on the same card. No second card slides up.
struct CardioCard: View {
    let onLog: (CardioEntry) -> Void
    @EnvironmentObject private var model: AppModel
    @CloseCard private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var pick: String?
    @ObservedObject private var health = HealthSync.shared
    @AppStorage(HealthSync.readsKey) private var readsHealth = false
    /// Walks, runs and rides from the Watch, newest first. One that was added stays, so it can be taken back.
    @State private var offers: [RecordedBout] = []
    @State private var added: Set<String> = []
    @State private var showsAll = false

    init(onLog: @escaping (CardioEntry) -> Void) {
        self.onLog = onLog
        // Back to what is being timed, or was being filled in when iOS closed the app.
        let cardio = Unsaved.value(.cardio, as: KeptCardio.self).flatMap { $0.host == .card ? $0.name : nil }
        _pick = State(initialValue: CardioClock.shared.run?.name ?? Unsaved.value(.hold, as: KeptHold.self)?.name ?? cardio)
    }

    /// The three cardio bouts you logged most recently, newest first, without the ones in `training`. Classes are
    /// logged from their own workout name, not from this list.
    private func recent(without training: [String]) -> [String] {
        var seen = Set(training.map(normName))
        var out: [String] = []
        for day in model.history.reversed().prefix(120) {
            for bout in model.cardio(on: day.entry) where !bout.activity.isClass && seen.insert(normName(bout.name)).inserted {
                out.append(bout.name)
                if out.count == 3 { return out }
            }
        }
        return out
    }

    /// Each recent one's last numbers, "3 mph · 10 min". Without the heart rate, which says nothing about what to log.
    private func lastNumbers(_ names: [String]) -> [String: String] {
        var out: [String: String] = [:]
        for day in model.history.reversed().prefix(120) {
            for bout in model.cardio(on: day.entry).reversed() where names.contains(bout.name) && out[bout.name] == nil {
                out[bout.name] = bout.withoutHeart.summary
            }
            if out.count == names.count { break }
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
            if let pick, model.isHold(pick) {
                HoldForm(name: pick, last: model.lastHold(pick), timed: !model.isSample) { sets in
                    withAnimation(Theme.spring) { model.logHold(pick, sets) }
                    dismiss()
                }
                .transition(Theme.over).zIndex(1)
            } else if let pick {
                CardioForm(name: pick, standalone: true, last: model.lastBout(pick), timed: !model.isSample, onLog: onLog)
                    .transition(Theme.over).zIndex(1)
            } else {
                list.transition(Theme.under)
            }
        }
        .animation(reduceMotion ? nil : Theme.snappy, value: pick)
        .clipped()
        .background(Theme.background)
    }

    private var list: some View {
        let training = model.prefs.trainingNames
        let recent = self.recent(without: training)
        return VStack(alignment: .leading, spacing: Theme.group) {
            CardBar(title: "Cardio", close: { dismiss() })
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.section) {
                    if !offers.isEmpty { fromWatch.transition(Theme.unfold) }
                    rows("Your training", training, last: lastTraining(training))
                    rows("Recent", recent, last: lastNumbers(recent))
                    group("Indoor", others(.indoor, skipping: recent))
                    // Not one that stands under Your training already.
                    group("Planks and holds", model.holdsToOffer.filter { name in
                        !training.contains { normName($0) == normName(name) }
                    })
                    group("Outdoor", others(.outdoor, skipping: recent))
                    if asksForWatch { watchQuestion.transition(Theme.unfold) }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onAppear { offers = currentOffers }
        .task {
            await health.refreshRecorded()
            if await health.askAgain() { await health.refreshRecorded() }
        }
        .onChange(of: health.recorded) {
            withAnimation(reduceMotion ? nil : Theme.snappy) { offers = currentOffers }
        }
        .animation(reduceMotion ? nil : Theme.snappy, value: readsHealth)
    }

    // MARK: From Apple Watch

    private var currentOffers: [RecordedBout] {
        (offers.filter { added.contains($0.id) } + model.boutsToOffer(health.recorded)).sorted { $0.start > $1.start }
    }

    /// Off so far, on an iPhone with a Watch.
    private var asksForWatch: Bool { !readsHealth && !model.isSample && health.status != .unavailable && WatchLink.shared.isPaired }

    private var fromWatch: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("From Apple Watch").font(.headline).accessibilityAddTraits(.isHeader)
            ForEach(showsAll ? offers : Array(offers.prefix(3))) { bout in
                watchRow(bout).transition(Theme.unfold)
            }
            if !showsAll, offers.count > 3 {
                Button {
                    withAnimation(reduceMotion ? nil : Theme.snappy) { showsAll = true }
                } label: {
                    Text("Show \(offers.count - 3) more")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.text)
                        .frame(minHeight: Theme.tap)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.press)
                .transition(Theme.unfold)
            }
        }
    }

    private func watchRow(_ bout: RecordedBout) -> some View {
        let entry = bout.entry(metric: model.speedUnit == "km/h"), isAdded = added.contains(bout.id)
        let far = entry.distance.map { " · \(jsNumber($0)) \(entry.distanceUnit ?? "mi")" } ?? ""
        let details = "\(Self.when(bout.start)) · \(jsNumber(entry.minutes)) min\(far)"
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
            : AnyLayout(HStackLayout(spacing: 14))
        return layout {
            CardioSymbol(name: entry.name)
                .foregroundStyle(Theme.onText)
                .frame(width: 42, height: 42)
                .background(Theme.text, in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.name).font(.body.weight(.semibold))
                Text(details).font(.subheadline.weight(.medium)).monospacedDigit().foregroundStyle(Theme.mid)
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            Button { toggle(bout) } label: {
                // As wide as the longer word, so nothing beside it moves.
                Text("Added").hidden()
                    .overlay { Text(isAdded ? "Added" : "Add").fixedSize().rolls(isAdded, alignment: .center) }
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 16)
                    .frame(minHeight: Theme.tap)
                    .picked(!isAdded, in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.press)
            .sensoryFeedback(.impact(weight: .medium), trigger: isAdded)
            .accessibilityLabel(isAdded ? "Remove \(entry.name) from the log" : "Add \(entry.name) to the log")
        }
        .padding(.horizontal, 14).padding(.vertical, 11)
        .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
        .background(Theme.tile, in: Theme.squircleSmall)
    }

    /// Add, and tapped again back out.
    private func toggle(_ bout: RecordedBout) {
        withAnimation(reduceMotion ? nil : Theme.snappy) {
            if added.contains(bout.id) {
                model.removeRecorded(bout)
                added.remove(bout.id)
            } else if model.addRecorded(bout) {
                added.insert(bout.id)
            }
        }
    }

    /// "Today, 5:10 PM", "Yesterday, 5:10 PM", "Wed, 5:10 PM".
    private static func when(_ date: Date) -> String {
        let day = Calendar.log.isDateInToday(date) ? "Today" : Calendar.log.isDateInYesterday(date) ? "Yesterday"
            : date.formatted(.dateTime.weekday(.abbreviated))
        return "\(day), \(date.formatted(date: .omitted, time: .shortened))"
    }

    /// Last on the card, so it is never in the way of logging.
    private var watchQuestion: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("From Apple Watch").font(.headline).accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 10) {
                Text("See the walks, runs and rides your Watch recorded here, and add them with one tap.")
                    .font(.subheadline.weight(.medium))
                    .fixedSize(horizontal: false, vertical: true)
                Button("Turn on") { Task { await health.setReads(true) } }
                    .buttonStyle(.glassCapsule).felt()
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.tile, in: Theme.squircleSmall)
        }
    }

    /// "Last time 90 min" for each one done before.
    private func lastTraining(_ names: [String]) -> [String: String] {
        names.reduce(into: [:]) { out, name in
            out[name] = model.lastBout(name).map { "Last time \($0.entry.summary)" }
        }
    }

    /// The training from Settings or the last three, a row each, with what they were last time.
    @ViewBuilder
    private func rows(_ title: String, _ names: [String], last: [String: String]) -> some View {
        if !names.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text(title).font(.headline).accessibilityAddTraits(.isHeader)
                ForEach(names, id: \.self) { name in
                    Button { pick = name } label: {
                        HStack(spacing: 14) {
                            CardioSymbol(name: name)
                                .foregroundStyle(Theme.onText)
                                .frame(width: 42, height: 42)
                                .background(Theme.text, in: Circle())
                            VStack(alignment: .leading, spacing: 2) {
                                Text(name).font(.body.weight(.semibold))
                                if let numbers = last[name] {
                                    Text(numbers).font(.subheadline.weight(.medium)).monospacedDigit()
                                        .foregroundStyle(Theme.mid)
                                }
                            }
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }
                        .foregroundStyle(Theme.text)
                        .padding(.horizontal, 14).padding(.vertical, 11)
                        .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
                        .background(Theme.tile, in: Theme.squircleSmall)
                        .contentShape(Theme.squircleSmall)
                    }
                    .buttonStyle(.tile(Theme.squircleSmall))
                    .accessibilityLabel(last[name].map { "\(name), \($0.hasPrefix("Last time") ? $0 : "last time " + $0)" } ?? name)
                }
            }
        }
    }

    /// Room for two lines ("Stair Climber") at every text size, so the tiles of a row stay one height.
    @ScaledMetric(relativeTo: .body) private var tileHeight: CGFloat = 56

    /// Indoor or Outdoor, two to a row, each just the activity ("Walk").
    @ViewBuilder
    private func group(_ title: String, _ names: [String]) -> some View {
        if !names.isEmpty {
            let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: typeSize.isAccessibilitySize ? 1 : 2)
            VStack(alignment: .leading, spacing: 8) {
                Text(title).font(.headline).accessibilityAddTraits(.isHeader)
                LazyVGrid(columns: columns, spacing: 8) {
                    ForEach(names, id: \.self) { name in
                        Button { pick = name } label: {
                            HStack(spacing: 10) {
                                CardioSymbol(name: name).frame(width: 28)
                                Text(cardioSpec(name)?.activity.title ?? name)
                                    .font(.body.weight(.semibold))
                                    .lineLimit(2)
                                    .minimumScaleFactor(0.75)
                                    .multilineTextAlignment(.leading)
                                Spacer(minLength: 0)
                            }
                            .foregroundStyle(Theme.text)
                            .padding(.horizontal, 14).padding(.vertical, 6)
                            .frame(maxWidth: .infinity, minHeight: tileHeight, alignment: .leading)
                            .background(Theme.tile, in: Theme.squircleSmall)
                            .contentShape(Theme.squircleSmall)
                        }
                        .buttonStyle(.tile(Theme.squircleSmall))
                        .accessibilityLabel(name)
                    }
                }
            }
        }
    }
}

/// The activity's own figure: a bike for cycling, a rower for rowing.
struct CardioSymbol: View {
    let name: String

    static func symbol(_ name: String) -> String {
        guard let spec = cardioSpec(name), !isSport(name) else { return namesTime(name) ? hold(name) : sport(name) }
        switch spec.activity {
        case .walk: return "figure.walk"
        case .jog: return "figure.run"
        case .row: return "figure.rower"
        case .cycling: return spec.place == .outdoor ? "figure.outdoor.cycle" : "figure.indoor.cycle"
        case .stairClimber: return "figure.stair.stepper"
        case .elliptical: return "figure.elliptical"
        case .other: return "figure.mixed.cardio"
        case .solidCore: return "figure.core.training"
        case .pilates: return "figure.pilates"
        }
    }

    /// A plank and the like. Hanging from a bar and sitting against a wall are no core work.
    private static func hold(_ name: String) -> String {
        let word = normName(name)
        return word.contains("hang") ? "figure.play" : word.contains("sit") ? "figure.strengthtraining.functional" : "figure.core.training"
    }

    /// A sport by the user's own word for it. BJJ is grappling: two people in a hold, never a kick.
    private static func sport(_ name: String) -> String {
        let word = normName(name).replacingOccurrences(of: "-", with: " ")
        func says(_ words: String...) -> Bool { words.contains { word.contains($0) } }
        if says("bjj", "jiu", "jitsu", "grappling", "wrestling", "judo", "sambo") { return "figure.wrestling" }
        if says("kickboxing", "muay thai") { return "figure.kickboxing" }
        if says("boxing") { return "figure.boxing" }
        if says("karate", "taekwondo", "martial art") { return "figure.martial.arts" }
        if says("swim") { return "figure.pool.swim" }
        if says("climbing", "bouldering") { return "figure.climbing" }
        if says("yoga") { return "figure.yoga" }
        if says("soccer") { return "figure.soccer" }
        if says("basketball") { return "figure.basketball" }
        if says("volleyball") { return "figure.volleyball" }
        if says("tennis") { return "figure.tennis" }
        if says("dance", "dancing") { return "figure.dance" }
        if says("running") { return "figure.run" }
        return "figure.mixed.cardio"
    }

    var body: some View {
        Image(systemName: Self.symbol(name))
            .font(.title3.weight(.semibold))
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .accessibilityHidden(true)
    }
}

/// Each class activity's type list: the built-in one, plus types the user added or renamed to their studio's own
/// words. Kept on this device (UserDefaults), like the last type picked. A rename changes the list only; classes
/// already logged keep the name they were logged with.
enum ClassTypes {
    private struct Stored: Codable { var name: String; var minutes: Double }

    private static func key(_ activity: CardioActivity) -> String { "class.\(activity.rawValue).types" }

    static func list(_ activity: CardioActivity) -> [StudioClass] {
        guard let data = UserDefaults.standard.data(forKey: key(activity)),
              let stored = try? JSONDecoder().decode([Stored].self, from: data), !stored.isEmpty else {
            return studioClasses(activity)
        }
        return stored.map { StudioClass($0.name, $0.minutes) }
    }

    private static func save(_ list: [StudioClass], _ activity: CardioActivity) {
        let stored = list.map { Stored(name: $0.name, minutes: $0.minutes) }
        if let data = try? JSONEncoder().encode(stored) { UserDefaults.standard.set(data, forKey: key(activity)) }
    }

    private static func clean(_ name: String) -> String? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : String(trimmed.prefix(60))
    }

    /// Adds a type at the end (its length starts at the minutes on screen). An existing name is picked, not doubled.
    static func add(_ name: String, minutes: Double, to activity: CardioActivity) -> StudioClass? {
        guard let name = clean(name) else { return nil }
        var all = list(activity)
        if let same = all.first(where: { normName($0.name) == normName(name) }) { return same }
        let new = StudioClass(properName(name), max(minutes, 1))
        all.append(new)
        save(all, activity)
        return new
    }

    /// Renames a type in place, keeping its length and spot in the list.
    static func rename(_ item: StudioClass, to name: String, in activity: CardioActivity) -> StudioClass? {
        guard let name = clean(name) else { return nil }
        var all = list(activity)
        guard let index = all.firstIndex(of: item),
              !all.contains(where: { $0 != item && normName($0.name) == normName(name) }) else { return nil }
        all[index] = StudioClass(name == item.name ? name : properName(name), item.minutes)
        save(all, activity)
        return all[index]
    }

    /// "Full body 50" shows as "Full body" over "50 min". A name without the length shows its length under it.
    static func display(_ item: StudioClass) -> (name: String, length: String) {
        let length = "\(jsNumber(item.minutes)) min"
        let suffix = " \(jsNumber(item.minutes))"
        if item.name.hasSuffix(suffix), item.name.count > suffix.count {
            return (String(item.name.dropLast(suffix.count)), length)
        }
        return (item.name, length)
    }
}

/// One opening of the class card. Each is its own, so a card opened right after another never shows the one before it.
struct ClassToLog: Identifiable {
    let id = UUID()
    let name: String
}

/// Start on a class (Today): the class already happened, so this card logs it in one go (which class, when it
/// started, how long) and lands on the finished workout. Cooldown logs it too, then turns into the cooldown card.
struct ClassLogCard: View {
    /// Kept from the first render: the owner clears its name as the card slides away.
    @State private var name: String
    @State private var cooling = false
    @EnvironmentObject private var model: AppModel
    @CloseCard private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(name: String) { _name = State(initialValue: name) }

    var body: some View {
        ZStack {
            if cooling {
                CooldownCard()
                    .transition(Theme.over).zIndex(1)
            } else {
                CardioForm(name: name, title: name, standalone: true, host: .classLog(name), onCooldown: { entry in
                    log(entry)
                    withAnimation(reduceMotion ? nil : Theme.snappy) { cooling = true }
                }) { entry in
                    log(entry)
                    dismiss()
                }
                .transition(Theme.under)
            }
        }
        .clipped()
        .background(Theme.background)
    }

    private func log(_ entry: CardioEntry) {
        model.logClass(entry, name: name)
        // Its heart rate, when the card had not read it yet.
        Task { await HealthSync.shared.fillClasses() }
    }
}
