"""Temporary: adds the three rough movements to LookQA and keeps every frame of each, large (used by roughqa.yml)."""
f = "tools/LookQA/LookQA.swift"
s = open(f).read().rstrip()
assert s.endswith("}")
open(f, "w").write(s[:-1] + open("tools/LookQA/rough.swift.txt").read())
f = "tools/LookQA/strips.py"
s = open(f).read()
s = s.replace("WIDTH, PER_ROW, ROWS = 116, 14, 10", """name = sys.argv[2]
BOX = (0.4, 0.03, 1, 0.42) if "Menus" in name else (0, 0, 1, 0.24) if "Fling" in name else (0, 0.1, 1, 0.95)
WIDTH, PER_ROW, ROWS = (190, 16, 6) if "Menus" in name else (300, 6, 14) if "Fling" in name else (170, 14, 6)""")
s = s.replace("small = frame.to_image(width=WIDTH, height=round(WIDTH * frame.height / frame.width))",
              "im = frame.to_image(); w, h0 = im.size; im = im.crop((int(BOX[0]*w), int(BOX[1]*h0), int(BOX[2]*w), int(BOX[3]*h0))); "
              "small = im.resize((WIDTH, round(WIDTH * im.height / im.width)))")
s = s.replace("bursts = [b for b in bursts if len(b) > 2]", """bursts = [b for b in bursts if len(b) > 2]
if "Fling" in name:  # every frame, in rows of six
    bursts = [b[i:i + PER_ROW] for b in bursts for i in range(0, min(len(b), 30), PER_ROW)]
for n, b in enumerate(bursts): print("QA GAPS", n, " ".join(f"{(y[0]-x[0])*1000:.0f}" for x, y in zip(b, b[1:])))""")
open(f, "w").write(s)
