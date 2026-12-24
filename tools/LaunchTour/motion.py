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
- FAIL "cut" (names starting `morph`: something appears, goes or moves in place): the whole change took one or two
  frames inside 100 ms.
- FAIL "went away and came back" (names starting `morph`): a card was taken down and opened again.
- FAIL "came back up" (names starting `close_drag`): a card dragged shut moved up again before it was gone.
- FAIL "dropped" (names starting `close`): a card fell in one frame, by the height of its number pad, before it slid away.
- FAIL "the card vanished" (names starting `close`): a card was taken down where it stood instead of sliding off.
- FAIL "dimmed again" (steps starting `close_drag`): the page behind that card went lighter, then darker again.
- FAIL "cut ... brightness": the page went dark (behind a card) or light in a single frame instead of fading. Judged
  where the page shows the same things before and after, so a card or a scroll passing over it doesn't count.
- FAIL "moved on after the drop had landed" (names starting `drop`): some cards glided on while others stood still.
- Steps named `drag...` follow a finger that may go both ways, so the backward rule is skipped for them.

Changes that are not slides (a number rolling, a fade, a cursor) are listed but never fail.
TOUR_FILM=<regex> also prints the frames of the steps whose names match, side by side with their times, to look at.
TOUR_FILM_BIG=<regex>: those of them printed at one pixel a point instead of half (small moves, like digits rolling).
Needs numpy, av (PyAV) and pillow.
"""
import base64, re, sys, os, struct, zlib
import numpy as np
import av

STILL = 0.12      # s of no movement that counts as landed
MOVE = 0.35       # mean grey-level change (0-255) for a pair to count as moving
LATE_PT = 2       # a slide this big after landing fails
BACK_PT = 3       # this much backward while opening fails
LEAD = 0.5        # s before the mark that the window starts (touch and clock alignment slack)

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
    # Each flip shows up on screen some time after the command that made it (the simulator's render lag varies by
    # up to a second on the CI Mac), so each offset is an underestimate by that lag: the larger one has the smaller
    # lag. The recorder's own start (logged once it said so) is an upper bound.
    best = min(max(offsets), rec_start)
    return best, f"Light/Dark flips (offsets {offsets[0]:.3f}, {offsets[1]:.3f}, used {best:.3f}; recorder said {rec_start:.3f})"


rec_start, how = clock_offset()
print(f"QA MOTION clock from {how}")

marks, screen, slow = [], None, set()
for line in open(test_log, errors="replace"):
    m = re.search(r"QA MARK (\S+) ([0-9.]+)", line)
    if m:
        marks.append((m.group(1), float(m.group(2))))
    m = re.search(r"QA no clock flip for mark (\d+)", line)
    if m:
        slow.add(int(m.group(1)))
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


def flip_offsets():
    """(unix time, offset) anchors from the status bar clock flips: the tour flips the clock before each marked
    step and logs the mark once the flip is done (it skips the wait, and says so, if the flip is slow). So the frame
    where the clock changed is just before the mark's logged time. Each flip is matched to the clock change nearest
    where it is expected; the offset between anchors is interpolated."""
    anchors = [(sync[0] if sync else rec_start, rec_start)]
    if not marks or not ticks:
        return anchors  # no flips recorded: the Light/Dark sync alone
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
    off, used, found = rec_start, set(), 0
    for i, (name, t) in enumerate(marks, 1):
        expect = t - off
        near = [v for v in changes if v not in used and abs(v - expect) < 3.0]
        if not near:
            continue
        v = min(near, key=lambda v: abs(v - expect))
        used.add(v)
        if i in slow:
            continue  # its flip came after the touch: not an anchor
        off = t - v
        anchors.append((t, off))
        found += 1
    print(f"QA MOTION clock flips: {found} of {len(marks)} marks anchored ({len(changes)} clock changes seen); "
          f"offset range {max(a[1] for a in anchors) - min(a[1] for a in anchors):.2f} s over the tour")
    return anchors


anchors = flip_offsets()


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
    # A swipe's touch can start seconds after its mark (XCTest waits for the app to be idle first).
    # A close is over well inside 2 s (the tour waits 1.4 s); after that it's the tour's next scroll or tap.
    span = 6.0 if name.startswith(("bounce_", "morph")) else 2.0 if name.startswith("close") else 3.0
    # The marks and the video can be off by up to about half a second. A morph's long window reaches the next step, so
    # it stops short of it: the tour's next swipe, seen early, read as the page moving after it had landed.
    if name.startswith("morph") and i + 1 < len(marks):
        end = max(t + 1.0, end - LEAD)
    windows.append([name, t - LEAD, min(end, t + span), t, [], offset_at(t)])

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


def best_shift(a, b, limit, hint=0):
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
    # Repeating content (a list of like rows, a keypad) matches nearly as well one row off. Among shifts that match
    # about as well as the best, take the one nearest the previous frame's slide: a card keeps its course, so a
    # near-tie is not read as a jump back by one row. A clearly better match still wins.
    if hint:
        near = [k for k in errs if errs[k] <= errs[s] * 1.15 + 0.05 and k != 0]
        if near:
            s = min(near, key=lambda k: (abs(k - hint), errs[k]))
    return s, errs[s], errs[0]


def slide(a, b, hint=(0, 0)):
    """(dx, dy) when the change from a to b is a clear slide, else None. `hint` is the previous pair's slide."""
    ra, ca = a
    rb, cb = b
    out = [0, 0]
    for axis, (pa, pb, limit) in ((1, (ra, rb, 220)), (0, (ca, cb, 160))):
        found = best_shift(pa, pb, limit, hint[axis])
        if found and found[0] != 0 and found[1] < 0.5 * found[2] and found[2] - found[1] > 0.8:
            out[axis] = found[0]
    return tuple(out) if out != [0, 0] else None


