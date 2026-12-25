import Foundation

// MARK: - Brand new lifter preset

/// The brand new lifter preset: Push, Pull and Legs, four exercises each, three sets of each. Taken from the
/// developer's own push/pull/legs days, with lat pulldowns in place of weighted pull-ups. Every preset spells its
/// exercises as the catalog does: a name of its own ("Squats") and the catalog's ("Squat") were two exercises.
public enum BeginnerProgram {
    public static let setsPerExercise = 3
    /// Reps a first set starts at when the exercise has never been logged.
    public static let startingReps = 8

    public static let days: [(day: String, exercises: [String])] = [
        ("Push", ["Bench press", "Incline dumbbell press", "Lateral raises", "Tricep pushdowns"]),
        ("Pull", ["Lat pulldown", "Seated cable row", "Barbell curl", "Hammer curl"]),
        ("Legs", ["Squat", "Romanian deadlift", "Leg extension", "Lying leg curl"])
    ]

    /// The preset's exercises for a day type ("Push", "push", "Push (light)"), nil for any other day.
    public static func exercises(for dayName: String) -> [String]? {
        guard let key = normalizeDay(dayName).key else { return nil }
        return days.first { normalizeDay($0.day).key == key }?.exercises.map(properName)
    }
}

// MARK: - Default exercises for the other presets

/// Starting exercises for the Push / Pull / Legs, Upper / Lower, Upper / Lower A/B and Full body presets, so a
/// fresh start opens on a full workout instead of an empty one. Three sets each. Push / Pull / Legs is the
/// developer's own days, with lat pulldowns in place of weighted pull-ups. Like the brand new lifter's, they apply
/// only until the day type is first logged.
public enum PresetProgram {
    public static let setsPerExercise = 3

    public static let pushPullLegs: [(day: String, exercises: [String])] = [
        ("Push", ["Bench press", "Incline dumbbell press", "Lateral raises", "Tricep pushdowns"]),
        ("Pull", ["Lat pulldown", "Seated cable row", "Hammer curl", "Shrugs"]),
        ("Legs", ["Romanian deadlift", "Leg press", "Leg extension", "Lying leg curl", "Standing calf raises"])
    ]

    public static let upperLower: [(day: String, exercises: [String])] = [
        ("Upper", ["Bench press", "Barbell row", "Overhead press", "Lat pulldown", "Barbell curl",
                   "Tricep pushdowns"]),
        ("Lower", ["Squat", "Romanian deadlift", "Leg press", "Lying leg curl", "Standing calf raises"])
    ]

    public static let upperLowerAB: [(day: String, exercises: [String])] = [
        ("Lower A", ["Squat", "Romanian deadlift", "Leg extension", "Lying leg curl", "Standing calf raises"]),
        ("Upper A", ["Bench press", "Barbell row", "Overhead press", "Lat pulldown", "Tricep pushdowns"]),
        ("Lower B", ["Leg press", "Bulgarian split squat", "Hip thrust", "Seated leg curl", "Seated calf raises"]),
        ("Upper B", ["Incline dumbbell press", "Seated cable row", "Dumbbell shoulder press", "Lateral raises",
                     "Barbell curl"])
    ]

    public static let fullBody: [(day: String, exercises: [String])] = [
        ("Full body", ["Squat", "Bench press", "Barbell row", "Overhead press", "Romanian deadlift"])
    ]

    /// The preset's days and exercises; empty for auto and custom, which have no preset list.
    public static func days(_ split: SplitPreset) -> [(day: String, exercises: [String])] {
        switch split {
        case .auto, .custom: return []
        case .beginner: return BeginnerProgram.days
        case .pushPullLegs: return pushPullLegs
        case .upperLower: return upperLower
        case .upperLowerAB: return upperLowerAB
        case .fullBody: return fullBody
        }
    }

