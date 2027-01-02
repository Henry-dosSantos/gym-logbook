import DossierCore
import SwiftUI

// What an AI made of a coach's workouts, before any of it is saved: every workout with its day, its exercises and what
// adding it does to that day (`addingIncoming`). Each can go on another day or be left out.

struct IncomingPreview: View {
    let workouts: [IncomingWorkout]
    @Binding var choices: [Int: IncomingChoice]
    /// What adding them comes to now.
    let result: IncomingResult
    @EnvironmentObject private var model: AppModel
    @State private var dating: IncomingWorkout?

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Theme.group) {
                VStack(alignment: .leading, spacing: 4) {
                    let title = workouts.count == 1 ? "1 workout" : "\(workouts.count) workouts"
                    Text(title).font(.largeTitle.bold()).fontDesign(.rounded).accessibilityAddTraits(.isHeader)
                    Text(summary).font(.body).rolls(summary).fixedSize(horizontal: false, vertical: true)
                }
                .padding(.bottom, Theme.near)
                ForEach(workouts) { tile($0) }
            }
            .padding(.vertical, Theme.section)
        }
        .scrollBounceBehavior(.basedOnSize)
        .cardCover(item: $dating) { workout in
            IncomingDayCard(name: workout.name, day: choice(workout).day, today: model.todayDate) { day in
                var moved = workout
                moved.day = day
                choose(workout, usualChoice(moved, model.todayDate))
            }
        }
    }

    /// "3 planned, 1 logged, 1 needs a date."
    private var summary: String {
        let effects = workouts.compactMap { result.effects[$0.id] }
        func count(_ test: (IncomingEffect) -> Bool) -> Int { effects.filter(test).count }
        let planned = count { if case .joinsPlan = $0 { return true } else { return $0 == .planned } }
        let logged = count { if case .joinsLogged = $0 { return true } else { return $0 == .logged || $0 == .loggedToo } }
        let undated = count { $0 == .needsDate }
        let left = effects.count - planned - logged - undated
        let parts = [planned > 0 ? "\(planned) to plan" : nil, logged > 0 ? "\(logged) to log" : nil,
                     undated > 0 ? (undated == 1 ? "1 needs a date" : "\(undated) need a date") : nil,
                     left > 0 ? "\(left) left out" : nil].compactMap { $0 }
        return parts.joined(separator: ", ") + ". Nothing in your log is changed or deleted."
    }

    private func choice(_ workout: IncomingWorkout) -> IncomingChoice {
        choices[workout.id] ?? usualChoice(workout, model.todayDate)
    }

    private func choose(_ workout: IncomingWorkout, _ new: IncomingChoice) {
        withAnimation(Theme.spring) { choices[workout.id] = new }
    }

    private func tile(_ workout: IncomingWorkout) -> some View {
        let picked = choice(workout), effect = result.effects[workout.id] ?? .leftOut
        let day = picked.day.map { AwayText.day($0) } ?? "No date"
        let words = said(effect)
        return VStack(alignment: .leading, spacing: Theme.group) {
            VStack(alignment: .leading, spacing: 4) {
                Text(workout.name).font(.title2.bold()).fontDesign(.rounded)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Text(day).font(.body.weight(.semibold)).rolls(day).fixedSize(horizontal: false, vertical: true)
                Label {
                    Text(words).fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: effect.adds ? "checkmark.circle.fill" : "exclamationmark.triangle")
                }
                .font(.subheadline.weight(.semibold))
            }
            if let plan = ownPlan(picked), picked.use == .plan, !workout.isRest {
                ChoiceBar(options: [("Add to \(plan.dayName)", false), ("Replace it", true)], selection: Binding(
                    get: { picked.replaces },
                    set: { new in
                        var next = picked
                        next.replaces = new
                        choose(workout, next)
                    }))
                    .environment(\.choicesFade, true)
            }
            if !workout.exercises.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(Array(shown(workout, picked).enumerated()), id: \.offset) { _, exercise in row(exercise) }
                }
            }
            if let note = workout.note {
                Text(note).font(.subheadline).fixedSize(horizontal: false, vertical: true)
            }
            buttons(workout, picked, effect)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.tile, in: Theme.squircle)
    }

    private func row(_ exercise: PlannedExercise) -> some View {
        let scale = model.scale(for: exercise.name)
        let sets = exercise.sets.isEmpty ? nil : plannedSetsSummary(exercise.sets.map { scale.set($0) }, units: model.unit(exercise.name))
        return VStack(alignment: .leading, spacing: 2) {
            Text(properName(exercise.name)).font(.headline).fixedSize(horizontal: false, vertical: true)
            if let sets { Text(sets).font(.subheadline.weight(.semibold)).fixedSize(horizontal: false, vertical: true) }
            if let note = exercise.note { Text(note).font(.subheadline).fixedSize(horizontal: false, vertical: true) }
        }
        .accessibilityElement(children: .combine)
    }

    /// The exercises as they came, with the weights the app fills in where the coach gave none.
    private func shown(_ workout: IncomingWorkout, _ picked: IncomingChoice) -> [PlannedExercise] {
        guard picked.use == .plan, let day = picked.day, let plan = result.plans[day] else { return workout.exercises }
        let open = Set(workout.open.map(model.key))
        return workout.exercises.map { exercise in
            guard open.contains(model.key(exercise.name)) || exercise.sets.isEmpty,
                  let filled = plan.exercise(exercise.name, model.settings.aliases) else { return exercise }
            var out = exercise
            out.sets = filled.sets
            return out
        }
    }

    /// The day's plan made by hand or brought before, which a coach's workout would join.
    private func ownPlan(_ picked: IncomingChoice) -> PlannedWorkout? {
        guard let day = picked.day, let plan = model.plans.plan(on: day), !plan.isRest, !plan.exercises.isEmpty else { return nil }
        return plan
    }

    private func said(_ effect: IncomingEffect) -> String {
        func exercises(_ n: Int) -> String { n == 1 ? "1 exercise" : "\(n) exercises" }
        switch effect {
        case .needsDate: return "Needs a date to be added"
        case .leftOut: return "Left out"
        case .gone: return "This day has passed, so it isn\u{2019}t added"
        case .todayTaken: return "Today already has a workout"
        case .planned: return "Will be planned"
        case let .joinsPlan(name, 0): return "Will update your planned \(name)"
        case let .joinsPlan(name, n): return "Will add \(exercises(n)) to your planned \(name)"
        case let .planHasIt(name): return isRestDay(name) ? "Already a rest day" : "Already in your planned \(name)"
        case .logged: return "Will be logged as done"
        case .loggedToo: return "Will be logged as another workout that day"
        case let .joinsLogged(name, n): return "Will add \(exercises(n)) to the \(name) you logged"
        case .alreadyLogged: return "Already in your log"
        }
    }

    @ViewBuilder private func buttons(_ workout: IncomingWorkout, _ picked: IncomingChoice, _ effect: IncomingEffect) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { buttonRow(workout, picked, effect) }
            VStack(alignment: .leading, spacing: 8) { buttonRow(workout, picked, effect) }
        }
    }

    @ViewBuilder private func buttonRow(_ workout: IncomingWorkout, _ picked: IncomingChoice, _ effect: IncomingEffect) -> some View {
        if effect == .gone, !workout.isRest {
            Button("I did this", systemImage: "checkmark") { choose(workout, IncomingChoice(day: picked.day, use: .log)) }
                .buttonStyle(GlassCapsuleStyle())
        }
        if effect == .leftOut, let day = picked.day {
            Button("Add", systemImage: "plus") {
                choose(workout, IncomingChoice(day: day, use: day >= model.todayDate && (workout.planned || day > model.todayDate) ? .plan : .log))
            }
            .buttonStyle(GlassCapsuleStyle())
        }
        Button(picked.day == nil ? "Choose a date" : "Change date", systemImage: "calendar") { dating = workout }
            .buttonStyle(GlassCapsuleStyle())
        if effect.adds {
            Button("Leave out", systemImage: "xmark") { choose(workout, IncomingChoice(day: picked.day, use: .out)) }
                .buttonStyle(GlassCapsuleStyle())
        }
    }
}

