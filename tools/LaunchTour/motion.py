#!/usr/bin/env python3
"""Motion check for the launch tour: does anything move after an open has landed?

    motion.py VIDEO RECORD_START_EPOCH TEST_LOG [--strips DIR]

VIDEO is the simulator's screen recording of the whole tour, RECORD_START_EPOCH the Unix time its first frame was
taken, TEST_LOG the xcodebuild output with the tour's `QA MARK <name> <unix time>` lines (one per open) and its
`QA SCREEN <w>x<h>` line (the screen in points).

For each open, frames from just before the tap to just before the next step are compared in pairs. A pair that
moves is matched against itself shifted up/down (row profiles) and left/right (column profiles): a clear best shift is
a slide of that many points. The open has landed at its first stillness of 120 ms or more. Then:

- FAIL "after landing": any slide of 2 pt or more after it landed (the card or page dropping into place late).
- FAIL "backward": while opening, slides against the open's own direction adding to 3 pt or more (a jolt back; the
  cards' spring, bounce 0.08, overshoots well under 1 pt).

- FAIL "vanished" (closes, names starting `close`, and tab swipes, `swipe_tab`): the screen changed in one or two
  frames inside 100 ms, so the card or page disappeared or jumped instead of sliding.
- Steps named `drag...` follow a finger that may go both ways, so the backward rule is skipped for them.

Changes that are not slides (a number rolling, a fade, a cursor) are listed but never fail.
Needs numpy and av (PyAV).
"""
import base64, re, sys, os, struct, zlib
import numpy as np
import av

STILL = 0.12      # s of no movement that counts as landed
MOVE = 0.35       # mean grey-level change (0-255) for a pair to count as moving
LATE_PT = 2       # a slide this big after landing fails
BACK_PT = 3       # this much backward while opening fails
LEAD = 0.25       # s before the mark that the window starts (touch and clock alignment slack)

video, rec_start, test_log = sys.argv[1], float(sys.argv[2]), sys.argv[3]
strips_dir = sys.argv[sys.argv.index("--strips") + 1] if "--strips" in sys.argv else None
sync = []
if "--sync" in sys.argv:
    sync = [float(x) for x in sys.argv[sys.argv.index("--sync") + 1].split(",") if x.strip()]
ticks = []
if "--ticks" in sys.argv:
    try:
        ticks = [float(x) for x in open(sys.argv[sys.argv.index("--ticks") + 1]) if x.strip()]
    except OSError:
        pass
BAR = 22          # pt at the top: the status bar, where the clock ticks; left out of the motion check


def clock_offset():
    """Unix time of the video's time 0, from the Light/Dark flips the CI script made at known times: the first
    two frames whose average brightness jumps. Falls back to the recorder's reported start."""
    if len(sync) < 2:
        return rec_start, "recorder start"
    c = av.open(video)
    st = c.streams.video[0]
    jumps, prev = [], None
    for fr in c.decode(st):
        if fr.time is None:
            continue
        if fr.time > sync[-1] - rec_start + 15:
            break
        level = float(fr.to_ndarray(format="gray", width=64, height=112).mean())
        if prev is not None and abs(level - prev[1]) > 25 and (not jumps or fr.time - jumps[-1] > 1.0):
            jumps.append(fr.time)
        prev = (fr.time, level)
    c.close()
    if len(jumps) < 2:
        return rec_start, f"recorder start (found {len(jumps)} of 2 flips)"
    offsets = [sync[0] - jumps[0], sync[1] - jumps[1]]
    return sum(offsets) / 2, f"Light/Dark flips (offsets {offsets[0]:.3f}, {offsets[1]:.3f}; recorder said {rec_start:.3f})"


rec_start, how = clock_offset()
print(f"QA MOTION clock from {how}")