    /// The preset's exercises for a day type ("Upper A", "upper a", "Upper A (light)"), nil for any other day.
    public static func exercises(_ split: SplitPreset, for dayName: String) -> [String]? {
        guard let key = normalizeDay(dayName).key else { return nil }
        return days(split).first { normalizeDay($0.day).key == key }?.exercises.map(properName)
    }

    /// Sets each starting exercise gets.
    public static func sets(_ split: SplitPreset) -> Int {
        split == .beginner ? BeginnerProgram.setsPerExercise : setsPerExercise
    }
}

/// The preset's exercises for `dayKey` while that day type has never been logged with an exercise. Once it has,
/// the log is the plan (the same exercises, with real weights), so this returns nil. `split` defaults to the
/// brand new lifter preset. `ignoring` is the entry of the workout under way: its own first set must not end the
/// plan it is following.
public func starterExercises(_ doc: Doc, dayKey: String?, split: SplitPreset = .beginner,
                             ignoring entry: Int? = nil) -> [String]? {
    guard let dayKey, let names = PresetProgram.exercises(split, for: dayKey) else { return nil }
    let done = doc.entries.enumerated().contains {
        $0.offset != entry && $0.element.dayKey == dayKey && !countingLines($0.element).isEmpty
    }
    return done ? nil : names
}

// MARK: - Beginner tips

/// One group of beginner tips.
public struct TipSection: Equatable, Sendable {
    public let title: String
    /// SF Symbol name.
    public let symbol: String
    public let tips: [String]
}

/// Lifting basics for brand new lifters, grouped by subject. Shown after the tutorial when the brand new lifter
/// preset is picked, and from the small tips button on Today until it is turned off in Settings.
public let beginnerTips: [TipSection] = [
    TipSection(title: "Show up", symbol: "calendar", tips: [
        "Showing up is the most important thing, even when you're tired or don't want to go. The days I hated going and felt the most bored turned out to be my most important lifting days.",
        "Consistency and logging your workouts matter most. Every workout you log is another page in your book.",
        "Set realistic goals for both strength and physique. Progress can be painfully slow and boring. Keep showing up."
    ]),
    TipSection(title: "Form and pain", symbol: "exclamationmark.triangle", tips: [
        "FORM IS MOST IMPORTANT. If something feels wrong, stop and ask the gym staff (if there are any) to help you.",
        "If you feel a SHARP pain, STOP! Move on to a different exercise.",
        "Good pain and bad pain are different, and not all bad pain is sharp. Listen to your body.",
        "For your first few months, focus on getting your form down and improving steadily."
    ]),
    TipSection(title: "Pick a plan and stick with it", symbol: "list.bullet", tips: [
        "Do the exercises you like. If you don't like the exercises you're doing, you're less likely to push hard and stay consistent.",
        "Stick with one plan, without changing it much, for at least a few months. On a new exercise the weight often goes up very quickly. Most of that early jump is you learning to do the exercise more efficiently, and less of it is new strength.",
        "You don't need a lot of reps. High reps (12 or more) often tire out your central nervous system and keep you from training as often. I train in the 3 to 8 rep range on most exercises.",
        "There's a lot of misinformation about lifting online. Many people share their opinions without much research behind them. Do what you like doing and stay consistent."
    ]),
    TipSection(title: "Measure real progress", symbol: "chart.line.uptrend.xyaxis", tips: [
        "Soreness doesn't tell you how well you worked a muscle or how good a workout was. Don't go by soreness. Go by your strength progress.",
        "Lifting a weight once doesn't always mean you got stronger, especially if your form was loose. Loose form and momentum let you move more weight because you're \"cheating\" the exercise, while your actual strength stays the same.",
        "You'll hit plateaus. When I do, I keep doing the same exercises and reps until I can finally do one more rep with good form, then build momentum from there."
    ]),
    TipSection(title: "Recover", symbol: "bed.double", tips: [
        "Sleep, stress and eating well are extremely important. Poor sleep, a lot of stress or poor nutrition can lower your lifts dramatically."
    ])
]
