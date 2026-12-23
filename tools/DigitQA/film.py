"""Frames of every key press in a digits film (TOUR_ONLY=final TOUR_PART=digits), cropped to the box typed in, and how
many pixels changed just outside that box: film.py TOUR.mp4 REC-START TEST.log OUTDIR LABEL"""
import re, sys, os
import av, numpy as np
from PIL import Image

film, start, log, out, label = sys.argv[1:6]
start = float(open(start).read())
os.makedirs(out, exist_ok=True)
boxes, keys = {}, []
for line in open(log, errors="replace"):
    if m := re.search(r"QA BOX (\S+) ([-\d. ]+)", line):
        boxes[m[1]] = [float(v) for v in m[2].split()]
    if m := re.search(r"QA MARK drag_(\S+?)_(key\S+|fast\S*) ([\d.]+)", line):
        if m[1] in boxes: keys.append((m[1], m[2], float(m[3]) - start))
print("QA", label, len(keys), "keys,", list(boxes))

def crop(img, name, pad):
    x, y, w, h, W, H = boxes[name]
    s = img.shape[1] / W
    return img[max(0, int((y - pad) * s)):int((y + h + pad) * s)], s

def flush(name, key, frames):
    # From the first frame that changed much more than a blinking cursor does.
    first = next((i for i in range(1, len(frames))
                  if (np.abs(frames[i].astype(np.int16) - frames[i-1]).max(2) > 40).sum() > 500), None)
    if first is None:
        print(f"QA {label} {name} {key}: no change seen"); return
    used = frames[first-1:first+14]
    x, y, w, h, W, H = boxes[name]
    s = used[0].shape[1] / W
    tile = 6 if h > 40 else 11
    top, bottom = int((60 - tile - 9) * s), int((60 - tile - 1.5) * s)
    low, lower = int((60 + h + tile + 1.5) * s), int((60 + h + tile + 9) * s)
    outside = 0
    for a, b in zip(used, used[1:]):
        d = np.abs(a.astype(np.int16) - b).max(2) > 24
        outside = max(outside, int(d[top:bottom].sum() + d[low:lower].sum()))
    print(f"QA {label} {name} {key}: {len(used)} frames, most pixels changed just above or below the box {outside}")
    hh, ww = used[0].shape[:2]
    small = [Image.fromarray(f).resize((330, hh * 330 // ww)) for f in used]
    sheet = Image.new("RGB", (330 * 5 + 16, (small[0].height + 4) * 3), (255, 0, 120))
    for i, f in enumerate(small): sheet.paste(f, ((i % 5) * 334, (i // 5) * (f.height + 4)))
    sheet.save(f"{out}/{label}-{name}-{key}.jpg", quality=60)

i, kept, waiting = 0, [], list(keys)
seen = {}
order = sorted(range(len(keys)), key=lambda k: keys[k][2])
live = {k: [] for k in order}
done = set()
c = av.open(film)
for frame in c.decode(video=0):
    t = float(frame.pts * frame.time_base)
    img = None
    for k in order:
        if k in done: continue
        name, key, at = keys[k]
        if t < at - 0.6: break
        if t > at + 1.0:
            flush(name, f"{k:02d}-{key}", live.pop(k)) ; done.add(k); continue
        if img is None: img = frame.to_ndarray(format="rgb24")
        live[k].append(crop(img, name, 60)[0].copy())
for k in order:
    if k not in done and live.get(k): flush(keys[k][0], f"{k:02d}-{keys[k][1]}", live[k])
