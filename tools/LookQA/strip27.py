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
