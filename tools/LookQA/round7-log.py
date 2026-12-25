"""Temporary: gives the made-up log what round seven shows. python round7-log.py LOG"""
import re, sys
p = sys.argv[1]
out, year, month = [], 0, 0
for line in open(p, encoding="utf-8").read().split("\n"):
    m = re.fullmatch(r"(\d+)/\d+/(\d+)", line)
    if m: month, year = int(m[1]), int(m[2])
    # Leg curls reached the whole stack in the summer of 2026.
    if line.startswith("Leg curls-") and (year, month) >= (26, 6):
        i = iter(range(3))
        line = "Leg curls-" + "".join(f"max-{8 + (month % 4) + (1 if n == 0 else 0)}/" for n in i)
    # Exercises long given up.
    if line.startswith("Hammer Curls-") and year < 25:
        line = line.replace("Hammer Curls", ["Preacher Curls", "Spider Curls", "Seated Incline Dumbbell Curls"][year % 3])
    if line.startswith("Squats-") and month % 3 == 0:
        line = re.sub(r"/", " (shoulder tight in the hole)/", line, count=1)
    out.append(line)
open(p, "w", encoding="utf-8").write("\n".join(out))
