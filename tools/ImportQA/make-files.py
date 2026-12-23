"""Made-up logs and a Strong-style CSV: python3 make-files.py OUTDIR. Prints the day the import adds to."""
import datetime, sys
out = sys.argv[1]
d = datetime.date.today() - datetime.timedelta(days=2)
long_name = "Single Arm Incline Dumbbell Rear Delt Row"
rows = ["Date,Workout Name,Exercise Name,Set Order,Weight,Reps,Distance,Seconds"]
def row(day, w, e, i, wt, r, dist, s): rows.append(f"{day} 18:00:00,{w},{e},{i},{wt},{r},{dist},{s}")
row(d, "Push", "Bench Press", 1, 185, 5, 0, 0)
row(d, "Push", "Bench Press", 2, 185, 5, 0, 0)
row(d, "Core and carries", "Plank", 1, 0, 0, 0, 60)
row(d, "Core and carries", "Plank", 2, 25, 0, 0, 150)
row(d, "Core and carries", "Farmers Walk", 1, 70, 0, 40, 0)
row(d, "Core and carries", long_name, 1, 35, 0, 0, 45)
row(d, "Core and carries", "Running", 1, 0, 0, 3.1, 1500)
row(d - datetime.timedelta(days=30), "Pull", "Row", 1, 135, 8, 0, 0)
row(d - datetime.timedelta(days=30), "Pull", "Row", 2, 0, 0, 0, 0)
open(f"{out}/import.csv", "w").write("\n".join(rows) + "\n")
lines = []
names = ["Push", "Pull", "Legs"]
lifts = {"Push": "Bench Press-185-5/185-5/", "Pull": "Row-135-8/135-8/", "Legs": "Squat-225-5/225-5/"}
for i in range(300, -1, -1):
    day = d - datetime.timedelta(days=3 * i)
    w = names[(-i) % 3]
    lines += [f"{day.month}/{day.day}/{day.year % 100}", w, lifts[w], f"{long_name}-35s-10/35s-9/", ""]
open(f"{out}/log.txt", "w").write("\n".join(lines))
print(d.strftime("%B ") + str(d.day))
