"""Draws the finished-workout sounds from sine waves. Nothing sampled, so nothing to license.
usage: python3 make_sounds.py OUTDIR"""
import sys, wave, numpy as np
SR = 44100
def note(f, dur, partials, decay, attack=.004, tap=0.):
    t = np.arange(int(dur*SR))/SR
    y = sum(a*np.sin(2*np.pi*f*r*t)*np.exp(-t/(decay*k)) for r, a, k in partials)
    y *= np.minimum(1, t/attack)**2 * (3-2*np.minimum(1, t/attack))**0
    if tap:  # the touch of the mallet: a few ms of soft, low noise
        n = np.random.default_rng(4).normal(size=len(t))
        n = np.convolve(n, np.hanning(41)/20, 'same')
        y += tap*n*np.exp(-t/.006)*np.minimum(1, t/.001)
    return y
def mix(parts, dur):
    out = np.zeros(int(dur*SR))
    for at, y in parts:
        i = int(at*SR); y = y[:len(out)-i]; out[i:i+len(y)] += y
    return out
def room(y, wet=.12):  # a little space, so it does not stop dead
    out = y.copy()
    for d, g in ((.023, .7), (.037, .55), (.053, .42), (.071, .3)):
        i = int(d*SR); out[i:] += wet*g*y[:-i]
    return out
def rms(y):  # loudest 50 ms
    w = int(.05*SR); return np.sqrt(np.convolve(y**2, np.ones(w)/w, 'valid').max())
MALLET = [(1, 1, 1), (2, .16, .55), (3.93, .10, .22), (6.2, .02, .1)]
BELL = [(1, 1, 1), (2.0, .30, .7), (2.76, .13, .4), (5.4, .03, .15)]
PLATE = [(1, 1, .8), (1.58, .5, .6), (2.41, .3, .45), (3.3, .14, .3), (4.7, .05, .2)]
S = {
 # two soft notes going up, G5 then C6
 'two-notes': (mix([(0, .8*note(783.99, .9, MALLET, .16, tap=.15)), (.13, note(1046.5, .97, MALLET, .24, tap=.15))], 1.1)),
 # one round note, E5
 'one-note': mix([(0, note(659.26, 1.2, BELL, .28, .008))], 1.2),
 # a plate set down: a dull knock and a short ring
 'plate': mix([(0, .9*note(196, .3, [(1, 1, 1), (2.1, .6, .7)], .035, .002, tap=.5)), (.004, .55*note(587.33, .9, PLATE, .2, .003))], .9),
}
for name, y in S.items():
    y = room(y); n = int(.12*SR); y[-n:] *= np.cos(np.linspace(0, np.pi/2, n))**2
    y *= .1/rms(y)                        # all equally loud, about -20 dBFS
    y *= min(1, .5/np.abs(y).max())
    with wave.open(f'{sys.argv[1]}/{name}.wav', 'wb') as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR)
        w.writeframes((y*32767).round().astype('<i2').tobytes())
    f = np.fft.rfftfreq(len(y), 1/SR); P = np.abs(np.fft.rfft(y))**2
    print(name, f'{len(y)/SR:.2f}s peak {20*np.log10(np.abs(y).max()):.1f} dB rms {20*np.log10(rms(y)):.1f} dB, {P[f>450].sum()/P.sum():.0%} above 450 Hz, first {abs(y[0]):.4f} last {abs(y[-1]):.4f}, {len(y)*2//1024} KB')