TILE = 24         # pt: the page's brightness is followed in squares of this size


def tiles(img):
    """The picture in squares of TILE pt, as (rows, columns, pixels)."""
    h, w = img.shape[0] // TILE, img.shape[1] // TILE
    return img[:h * TILE, :w * TILE].reshape(h, TILE, w, TILE).swapaxes(1, 2).reshape(h, w, -1).astype(np.float32)


def alike(a, b):
    """Which squares show the same thing in both pictures, however bright (or with dark and light swapped)."""
    da, db = a - a.mean(axis=2, keepdims=True), b - b.mean(axis=2, keepdims=True)
    size = np.sqrt((da * da).sum(axis=2) * (db * db).sum(axis=2))
    return np.abs((da * db).sum(axis=2)) >= 0.9 * np.maximum(size, 1)


def dimmed_at_once(frames, start):
    """A page going dark (or light) in a single frame. Every dimming should fade.

    Followed in the squares of the page that show the same thing throughout: a card, a white button or a scrolled list
    passing over a square changes its brightness too, and says nothing about the page behind. A square was cut when it
    changed by a third or more between two frames and by next to nothing in the frames around them. A fade that lost
    frames to a busy Mac still shows its first or last steps, and a frame the recorder wrote twice is not a stop.
    Returns the time, or None."""
    level = [(t, img[: img.shape[0] // TILE * TILE, : img.shape[1] // TILE * TILE]
              .reshape(img.shape[0] // TILE, TILE, -1, TILE).mean(axis=(1, 3))) for t, img in frames]
    for i in range(1, len(frames)):
        (t0, a), (t1, b) = level[i - 1], level[i]
        jump = np.abs(b - a)
        cut = (jump > 4) & (jump > 0.33 * np.maximum(a, b))
        if t1 < start or cut.sum() < 10:
            continue
        before, after = tiles(frames[i - 1][1]), tiles(frames[i][1])
        drawn = before.std(axis=2) > 3
        cut &= drawn & (after.std(axis=2) > 1) & alike(before, after)
        for side, near, still in ((range(i - 2, -1, -1), before, a), (range(i + 1, len(frames)), after, b)):
            seen = cut.copy()
            for j in side:
                if abs(level[j][0] - (t0 if j < i else t1)) > 0.25 or cut.sum() < 10:
                    break
                same = alike(near, tiles(frames[j][1]))
                # Covered or uncovered in the very next frame: nobody knows what the page was doing there.
                if abs(j - (i - 1 if j < i else i)) == 1:
                    cut &= same
                seen &= same
                cut &= ~seen | (np.abs(level[j][1] - still) < 0.08 * jump)
        if cut.sum() >= max(10, 0.2 * drawn.sum()):
            return t1
    return None


def carried_on(before, still, after):
    """True when everything that slid up or down between `still` and `after` had been sliding the same way between
    `before` and `still` (row profiles). Judged in 48 pt pieces of the page; a piece with no clear match has no say."""
    def moved(y, other, limit):
        piece = still[:, y:y + 48]
        errs = {s: float(np.abs(other[:, y + s:y + s + 48] - piece).mean())
                for s in range(-limit, limit + 1) if 0 <= y + s and y + s + 48 <= still.shape[1]}
        s = min(errs, key=lambda k: (errs[k], abs(k)))
        if s == 0:
            return 0
        return s if errs[s] < 0.5 * errs[0] and errs[0] - errs[s] > 0.8 else None
    same = 0
    for y in range(0, still.shape[1] - 48, 12):
        later = moved(y, after, 20)
        if not later or abs(later) < LATE_PT:
            continue
        earlier = moved(y, before, 60)
        if earlier is None:
            continue
        if earlier * later >= 0:  # it came from the side it now moves to, or had not been moving
            return False
        same += 1
    return same > 0


def strip_png(name, imgs, cols=8):
    """Prints frames as one grid PNG into the log (top 60% of the screen, half size)."""
    if not imgs:
        return
    cells = [im[: int(im.shape[0] * 0.6):2, ::2] for im in imgs]
    h, w = cells[0].shape
    rows = []
    for r in range(0, len(cells), cols):
        row = cells[r:r + cols]
        row += [np.zeros((h, w), np.uint8)] * (cols - len(row))
        rows.append(np.concatenate([np.pad(c, ((0, 2), (0, 2)), constant_values=255) for c in row], axis=1))
    print(f"QA STRIP {name} BEGIN")
    print(base64.b64encode(png(np.concatenate(rows, axis=0))).decode())
    print(f"QA STRIP {name} END")


def check_bounce(name, start, end, mark, frames):
    """A swipe past the top edge: the page may slide (scroll, overshoot, spring back) as one piece, then must stay
    put. Fails on a slide of 2 pt or more once it has been still for 120 ms, and on parts of the page sliding
    differently from the rest (a row lagging behind and catching up). Prints every frame's movement per quarter of
    the screen's width, and the frames themselves, so a failure can be read from the job log."""
    frames = [f for f in frames if f[0] >= start - 0.2]
    if len(frames) < 2:
        return f"{name}: no frames recorded", None
    trace, steps = [], []
    for i in range(1, len(frames)):
        t = frames[i][0]
        a, b = frames[i - 1][1], frames[i][1]
        change = float(np.abs(a[::2, ::2].astype(np.int16) - b[::2, ::2].astype(np.int16)).mean())
        per = []
        if change >= MOVE:
            ra, _ = profiles(a)
            rb, _ = profiles(b)
            for k in range(4):
                found = best_shift(ra[k:k + 1], rb[k:k + 1], 220)
                ok = found and found[0] != 0 and found[1] < 0.5 * found[2] and found[2] - found[1] > 0.8
                per.append(found[0] if ok else (0 if found else None))
        steps.append((t, change, per))
        if change >= MOVE:
            trace.append(f"{int((t - mark) * 1000):+5d} ms  change {change:5.1f}  " +
                         " ".join("  ." if p is None else f"{p:+3d}" for p in per))
        elif trace and trace[-1] != "  still":
            trace.append("  still")
    # Still moving as the window closes: that is the test's next touch starting (or a bounce the window cut off).
    # Judged as the page at rest, its last frame put "rest" a few points off, and the page then failed for coming to
    # its real one. The burst is left out of the check, and said so.
    note = ""
    if steps[-1][1] >= MOVE and frames[-1][0] > end - 0.1:
        k = len(frames) - 1
        while k > 1 and steps[k - 2][1] >= MOVE and frames[k][0] - frames[k - 1][0] < STILL:
            k -= 1
        note = f" (left out: movement from {int((frames[k][0] - mark) * 1000):+d} ms, cut off by the end of the window)"
        frames, steps = frames[:k], steps[:k - 1]
    moving = [st for st in steps if st[1] >= MOVE and st[0] >= start]
    bad = []
    if moving:
        # Where each frame sits against the last one (the page at rest), per quarter of the width. Once the page has
        # come back from the bounce to within 1 pt of rest, it must stay there: a part sliding 2 pt or more away
        # again is the jump after the bounce. Holding a pull is not "back at rest", so this only starts after the
        # last frame that was 8 pt or more away.
        rest = profiles(frames[-1][1])[0]
        away = []
        for t, img in frames:
            r = profiles(img)[0]
            per = []
            for k in range(4):
                found = best_shift(rest[k:k + 1], r[k:k + 1], 220)
                per.append(0 if found is None else found[0] if found[1] < 0.5 * found[2] else None)
            away.append((t, per))
        far = [i for i, (t, per) in enumerate(away) if any(p is None or abs(p) >= 8 for p in per)]
        back = None
        for i in range((far[-1] + 1) if far else 0, len(away)):
            per = away[i][1]
            if back is None and all(p is not None and abs(p) <= 1 for p in per):
                back = away[i][0]
            elif back is not None and any(p is None or abs(p) >= LATE_PT for p in per):
                bad.append(f"back at rest at {int((back - mark) * 1000):+d} ms, then {per} pt off at "
                           f"{int((away[i][0] - mark) * 1000):+d} ms")
                break
        # Parts disagreeing: two quarters both sliding, in different amounts (beyond a 2 pt rounding slack).
        # A quarter whose best match sits at the edge of the search (+-220 pt) found nothing real (a fast fling
        # moves 120 pt a frame and a sparse quarter "matches" at the limit), and a big slide between two frames can
        # match repeating rows at the wrong place: only small slides count.
        def real(per):
            return [p for p in per if p and abs(p) < 215]
        split = [st for st in moving
                 if len(real(st[2])) >= 2 and all(p is None or abs(p) <= 30 for p in st[2])
                 and max(real(st[2])) - min(real(st[2])) > 2]
        if split:
            bad.append("parts of the page slid apart: " + ", ".join(
                f"{st[2]} at {int((st[0] - mark) * 1000):+d} ms" for st in split[:6]))
    print(f"QA BOUNCE {name} trace (ms from the mark, change, slide in pt for each quarter of the width, + = down)")
    for line in trace:
        print(f"QA BOUNCE   {line}")
    if moving:
        film = [img for t, img in frames if moving[0][0] - 0.05 <= t <= moving[-1][0] + 0.3]
        strip_png(name, film[::max(1, len(film) // 32)][:32])
    desc = f"{name}: {len(moving)} moving frames{note}"
    return desc, ("; ".join(bad) if bad else None)


rects = {}
for line in open(test_log, errors="replace"):
    m = re.search(r"QA RECT (\S+) (-?\d+) (-?\d+) (\d+) (\d+)", line)
    if m:
        x, y, w, h = (int(v) for v in m.group(2, 3, 4, 5))
        rects[m.group(1)] = (x, y - BAR, w, h)  # frames here start below the status bar


def glass_strip(name, frames):
    """Frames around a control (from its QA RECT line), full size, for reading by eye: a drag that starts on it."""
    if name not in rects:
        return
    x, y, w, h = rects[name]
    pad = 40
    crops = []
    for t, img in frames:
        top, left = max(0, y - pad), max(0, x - pad)
        crops.append(img[top:y + h + 260, left:x + w + pad])
    changed = [c for i, c in enumerate(crops) if i == 0 or np.abs(c.astype(np.int16) - crops[i - 1]).mean() > 0.3]
    print(f"QA GLASS {name}: {len(changed)} changed frames of {len(crops)}")
    cells = changed[:48]
    if cells:
        hh = min(c.shape[0] for c in cells)
        cells = [c[:hh] for c in cells]
        rows = [np.concatenate([np.pad(c, ((0, 2), (0, 2)), constant_values=255) for c in cells[r:r + 12]]
                               + [np.zeros((hh + 2, cells[0].shape[1] + 2), np.uint8)] * (12 - len(cells[r:r + 12])),
                               axis=1) for r in range(0, len(cells), 12)]
        print(f"QA STRIP {name} BEGIN")
        print(base64.b64encode(png(np.concatenate(rows, axis=0))).decode())
        print(f"QA STRIP {name} END")


GLASS_CHANGE = 8  # mean grey levels: the control looking different from itself before the touch, wherever it is


def glass_check(name, frames):
    """A scroll that starts on a glass control: in every frame the control must look as it did before the touch,
    just moved with the page. Each frame is searched up and down for the best match to the control's first picture;
    a poor best match means it swelled, brightened or stretched under the finger."""
    if name not in rects or len(frames) < 2:
        return None
    x, y, w, h = rects[name]
    pad = 4
    x0, x1 = max(0, x - pad), x + w + pad
    template = frames[0][1][max(0, y - pad):y + h + pad, x0:x1].astype(np.int16)
    th = template.shape[0]
    worst, at = 0.0, 0.0
    for t, img in frames[1:]:
        band = img[:, x0:x1].astype(np.int16)
        best = min(float(np.abs(band[top:top + th] - template).mean())
                   for top in range(0, band.shape[0] - th))
        if best > worst:
            worst, at = best, t - frames[0][0]
    print(f"QA GLASS {name}: worst match {worst:.1f} at +{int(at * 1000)} ms (fails at {GLASS_CHANGE})")
    if worst >= GLASS_CHANGE:
        return f"the control changed shape or brightness under a scroll touch (off by {worst:.1f} at +{int(at * 1000)} ms)"
    return None


CARD_BACK_PT = 8  # a card dragged shut that comes back up this far


def card_path(name, frames):
    """Where the top of a closing card is in each frame it can be found in, as [(time, y)]. The strip of the card under
    its grabber (from the step's QA RECT line) is followed from frame to frame; the page behind, brightening as the
    card leaves, hides its moves from the whole-screen slides. The bottom of the picture: it is gone."""
    if name not in rects or len(frames) < 3:
        return []
    x, y, w, h = rects[name]
    top, wide = max(0, y + h + 4), frames[0][1].shape[1]
    x0, x1 = int(wide * 0.12), int(wide * 0.88)
    strip = frames[0][1][top:top + 70, x0:x1].astype(np.int16)
    if strip.shape[0] < 70 or strip.std() < 5:
        return []
    # The title is little ink on a plain card: any plain part of the screen is nearly as close as a blurred copy of the
    # strip itself. A place counts only when it is clearly closer than plain card would be.
    plain = float(np.abs(strip - np.median(strip)).mean())
    # Near the bottom only the top of the strip is on screen: enough, as soon as it reaches the card's title.
    least = next(n for n in range(30, 71) if strip[:n].std() >= 5)
    first, lowest = max(0, top - 40), top
    path = [(frames[0][0], top)]
    for t, img in frames[1:]:
        band = img[:, x0:x1].astype(np.int16)
        errs = [float(np.abs(band[r:r + 70] - strip[:band.shape[0] - r]).mean())
                for r in range(first, band.shape[0] - least, 2)]
        k = int(np.argmin(errs))
        here = first + 2 * k
        if errs[k] > max(10, plain) and lowest > top + 60:
            here = band.shape[0]  # on its way out and no longer on screen: seen again after this, it came back
        elif errs[k] > min(7, 0.6 * plain):
            continue
        path.append((t, here))
        lowest = max(lowest, here)
    return path


def card_check(name, frames):
    """A card dragged shut only ever goes down: under the finger, then on off the screen."""
    lowest, back, at = 0, 0, 0.0
    for t, here in card_path(name, frames):
        if lowest - here > back:
            back, at = lowest - here, t - frames[0][0]
        lowest = max(lowest, here)
    if back >= CARD_BACK_PT:
        return f"the card came back up {back} pt on its way out (at +{int(at * 1000)} ms)"
    return None


def drop_check(name, frames):
    """A card closed with a button leaves in one slide. Losing the room its number pad held, it dropped by the pad's
    height in one frame and stood there, behind the pad, before it slid away."""
    path = card_path(name, frames)
    for (t0, a), (t1, b), (t2, c) in zip(path, path[1:], path[2:]):
        if abs(a - path[0][1]) < 4 and b - a >= 100 and abs(c - b) < 4 and t2 - t1 >= 0.03 and b < path[-1][1] - 40:
            return f"the card dropped {b - a} pt in one frame, then stood still before it left"
    return None


def rest_check(landed, last):
    """A dropped card has landed: everything stays where it is. Cards that glide on a few points while the others stand
    still are no slide of the page, so each strip of text is looked for on its own in the last picture, up and down.
    Strips that are found nowhere are covered (the Undo bar) or changed (a time), which is no movement."""
    a, b = (img[:, 16:img.shape[1] - 70].astype(np.int16) for img in (landed, last))
    high, reach, moved = 24, 60, []
    for top in range(0, a.shape[0] - high, 12):
        strip = a[top:top + high]
        if strip.std() < 8:
            continue
        here = float(np.abs(b[top:top + high] - strip).mean())
        if here < 1.5:
            continue
        rows = range(max(0, top - reach), min(b.shape[0] - high, top + reach) + 1)
        errs = [float(np.abs(b[r:r + high] - strip).mean()) for r in rows]
        k = int(np.argmin(errs))
        # A strip with little ink on it is nearly as close to an empty place: it has to be clearly closer than that.
        plain = float(np.abs(strip - np.median(strip)).mean())
        if errs[k] < 0.35 * min(here, plain) and abs(rows[k] - top) >= LATE_PT:
            moved.append((top + BAR, rows[k] - top))
    # Two strips close to each other going the same way: part of one card.
    moved = [(y, d) for y, d in moved if any(0 < abs(y - z) <= 48 and abs(d - e) <= 1 for z, e in moved)]
    if not moved:
        return None
    return "cards moved on after the drop had landed: " + ", ".join(f"{d:+d} pt at y {y}" for y, d in moved[:8])


def part_gone(w):
    """How much of its way a card has gone, `w` being the time since it left in units of the spring of
    CardMotion.close (smooth, 0.26 s)."""
    return 1 - (1 + w) * np.exp(-w)


WAY_TIMES = np.linspace(0, 12, 1201)


def page_shows(frames, i, top):
    """Whether frame `i` shows the page behind from `top` down, where the card should be: the same things as once the
    card is gone. None when the page is too plain there to say. False: the card, or the number pad it slid behind."""
    t, img = frames[i]
    top = min(top, img.shape[0] - 2 * TILE)
    later = [f for f in frames[i + 1:] if f[0] <= t + 0.6]
    if not later:
        return None
    page, now = tiles(later[-1][1][top:top + 5 * TILE]), tiles(img[top:top + 5 * TILE])
    drawn = page.std(axis=2) > 3
    return bool(alike(page, now)[drawn].mean() > 0.5) if drawn.sum() >= 5 else None


def gone_check(name, frames):
    """A card leaves by sliding off the screen. Taken down where it stood (a slide that never ran, or was cut off), it is
    there in one frame, at rest or under a slow finger, and nowhere in the next."""
    path = card_path(name, frames)
    if not path:
        return None
    height, rest = frames[0][1].shape[0], path[0][1]
    for k in range(1, len(path)):
        (t1, b), (t2, c) = path[k - 1], path[k]
        if c < height or b >= height - 60:
            continue
        # Since when it was there. The recorder writes some frames twice: a card seen twice in one place is still
        # moving, one that stays there longer stands.
        i = k - 1
        while i > 0 and abs(path[i - 1][1] - b) < 4:
            i -= 1
        since = path[i][0]
        stands = i == 0 or t1 - since >= 0.04
        speed = 0 if stands else (b - path[i - 1][1]) / max(since - path[i - 1][0], 0.008)
        if t2 - t1 > 0.1 or (speed >= 1000 and since == t1):
            return None
        ran = t2 - (t1 if stands else since)
        if stands or name.startswith("close_drag"):
            # How far the slide away gets from a standing start in the time between the two frames, and what the
            # finger's own speed adds.
            reach = (height - b + 60) * part_gone(24 * ran) + max(speed, 0) * ran
        else:
            # Caught on its way after a button closed it: that slide goes the whole screen's height and 60 pt more,
            # however low the card stood.
            way = height + BAR + 60
            gone = float(np.interp((b - rest) / way, part_gone(WAY_TIMES), WAY_TIMES))
            reach = way * (part_gone(gone + 24 * ran) - part_gone(gone))
        at = next(j for j, f in enumerate(frames) if f[0] == t2)
        if height - b > 1.15 * reach and (stands or page_shows(frames, at, int(b + 1.15 * reach)) is not False):
            return f"the card vanished with {height - b} pt of it still on screen (at +{int((t2 - frames[0][0]) * 1000)} ms)"
        return None
    return None


AWAY = 12  # mean grey levels: the screen looking nothing like it did


def away_check(frames):
    """A change in place goes from one picture to the next. A card that was taken down and came up again leaves the screen
    for a while and then looks nearly as it did before."""
    if len(frames) < 3:
        return None
    first = frames[0][1][::2, ::2].astype(np.int16)
    far = [float(np.abs(img[::2, ::2] - first).mean()) for _, img in frames]
    k = int(np.argmax(far))
    if far[k] >= AWAY and far[-1] < 0.2 * far[k]:
        return f"the screen went away and came back (furthest off at +{int((frames[k][0] - frames[0][0]) * 1000)} ms)"
    return None


def dimming_check(name, frames):
    """The page behind a card dragged shut only gets lighter: measured above the card, where nothing else moves."""
    if name not in rects or len(frames) < 3:
        return None
    above = int(rects[name][1]) - 24
    if above < 16:
        return None
    level = [(t, float(img[:above, ::2].mean())) for t, img in frames]
    room = max(v for _, v in level) - level[0][1]
    highest = level[0][1]
    for t, v in level[1:]:
        if highest - v > max(3, 0.03 * room):
            return f"the page behind dimmed again as the card left (at +{int((t - frames[0][0]) * 1000)} ms)"
        highest = max(highest, v)
    return None


def film(name, start, mark, frames, cols=12, most=24):
    """The changed frames of a step as one JPEG in the log, each with its time from the mark in ms."""
    import io
    from PIL import Image, ImageDraw
    kept = [frames[0]] if frames else []
    for f in frames[1:]:
        if f[0] >= start and np.abs(f[1][::2, ::2].astype(np.int16) - kept[-1][1][::2, ::2]).mean() > 0.08:
            kept.append(f)
    if len(kept) > most:
        kept = [kept[round(i * (len(kept) - 1) / (most - 1))] for i in range(most)]
    if not kept:
        return
    big = os.environ.get("TOUR_FILM_BIG")
    if big and re.search(big, name):
        kept, cols, half = kept[:16], 8, 1
    else:
        half = 2
    h, w = kept[0][1][::half, ::half].shape
    sheet = Image.new("L", (cols * (w + 3), -(-len(kept) // cols) * (h + 14)), 128)
    draw = ImageDraw.Draw(sheet)
    for i, (t, img) in enumerate(kept):
        x, y = i % cols * (w + 3), i // cols * (h + 14)
        draw.text((x + 2, y + 1), f"{int((t - mark) * 1000):+d}", fill=0)
        sheet.paste(Image.fromarray(img).resize((w, h)), (x, y + 13))
    out = io.BytesIO()
    sheet.save(out, "JPEG", quality=45)
    print(f"QA IMG film-{name}.jpg BEGIN")
    print(base64.b64encode(out.getvalue()).decode())
    print(f"QA IMG film-{name}.jpg END")


if os.environ.get("TOUR_FILM"):
    for name, start, end, mark, frames, _ in windows:
        if re.search(os.environ["TOUR_FILM"], name):
            film(name, start, mark, frames)

failures, report, inconclusive = [], [], []
for name, start, end, mark, frames, _ in windows:
    if name.startswith("glass_"):
        shown = [f for f in frames if f[0] >= start]
        glass_strip(name, shown)
        bad = glass_check(name, shown)
        if bad:
            failures.append(f"{name}: {bad}")
            report.append(f"FAIL {name} | {bad}")
        else:
            report.append(f"ok   {name}: the control only moved with the page")
        continue
    if name.startswith("scroll_"):
        continue  # the test's own fling; marked only so the page's open window ends before it
    if name.startswith("bounce_"):
        desc, bad = check_bounce(name, start, end, mark, frames)
        if bad:
            failures.append(f"{name}: {bad}")
            report.append(f"FAIL {desc} | {bad}")
        else:
            report.append(f"ok   {desc}")
        continue
    frames = [f for f in frames if f[0] >= start - 0.2]
    if len(frames) < 2:
        report.append(f"{name}: no frames recorded")
        continue
    prof = [profiles(img) for _, img in frames]
    steps = []  # (t, moving, slide)
    last = (0, 0)
    for i in range(1, len(frames)):
        t = frames[i][0]
        a, b = frames[i - 1][1], frames[i][1]
        change = float(np.abs(a[::2, ::2].astype(np.int16) - b[::2, ::2].astype(np.int16)).mean())
        moving = change >= MOVE
        # A fade (the whole screen brightening or dimming) has no slide: profile matching on it finds made-up
        # shifts, like a 206 pt jump on a screen fading in from black.
        fade = moving and abs(float(b[::2, ::2].mean()) - float(a[::2, ::2].mean())) > 0.6 * change
        found = slide(prof[i - 1], prof[i], last) if moving and not fade else None
        # A real slide of more than 20 pt changes much of the screen; a faint change read as a long slide is a match
        # on a fading or nearly blank picture.
        if found and max(abs(found[0]), abs(found[1])) > 20 and change < 3:
            found = None
        last = found or (0, 0)
        steps.append((t, moving, found, change))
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
    # A page swap's first frame (two different pages) can match as a long slide the wrong way; when every later
    # slide of the open goes the other way, it was that.
    slid = [st for st in opening if st[2]]
    if len(slid) >= 4 and not name.startswith("close"):
        k = 0 if abs(slid[0][2][0]) >= abs(slid[0][2][1]) else 1
        if slid[0][2][k] and all(st[2][k] * slid[0][2][k] <= 0 for st in slid[1:]):
            opening = [st for st in opening if st is not slid[0]]
    sx = sum(st[2][0] for st in opening if st[2])
    sy = sum(st[2][1] for st in opening if st[2])
    axis = 1 if abs(sy) >= abs(sx) else 0
    main = sy if axis else sx
    back = sum(abs(st[2][axis]) for st in opening if st[2] and main and st[2][axis] * main < 0)
    # The rest timer counts down: its digits roll every second by design.
    # A drag's finger stays down for as long as the test holds it, so its slides after a pause are the finger.
    late = [] if ("rest_timer" in name or name.startswith("drag")) else \
        [(st[0] - landed, st[2]) for st in later if st[2]]
    # The open carrying on the same way after a pause is a dropped-frames hitch (the CI Mac is slower than a
    # phone): reported, not failed. Movement the other way, or on the other axis, is a jump after landing.
    # 1 pt steps at the end are the spring's tail.
    hitch = [d for dt, d in late if dt < 0.6 and main and d[axis] * main > 0 and d[1 - axis] == 0]
    # A dropped card and the ones making room for it settle in opposite directions at once, and each frame reads as
    # whichever moved most. So there every card is followed by itself.
    if name.startswith("drop") and late and late[-1][0] < 0.6 and all(d[0] == 0 for _, d in late):
        at = {f[0]: i for i, f in enumerate(frames)}
        stop = at[landed]
        # Compared with 0.15 s earlier: further back, the card was still under the finger, a card's height away.
        begin = min(next(i for i in range(stop + 1) if frames[i][0] >= landed - 0.15), max(stop - 1, 0))
        if carried_on(prof[begin][0], prof[stop][0], prof[at[[st[0] for st in later if st[2]][-1]]][0]):
            hitch = [d for _, d in late]
    tail = [d for dt, d in late if max(abs(d[0]), abs(d[1])) <= 1]
    if hitch and len(hitch) + len([d for d in tail if d not in hitch]) >= len(late):
        report_hitch = sum(abs(d[axis]) for d in hitch)
        late = []
    else:
        report_hitch = 0
    # A single slide of LATE_PT or more fails; 1 pt steps alone are a spring's tail seen through dropped frames.
    drift = max([max(abs(d[0]), abs(d[1])) for _, d in late] or [0])
    if drift < LATE_PT:
        late = []
    other = [st for st in later if not st[2]]
    word = {0: ("right", "left"), 1: ("down", "up")}
    desc = (f"opened {abs(main)} pt {word[axis][0] if main > 0 else word[axis][1]} in "
            f"{landed - opening[0][0] + 1 / 60:.2f} s, {int((opening[0][0] - mark) * 1000)} ms after the mark")
    bad = []
    if name.startswith("close_drag") and (went_back := card_check(name, frames) or dimming_check(name, frames)):
        bad.append(went_back)
    if name.startswith("close") and (lost := drop_check(name, frames) or gone_check(name, frames)):
        bad.append(lost)
    if name.startswith("drop") and (went_on := rest_check([img for t, img in frames if t <= landed][-1], frames[-1][1])):
        bad.append(went_on)
    # From the last picture before it moved to the one it landed on. Not for coming back into the app.
    if name.startswith("morph") and "back_into" not in name:
        shown = [f for f in frames if f[0] <= landed]
        begin = max((i for i, f in enumerate(shown) if f[0] < opening[0][0]), default=0)
        if gone := away_check(shown[begin:]):
            bad.append(gone)
    big = [st for st in opening if st[3] >= 2.0]
    # Slides anywhere in the window (the close ran, the clock just put the open on a later burst): not a vanish.
    slid_in_window = any(st[2] and max(abs(st[2][0]), abs(st[2][1])) >= 5 for st in steps)
    # A card seen partway down slid, also when the page brightening behind it hides that from the whole-screen slides.
    # One that dropped and then stood there is drop_check's.
    if name.startswith("close") and (path := card_path(name, frames)):
        slid_in_window |= any(path[0][1] + 40 <= y <= frames[0][1].shape[0] - 40 for _, y in path)
    if name.startswith(("close", "swipe_tab")) and big and abs(main) < 20 and not slid_in_window:
        span = big[-1][0] - big[0][0] + 1 / 60
        if len(big) <= 2 and span < 0.1:
            # The recorder only writes a frame when the screen changes, and on a busy CI Mac it drops frames. A
            # vanish is only proven when it was recording smoothly right then: a frame within 60 ms before.
            before = [f[0] for f in frames if f[0] < big[0][0]]
            if before and big[0][0] - before[-1] <= 0.06:
                bad.append(f"vanished: the screen changed in {len(big)} frame(s) ({int(span * 1000)} ms) with no slide")
            else:
                inconclusive.append(f"{name}: changed in {len(big)} frame(s) but the recorder had dropped frames "
                                    f"({int((big[0][0] - (before[-1] if before else start)) * 1000)} ms gap)")
    dark = None if name.startswith(("tab", "swipe_tab", "drag", "drop")) else dimmed_at_once(frames, start)
    if dark is not None:
        bad.append(f"cut: the page changed brightness in one frame at {int((dark - mark) * 1000):+d} ms")
    # In place, a change has no travel of its own: a row gone in one frame reads as a one-frame slide of the rows
    # under it. So only the number of frames counts.
    if name.startswith("morph") and big and len(opening) <= 2 and opening[-1][0] - opening[0][0] + 1 / 60 < 0.1:
        before = [f[0] for f in frames if f[0] < opening[0][0]]
        if before and opening[0][0] - before[-1] <= 0.06:
            bad.append(f"cut: the screen changed in {len(opening)} frame(s) with no animation")
        else:
            inconclusive.append(f"{name}: changed in {len(opening)} frame(s) but the recorder had dropped frames")
    # A card's open spring (CardMotion.open, bounce 0.08) overshoots by about 1% of its travel: 3-4 pt on a tall
    # card is the design. A jolt is more than that.
    # A drag's own course and a dropped card's snap into its slot can both run either way; "drop_" windows still
    # get the after-landing check (the drop mark is logged once the finger is up).
    if back >= max(BACK_PT, 0.02 * abs(main)) and not name.startswith(("drag", "drop", "morph")):
        bad.append(f"jolted {back} pt backward while opening")
    if late:
        moves = ", ".join(f"{('%+d pt down' % d[1]) if d[1] else ('%+d pt right' % d[0])} at +{int(dt * 1000)} ms"
                          for dt, d in late[:6])
        total_y = sum(d[1] for _, d in late)
        total_x = sum(d[0] for _, d in late)
        bad.append(f"moved after landing: {moves} (total {total_x:+d} x, {total_y:+d} y pt)")
    line = f"{name}: {desc}"
    if name.startswith("morph"):
        line += f", {len(opening)} frames"
        for st in steps:
            if st[1]:
                print(f"QA TRACE {name} {int((st[0] - mark) * 1000):+6d} ms  change {st[3]:5.1f}  slide {st[2]}")
    if report_hitch:
        line += f"; paused and went {report_hitch} pt further (dropped frames)"
    if other:
        line += f"; {len(other)} later non-slide changes (largest {max(o[3] for o in other):.1f})"
    if bad:
        failures.append(f"{name}: " + "; ".join(bad))
        # Every moving frame of the window, to read what happened from the job log.
        for st in steps:
            if st[1]:
                print(f"QA TRACE {name} {int((st[0] - mark) * 1000):+6d} ms  change {st[3]:5.1f}  slide {st[2]}")
        # And every frame, moving or not, as numbers: how bright the page is, and where the closing card's title is.
        tops = dict(card_path(name, frames)) if name.startswith("close") else {}
        print(f"QA FRAMES {name} " + " ".join(f"{int((t - mark) * 1000):+d}:{img[::4, ::4].mean():.1f}" +
              (f"@{tops[t]}" if t in tops else "") for t, img in frames))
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
for line in inconclusive:
    print("QA MOTION not judged: " + line)
print(f"QA MOTION {len(windows)} opens, closes and gestures checked, {len(failures)} failed")
summary = os.environ.get("GITHUB_STEP_SUMMARY")
if summary:
    with open(summary, "a") as fh:
        fh.write(f"### Motion check: {len(failures)} of {len(windows)} opens, closes and gestures failed\n\n")
        for f in failures:
            fh.write(f"- {f}\n")
        fh.write("\n<details><summary>Every open</summary>\n\n```\n" + "\n".join(report) + "\n```\n</details>\n")
sys.exit(1 if failures else 0)
