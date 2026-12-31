import DossierCore
import SwiftUI

/// Every logged class of one kind (core class, Pilates), newest first, named as the user calls it.
struct ClassGroup: Identifiable, Equatable {
    struct Item: Equatable {
        let day: WorkoutDay
        let bout: CardioEntry
    }

    let activity: CardioActivity
    /// The user's own name for the class, from their latest one ("Solid Core"), else the built-in one.
    let title: String
    let items: [Item]
    var id: String { activity.rawValue }
    var count: String { items.count == 1 ? "1 class" : "\(items.count) classes" }
}

extension AppModel {
    /// The class kinds the log has, each with its classes. Empty without any class.
    var classGroups: [ClassGroup] {
        let day = todayDate
        if let hit = classCache, hit.day == day { return hit.groups }
        let groups = findClassGroups()
        classCache = (day, groups)
        return groups
    }

    private func findClassGroups() -> [ClassGroup] {
        var found: [CardioActivity: [ClassGroup.Item]] = [:]
        var titles: [CardioActivity: String] = [:]
        for day in history.reversed() {
            for bout in cardio(on: day.entry) where bout.activity.isClass {
                found[bout.activity, default: []].append(ClassGroup.Item(day: day, bout: bout))
                if titles[bout.activity] == nil, let name = day.dayName, classActivity(name) == bout.activity {
                    titles[bout.activity] = name
                }
            }
        }
        return CardioActivity.allCases.compactMap { activity in
            guard let items = found[activity], !items.isEmpty else { return nil }
            return ClassGroup(activity: activity, title: titles[activity] ?? activity.title, items: items)
        }
    }
}

/// One chip per class kind, in Progress's filters: a tap opens the list of every class of that kind.
struct ClassChips: View {
    let groups: [ClassGroup]
    /// Among the filters: all of them at once, in lines, like the chips over them.
    var wraps = false
    let open: (ClassGroup) -> Void

    var body: some View {
        if !groups.isEmpty, wraps {
            PillFlow(spacing: 6, rowSpacing: 0) {
                ForEach(groups) { group in
                    Button { open(group) } label: { Text(group.title).filterChip(false) }
                        .buttonStyle(.press)
                        .accessibilityLabel("\(group.title), \(group.count)")
                        .accessibilityHint("Shows every \(group.title) class")
                }
            }
        } else if !groups.isEmpty {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(groups) { group in
                        Button { open(group) } label: {
                            Text(group.title)
                                .font(.subheadline.weight(.semibold))
                                .padding(.horizontal, 14).frame(minHeight: Theme.tap)
                                .modifier(ChipStyle(active: false))
                        }
                        .buttonStyle(.press)
                        .accessibilityLabel("\(group.title), \(group.count)")
                        .accessibilityHint("Shows every \(group.title) class")
                    }
                }
                .padding(.vertical, 3)
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
            .reservesHorizontalDrag()
        }
    }
}

/// Every class of one kind: which class, the day, how long. A tap opens that workout in History.
struct ClassListCard: View {
    let group: ClassGroup
    @EnvironmentObject private var model: AppModel
    @CloseCard private var dismiss

    private var totalText: String {
        let minutes = Int(group.items.reduce(0) { $0 + $1.bout.minutes }.rounded())
        let time = minutes >= 60 ? "\(minutes / 60) h \(minutes % 60) min" : "\(minutes) min"
        return "\(group.count) · \(time)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.group) {
            CardBar(title: group.title, close: { dismiss() })
            Text(totalText).font(.subheadline.weight(.medium)).foregroundStyle(Theme.mid)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(group.items.enumerated()), id: \.offset) { index, item in
                        if index > 0 { Divider() }
                        row(item)
                    }
                }
                // Room for a pressed row's gray, which the scroll view cut off.
                .padding(.horizontal, 12)
            }
            .padding(.horizontal, -12)
            .scrollBounceBehavior(.basedOnSize)
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.background)
    }

    private func row(_ item: ClassGroup.Item) -> some View {
        let date = item.day.date.date().formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().year())
        let start = item.bout.startTime.flatMap(Self.clock)
        return Button {
            dismiss()
            model.route.showWorkout(item.day)
        } label: {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.bout.classType.flatMap { $0.isEmpty ? nil : $0 } ?? group.title)
                        .font(.body.weight(.semibold))
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Text([date, start].compactMap { $0 }.joined(separator: " · "))
                        .font(.subheadline).foregroundStyle(Theme.mid)
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 2) {
                    Text("\(jsNumber(item.bout.minutes)) min").font(.body.weight(.medium)).monospacedDigit()
                    if let avg = item.bout.avgHeartRate {
                        Text("\(avg) bpm avg").font(.subheadline).foregroundStyle(Theme.mid)
                    }
                }
                .fixedSize()
            }
            .foregroundStyle(Theme.text)
            .frame(minHeight: 58)
            .contentShape(Rectangle())
        }
        .buttonStyle(.row(in: Theme.squircleSmall, out: 12))
        .accessibilityHint("Opens this class in History")
    }

    /// "18:05" as "6:05 PM".
    private static func clock(_ text: String) -> String? {
        let parts = text.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2 else { return nil }
        return CardioForm.clockText(Double(parts[0] * 60 + parts[1]))
    }
}
