#!/usr/bin/env python3
"""Mist clip v2 sound design, 26.0 s stereo 48 kHz.

Every layer is synthesized here (no sampled recordings), so the result is
original and released as CC0 with the rest of the kit.

Layers
  - low drone: detuned sub sines with slow, non-repeating swells
  - wind: decorrelated filtered noise, gusts from summed slow LFOs
  - distant forest: sparse creaks, far rustles, one far owl-like call
  - footsteps: player (lighter) and creature (heavier), leaf/twig crunch
  - close breathing with a low growl undertone
  - heartbeat that builds in rate and level toward the reveal
  - one reveal sting: sharp transient, low impact, dissonant bowed cluster
"""
import math
import wave
import numpy as np

SR = 48000
DUR = 26.0
N = int(SR * DUR)
rng = np.random.default_rng(31122026)
t_all = np.arange(N) / SR

L = np.zeros(N)
R = np.zeros(N)


def fft_filter(x, lo=None, hi=None, slope=4.0):
    """Zero-phase band filter. lo/hi in Hz, soft Butterworth-like slopes."""
    n = len(x)
    X = np.fft.rfft(x)
    f = np.fft.rfftfreq(n, 1.0 / SR)
    g = np.ones_like(f)
    if lo:
        g *= 1.0 / np.sqrt(1.0 + (lo / np.maximum(f, 1e-6)) ** (2 * slope))
    if hi:
        g *= 1.0 / np.sqrt(1.0 + (f / hi) ** (2 * slope))
    return np.fft.irfft(X * g, n)


def noise(n):
    return rng.standard_normal(n)


def slow_mod(n, freqs, phases=None):
    t = np.arange(n) / SR
    out = np.zeros(n)
    for i, fr in enumerate(freqs):
        ph = 0.0 if phases is None else phases[i]
        out += np.sin(2 * np.pi * fr * t + ph + rng.uniform(0, 6.28) * 0)
    out /= len(freqs)
    return out


def place(mono, t0, pan, gain, dist=1.0):
    """Stereo placement with constant-power pan, distance low-pass and a small ITD."""
    i0 = int(round(t0 * SR))
    if i0 >= N or i0 + len(mono) <= 0:
        return
    m = mono
    if i0 < 0:
        m = m[-i0:]
        i0 = 0
    # air absorption: farther sounds lose highs
    cutoff = max(900.0, 14000.0 / (1.0 + 0.22 * max(dist - 1.0, 0.0)))
    if dist > 1.5:
        m = fft_filter(m, hi=cutoff, slope=2.0)
    atten = gain / (1.0 + 0.10 * max(dist - 1.0, 0.0) ** 1.2)
    pan = float(np.clip(pan, -1.0, 1.0))
    gl = math.sqrt(0.5 * (1.0 - pan)) * atten
    gr = math.sqrt(0.5 * (1.0 + pan)) * atten
    itd = int(abs(pan) * 0.0006 * SR)
    end = min(len(m), N - i0)
    if pan >= 0:
        R[i0:i0 + end] += m[:end] * gr
        j = i0 + itd
        e2 = min(len(m), N - j)
        if e2 > 0:
            L[j:j + e2] += m[:e2] * gl
    else:
        L[i0:i0 + end] += m[:end] * gl
        j = i0 + itd
        e2 = min(len(m), N - j)
        if e2 > 0:
            R[j:j + e2] += m[:e2] * gr


# ---------------------------------------------------------------- ambience
def drone():
    t = t_all
    out = np.zeros(N)
    for f0, amp in [(36.7, 1.0), (37.15, 0.8), (55.0, 0.45), (73.4, 0.22), (27.5, 0.55)]:
        drift = 0.15 * np.sin(2 * np.pi * rng.uniform(0.013, 0.04) * t + rng.uniform(0, 6))
        ph = 2 * np.pi * np.cumsum(f0 + drift) / SR
        out += amp * np.sin(ph)
    swell = 0.72 + 0.28 * np.sin(2 * np.pi * 0.037 * t + 0.8) * np.sin(2 * np.pi * 0.061 * t)
    # slowly rising tension
    rise = 0.75 + 0.45 * np.clip(t / 23.0, 0, 1)
    rumble = fft_filter(noise(N), lo=25, hi=90) * 2.2
    return (out * 0.16 + rumble * 0.05) * swell * rise


