#!/usr/bin/env python3
"""Synthesises the ArcX launch video score + sound effects (no samples, no external assets).
Timed to the cues in index.html. Output: audio.wav (44.1 kHz stereo)."""
import numpy as np, wave, sys

SR = 44100
DUR = 20.0
N = int(SR * DUR)
rng = np.random.default_rng(7)
L = np.zeros(N); R = np.zeros(N)

def tt(d): return np.arange(int(SR * d)) / SR
def add(sig, at, gain=1.0, pan=0.0):
    i = int(at * SR)
    if i >= N: return
    sig = sig[: N - i]
    L[i:i + len(sig)] += sig * gain * (1 - max(pan, 0))
    R[i:i + len(sig)] += sig * gain * (1 + min(pan, 0))
def fft_filter(x, lo=None, hi=None):
    X = np.fft.rfft(x); f = np.fft.rfftfreq(len(x), 1 / SR)
    m = np.ones_like(f)
    if hi: m *= 1 / (1 + (f / hi) ** 4)          # low-pass
    if lo: m *= 1 / (1 + (lo / np.maximum(f, 1)) ** 4)  # high-pass
    return np.fft.irfft(X * m, len(x))
def env(n, a, d, curve=3.0):
    e = np.ones(n); na = max(1, int(a * SR))
    e[:na] = np.linspace(0, 1, na)
    nd = n - na; e[na:] = np.exp(-curve * np.linspace(0, 1, max(nd, 1)))[:nd]
    return e
def hz(m): return 440.0 * 2 ** ((m - 69) / 12)

# ---------- instruments ----------
def kick(d=.32):
    t = tt(d); f = 48 + 90 * np.exp(-t * 28)
    ph = 2 * np.pi * np.cumsum(f) / SR
    return np.sin(ph) * np.exp(-t * 9) * 1.0
def hat(d=.06):
    n = fft_filter(rng.standard_normal(int(SR * d)), lo=7000)
    return n * np.exp(-tt(d) * 70) * .25
def clap(d=.18):
    n = fft_filter(rng.standard_normal(int(SR * d)), lo=900, hi=6000)
    e = np.exp(-tt(d) * 24) * (1 + .8 * (np.sin(tt(d) * 2 * np.pi * 90) > .6))
    return n * e * .5
def bass(m, d):
    t = tt(d); f = hz(m)
    s = np.sin(2 * np.pi * f * t) + .35 * np.sin(2 * np.pi * 2 * f * t)
    return s * env(len(t), .01, d, 2.2) * .55
def pluck(m, d=.28):
    t = tt(d); f = hz(m)
    s = sum(np.sin(2 * np.pi * f * k * t) / k for k in (1, 2, 3, 4)) * .5
    s += .3 * np.sign(np.sin(2 * np.pi * f * t))
    s = fft_filter(s, hi=3200)
    return s * env(len(t), .004, d, 7) * .30
def pad(ms, d):
    t = tt(d); out = np.zeros(len(t))
    for m in ms:
        for det in (-.07, 0, .07):
            f = hz(m) * 2 ** (det / 12)
            out += 2 * ((f * t) % 1) - 1
    out = fft_filter(out, hi=1400) / (len(ms) * 3)
    a = np.minimum(1, t / 1.0) * np.minimum(1, (d - t) / .8)
    return out * a * .9
def whoosh(d=.55, up=True, bright=5200):
    n = rng.standard_normal(int(SR * d)); t = np.linspace(0, 1, len(n))
    # sweep by blending progressively-filtered noise bands
    lo = fft_filter(n, hi=500); mid = fft_filter(n, lo=500, hi=2200); hi = fft_filter(n, lo=2200, hi=bright)
    w = (1 - t) if not up else t
    s = lo * (1 - w) * .8 + mid * np.sin(np.pi * t) + hi * w * .7
    e = np.sin(np.pi * t) ** 1.6
    return s * e * .5
def tick(f=1900, d=.04):
    t = tt(d); return (np.sin(2 * np.pi * f * t) * .6 + fft_filter(rng.standard_normal(len(t)), lo=3000) * .4) * np.exp(-t * 110) * .45
def pop(f=520, d=.16):
    t = tt(d); fr = f * (1 + 1.4 * np.exp(-t * 40))
    return np.sin(2 * np.pi * np.cumsum(fr) / SR) * np.exp(-t * 20) * .55
def thunk(f=120, d=.25):
    t = tt(d); fr = f * (1 + 1.2 * np.exp(-t * 30))
    return np.sin(2 * np.pi * np.cumsum(fr) / SR) * np.exp(-t * 13) * .8
def ping(m, d=.7):
    t = tt(d); f = hz(m)
    s = np.sin(2 * np.pi * f * t) + .4 * np.sin(2 * np.pi * 2.01 * f * t) + .15 * np.sin(2 * np.pi * 3.02 * f * t)
    return s * env(len(t), .003, d, 5) * .35
def impact(d=1.6):
    t = tt(d); k = kick(.5); body = np.zeros(len(t)); body[:len(k)] = k
    n = fft_filter(rng.standard_normal(len(t)), hi=2500) * np.exp(-t * 3.5) * .5
    sub = np.sin(2 * np.pi * 41 * t) * np.exp(-t * 2.2) * .8
    return body + n + sub
def riser(d=.9):
    n = rng.standard_normal(int(SR * d)); t = np.linspace(0, 1, len(n))
    s = fft_filter(n, lo=1500, hi=9000) * t ** 2.2
    tone = np.sin(2 * np.pi * np.cumsum(200 * 2 ** (t * 2.5)) / SR) * t ** 2 * .3
    return (s * .5 + tone) * .6