/// The day a workout goes on: a month, from a year back to a year ahead.
private struct IncomingDayCard: View {
    let name: String
    let today: DayDate
    let pick: (DayDate) -> Void
    @CloseCard private var dismiss
    @State private var day: DayDate?
    /// The month showing, as year * 12 + month - 1.
    @State private var month: Int
    @State private var way = PageWay()
    private let calendar = Calendar.log

    init(name: String, day: DayDate?, today: DayDate, pick: @escaping (DayDate) -> Void) {
        self.name = name
        self.today = today
        self.pick = pick
        _day = State(initialValue: day)
        _month = State(initialValue: Self.index(day ?? today))
    }

    private static func index(_ day: DayDate) -> Int { day.year * 12 + day.month - 1 }

    var body: some View {
        let title = day.map { AwayText.day($0) } ?? "Choose a date"
        VStack(alignment: .leading, spacing: Theme.group) {
            CardBar(title: name, closeLabel: "Cancel", close: { dismiss() }, confirmEnabled: day != nil) {
                guard let day else { return }
                let pick = self.pick
                dismiss { pick(day) }
            }
            Text(title).font(.title2.bold()).fontDesign(.rounded).rolls(title)
                .fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 4) {
                monthBar
                weekdays
                days
                    .turnsPage(month, way)
                    .holdsPages(way, margin: 8)
            }
            .padding(.horizontal, 12)
            .padding(.top, 6)
            .padding(.bottom, 10)
            .background(Theme.tile, in: Theme.squircle)
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .padding(.horizontal, 20)
        .padding(.top, 22)
        .padding(.bottom, 20)
        .frame(maxWidth: .infinity)
        .cardSurface()
        .sensoryFeedback(.selection, trigger: day)
    }

