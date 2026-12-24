"""Temporary: the log after the tour, against the one it started from: only place tags and today's workout may differ."""
import re, sys
a, b = (open(p).read().rstrip().split("\n") for p in sys.argv[1:3])
diff = [(x, y) for x, y in zip(a, b) if x != y]
ok = all(re.sub(r" \(home\)$", "", x) == re.sub(r" \(place: Garage Gym\)$", "", y) and "(home)" in x for x, y in diff)
print("QA LOG lines", len(a), len(b), "changed", len(diff), "only the tag:", ok, "left (home):", sum("(home)" in y for y in b))
print("QA LOG new:", b[len(a):])
sys.exit(0 if ok and diff else 1)
