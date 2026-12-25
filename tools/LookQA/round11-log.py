"""Temporary: the last workouts of the made-up log cut short, for lists that must fill up again. The second exercise is
left out of the last two of each split (it leaves the list), the last of each has only its first two exercises (the rest
stays), and the last workout of all was at home."""
import re, sys
path = sys.argv[1]
blocks = open(path).read().rstrip("\n").split("\n\n")
seen, last = {}, True
for i in range(len(blocks) - 1, -1, -1):
    lines = blocks[i].split("\n")
    day = re.sub(r" \(.*", "", lines[1]) if len(lines) > 1 else ""
    if day not in ("Push", "Pull", "Upper Body Pull", "Legs") or "(" in lines[1]:
        continue
    k = seen[day] = seen.get(day, 0) + 1
    if k > 2:
        continue
    def name(l): return re.split(r"-(?=[\dm])| \(", l)[0]
    names = []
    for l in lines[2:]:
        if re.search(r"-.*/", l) and name(l) not in names: names.append(name(l))
    drop = set(names[1:2]) | (set(names[3:]) if k == 1 else set())
    lines = lines[:2] + [l for l in lines[2:] if name(l) not in drop and "uperset" not in l]
    # A dumbbell exercise, for the Each switch.
    if day == "Legs":
        lines += ["DB Lunges-50s-10/50s-10/45s-9/"]
    if last:
        lines[1] += " (home)"
        last = False
    blocks[i] = "\n".join(lines)
    print("QA LOG", lines[:2], names, "dropped", drop)
open(path, "w").write("\n\n".join(blocks) + "\n")
