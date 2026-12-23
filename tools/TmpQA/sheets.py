# film, first frame's clock, test log, out dir, prefix: one sheet of frames per mark
import sys, re, av
from PIL import Image, ImageDraw
film, start, log, out, pre = sys.argv[1:6]
start = float(start)
marks = [(float(a) - start, b) for a, b in re.findall(r"QA MARK ([\d.]+) (\S+)", open(log, errors="ignore").read())]
sheets = {i: [] for i in range(len(marks))}
c = av.open(film); s = c.streams.video[0]; s.thread_type = "AUTO"
for f in c.decode(s):
    t = float(f.pts * s.time_base); im = None
    for i, (m, n) in enumerate(marks):
        end = min(1.9, (marks[i + 1][0] - m) if i + 1 < len(marks) else 9)
        if m - 0.05 <= t < m + end:
            if im is None:
                im = f.to_image(); im = im.crop((0, 0, im.width, int(im.height * 0.62))); im = im.resize((210, int(210 * im.height / im.width)))
            sheets[i].append((t - m, im))
for i, fr in sheets.items():
    if not fr: print("QA no frames", marks[i][1]); continue
    print("QA FRAMES", marks[i][1], len(fr), " ".join(f"{t*1000:.0f}" for t, _ in fr))
    if len(fr) > 40: fr = [fr[round(k * (len(fr) - 1) / 39)] for k in range(40)]
    w, h = fr[0][1].size; cols = 8; rows = -(-len(fr) // cols)
    sh = Image.new("RGB", (cols * (w + 4), rows * (h + 16)), (200, 40, 40)); d = ImageDraw.Draw(sh)
    for k, (t, im) in enumerate(fr):
        x, y = k % cols * (w + 4), k // cols * (h + 16); sh.paste(im, (x, y + 14)); d.text((x + 2, y + 1), f"{t*1000:.0f}", fill="white")
    sh.save(f"{out}/film-{pre}-{i:02d}-{marks[i][1]}.jpg", quality=55)