marks, screen = [], None
for line in open(test_log, errors="replace"):
    m = re.search(r"QA MARK (\S+) ([0-9.]+)", line)
    if m:
        marks.append((m.group(1), float(m.group(2))))
    m = re.search(r"QA SCREEN (\d+)x(\d+)", line)
    if m:
        screen = (int(m.group(1)), int(m.group(2)))
if not marks:
    print("QA MOTION no marks in the test log: the tour did not get far enough to check motion")
    sys.exit(1)

container = av.open(video)
stream = container.streams.video[0]
W, H = screen if screen else (stream.codec_context.width // 2, stream.codec_context.height // 2)
container.close()


def tick_offsets():
    """(unix time, offset) pairs from the status bar clock ticks: each tick is matched to the frame nearest its
    expected place in which the clock (and little else) changed. The offset between ticks is interpolated."""
    anchors = [(sync[0] if sync else rec_start, rec_start)]
    if not ticks:
        return anchors
    c = av.open(video)
    changes, prev = [], None
    for fr in c.decode(c.streams.video[0]):
        if fr.time is None:
            continue
        img = fr.to_ndarray(format="gray", width=W // 2, height=H // 2)
        clock = img[: BAR // 2 - 2, W // 2 * 3 // 10: W // 2 * 7 // 10].astype(np.int16)
        rest = img[BAR // 2:: 4, :: 4].astype(np.int16)
        if prev is not None:
            dc = float(np.abs(clock - prev[0]).mean())
            dr = float(np.abs(rest - prev[1]).mean())
            if dc > 4 and dc > 4 * dr:
                changes.append(fr.time)
        prev = (clock, rest)
    c.close()
    off = rec_start
    for t in ticks:
        expect = t - off
        near = [v for v in changes if abs(v - expect) < 3.0]
        if near:
            v = min(near, key=lambda v: abs(v - expect))
            off = t - v
            anchors.append((t, off))
    print("QA MOTION tick offsets: " + " ".join(f"{a[1] - anchors[0][1]:+.2f}" for a in anchors[1:]))
    print(f"QA MOTION clock ticks: {len(anchors) - 1} of {len(ticks)} found; offset drift "
          f"{max(a[1] for a in anchors) - min(a[1] for a in anchors):.2f} s over the tour")
    return anchors


anchors = tick_offsets()


def offset_at(t):
    before = [a for a in anchors if a[0] <= t]
    after = [a for a in anchors if a[0] > t]
    if not before:
        return anchors[0][1]
    if not after:
        return before[-1][1]
    (t0, o0), (t1, o1) = before[-1], after[0]
    return o0 + (o1 - o0) * (t - t0) / (t1 - t0)


windows = []
for i, (name, t) in enumerate(marks):
    end = marks[i + 1][1] - 0.05 if i + 1 < len(marks) else t + 2.0
    windows.append([name, t - LEAD, min(end, t + 3.0), t, [], offset_at(t)])

container = av.open(video)
stream = container.streams.video[0]
wi = 0
for frame in container.decode(stream):
    if frame.time is None:
        continue
    while wi < len(windows) and frame.time + windows[wi][5] > windows[wi][2]:
        wi += 1
    if wi >= len(windows):
        break
    # A frame can belong to the window it falls in, and the frame just before a window is its starting picture.
    for w in windows[wi:wi + 2]:
        t = frame.time + w[5]
        if w[1] - 0.2 <= t <= w[2]:
            w[4].append((t, frame.to_ndarray(format="gray", width=W, height=H)[BAR:]))
container.close()


def png(gray):
    """A greyscale PNG of a uint8 array."""
    h, w = gray.shape
    raw = b"".join(b"\x00" + gray[r].tobytes() for r in range(h))
    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data) & 0xffffffff)
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 0, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(raw, 6)) + chunk(b"IEND", b""))


def profiles(img):
    f = img.astype(np.float32)
    rows = np.stack([s.mean(axis=1) for s in np.array_split(f, 4, axis=1)])   # 4 x H
    cols = np.stack([s.mean(axis=0) for s in np.array_split(f, 4, axis=0)])   # 4 x W
    return rows, cols


