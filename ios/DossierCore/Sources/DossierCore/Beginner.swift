import Foundation

// MARK: - Brand new lifter preset

/// The brand new lifter preset: Push, Pull and Legs, four exercises each, three sets of each. Taken from the
/// developer's own push/pull/legs days, with lat pulldowns in place of weighted pull-ups.
public enum BeginnerProgram {
    public static let setsPerExercise = 3
    /// Reps a first set starts at when the exercise has never been logged.
    public static let startingReps = 8

    public static let days: [(day: String, exercises: [String])] = [
        ("Push", ["Bench", "Incline db", "Db lat raises", "Tricep pushdowns"]),
        ("Pull", ["Lat pulldowns", "Seated cable rows", "Barbell curls", "Hammer curls"]),
        ("Legs", ["Squats", "Romanian deadlifts", "Leg extensions", "Leg curls"])
    ]

    /// The preset's exercises for a day type ("Push", "push", "Push (light)"), nil for any other day.
    public static func exercises(for dayName: String) -> [String]? {
        guard let key = normalizeDay(dayName).key else { return nil }
        return days.first { normalizeDay($0.day).key == key }?.exercises
    }
}

/// The preset's exercises for `dayKey` while that day type has never been logged with an exercise. Once it has,
/// the log is the plan (the same exercises, with real weights), so this returns nil.
public func starterExercises(_ doc: Doc, dayKey: String?) -> [String]? {
    guard let dayKey, let names = BeginnerProgram.exercises(for: dayKey) else { return nil }
    let done = doc.entries.contains { $0.dayKey == dayKey && !countingLines($0).isEmpty }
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
