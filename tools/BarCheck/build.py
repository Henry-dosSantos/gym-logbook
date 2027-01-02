"""Takes the workout's top bar out of the app (now, and before the fix) and writes one Swift file that runs both on a Mac."""
import subprocess, sys
src = "ios/DossierTap/Sources/"
def parts(read, tag):
    w, r = read(src + "WorkoutView.swift"), read(src + "RestTimer.swift")
    row = w[w.index("    private var morphBar: some View {"):w.index("    /// A small ring and the seconds left; tap for the big timer.")]
    a = w.find("/// `low` at 0, `high` at 1.")
    if a < 0: a = w.index("/// The calculator and chart in the top bar, gone (0)")
    kinds = w[a:w.index("/// What reads `BarPlace` is drawn in here")]
    over = r[r.index("struct RestOverText: View {"):r.index("/// The ring with the time in it, which a finger can turn.")]
    row = row.replace(".clipShape(Capsule())", '.clipShape(Capsule()).probe("orange")')
    row = row.replace(".glassEffect(.regular.interactive(), in: Capsule())\n        .coachMark(resting", '.glassEffect(.regular.interactive(), in: Capsule()).probe("pill")\n        .coachMark(resting')
    row = row.replace(".glassEffect(barCompact ?", '.probe("name").glassEffect(barCompact ?')
    row = row.replace(".allowsHitTesting(on)\n", '.probe("tools").allowsHitTesting(on)\n')
    row = row.replace(".accessibilityLabel(model.note", '.probe("note").accessibilityLabel(model.note')
    assert row.count(".probe(") == 5, row.count(".probe(")
    return "enum %s {\n%s\n%s\n@MainActor struct Bar: View {\n%s\n%s\n    var body: some View { morphBar }\n}\n}\n" % (
        tag, kinds.replace("private struct", "struct").replace("\nprivate func ", "\nstatic func ").replace("/// `low` at 0, `high` at 1.\nprivate func", "static func"), over, open("tools/BarCheck/state.txt").read(), row)
old = lambda p: subprocess.check_output(["git", "show", sys.argv[1] + ":" + p], text=True)
print(open("tools/BarCheck/stubs.txt").read())
print(parts(old, "Old")); print(parts(lambda p: open(p).read(), "New"))
print(open("tools/BarCheck/main.txt").read())