def best_shift(a, b, limit):
    """How far b's content sits from a's along the profile axis: b[y] ~ a[y - s], judged only where the profile
    changed (the still parts around a moving card would otherwise always vote for no shift).
    Returns (s, err(s), err(0)), or None when too little changed to say."""
    n = a.shape[1]
    changed = np.nonzero(np.abs(b - a).max(axis=0) > 1.0)[0]
    if changed.size < 6:
        return None
    errs = {}
    for s in range(-limit, limit + 1):
        y = changed[(changed - s >= 0) & (changed - s < n)]
        if y.size < max(6, changed.size // 3):
            continue
        d = np.abs(b[:, y] - a[:, y - s]).ravel()
        k = max(1, int(d.size * 0.8))
        errs[s] = float(np.partition(d, k - 1)[:k].mean())
    if 0 not in errs:
        return None
    s = min(errs, key=lambda k: (errs[k], abs(k)))
    return s, errs[s], errs[0]


def slide(a, b):
    """(dx, dy) when the change from a to b is a clear slide, else None."""
    ra, ca = a
    rb, cb = b
    out = [0, 0]
    for axis, (pa, pb, limit) in ((1, (ra, rb, 220)), (0, (ca, cb, 160))):
        found = best_shift(pa, pb, limit)
        if found and found[0] != 0 and found[1] < 0.5 * found[2] and found[2] - found[1] > 0.8:
            out[axis] = found[0]
    return tuple(out) if out != [0, 0] else None


failures, report = [], []
for name, start, end, mark, frames, _ in windows:
    frames = [f for f in frames if f[0] >= start - 0.2]
    if len(frames) < 2:
        report.append(f"{name}: no frames recorded")
        continue
    prof = [profiles(img) for _, img in frames]
    steps = []  # (t, moving, slide)
    for i in range(1, len(frames)):
        t = frames[i][0]
        a, b = frames[i - 1][1], frames[i][1]
        change = float(np.abs(a[::2, ::2].astype(np.int16) - b[::2, ::2].astype(np.int16)).mean())
        moving = change >= MOVE
        steps.append((t, moving, slide(prof[i - 1], prof[i]) if moving else None, change))
    moving = [s for s in steps if s[1] and s[0] >= start]
    if not moving:
        report.append(f"{name}: nothing moved (did the tap open anything?)")
        continue
    # Bursts of movement, split at STILL seconds of nothing moving. The open is the burst that slides furthest
    # (or changes most when nothing slides): XCTest's tap lands anywhere from 0.1 to 1.5 s after the mark, and a
    # button's own press highlight comes first, so the first change is not always the open.
    bursts = [[moving[0]]]
    for st in moving[1:]:
        if st[0] - bursts[-1][-1][0] >= STILL:
            bursts.append([])
        bursts[-1].append(st)
    def travel(b):
        return sum(abs(x[2][0]) + abs(x[2][1]) for x in b if x[2])
    pick = max(range(len(bursts)), key=lambda k: (travel(bursts[k]), sum(x[3] for x in bursts[k])))
    opening = bursts[pick]
    landed = opening[-1][0]
    later = [st for b in bursts[pick + 1:] for st in b]
    sx = sum(st[2][0] for st in opening if st[2])
    sy = sum(st[2][1] for st in opening if st[2])
    axis = 1 if abs(sy) >= abs(sx) else 0
    main = sy if axis else sx
    back = sum(abs(st[2][axis]) for st in opening if st[2] and main and st[2][axis] * main < 0)
    late = [(st[0] - landed, st[2]) for st in later if st[2]]
    # The open carrying on the same way after a pause is a dropped-frames hitch (the CI Mac is slower than a
    # phone): reported, not failed. Movement the other way, or on the other axis, is a jump after landing.
    hitch = [d for dt, d in late if dt < 0.4 and main and d[axis] * main > 0 and d[1 - axis] == 0]
    if hitch and len(hitch) == len(late):
        report_hitch = sum(abs(d[axis]) for d in hitch)
        late = []
    else:
        report_hitch = 0
    drift = max(abs(sum(d[0] for _, d in late)), abs(sum(d[1] for _, d in late)),
                max([max(abs(d[0]), abs(d[1])) for _, d in late] or [0]))
    if drift < LATE_PT:
        late = []
    other = [st for st in later if not st[2]]
    word = {0: ("right", "left"), 1: ("down", "up")}
    desc = (f"opened {abs(main)} pt {word[axis][0] if main > 0 else word[axis][1]} in "
            f"{landed - opening[0][0] + 1 / 60:.2f} s, {int((opening[0][0] - mark) * 1000)} ms after the mark")
    bad = []
    big = [st for st in opening if st[3] >= 2.0]
    if name.startswith(("close", "swipe_tab")) and big:
        span = big[-1][0] - big[0][0] + 1 / 60
        if len(big) <= 2 and span < 0.1:
            bad.append(f"vanished: the screen changed in {len(big)} frame(s) ({int(span * 1000)} ms) with no slide")
    if back >= BACK_PT and not name.startswith("drag"):
        bad.append(f"jolted {back} pt backward while opening")
    if late:
        moves = ", ".join(f"{('%+d pt down' % d[1]) if d[1] else ('%+d pt right' % d[0])} at +{int(dt * 1000)} ms"
                          for dt, d in late[:6])
        total_y = sum(d[1] for _, d in late)
        total_x = sum(d[0] for _, d in late)
        bad.append(f"moved after landing: {moves} (total {total_x:+d} x, {total_y:+d} y pt)")
    line = f"{name}: {desc}"
    if report_hitch:
        line += f"; paused and went {report_hitch} pt further (dropped frames)"
    if other:
        line += f"; {len(other)} later non-slide changes (largest {max(o[3] for o in other):.1f})"
    if bad:
        failures.append(f"{name}: " + "; ".join(bad))
        line = "FAIL " + line + " | " + "; ".join(bad)
        # A strip of what moved, printed into the log as a PNG (the job log is what can be read from outside).
        film = [img for t, img in frames if opening[0][0] - 0.05 <= t <= landed + 0.8]
        if film:
            step = max(1, len(film) // 10)
            pick = film[::step][:10]
            strip = np.concatenate([p[::3, ::3] for p in pick], axis=1)
            print(f"QA STRIP {name} BEGIN")
            print(base64.b64encode(png(strip)).decode())
            print(f"QA STRIP {name} END")
        if strips_dir:
            os.makedirs(strips_dir, exist_ok=True)
            pick = [img for t, img in frames if landed - 0.1 <= t <= landed + 0.5][:10]
            if pick:
                strip = np.concatenate([p[::2, ::2] for p in pick], axis=1)
                with open(os.path.join(strips_dir, f"{name}.pgm"), "wb") as fh:
                    fh.write(b"P5\n%d %d\n255\n" % (strip.shape[1], strip.shape[0]))
                    fh.write(strip.tobytes())
    else:
        line = "ok   " + line
    report.append(line)

for line in report:
    print("QA MOTION " + line)
print(f"QA MOTION {len(windows)} opens, closes and gestures checked, {len(failures)} failed")
summary = os.environ.get("GITHUB_STEP_SUMMARY")
if summary:
    with open(summary, "a") as fh:
        fh.write(f"### Motion check: {len(failures)} of {len(windows)} opens, closes and gestures failed\n\n")
        for f in failures:
            fh.write(f"- {f}\n")
        fh.write("\n<details><summary>Every open</summary>\n\n```\n" + "\n".join(report) + "\n```\n</details>\n")
sys.exit(1 if failures else 0)
