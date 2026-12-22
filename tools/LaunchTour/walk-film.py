#!/usr/bin/env python3
"""TEMPORARY, never merged: the changed frames of each step of the guided walkthrough as contact sheets in the job log.

    walk-film.py VIDEO REC_START WALK_LOG REGEX
"""
import base64, io, re, sys
import av
import numpy as np
from PIL import Image, ImageDraw

video, start, log, want = sys.argv[1], float(sys.argv[2]), sys.argv[3], sys.argv[4]
marks = [(m.group(1), float(m.group(2)) - start) for l in open(log, errors="replace")
         if (m := re.search(r"QA MARK (\S+) ([0-9.]+)", l))]
windows = [(n, t - 0.6, min(t + 22.0, marks[i + 1][1] - 0.2 if i + 1 < len(marks) else t + 22.0), t)
           for i, (n, t) in enumerate(marks) if re.search(want, n)]
kept = {i: [] for i in range(len(windows))}
last = {}
c = av.open(video)
st = c.streams.video[0]
st.thread_type = "AUTO"
W = 188
wi = 0
for fr in c.decode(st):
    if fr.time is None:
        continue
    while wi < len(windows) and fr.time > windows[wi][2]:
        wi += 1
    if wi >= len(windows):
        break
    if fr.time < windows[wi][1]:
        continue
    H = round(W * fr.height / fr.width)
    img = fr.to_ndarray(format="rgb24", width=W, height=H)
    small = img[::2, ::2].astype(np.int16)
    prev = last.get(wi)
    d = 99.0 if prev is None else float(np.abs(small - prev).mean())
    if d > 0.12:
        kept[wi].append((fr.time - windows[wi][3], d, img))
        last[wi] = small
for i, (name, a, b, t) in enumerate(windows):
    frames = kept[i]
    if not frames:
        print(f"QA FILM {name}: no frames"); continue
    print(f"QA FILM {name}: " + " ".join(f"{int(x[0] * 1000)}:{x[1]:.1f}" for x in frames[1:])[:1500])
    most, cols = 60, 12
    if len(frames) > most:
        # The pulsing dot changes a little all the time. The frames that change more are the ones to see.
        big = [f for f in frames if f[1] > 0.6]
        frames = big if len(big) >= 12 else frames
    if len(frames) > most:
        frames = [frames[round(k * (len(frames) - 1) / (most - 1))] for k in range(most)]
    h, w = frames[0][2].shape[:2]
    sheet = Image.new("RGB", (cols * (w + 4), -(-len(frames) // cols) * (h + 14)), (255, 0, 255))
    draw = ImageDraw.Draw(sheet)
    for k, (at, d, img) in enumerate(frames):
        x, y = k % cols * (w + 4), k // cols * (h + 14)
        draw.rectangle((x, y, x + w, y + 13), fill=(255, 255, 255))
        draw.text((x + 2, y + 1), f"{int(at * 1000):+d}  ({d:.1f})", fill=(0, 0, 0))
        sheet.paste(Image.fromarray(img), (x, y + 13))
    out = io.BytesIO()
    sheet.save(out, "JPEG", quality=50)
    print(f"QA IMG film-{i:02d}-{name}.jpg BEGIN")
    print(base64.b64encode(out.getvalue()).decode())
    print(f"QA IMG film-{i:02d}-{name}.jpg END")
