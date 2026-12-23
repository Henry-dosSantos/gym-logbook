"""A made-up log of 480 Pull days over four years whose first exercise is an assisted one: python3 make-log.py OUT"""
import datetime, sys
now = datetime.datetime.now()
end = now.date() - datetime.timedelta(days=2 if now.hour < 4 else 1)
n, lines = 480, []
for i in range(n):
    d = end - datetime.timedelta(days=3 * (n - 1 - i))
    left = n - 1 - i
    help_ = 45 + 5 * min(24, (left // 2 + 3) // 4)
    reps = 10 if left < 2 else 7 + i % 3
    row = 40 + 5 * (i // 60)
    lines += [f"{d.month}/{d.day}/{d.year % 100}", "Pull",
              f"Assisted Pull Ups-{help_}-{reps}/{help_}-{reps}/{help_ + 10}-{reps}/",
              f"Single Arm Incline Dumbbell Rear Delt Rows-{row}s-{8 + i % 3}/{row}s-8/{row}s-8/",
              f"Underhand Rows-{100 + 5 * (i // 40)}-8/{100 + 5 * (i // 40)}-8/", "Hammer Curls-35-10/35-10/", ""]
open(sys.argv[1], "w").write("\n".join(lines) + "\n")
