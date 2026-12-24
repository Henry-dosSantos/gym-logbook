"""Temporary: python tempclip.py VIDEO OFFSET LOG OUT FROM TO: frames of the film between two marks, as one sheet."""
import re, sys, av
from PIL import Image, ImageDraw
video, start, log, out, a, b = sys.argv[1:]
marks = {m[0]: float(m[1]) - float(open(start).read()) for m in re.findall(r"QA MARK (\S+) ([0-9.]+)", open(log).read())}
lo, hi = marks[a], marks[b]
frames, last = [], None
with av.open(video) as v:
    for f in v.decode(video=0):
        t = float(f.pts * f.time_base)
        if t < lo - 0.2 or t > hi + 1.2: continue
        im = f.to_image(width=150, height=round(150 * f.height / f.width))
        g = im.convert("L").tobytes()
        if last is None or sum(abs(x - y) > 8 for x, y in zip(g[::7], last[::7])) > len(g) / 7 * 0.004: frames.append((t, im)); last = g
step = max(1, -(-len(frames) // 60)); frames = frames[::step]
h = frames[0][1].height + 14
sheet = Image.new("RGB", (12 * 153, h * -(-len(frames) // 12)), (90, 90, 90)); d = ImageDraw.Draw(sheet)
for i, (t, im) in enumerate(frames):
    x, y = i % 12 * 153, i // 12 * h
    sheet.paste(im, (x, y + 12)); d.text((x + 2, y), f"{t:.2f}", fill=(255, 255, 0))
sheet.save(out, quality=65)
