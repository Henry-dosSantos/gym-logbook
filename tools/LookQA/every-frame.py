"""Every movement in a film of a test, as a row of frames: python strips.py VIDEO OUT-PREFIX"""
import sys
import av
import numpy as np
from PIL import Image, ImageDraw

WIDTH, PER_ROW = 150, 16
bursts, burst, last, still = [], [], None, None
with av.open(sys.argv[1]) as video:
    stream = video.streams.video[0]
    stream.thread_type = "AUTO"
    for frame in video.decode(stream):
        t = float(frame.pts * frame.time_base)
        small = frame.to_image(width=WIDTH, height=round(WIDTH * frame.height / frame.width))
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
bursts = [b for b in bursts if len(b) > 2]
print("QA FILM", sys.argv[2].split("/")[-1], len(bursts), "movements")
for n, b in enumerate(bursts):
    b = b[:64]
    h = b[0][1].height + 14
    sheet = Image.new("RGB", (PER_ROW * (WIDTH + 3), h * -(-len(b) // PER_ROW)), (90, 90, 90))
    draw = ImageDraw.Draw(sheet)
    for i, (t, image) in enumerate(b):
        x, y = i % PER_ROW * (WIDTH + 3), i // PER_ROW * h
        sheet.paste(image, (x, y + 12))
        draw.text((x + 2, y), f"{t:.2f}", fill=(255, 255, 0))
    sheet.save(f"{sys.argv[2]}-{n:02d}.jpg", quality=55)
