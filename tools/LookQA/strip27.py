"""Temporary: takes the iOS 27 calls out of this checkout, so Xcode 26 on a macos-26 Mac can build it for pictures."""
import re
B = "ios/DossierTap/"
def cut(f, pairs):
    s = open(B + f).read()
    for a, b in pairs:
        s, n = re.subn(a, b, s, count=1, flags=re.S)
        assert n == 1, (f, a)
    open(B + f, "w").write(s)
cut("Sources/Fold.swift", [
    (r"        if #available\(iOS 27\.1, \*\) \{\n            guard.*?\n        \}\n        return \.none", "        return .none"),
    (r"        if #available\(iOS 27\.1, \*\) \{\n            modifier.*?else \{\n            self\n        \}\n", "        self\n"),
    (r"@available\(iOS 27\.1, \*\)\nprivate struct SideBars.*\Z", ""),
])
cut("LiveWidget/DossierWidgets.swift", [(r"        if #available\(iOS 27\.0[^\n]*\n", ""), (r"        var families", "        let families")])
cut("LiveWidget/WorkoutLiveActivity.swift", [
    (r"        if #available\(iOS 27, \*\) \{.*?else \{\n(            CompactTimeBody[^\n]*\n)        \}\n", r"\1"),
    (r"@available\(iOS 27, \*\)\nprivate struct LimitedCompactTime.*?\n\}\n", ""),
])
cut("Sources/AppModel.swift", [
    (r"var now: Date \{ Date\(\) \}", 'var now: Date { Date().addingTimeInterval(FileManager.default.fileExists(atPath: "/tmp/dossier-late") ? 4500 : 0) }'),
    (r"            let persisted = opening\?\.text \?\? text\n", '            if FileManager.default.fileExists(atPath: "/tmp/dossier-full") { throw CocoaError(.fileWriteOutOfSpace) }\n            let persisted = opening?.text ?? text\n'),
])
# A second activity, as another app would have one, so the Island shows its small circles; with long words to hold open.
cut("Sources/Live/LiveWorkoutController.swift", [
    (r"            await activity\.update\(content, alertConfiguration: alerting\)\n", """            await activity.update(content, alertConfiguration: alerting)
            if FileManager.default.fileExists(atPath: "/tmp/dossier-two") {
                try? FileManager.default.removeItem(atPath: "/tmp/dossier-two")
                var other = state
                other.exercise = "Single Arm Incline Dumbbell Rear Delt Rows Behind The Back"
                other.weight = "Warm-up: 232.5 lb each side × 12 reps"
                if FileManager.default.fileExists(atPath: "/tmp/dossier-nine") {
                    other.restEnd = nil; other.restDone = true; other.restOver = Date.now.addingTimeInterval(-583)
                } else {
                    other.restEnd = Date.now.addingTimeInterval(640); other.restTotal = 640
                }
                do {
                    _ = try Activity.request(attributes: WorkoutActivityAttributes(day: "Other"), content: ActivityContent(state: other, staleDate: other.restEnd, relevanceScore: 60), pushType: nil)
                    try? "ok".write(toFile: "/tmp/dossier-second", atomically: true, encoding: .utf8)
                } catch { try? "\\(error)".write(toFile: "/tmp/dossier-second", atomically: true, encoding: .utf8) }
            }
"""),
])
# The small circle at every length of time, in a row under the Lock Screen's card, and in place of the Island's symbol.
cut("LiveWidget/WorkoutLiveActivity.swift", [
    (r"(\} compactLeading: \{\n)", r"\1                if case .idle = rest {} else { MinimalRest(rest: rest) }\n                if case .idle = rest {\n"),
    (r"(\"Dossier\"\)\n)(            \} compactTrailing)", r"\1                }\n\2"),
    (r"    var body: some View \{\n        HStack\(alignment: \.center, spacing: 12\)", """    var body: some View {
        VStack(spacing: 0) {
            card
            HStack(spacing: 14) {
                let now = Date.now
                MinimalRest(rest: .running(start: now, end: now.addingTimeInterval(660)))
                MinimalRest(rest: .running(start: now, end: now.addingTimeInterval(200)))
                MinimalRest(rest: .running(start: now, end: now.addingTimeInterval(55)))
                MinimalRest(rest: .done(since: now.addingTimeInterval(-3)))
                MinimalRest(rest: .done(since: now.addingTimeInterval(-540)))
                MinimalRest(rest: .done(since: now.addingTimeInterval(-900)))
            }
            .padding(3).background(.black)
        }
        .activityBackgroundTint(backgroundTint)
    }

    private var card: some View {
        HStack(alignment: .center, spacing: 12)"""),
])
