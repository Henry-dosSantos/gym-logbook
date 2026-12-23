import AppIntents

// Compiled into the app and the widget extension. `Button(intent:)` in the widget needs the types; a
// LiveActivityIntent runs in the APP's process, so only the app's copy does the work. The extension is built with
// the LIVE_EXTENSION condition (project.yml) and gets stubs.

struct RepsUpIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "More reps"
    init() {}
    func perform() async throws -> some IntentResult {
        #if !LIVE_EXTENSION
        await LiveWorkoutController.run(saves: false) { $0.repsUp() }
        #endif
        return .result()
    }
}

struct RepsDownIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Fewer reps"
    init() {}
    func perform() async throws -> some IntentResult {
        #if !LIVE_EXTENSION
        await LiveWorkoutController.run(saves: false) { $0.repsDown() }
        #endif
        return .result()
    }
}

struct LogSetIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Log set"
    init() {}
    func perform() async throws -> some IntentResult {
        #if !LIVE_EXTENSION
        await LiveWorkoutController.run { $0.logRemotely(advancing: false) }
        #endif
        return .result()
    }
}

struct NextExerciseIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Next exercise"
    init() {}
    func perform() async throws -> some IntentResult {
        #if !LIVE_EXTENSION
        await LiveWorkoutController.run { $0.goNext() }
        #endif
        return .result()
    }
}

struct PreviousExerciseIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Previous exercise"
    init() {}
    func perform() async throws -> some IntentResult {
        #if !LIVE_EXTENSION
        await LiveWorkoutController.run { $0.goPrevious() }
        #endif
        return .result()
    }
}

struct AddRestIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Add 15 seconds of rest"
    init() {}
    func perform() async throws -> some IntentResult {
        #if !LIVE_EXTENSION
        await LiveWorkoutController.run(saves: false) { $0.addRest(15) }
        #endif
        return .result()
    }
}
