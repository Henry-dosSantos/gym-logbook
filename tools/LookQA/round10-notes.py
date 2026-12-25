"""Temporary: notes on exercises and on single sets in the last workouts of the made-up log."""
import re, sys
p = sys.argv[1]
lines = open(p, encoding="utf-8").read().split("\n")
count = {}
for i in range(len(lines) - 1, -1, -1):
    m = re.match(r"(Bench|Squats|Single Arm Incline Dumbbell Rear Delt Rows|Incline DB)-", lines[i])
    if not m: continue
    n = count[m[1]] = count.get(m[1], 0) + 1
    if n == 1: lines[i] += " (narrow grip, elbows tucked, shoulder felt fine)"
    if n == 2: lines[i] = lines[i].replace("/", " (paused)/", 1)
open(p, "w", encoding="utf-8").write("\n".join(lines))
