"""Temporary: gives the made-up log what round six shows: notes, pull-ups without weight, cardio with numbers."""
import re, sys
path = sys.argv[1]
s = open(path, encoding="utf-8").read()
s = re.sub(r"^Face Pulls-(.*)$", lambda m: "Pull Ups-" + "/".join(re.sub(r"^[^-]*-", "", p) for p in m[1].strip("/").split("/")) + "/", s, flags=re.M)
def last(name, note, set_note=None):
    global s
    hits = list(re.finditer(rf"^{re.escape(name)}-(.*)$", s, flags=re.M))
    if not hits: return print("QA no", name)
    m = hits[-1]
    sets = m[1]
    if set_note: sets = sets.replace("/", f" ({set_note})/", 1)
    s = s[:m.start()] + f"{name} ({note})-{sets}" + s[m.end():]
long = "Elbows in and a full stretch at the bottom. Third set was a grind, so stay at this weight until all three are clean."
for name in ("Bench", "Weighted Chin Ups", "Squats"): last(name, "Elbows in. Go up next time.", "grip slipped")
for name in ("Incline DB", "Underhand Rows", "RDLs"): last(name, long)
s = s.rstrip("\n") + '\n{cardio}{"activity":"jog","distance":3.1,"distanceUnit":"mi","minutes":28,"place":"outdoor","speed":6.6,"speedUnit":"mph"}\n{cardio}{"activity":"walk","incline":3,"minutes":30,"place":"indoor","speed":3.4,"speedUnit":"mph"}\nNote: New shoes. Slept well, and the last set still moved fast.\n'
open(path, "w", encoding="utf-8").write(s)
print("QA round6 log", s.count("Pull Ups-"))
