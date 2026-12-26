#!/usr/bin/env python3
"""Writes a made-up workout log the size of a real one (about 4,000 lines over four and a half years) for the launch
tour. Synthetic on purpose: this repository is public, so no real person's log goes in it. It still has what a real
log has: three splits, warm-ups, dumbbell pairs ("80s"), Max, failure sets, notes, supersets, a second place, cardio and
studio classes. It ends yesterday, so today is open and Home offers today's workout. Before 4 AM it ends the day before
that: until then the app takes last night's workout as still going (Suggest.swift), and Home would show it in progress.

    python3 make-log.py OUT [YEARS]
"""
import datetime, json, random, sys

out = sys.argv[1]
random.seed(7)  # same log every run
now = datetime.datetime.now()
end = now.date() - datetime.timedelta(days=2 if now.hour < 4 else 1)
start = datetime.date(end.year - (int(sys.argv[2]) if len(sys.argv) > 2 else 4), 7, 11)

SPLITS = {
    "Push": [("Bench", 135, 5, 4, "bar"), ("Incline DB", 60, 8, 3, "db"), ("Overhead Press", 95, 6, 3, "bar"),
             ("DB Lat Raises", 20, 12, 3, "db"), ("Tricep Pushdowns", 50, 12, 3, "cable")],
    "Pull": [("Weighted Chin Ups", 180, 5, 3, "bw"), ("Underhand Rows", 155, 8, 3, "bar"),
             ("Hammer Curls", 35, 10, 3, "db"), ("Single Arm Cable Rows", 60, 12, 2, "cable"), ("Face Pulls", 40, 15, 2, "cable")],
    "Legs": [("Squats", 185, 5, 3, "bar"), ("RDLs", 185, 8, 3, "bar"), ("Leg press", 270, 10, 3, "machine"),
             ("Leg curls", 90, 12, 3, "machine"), ("Seated Calf Raises", 135, 12, 3, "machine"), ("Weighted Sit Ups", 25, 10, 3, "plate")],
}
NOTES = ["Felt strong.", "Short on time, cut the last exercise.", "Gym was packed, waited for the rack.",
         "Left shoulder a little tight.", "Slept badly, kept it light.", "New gym shoes.", "Spotter on the last set."]
order = ["Push", "Pull", "Legs"]

def weight_text(w, kind):
    if kind == "db":
        return f"{w}s"
    return str(w)

# Classes draw from their own generator, so the rest of the log stays the same as before they had types.
classes = random.Random(11)
CLASS_TYPES = [("I 50 · Intro", 50), ("S 50 · Full body", 50), ("F 50 · Core + obliques + upper", 50),
               ("F 50 · Core + obliques + lower", 50), ("F 50 · Core + lower + upper", 50), ("P 30 · Core + lower", 30),
               ("P 30 · Core + upper", 30), ("A 65 · Full body", 65)]

lines, d, i = [], start, 0
while d <= end:
    weeks = (d - start).days / 7.0
    roll = random.random()
    if d.weekday() == 6 and roll < 0.35:  # some Sundays: a class or cardio on its own
        lines.append(f"{d.month}/{d.day}/{d.year % 100}")
        if roll < 0.15:
            lines.append("Solid Core")
            kind, length = classes.choice(CLASS_TYPES)
            hour = classes.choice([7, 9, 12, 17, 18])
            lines.append("{cardio}" + json.dumps({"activity": "solidCore", "classType": kind, "place": "indoor",
                                                  "minutes": length + classes.choice([-2, 0, 0, 1]),
                                                  "startTime": f"{hour:02d}:{classes.choice([0, 15, 30]):02d}"},
                                                 sort_keys=True, separators=(",", ":"), ensure_ascii=False))
        else:
            lines.append("Cardio")
            lines.append("{cardio}" + json.dumps({"activity": "walk", "incline": 6, "minutes": 25, "place": "indoor",
                                                  "speed": 3.4, "speedUnit": "mph"}, sort_keys=True, separators=(",", ":")))
        lines.append("")
    elif d.weekday() in (0, 1, 3, 4, 5) and roll < 0.86:
        name = order[i % 3]; i += 1
        lines.append(f"{d.month}/{d.day}/{d.year % 100}")
        lines.append(name + (" (home)" if roll < 0.05 else ""))
        for k, (ex, base, reps, sets, kind) in enumerate(SPLITS[name]):
            if random.random() < 0.12:
                continue
            w = int(base * (1 + 0.012 * weeks ** 0.8) / 5) * 5
            if k == 0 and kind == "bar" and random.random() < 0.6:
                lines.append(f"{ex} (warm-up)-{int(w * 0.5 / 5) * 5}-8/{int(w * 0.75 / 5) * 5}-4/")
            # The last two exercises as a superset, as a real log writes it: often, and always in the last month
            # (today's workout starts with them paired).
            if k == len(SPLITS[name]) - 2 and (random.random() < 0.25 or (end - d).days < 30):
                lines.append("Superset:")
            parts = []
            for s in range(sets):
                r = max(1, reps + random.choice((-1, 0, 0, 1)) - s // 2)
                if kind == "cable" and random.random() < 0.15:
                    parts.append(f"max-{r}")
                elif s == sets - 1 and random.random() < 0.05:
                    parts.append(f"{weight_text(w - 10, kind)}-failure")
                else:
                    parts.append(f"{weight_text(w - 5 * (s // 2), kind)}-{r}")
            lines.append(ex + "-" + "/".join(parts) + "/")
        if random.random() < 0.18:
            lines.append("Note: " + random.choice(NOTES))
        lines.append("")
    d += datetime.timedelta(days=1)

open(out, "w", encoding="utf-8").write("\n".join(lines) + "\n")
print(f"QA seed log: {len(lines)} lines, {sum(1 for l in lines if '/' in l and l[:1].isdigit())} workouts, {start} to {end}")