def wind(seed_shift):
    r = np.random.default_rng(1000 + seed_shift)
    raw = r.standard_normal(N)
    body = fft_filter(raw, lo=90, hi=700, slope=2.0)
    air = fft_filter(r.standard_normal(N), lo=700, hi=2600, slope=2.0)
    t = t_all
    gust = np.zeros(N)
    for fr, a in [(0.043, 1.0), (0.071, 0.7), (0.113, 0.45), (0.019, 0.8)]:
        gust += a * np.sin(2 * np.pi * fr * t + r.uniform(0, 6.28))
    gust = 0.55 + 0.45 * (gust / 2.95)
    gust = np.clip(gust, 0.15, 1.2)
    return (body * 0.9 + air * 0.10 * gust) * gust


d = drone()
wl = wind(1)
wr = wind(2)
amb_l = d + wl * 0.13
amb_r = d + wr * 0.13

# duck ambience in the dead-silence window, but never to digital zero
duck = np.ones(N)
for s0, s1, depth in [(20.2, 22.35, 0.22), (11.1, 11.55, 0.55)]:
    a = np.clip((t_all - (s0 - 0.4)) / 0.4, 0, 1)
    b = np.clip((t_all - s1) / 0.6, 0, 1)
    duck *= 1.0 - (1.0 - depth) * a * (1.0 - b)
# after the cut, ambience drops away under the sting tail
duck *= 1.0 - 0.75 * np.clip((t_all - 24.75) / 0.08, 0, 1)
L += amb_l * duck
R += amb_r * duck


# ---------------------------------------------------------------- distant forest
def creak(dur=1.4):
    n = int(SR * dur)
    t = np.arange(n) / SR
    f = rng.uniform(180, 320) * (1 + 0.08 * np.sin(2 * np.pi * rng.uniform(0.6, 1.4) * t))
    ph = 2 * np.pi * np.cumsum(f) / SR
    stick = np.sin(ph) + 0.4 * np.sin(2 * ph) + 0.2 * np.sin(3.01 * ph)
    # stick-slip amplitude flutter
    flutter = 0.5 + 0.5 * np.sign(np.sin(2 * np.pi * rng.uniform(9, 17) * t))
    flutter = np.convolve(flutter, np.ones(60) / 60, mode="same")
    env = np.sin(np.pi * t / dur) ** 2
    grit = fft_filter(noise(n), lo=300, hi=1800) * 0.25
    return (stick * flutter * 0.5 + grit) * env


def far_rustle(dur=1.1):
    n = int(SR * dur)
    t = np.arange(n) / SR
    x = fft_filter(noise(n), lo=1200, hi=5000, slope=2)
    env = np.sin(np.pi * t / dur) ** 1.5
    trem = 0.6 + 0.4 * np.sin(2 * np.pi * rng.uniform(6, 11) * t)
    return x * env * trem


def owl():
    # two soft low hoots, far away
    parts = []
    for k, dur in enumerate([0.42, 0.62]):
        n = int(SR * dur)
        t = np.arange(n) / SR
        f = 330 - 25 * t / dur
        tone = np.sin(2 * np.pi * np.cumsum(f) / SR) + 0.25 * np.sin(4 * np.pi * np.cumsum(f) / SR)
        env = np.sin(np.pi * t / dur) ** 1.4
        parts.append(tone * env)
        parts.append(np.zeros(int(SR * (0.28 if k == 0 else 0.05))))
    return np.concatenate(parts) * 0.6


for t0, pan, dist, g in [(2.1, -0.8, 22, 0.5), (9.3, 0.7, 26, 0.42), (15.9, -0.55, 18, 0.5), (19.2, 0.85, 30, 0.35)]:
    place(creak(rng.uniform(1.0, 1.8)), t0, pan, g, dist)
for t0, pan, dist in [(1.2, 0.6, 16), (5.4, -0.7, 20), (12.9, 0.9, 14), (18.3, -0.4, 18), (22.9, 0.5, 12)]:
    place(far_rustle(rng.uniform(0.7, 1.4)), t0, pan, 0.16, dist)
place(owl(), 4.6, -0.65, 0.10, 35)


