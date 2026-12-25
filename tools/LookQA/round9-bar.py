"""Every movement in a film of a test, as a row of frames: python strips.py VIDEO OUT-PREFIX"""
import sys
import av
import numpy as np
from PIL import Image, ImageDraw

WIDTH, PER_ROW, ROWS = 300, 5, 40
bursts, burst, last, still = [], [], None, None
with av.open(sys.argv[1]) as video:
    stream = video.streams.video[0]
    stream.thread_type = "AUTO"
    for frame in video.decode(stream):
        t = float(frame.pts * frame.time_base)
        # The tab bar alone, close up.
        whole = frame.to_image()
        small = whole.crop((0, round(whole.height * 0.885), whole.width, round(whole.height * 0.975)))
        small = small.resize((WIDTH, round(WIDTH * small.height / small.width)))
        gray = np.asarray(small.convert("L"), dtype=np.int16)
        if last is not None and (np.abs(gray - last) > 8).mean() > 0.01:
            if burst and t - burst[-1][0] > 0.5:
                bursts.append(burst)
                burst = []
            if not burst and still:
                burst.append((t - 0.001, still[1]))
            burst.append((t, small))
        last, still = gray, (t, small)
if burst:
    bursts.append(burst)
bursts = [b for b in bursts if 6 < len(b) < 90][:44]
bursts = [b[i:i + PER_ROW] for b in bursts for i in range(0, min(len(b), 40), PER_ROW)]
print("QA FILM", sys.argv[2].split("/")[-1], len(bursts), "movements")
for page in range(0, len(bursts), ROWS):
    rows = bursts[page:page + ROWS]
    h = rows[0][0][1].height + 14
    sheet = Image.new("RGB", (PER_ROW * (WIDTH + 3), h * len(rows)), (90, 90, 90))
    draw = ImageDraw.Draw(sheet)
    for y, b in enumerate(rows):
        pick = b[:PER_ROW]
        for x, (t, image) in enumerate(pick):
            sheet.paste(image, (x * (WIDTH + 3), y * h + 12))
            draw.text((x * (WIDTH + 3) + 2, y * h), f"{t:.2f}", fill=(255, 255, 0))
    sheet.save(f"{sys.argv[2]}-{page // ROWS:02d}.jpg", quality=60)