    private var first: DayDate { DayDate(year: month / 12, month: month % 12 + 1, day: 1) }

    private var monthBar: some View {
        let title = first.date().formatted(.dateTime.month(.wide).year())
        return HStack {
            turn(-1, "chevron.left", "Previous month")
            Spacer(minLength: 0)
            Text(title).font(.headline).fontDesign(.rounded).rolls(title, alignment: .center)
            Spacer(minLength: 0)
            turn(1, "chevron.right", "Next month")
        }
        .foregroundStyle(Theme.text)
    }

    private func turn(_ by: Int, _ symbol: String, _ label: String) -> some View {
        Button {
            way.forward = by > 0
            withAnimation(Theme.snappy) { month += by }
        } label: {
            Image(systemName: symbol).font(.body.weight(.semibold)).frame(width: Theme.tap, height: Theme.tap)
                .contentShape(Rectangle())
        }
        .buttonStyle(.press)
        .disabled(abs(month + by - Self.index(today)) > 12)
        .accessibilityLabel(label)
    }

    private var weekdays: some View {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols, from = calendar.firstWeekday - 1
        let ordered = Array(symbols[from...] + symbols[..<from])
        return HStack(spacing: 0) {
            ForEach(Array(ordered.enumerated()), id: \.offset) { _, symbol in
                Text(symbol).font(.caption.weight(.semibold)).foregroundStyle(Theme.mid).frame(maxWidth: .infinity)
            }
        }
        .accessibilityHidden(true)
    }

    /// Always six weeks high, so the arrows stay under the finger from month to month.
    private var days: some View {
        let count = calendar.range(of: .day, in: .month, for: first.date())?.count ?? 30
        let lead = (first.weekday(calendar) - calendar.firstWeekday + 7) % 7
        return VStack(spacing: 0) {
            ForEach(0..<6, id: \.self) { row in
                HStack(spacing: 0) {
                    ForEach(0..<7, id: \.self) { column in
                        let number = row * 7 + column - lead + 1
                        if (1...count).contains(number) {
                            cell(DayDate(year: first.year, month: first.month, day: number))
                        } else {
                            Color.clear.frame(maxWidth: .infinity).frame(height: 42)
                        }
                    }
                }
            }
        }
    }

    private func cell(_ date: DayDate) -> some View {
        let picked = date == day
        return Button {
            withAnimation(Theme.snappy) { day = date }
        } label: {
            Text("\(date.day)")
                .font(.body.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(picked ? Theme.onText : Theme.text)
                .frame(width: 38, height: 38)
                .background {
                    if picked {
                        Circle().fill(Theme.text).transition(Theme.grow())
                    } else if date == today {
                        Circle().strokeBorder(Theme.text, lineWidth: 1.5)
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 42)
                .contentShape(Rectangle())
        }
        .buttonStyle(.press)
        .accessibilityLabel(AwayText.day(date) + (date == today ? ", today" : ""))
        .accessibilityAddTraits(picked ? .isSelected : [])
    }
}
