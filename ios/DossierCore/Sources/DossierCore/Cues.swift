import Foundation

// One short form cue per exercise, matched from the exercise name the user typed. Technique cues of the kind top
// bodybuilders and coaches teach, deliberately not attributed to anyone: an unverifiable quote with a real name on
// it would be worse than no cue. A static table, so it costs nothing at runtime.

/// Phrases are matched as whole words after `cueWords`; the first matching row wins, so specific rows come first
/// (incline curl before curl, leg curl before curl, lat raise before lat pulldown).
private let cueTable: [(phrases: [String], cue: String)] = [
    (["incline curl", "incline db curl", "incline dumbbell curl"], "Let your arms hang behind you and curl without moving your elbows forward."),
    (["hammer"], "Keep your thumbs up and curl the dumbbell toward your shoulder, not across your body."),
    (["preacher"], "Lower to a full stretch and keep your elbows planted on the pad."),
    (["leg curl", "hamstring curl", "lying curl", "seated curl"],
     "Keep your hips pressed down and curl your heels all the way to the pad."),
    (["curl"], "Pin your elbows at your sides and squeeze at the top without swinging."),
    (["leg extension", "quad extension"], "Pause for a second at the top and squeeze your quads hard."),
    (["skull"], "Lower the bar behind your forehead with your elbows still, then lock out fully."),
    (["overhead extension", "tricep extension", "french pre", "overhead tricep"],
     "Point your elbows forward and let the weight stretch your triceps behind your head."),
    (["pushdown", "push down", "pressdown", "press down"],
     "Pin your elbows to your sides and push down until your arms are completely straight."),
    (["close grip"], "Grip about shoulder width, keep your elbows close and finish the lockout with your triceps."),
    (["incline"], "Keep the bench around 30 degrees and press up and slightly back over your upper chest."),
    (["fly", "flye", "flie", "pec deck", "pec fly", "crossover"],
     "Hug a big tree with soft elbows and squeeze your chest, not your arms, at the top."),
    (["lat raise", "lateral raise", "side raise", "lateral"],
     "Lead with your elbows, raise to shoulder height and lower slowly."),
    (["rear delt", "reverse fly", "reverse flye", "reverse pec"],
     "Keep your arms nearly straight and sweep them wide, squeezing the backs of your shoulders."),
    (["face pull"], "Pull the rope toward your forehead and finish with your hands beside your ears."),
    (["shrug"], "Shrug straight up toward your ears and pause at the top without rolling your shoulders."),
    (["dip"], "Lean your chest forward and lower until your shoulders pass just below your elbows."),
    (["overhead pre", "shoulder pre", "military", "ohp", "arnold"],
     "Squeeze your glutes, keep your ribs down and press straight up over your head."),
    (["push up", "pushup"], "Keep your body in one straight line and touch your chest to the floor."),
    (["chest pre", "machine pre"], "Keep your shoulder blades back and press without letting your shoulders roll forward."),
    (["bench", "floor pre", "db pre", "dumbbell pre"],
     "Pin your shoulder blades back and down, plant your feet and touch your lower chest."),
    (["pull up", "pullup", "chin up", "chinup", "chin"],
     "Start from a dead hang and drive your elbows down to your ribs until your chin clears the bar."),
    (["pulldown", "pull down"], "Lean back slightly and drive your elbows down to bring the bar to your upper chest."),
    (["pullover"], "Keep a slight bend in your elbows and feel the stretch in your lats as the weight goes back."),
    (["db row", "dumbbell row", "one arm row", "single arm row", "kroc"],
     "Brace on the bench and pull the dumbbell toward your hip, not your shoulder."),
    (["cable row", "seated row", "machine row", "horizontal row", "low row"],
     "Sit tall, pull your elbows back past your torso and let your shoulders reach forward on the way back."),
    (["t bar", "tbar"], "Keep your chest up and pull the handles to your stomach without jerking."),
    (["row"], "Hinge to about 45 degrees with a flat back and pull the bar to your lower ribs."),
    (["rdl", "romanian", "stiff leg", "stiff legged"],
     "Push your hips back with soft knees until your hamstrings stretch, then stand tall."),
    (["good morning"], "Hinge at the hips with a flat back and stop when your hamstrings are fully stretched."),
    (["deadlift"], "Push the floor away and keep the bar touching your legs the whole way up."),
    (["front squat"], "Keep your elbows high and your torso upright as you sit straight down."),
    (["hack"], "Keep your feet mid-platform and lower under control until your thighs pass parallel."),
    (["leg pre"], "Lower until your knees come toward your chest without your lower back leaving the pad."),
    (["lunge", "split squat", "bulgarian", "step up"],
     "Drop your back knee straight down and drive up through your front heel."),
    (["squat"], "Brace hard, sit down between your heels and drive up with your chest tall."),
    (["hip thrust", "glute bridge"], "Tuck your chin, drive through your heels and lock out by squeezing your glutes."),
    (["calf", "calve"], "Pause in the deep stretch at the bottom, then rise as high as you can."),
    (["leg raise", "knee raise"], "Curl your pelvis up at the top instead of just swinging your legs."),
    (["crunch", "sit up", "situp", "ab"], "Curl your ribs toward your hips and breathe out hard at the top."),
    (["adductor", "abductor"], "Move slowly and pause for a second at the end of every rep."),
]

/// Lowercase words with punctuation as spaces and a trailing s dropped ("Db lat raises" -> "db lat raise",
/// "Pull-ups" -> "pull up"). "press" becomes "pre" the same way on both sides, which is why phrases say "pre".
private func cueWords(_ s: String) -> [String] {
    let letters = s.lowercased().map { $0.isLetter || $0.isNumber ? $0 : " " }
    return String(letters).split(separator: " ").map { word in
        var w = String(word)
        if w.hasSuffix("ss") { w = String(w.dropLast(2)) + "s" }
        if w.count > 2 && w.hasSuffix("s") { w = String(w.dropLast()) }
        return w
    }
}

private func containsRun(_ words: [String], _ phrase: [String]) -> Bool {
    guard !phrase.isEmpty, phrase.count <= words.count else { return false }
    for i in 0...(words.count - phrase.count) where Array(words[i..<(i + phrase.count)]) == phrase { return true }
    return false
}

private let compiledCues: [(phrases: [[String]], cue: String)] = cueTable.map { row in
    (row.phrases.map(cueWords), row.cue)
}

/// One short form cue for the exercise, or nil when nothing in the table matches the name.
public func cue(for exercise: String) -> String? {
    let words = cueWords(exercise)
    if words.isEmpty { return nil }
    for row in compiledCues where row.phrases.contains(where: { containsRun(words, $0) }) { return row.cue }
    return nil
}
