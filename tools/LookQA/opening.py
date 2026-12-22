"""Frames of a cold launch from a simulator recording: prints when each frame came and how bright it is, and saves the
frames of the opening side by side. python opening.py VIDEO OUT.jpg"""
import sys
import av
import numpy as np
from PIL import Image

frames = []
with av.open(sys.argv[1]) as video:
    for frame in video.decode(video=0):
        small = frame.to_image().resize((150, round(150 * frame.height / frame.width)))
        frames.append((float(frame.pts * frame.time_base), small, np.asarray(small.convert("L"), dtype=float)))
print("QA OPEN", sys.argv[1].split("/")[-1], len(frames), "frames", f"{frames[-1][0]:.2f}s")
# The recorder keeps changed frames only. Every change, with its share of changed pixels.
kept, last = [], None
for t, image, gray in frames:
    moved = 1.0 if last is None else float((np.abs(gray - last) > 6).mean())
    last = gray
    centre = gray[int(gray.shape[0] * .3):int(gray.shape[0] * .7)].mean()
    if moved > 0.0005:
        kept.append((t, image))
        print(f"QA OPEN  {t:7.3f}  mean {gray.mean():6.1f}  centre {centre:6.1f}  changed {moved * 100:5.1f}%")
kept = kept[:72]
if kept:
    w, h = kept[0][1].size
    sheet = Image.new("RGB", (w * 12, (h + 4) * -(-len(kept) // 12)), (120, 0, 0))
    for i, (_, image) in enumerate(kept):
        sheet.paste(image, (i % 12 * w, i // 12 * (h + 4)))
    sheet.save(sys.argv[2], quality=70)