# ---------- music: A minor, 120 bpm, 10 bars ----------
BPM = 120; B = 60 / BPM
chords = [(0, 4, 57, [57, 60, 64]), (4, 8, 53, [53, 57, 60]), (8, 12, 48, [48, 52, 55]),
          (12, 16, 55, [55, 59, 62]), (16, 20, 57, [57, 60, 64])]
for a, b, root, tri in chords:
    add(pad([m + 12 for m in tri] + [tri[0]], b - a + .6), a, .16 if a else .12)
    for beat in range(int((b - a) / B)):
        tm = a + beat * B
        if tm >= 2.0:   # the beat drops as the app rises
            add(bass(root - 12, B * .95), tm, .8)
# arp (8ths) from the drop
arp_idx = [0, 1, 2, 1, 2, 1, 0, 1]
for a, b, root, tri in chords:
    notes = [tri[0] + 12, tri[1] + 12, tri[2] + 12, tri[1] + 24]
    for k in range(int((b - a) / (B / 2))):
        tm = a + k * B / 2
        if tm < 2.0 or tm > 18.2: continue
        m = notes[[0, 1, 2, 3, 2, 1, 2, 3][k % 8]]
        add(pluck(m), tm, .55 + .15 * (k % 2), pan=.25 if k % 2 else -.25)
# drums
t = 2.0
while t < 18.3:
    add(kick(), t, .95)
    if t >= 6.0:
        add(clap(), t + B, .5) if int(round((t - 2.0) / B)) % 2 == 0 else None
    t += B
t = 2.5
while t < 18.3:
    add(hat(), t, .55 if int(round((t - 2.5) / B)) % 2 == 0 else .3, pan=.2); t += B / 2 if t >= 6 else B
# pre-drop and sparse hook pulse
for tm in (0.0, 0.5, 1.0, 1.5):
    add(kick(.2), tm, .35)
add(riser(.95), 1.05, .8)
# end: hit + tail
add(impact(), 18.3, 1.0)
add(pad([57, 60, 64, 69], 1.9), 18.3, .22)

# ---------- sound design cues (match index.html) ----------
add(whoosh(.5, True), 0.02, .55)      # Arc?
add(whoosh(.5, True), 0.38, .55)      # Dia?
for i in range(3): add(whoosh(.45, True), 1.15 + i * .12, .4)     # Fast. Private. Actually Mac.
add(whoosh(.7, False), 1.95, .8)      # app rises
add(impact(.8), 2.0, .55)
for tm in (2.5, 5.0, 7.6, 10.0, 13.4, 15.4, 16.9):
    add(whoosh(.45, True), tm, .45); add(whoosh(.35, True), tm + .09, .3)
for tm in (5.2, 7.8, 10.3, 13.7):      # keycaps land
    for j in range(2 if tm == 5.2 else 3): add(tick(1700 + 250 * j), tm + .06 + .07 * j, .7, pan=-.2 + .2 * j)
for tm in (3.5, 4.2): add(pop(420), tm, .45)       # space colour changes
add(pop(380), 7.4, .45)
add(pop(560), 5.15, .8)                            # command bar opens
for tm in (5.5, 5.78, 6.06): add(tick(2300), tm, .75)   # typing "res"
for k, tm in enumerate((5.9, 6.02, 6.14, 6.26)): add(tick(1400 + 120 * k, .03), tm, .35)
add(tick(1500), 6.8, .6); add(tick(1500), 7.2, .6)       # selection moves
add(thunk(120), 7.9, .9)                            # private tab: heavy "locked"
add(whoosh(.5, True), 10.4, .4)                     # summary slides in
for k, tm in enumerate((11.0, 11.6, 12.2)): add(ping(81 + 3 * k), tm + .1, .7, pan=.15)
add(whoosh(.4, False), 13.7, .35)
add(tick(1800), 14.15, .8); add(tick(2000), 14.65, .8)   # chips cycle MLA → APA → Harvard
add(ping(93, 1.0), 14.58, .9); add(ping(100, 1.0), 14.66, .6)  # "copied" chime
add(whoosh(.4, True), 15.45, .35)
add(ping(88, .5), 16.3, .7, pan=-.2); add(ping(95, .6), 16.6, .7, pan=.2)  # imports done
add(whoosh(.55, False), 17.0, .7)                   # sidebar hides
add(thunk(160, .18), 17.55, .6)                     # split opens
add(riser(.8), 17.5, .7)
for tm, g in ((18.65, .6), (18.8, .5), (18.95, .5)): add(tick(2600, .05), tm, g)

# ---------- master ----------
# duck music slightly is overkill; just limit, fade in/out
fade_in = np.minimum(1, np.arange(N) / (SR * .05))
fade_out = np.minimum(1, (N - np.arange(N)) / (SR * 1.4))
L *= fade_in * fade_out; R *= fade_in * fade_out
m = max(np.abs(L).max(), np.abs(R).max()); L /= m; R /= m
pcm = (np.stack([L, R], 1) * 0.89 * 32767).astype("<i2")
out = sys.argv[1] if len(sys.argv) > 1 else "audio.wav"
with wave.open(out, "wb") as w:
    w.setnchannels(2); w.setsampwidth(2); w.setframerate(SR); w.writeframes(pcm.tobytes())
print("wrote", out)
