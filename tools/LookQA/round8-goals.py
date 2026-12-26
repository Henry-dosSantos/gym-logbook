"""Temporary: three goals for the made-up log (dates in seconds since 2001, as the app writes them)."""
import json, sys, time
at = lambda days: time.time() - 978307200 + days * 86400
goals = {"bench": {"weight": 365, "reps": 3, "date": at(64), "mode": "actual"},
         "incline db": {"weight": 85, "reps": 6, "date": at(120), "mode": "estimated"},
         "single arm incline dumbbell rear delt rows": {"weight": 500, "reps": 3, "date": at(30), "mode": "actual"},
         "weighted chin ups": {"weight": 500, "reps": 3, "date": at(30), "mode": "actual"},
         "squats": {"weight": 185, "reps": 3, "date": at(10), "mode": "actual", "reachedOn": at(-40)}}
json.dump({"goals": goals, "celebrated": {"squats": True}}, open(sys.argv[1], "w"))
