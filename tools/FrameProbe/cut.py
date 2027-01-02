"""Temporary: makes project.yml build the app alone for the Mac itself (Catalyst), for measuring frames without a simulator."""
import os, re, pathlib, sys
here = pathlib.Path(__file__).resolve().parent
os.chdir(sys.argv[1])
p = pathlib.Path("ios/DossierTap/project.yml"); t = p.read_text()
for n in ("DossierTapLive", "DossierShare", "DossierWatch"):
    t = re.sub(rf"^      - target: {n}.*\n", "", t, flags=re.M)
t = t.replace('        PRODUCT_NAME: Dossier\n', '        PRODUCT_NAME: Dossier\n        SUPPORTS_MACCATALYST: YES\n        CODE_SIGN_ENTITLEMENTS: ""\n', 1)
t = t.replace('TARGETED_DEVICE_FAMILY: "1" # 1.0', 'TARGETED_DEVICE_FAMILY: "1,2" # 1.0', 1)
p.write_text(t)
import shutil
S = pathlib.Path("ios/DossierTap/Sources")
for f in ("Touch.m", "Probe.swift"): shutil.copy(here / f, S / f)
def patch(name, old, new, need=True):
    t = (S / name).read_text()
    if old not in t:
        if need: raise SystemExit(f"{name}: {old[:60]}")
        return
    (S / name).write_text(t.replace(old, new, 1))
patch("DossierApp.swift", "                .task {\n", "                .onAppear { Probe.shared.start() }\n                .task {\n")
patch("StripPages.swift", "        let now = CACurrentMediaTime(), past", "        Probe.note(Key.self == DayDate.self ? \"strip\" : \"months\", place)\n        let now = CACurrentMediaTime(), past")
patch("WeekSwipe.swift", "    func body(content: Content) -> some View { content.offset(x: -slide.place * slide.span) }",
      "    func body(content: Content) -> some View { content.modifier(SlidNoted(at: Double(slide.place))).offset(x: -slide.place * slide.span) }", False)
with open(S / "WeekSwipe.swift", "a") as f:
    f.write("\nprivate struct SlidNoted: ViewModifier, Animatable {\n    var at: Double\n    var animatableData: Double { get { at } set { at = newValue } }\n    func body(content: Content) -> some View { let _ = Probe.note(\"week\", at); return content }\n}\n")
patch("DayPeek.swift", "            let frame = geo.frame(in: .named(DayPeek.space))\n            return Spot(", "            let frame = geo.frame(in: .named(DayPeek.space))\n            let all = geo.frame(in: .global)\n            Task { @MainActor in Probe.week = all }\n            return Spot(")
patch("DayPeek.swift", "        let day = PeekDay(week.days[index], today: week.today, plan: week.plan, model: model)", "        let day = Probe.time(\"PeekDay\") { PeekDay(week.days[index], today: week.today, plan: week.plan, model: model) }", False)
patch("DayPeek.swift", "        guard new != look else { return }", "        guard new != look else { return }", False)
patch("PeekStage.swift", "            controller.view.layoutIfNeeded()", "            Probe.time(\"card laid out\") { controller.view.layoutIfNeeded() }", False)
patch("HistoryScreen.swift", "            .modifier(DayFelt(finger: finger, selected: selected))", "            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { Probe.month = $0 }\n            .modifier(DayFelt(finger: finger, selected: selected))")
patch("HistoryScreen.swift", "            dayList(day, workouts: byDate[day] ?? [], today: today).id(day)", "            Probe.time(\"day built\") { dayList(day, workouts: byDate[day] ?? [], today: today).id(day) }", False)
patch("HistoryScreen.swift", "        let days = model.history\n        let byDate", "        let _ = Probe.note(\"page drawn\", 1)\n        let days = model.history\n        let byDate")
shutil.copy(here / "Shim.swift", S / "Shim.swift")
for f in S.rglob("*.swift"):
    t = f.read_text(); n = t.replace("\nimport WatchConnectivity\n", "\n#if canImport(WatchConnectivity)\nimport WatchConnectivity\n#endif\n")
    if n != t: f.write_text(n)
t = (S / "Fold.swift").read_text()
t = re.sub(r"        if #available\(iOS 27.1, \*\) \{\n            guard.*?\n        \}\n", "", t, flags=re.S)
t = re.sub(r"        if #available\(iOS 27.1, \*\) \{\n.*?\} else \{\n            self\n        \}\n", "        self\n", t, flags=re.S)
t = t[:t.index("@available(iOS 27.1, *)")]
(S / "Fold.swift").write_text(t)
t = (S / "HealthSync.swift").read_text()
a = t.index("        guard #available(iOS 27, *) else { return [] }\n"); b = t.index("    private func save(_ workout: FinishedWorkout)")
(S / "HealthSync.swift").write_text(t[:a] + "        return []\n    }\n\n" + t[b:])
