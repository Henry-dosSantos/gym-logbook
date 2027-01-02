"""Takes the line of names out of LiftSwipe.swift (now and before the fix) and writes one Swift file that draws both."""
import re, subprocess, sys
path = "ios/DossierTap/Sources/LiftSwipe.swift"
def part(text, tag):
    a = text.index("private struct LiftStrip"); b = text.index("/// The same touch as the workout's name takes")
    code = text[a:b].replace("private struct", "struct")
    return re.sub(r"\b(LiftStrip|LiftPage|LiftLine)\b", lambda m: m[1] + tag, code)
now = open(path).read()
before = subprocess.check_output(["git", "show", sys.argv[1] + ":" + path], text=True)
print('import SwiftUI\nimport AppKit\nstruct LiftName: Equatable { var name: String; var prefix = "" }\n')
print(part(before, "Old")); print(part(now, "New"))
print(open("tools/NameLineCheck/main.txt").read())
