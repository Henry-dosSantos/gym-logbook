#!/usr/bin/env python3
"""A made-up year of training for the App Store pictures (tools/StoreShots/run.sh). Synthetic on purpose: the
repository and the pictures are public, so no real person's log goes in either. Today is always a Push day.

    python3 make-log.py DATA_CONTAINER [--mid | --done]

Writes the log, a Bench Press goal, rep ranges and settled first-run prefs. --mid adds today's workout with its first set logged,
--done with every exercise logged (ready for Finish).
"""
import datetime, json, math, os, random, sys, time

root, mode = sys.argv[1], (sys.argv[2] if len(sys.argv) > 2 else "")
random.seed(3)
today = datetime.date.today()

# name, weight a year ago, weight now, step, reps, sets, "s" for a pair of dumbbells
DAYS = {
    "Push": [("Bench Press", 155, 205, 5, 5, 4, ""), ("Incline Dumbbell Press", 45, 70, 5, 9, 3, "s"),
             ("Overhead Press", 85, 120, 5, 6, 3, ""), ("Lateral Raises", 15, 25, 5, 13, 3, "s"),
             ("Tricep Pushdowns", 40, 62.5, 2.5, 12, 3, "")],
    "Pull": [("Barbell Rows", 125, 175, 5, 8, 4, ""), ("Lat Pulldowns", 110, 160, 5, 10, 3, ""),
             ("Seated Cable Rows", 100, 145, 5, 10, 3, ""), ("Hammer Curls", 25, 40, 5, 10, 3, "s"),
             ("Face Pulls", 30, 50, 5, 15, 3, "")],
    "Legs": [("Squats", 185, 275, 5, 5, 4, ""), ("Romanian Deadlifts", 155, 225, 5, 8, 3, ""),
             ("Leg Press", 230, 360, 10, 10, 3, ""), ("Leg Curls", 70, 110, 5, 12, 3, ""),
             ("Calf Raises", 90, 140, 5, 14, 3, "")],
}
CYCLE = ["Legs", "Pull", "Push"]  # counting back from the last workout, so today comes out as Push
SPAN = 364.0

def num(w): return f"{w:g}"
def stamp(d): return f"{d.month}/{d.day}/{d.year % 100}"

def sets(row, back, count=None):
    name, start, now, step, reps, n, pair = row
    done = 1 - back / SPAN
    # A steady climb that slows down, with a lighter week now and then.
    w = start + (now - start) * (done ** 0.85)
    if (back // 7) % 9 == 5: w *= 0.93
    w = math.floor(w / step + 1e-9) * step
    return name + "-" + "/".join(
        f"{num(w)}{pair}-{max(1, reps + random.choice((0, 0, 1)) - i // 2)}" for i in range(count or n)) + "/"

lines, i, entries = [], 0, []
for back in range(1, int(SPAN)):
    if back % 7 not in (0, 2, 4, 5): continue  # the weekdays trained, today's one of them
    day = CYCLE[i % 3]; i += 1
    if back > 20 and random.random() < 0.07: continue
    entry = [stamp(today - datetime.timedelta(days=back)), day]
    for k, row in enumerate(DAYS[day]):
        if k == 0:
            top = row[2] - (row[2] - row[1]) * back / SPAN
            entry.append(f"{row[0]} (warm-up)-{int(top * .5 / 5) * 5}-8/{int(top * .75 / 5) * 5}-4/")
        entry.append(sets(row, back))
    entries.append(entry + [""])
# The last two Push days reached every rep, so today's plan puts 5 lb on the bar.
for n, entry in enumerate([e for e in entries if e[1] == "Push"][:2]):
    at = next(k for k, line in enumerate(entry) if line.startswith("Bench Press-"))
    entry[at] = "Bench Press-" + "200-6/" * 4
for entry in reversed(entries): lines += entry
if mode:
    lines += [stamp(today), "Push", "Bench Press (warm-up)-105-8/155-4/"]
    if mode == "--mid": lines += ["Bench Press-205-5/"]
    else:
        lines += ["Bench Press-205-5/205-5/205-5/205-6/"]
        lines += ["Incline Dumbbell Press-70s-10/70s-9/70s-9/", "Overhead Press-120-7/120-6/120-6/",
                  "Lateral Raises-25s-14/25s-13/25s-13/", "Tricep Pushdowns-62.5-13/62.5-12/62.5-12/"]
    lines += [""]

docs, support = os.path.join(root, "Documents"), os.path.join(root, "Library/Application Support/Dossier")
os.makedirs(docs, exist_ok=True); os.makedirs(support, exist_ok=True)
open(os.path.join(docs, "Dossier log.txt"), "w", encoding="utf-8").write("\n".join(lines) + "\n")
# Swift's JSONEncoder writes a date as seconds since 2001.
by = time.time() - 978307200 + 150 * 86400
json.dump({"goals": {"bench press": {"weight": 215, "reps": 5, "date": by, "mode": "actual"}}, "celebrated": {}},
          open(os.path.join(support, "goals.json"), "w"))
json.dump({"onboarded": True, "setupDone": True, "tutorialSeen": True, "beginnerTipsSeen": True, "seenDayHint": True,
           "restSeconds": 150}, open(os.path.join(support, "prefs.json"), "w"))
ranges = {"bench press": (4, 6), "overhead press": (5, 7), "lateral raises": (12, 15), "tricep pushdowns": (10, 13),
          "incline dumbbell press": (8, 10)}
json.dump({"aliases": [], "exercises": {k: {"repLow": a, "repHigh": b} for k, (a, b) in ranges.items()}},
          open(os.path.join(support, "settings.json"), "w"))
print(f"QA log: {len(lines)} lines, {len(entries)} workouts, today {stamp(today)} {mode}")