# ---------------------------------------------------------------- footsteps
def footstep(weight=1.0, twig=False):
    dur = 0.55
    n = int(SR * dur)
    t = np.arange(n) / SR
    # heel impact: low, short, not a click
    f0 = rng.uniform(48, 66)
    f = f0 * (1.35 - 0.55 * np.minimum(t / 0.09, 1.0))
    thud = np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t * 22.0) * 0.9
    body = fft_filter(noise(n), lo=60, hi=260) * np.exp(-t * 26.0) * 1.6
    # leaf crunch: dense band of small crackles, softened
    crunch = np.zeros(n)
    count = int(rng.integers(26, 40))
    for _ in range(count):
        c = rng.uniform(0.012, 0.30)
        ln = int(SR * rng.uniform(0.004, 0.014))
        i = int(c * SR)
        if i + ln >= n:
            continue
        grain = noise(ln) * np.hanning(ln) * rng.uniform(0.3, 1.0) * np.exp(-c * 6)
        crunch[i:i + ln] += grain
    crunch = fft_filter(crunch, lo=700, hi=4200, slope=2)
    scuff = fft_filter(noise(n), lo=250, hi=1400) * np.exp(-((t - 0.16) / 0.09) ** 2) * 0.35
    out = thud * 0.8 + body * 0.5 + crunch * 1.9 + scuff * 1.2
    if twig:
        i = int(rng.uniform(0.03, 0.08) * SR)
        ln = int(SR * 0.05)
        tt = np.arange(ln) / SR
        snap = (noise(ln) * np.exp(-tt * 160) + 0.5 * np.sin(2 * np.pi * rng.uniform(900, 1500) * tt) * np.exp(-tt * 90))
        snap = fft_filter(snap, lo=400, hi=3800)
        out[i:i + ln] += snap * 1.4
    return np.tanh(out * weight * 1.1)


def twig_snap():
    n = int(SR * 0.4)
    t = np.arange(n) / SR
    out = np.zeros(n)
    for k, off in enumerate([0.0, 0.017, 0.041]):
        i = int(off * SR)
        ln = n - i
        tt = np.arange(ln) / SR
        s = noise(ln) * np.exp(-tt * (150 - 20 * k)) * (1.0 - 0.25 * k)
        s += 0.45 * np.sin(2 * np.pi * rng.uniform(700, 1600) * tt) * np.exp(-tt * 70)
        out[i:] += s
    out = fft_filter(out, lo=350, hi=4500, slope=2)
    return out


# player steps: lighter, centred, close
PLAYER = [0.45, 1.05, 1.65, 2.25, 2.85, 6.55, 7.15, 7.75, 8.35, 17.75, 18.4, 19.05, 19.7]
for i, ts in enumerate(PLAYER):
    pan = 0.08 * (-1 if i % 2 else 1)
    place(footstep(0.55, twig=(i in (3, 10))), ts, pan, 0.42, 1.0)

# creature steps: heavier, irregular, off to the sides, moving in space
CREATURE = [
    # t, pan, dist, gain, twig
    (1.35, -0.75, 9.0, 0.55, False),
    (2.55, -0.70, 8.0, 0.60, True),
    (3.62, -0.85, 6.0, 0.70, True),   # just before the hand
    # matching the player's steps 6.55.. then stopping
    (6.62, 0.55, 6.5, 0.62, False),
    (7.22, 0.50, 5.8, 0.66, False),
    (7.83, 0.42, 5.2, 0.70, True),
    (8.30, 0.35, 4.8, 0.72, False),   # then it stops while the player takes one more
    # slow steps near the low eyes
    (9.9, 0.30, 6.0, 0.45, False),
    (10.7, 0.25, 5.5, 0.48, True),
    # look back: something behind
    (14.3, 0.25, 6.0, 0.55, False),
    (15.1, 0.15, 5.5, 0.58, True),
    # dark walk
    (18.1, -0.6, 8.0, 0.5, False),
    (19.35, -0.5, 6.5, 0.55, True),
    # close, before the glimpse
    (22.75, 0.2, 3.5, 0.7, False),
    (23.45, 0.1, 2.8, 0.8, True),
    (24.35, 0.05, 2.2, 0.9, False),   # the lurch
]
for ts, pan, dist, g, tw in CREATURE:
    place(footstep(1.0, twig=tw), ts, pan, g, dist)

place(twig_snap(), 3.45, -0.9, 0.85, 4.0)

# crossing: fast rush of leaves left to right
def rush():
    dur = 0.9
    n = int(SR * dur)
    t = np.arange(n) / SR
    x = fft_filter(noise(n), lo=500, hi=3800, slope=2)
    env = np.sin(np.pi * t / dur) ** 1.2
    return x * env
n_r = int(SR * 0.9)
rush_sig = rush()
# sweep pan by placing short slices
for k in range(9):
    a = int(k * n_r / 9)
    b = int((k + 1) * n_r / 9)
    seg = rush_sig[a:b] * np.hanning(b - a) ** 0.3
    pan = -0.9 + 1.8 * (k + 0.5) / 9
    place(seg, 11.62 + a / SR, pan, 0.55, 5.0)
for k, ts in enumerate([11.66, 11.84, 12.03, 12.21]):
    place(footstep(0.8, twig=(k == 2)), ts, -0.7 + 0.45 * k, 0.55, 5.5)


