"""The opening out of a simulator recording that holds several launches: python launch-films.py RAW.mp4 OUT (no ending) [SLOW].

Finds each launch by the black screen before the mark, keeps the one with the most frames while it moved, and writes
OUT.mp4 (60 frames a second at the times the frames were shown) and OUT.jpg (each new frame with its time)."""
import sys
from fractions import Fraction
import av
import numpy as np
from PIL import Image, ImageDraw

raw, out = sys.argv[1:3]
slow = float(sys.argv[3]) if len(sys.argv) > 3 else 1.0  # how many times slower the app played it
shown, last = [], None  # (time, frame number, share of it that changed, is the middle black)
with av.open(raw) as video:
    for number, frame in enumerate(video.decode(video=0)):
        gray = frame.reformat(width=180, height=round(180 * frame.height / frame.width), format="gray").to_ndarray().astype(int)
        moved = 1.0 if last is None else float((abs(gray - last) > 6).mean())
        last = gray
        rows, cols = gray.shape
        # Black all over, but for the status bar, the home bar and the strip beside a closed Duo's screen.
        dark = gray[int(rows * .12):int(rows * .93), 4:int(cols * .8)].max() < 24
        shown.append((float(frame.pts * frame.time_base), number, moved, dark))
print("QA FILM", raw.split("/")[-1], len(shown), "frames", f"{shown[-1][0]:.2f}s")

starts = [i for i in range(1, len(shown)) if shown[i - 1][3] and not shown[i][3]]
best = None
for i in starts:
    t0 = shown[i][0]
    run = [((s[0] - t0) / slow, *s[1:]) for s in shown if t0 - 0.12 <= s[0] <= t0 + 1.5 * slow]
    new = [s for s in run if s[2] > 0 and 0 <= s[0] <= 1.1]
    gaps = [b[0] - a[0] for a, b in zip(new, new[1:])]
    print(f"QA FILM  launch at {t0:.2f}: {len(new)} new frames, longest wait {max(gaps, default=0) * 1000:.0f} ms")
    if len(new) > 3 and (best is None or len(new) > len(best[2])):
        best = (t0, run, new)
if best is None:
    sys.exit("QA FILM no launch found")
t0, run, new = best
# At most one picture a screen refresh.
wanted, before = {}, None
for t, number, *_ in run:
    if before is None or t - before > 0.004 or slow == 1:
        wanted[number], before = t, t
pictures = []
with av.open(raw) as video:
    for number, frame in enumerate(video.decode(video=0)):
        if number in wanted:
            image = frame.to_image()
            pictures.append((wanted[number], image.resize((720, round(720 * image.height / image.width / 2) * 2), Image.LANCZOS)))

# The film: 60 frames a second, each picture held until the next one was shown.
w, h = pictures[0][1].size
with av.open(out + ".mp4", "w") as film:
    stream = film.add_stream("libx264", rate=60)
    stream.width, stream.height, stream.pix_fmt = w, h, "yuv420p"
    stream.options = {"crf": "18"}
    for n in range(int(1.6 * 60)):
        t = -0.12 + n / 60
        image = [p for p in pictures if p[0] <= t + 0.002][-1:] or pictures[:1]
        frame = av.VideoFrame.from_image(image[0][1])
        frame.pts, frame.time_base = n, Fraction(1, 60)
        film.mux(stream.encode(frame))
    film.mux(stream.encode())

times = {round(s[0], 4) for s in new}
kept = [p for p in pictures if round(p[0], 4) in times]
kept = kept[::max(1, -(-len(kept) // 72))]
cw, ch = 200, round(200 * h / w)
sheet = Image.new("RGB", ((cw + 4) * 12, (ch + 18) * -(-len(kept) // 12)), (120, 0, 0))
pen = ImageDraw.Draw(sheet)
for i, (t, image) in enumerate(kept):
    x, y = i % 12 * (cw + 4), i // 12 * (ch + 18)
    sheet.paste(image.resize((cw, ch), Image.LANCZOS), (x, y + 14))
    pen.text((x + 2, y + 1), f"{t * 1000:.0f} ms", fill=(255, 255, 255))
sheet.save(out + ".jpg", quality=70)
