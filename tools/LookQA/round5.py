"""Temporary: Import a file reads a file named by QA_IMPORT instead of opening the file picker (QA only)."""
f = "ios/DossierTap/Sources/ImportFlow.swift"
s = open(f).read()
a = "                } else {\n                    choosing = true\n"
assert s.count(a) == 1
s = s.replace(a, """                } else if let path = ProcessInfo.processInfo.environment["QA_IMPORT"] {
                    load(URL(fileURLWithPath: path))
                } else {
                    choosing = true
""")
open(f, "w").write(s)