# ---------------------------------------------------------------- breathing / growl
def breath(dur, growl=0.5):
    n = int(SR * dur)
    t = np.arange(n) / SR
    inhale = np.sin(np.pi * np.clip(t / (dur * 0.42), 0, 1)) ** 1.3
    exhale = np.where(t > dur * 0.5, np.sin(np.pi * np.clip((t - dur * 0.5) / (dur * 0.5), 0, 1)) ** 1.1, 0)
    air_in = fft_filter(noise(n), lo=400, hi=2200, slope=2) * inhale * 0.55
    air_out = fft_filter(noise(n), lo=250, hi=1600, slope=2) * exhale * 0.8
    # low growl: pulse train around 55-70 Hz through a couple of resonances
    f0 = 58 + 6 * np.sin(2 * np.pi * 0.7 * t)
    ph = np.cumsum(f0) / SR
    pulse = 2 * (ph - np.floor(ph)) - 1
    g = fft_filter(pulse, lo=45, hi=420, slope=2)
    g = g + 0.5 * fft_filter(pulse, lo=180, hi=520, slope=3)
    rasp = 0.7 + 0.3 * np.sin(2 * np.pi * 23 * t)
    growl_sig = g * exhale * rasp * growl * 1.4
    return air_in + air_out + growl_sig

place(breath(2.2, 0.35), 9.0, 0.28, 0.22, 5.0)
place(breath(2.6, 0.55), 14.0, 0.2, 0.34, 3.5)     # behind the player
place(breath(1.8, 0.4), 18.9, -0.5, 0.22, 6.0)
place(breath(2.4, 0.8), 22.45, 0.1, 0.55, 2.2)     # close, before the glimpse
place(breath(1.1, 1.0), 23.7, 0.05, 0.6, 1.8)


# ---------------------------------------------------------------- heartbeat
def thump(f=46.0, dur=0.28):
    n = int(SR * dur)
    t = np.arange(n) / SR
    ff = f * (1.25 - 0.35 * np.minimum(t / 0.06, 1))
    return np.sin(2 * np.pi * np.cumsum(ff) / SR) * np.exp(-t * 16) * (1 - np.exp(-t * 400))

hb_t = 8.0
while hb_t < 24.7:
    prog = np.clip((hb_t - 8.0) / 16.0, 0, 1)
    level = 0.05 + 0.30 * prog ** 1.6
    if 20.2 <= hb_t < 22.4:
        level *= 1.35
    place(thump(44), hb_t, 0.0, level, 1.0)
    place(thump(52, 0.22), hb_t + 0.19 - 0.05 * prog, 0.0, level * 0.7, 1.0)
    hb_t += 0.92 - 0.40 * prog


# ---------------------------------------------------------------- reveal sting
def sting():
    dur = 1.25
    n = int(SR * dur)
    t = np.arange(n) / SR
    # sharp but short transient
    crack = fft_filter(noise(n), lo=900, hi=6500, slope=2) * np.exp(-t * 60) * 0.9
    # low impact
    f = 70 * (1.6 - 0.7 * np.minimum(t / 0.25, 1))
    boom = np.sin(2 * np.pi * np.cumsum(f) / SR) * np.exp(-t * 3.2) * 1.1
    # dissonant bowed cluster, fast attack
    cluster = np.zeros(n)
    for fr, a in [(311, 0.5), (330, 0.45), (466, 0.35), (622, 0.25), (659, 0.22), (1245, 0.12)]:
        vib = 1 + 0.006 * np.sin(2 * np.pi * 5.5 * t + fr)
        cluster += a * np.sin(2 * np.pi * fr * vib * t + rng.uniform(0, 6))
    bow_noise = fft_filter(noise(n), lo=1500, hi=5000) * 0.15
    env = np.minimum(t / 0.012, 1.0) * np.exp(-t * 2.6)
    cluster = (cluster + bow_noise) * env
    return crack + boom + cluster * 0.55

place(sting(), 23.75, 0.0, 0.95, 1.0)

# ---------------------------------------------------------------- master
mix = np.stack([L, R], axis=1)
# gentle fades
fade_in = np.clip(t_all / 0.6, 0, 1)
fade_out = np.clip((DUR - t_all) / 0.5, 0, 1)
mix *= (fade_in * fade_out)[:, None]
# remove DC
mix -= mix.mean(axis=0, keepdims=True)
# soft saturation only on peaks above 0.8 of current peak, light
peak = np.max(np.abs(mix))
mix = mix / peak * 0.9

pcm = (np.clip(mix, -1, 1) * 32767).astype(np.int16)
with wave.open("/workspace/horror-kit-src/mist_clip_v2_audio_raw.wav", "wb") as w:
    w.setnchannels(2)
    w.setsampwidth(2)
    w.setframerate(SR)
    w.writeframes(pcm.tobytes())
print("wrote raw", peak)
