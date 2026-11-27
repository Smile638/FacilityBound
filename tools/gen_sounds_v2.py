#!/usr/bin/env python3
"""Authoring helper, sound pass v2 (Nov 2026). Synthesises ONLY the sounds the v2 audit judged weak
(the rest of res://audio/sfx/ from gen_sounds.py is kept as-is - re-running gen_sounds.py would
overwrite dash / keycard_beep / exit_alarm with the old versions, so run this afterwards).
  - footsteps by surface (tile / concrete / asphalt / metal) x speed (walk / run / crouch), 4 variants each,
    plus crawl scuffs: step_<speed>_<surface>_<n>.wav, step_crawl_<n>.wav
  - monster footsteps, 4 variants: hunter_step_<n>.wav (heavy thud + talon clicks + debris)
  - dash.wav (whoosh with body: swept band-pass noise + low rush), keycard_beep.wav (band-limited
    two-tone, no clicks), exit_alarm.wav (same tones, de-clicked envelopes)
Then patches res://audio/sound_set.tres so every new file is listed (variants share the base trim).
`python3 tools/gen_sounds_v2.py --only-hunter-steps` regenerates only hunter_step_1..4.wav.
22.05 kHz, 16-bit mono. Made here, CC0."""
import os, re, sys, wave
import numpy as np

SR = 22050
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "audio", "sfx")
rng = np.random.default_rng(20261116)


def t(sec): return np.arange(int(SR * sec)) / SR
def noise(sec): return rng.uniform(-1, 1, int(SR * sec))


def biquad(x, kind, f0, q=0.707):
    """RBJ cookbook biquad (lp / hp / bp), direct form I."""
    w0 = 2 * np.pi * f0 / SR
    c, s = np.cos(w0), np.sin(w0)
    al = s / (2 * q)
    if kind == "lp":
        b = [(1 - c) / 2, 1 - c, (1 - c) / 2]
    elif kind == "hp":
        b = [(1 + c) / 2, -(1 + c), (1 + c) / 2]
    else:  # band-pass, 0 dB peak
        b = [al, 0.0, -al]
    a = [1 + al, -2 * c, 1 - al]
    b = [v / a[0] for v in b]; a1, a2 = a[1] / a[0], a[2] / a[0]
    y = np.zeros(len(x)); x1 = x2 = y1 = y2 = 0.0
    for i, v in enumerate(x):
        o = b[0] * v + b[1] * x1 + b[2] * x2 - a1 * y1 - a2 * y2
        x2, x1, y2, y1 = x1, v, y1, o
        y[i] = o
    return y


def env(n, attack, decay):
    x = np.arange(n) / SR
    return np.clip(x / max(attack, 1e-4), 0, 1) * np.exp(-np.maximum(x - attack, 0) / max(decay, 1e-4))


def at(x, off, total):
    out = np.zeros(int(SR * total)); o = int(SR * off)
    out[o:o + len(x)] += x[:max(0, len(out) - o)]
    return out


def mode(f, dec, sec, amp=1.0):
    return np.sin(2 * np.pi * f * t(sec) + rng.uniform(0, 6.28)) * env(int(SR * sec), 0.0005, dec) * amp


def save(name, x, rms_db=None, peak=0.92):
    x = np.asarray(x, dtype=np.float64)
    x -= np.mean(x)
    fi = min(len(x), int(SR * 0.0015)); x[:fi] *= np.linspace(0, 1, fi)
    fo = min(len(x), int(SR * 0.006)); x[-fo:] *= np.linspace(1, 0, fo)
    if rms_db is not None:  # loudness-match the sound it replaces (keeps the mix balance)
        r = np.sqrt(np.mean(x ** 2)) or 1.0
        x = x * (10 ** (rms_db / 20) / r)
    m = np.max(np.abs(x)) or 1.0
    if m > peak:
        x = x / m * peak
    with wave.open(os.path.join(OUT, name + ".wav"), "wb") as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR)
        w.writeframes((x * 32767).astype(np.int16).tobytes())
    return name


HUNTER_STEP_LEN = 0.26        # s: shorter than the fastest sprint step (~0.29 s) - no overlap
HUNTER_STEP_HP_HZ = 48.0      # clean low cut under the thud
HUNTER_STEP_LOW_DB = -5.0     # 40-100 Hz share of every variant (dB re whole sound)
HUNTER_STEP_RMS = -14.9 + 10 * np.log10(0.5 / HUNTER_STEP_LEN)  # same energy as the old 0.5 s files


def _legacy_hunter_step_draws():
    """Consume exactly what the old hunter_step loop drew from `rng` (keeps later sounds identical)."""
    n = int(SR * 0.5)
    rng.uniform(58, 72)
    noise(0.5)
    for c in range(rng.integers(2, 4)):
        noise(0.02); rng.uniform(3000, 4500); rng.uniform(0.01, 0.07)
    noise(0.5); rng.uniform(0, 1, n)


def _peak(x, f0, gain_db, q=0.7):
    """RBJ peaking EQ."""
    w0 = 2 * np.pi * f0 / SR
    c, s_ = np.cos(w0), np.sin(w0)
    al = s_ / (2 * q); A = 10 ** (gain_db / 40)
    b = [1 + al * A, -2 * c, 1 - al * A]; a = [1 + al / A, -2 * c, 1 - al / A]
    b = [v / a[0] for v in b]; a1, a2 = a[1] / a[0], a[2] / a[0]
    y = np.zeros(len(x)); x1 = x2 = y1 = y2 = 0.0
    for i, v in enumerate(x):
        o = b[0] * v + b[1] * x1 + b[2] * x2 - a1 * y1 - a2 * y2
        x2, x1, y2, y1 = x1, v, y1, o
        y[i] = o
    return y


def _band_share(x, lo, hi):
    n = max(len(x), SR)
    p = np.abs(np.fft.rfft(x, n)) ** 2
    f = np.fft.rfftfreq(n, 1.0 / SR)
    return 10 * np.log10(p[(f >= lo) & (f < hi)].sum() + 1e-20) - 10 * np.log10(p.sum() + 1e-20)


def monster_steps():
    """hunter_step_1..4: tight low thud (fixed 62 -> 46 Hz, 45 ms decay) + a mid impact (floor
    slap / body, 150-900 Hz) + talon clicks + grit, 0.26 s long, high-passed at 48 Hz, and every
    variant's 40-100 Hz share matched to HUNTER_STEP_LOW_DB (peaking EQ at 65 Hz) so no step booms
    louder than the next. Own rng: the variants differ only in the mids / clicks / grit."""
    hr = np.random.default_rng(20261123)
    L = HUNTER_STEP_LEN
    n = int(SR * L)
    out = []
    for k in range(1, 5):
        thud = np.sin(2 * np.pi * np.cumsum(np.linspace(62.0, 46.0, n)) / SR) * env(n, 0.002, 0.045) * 1.2
        body = biquad(hr.uniform(-1, 1, n), "bp", hr.uniform(150, 190), 0.9) * env(n, 0.001, 0.035) * 1.6
        slap = biquad(hr.uniform(-1, 1, n), "lp", 900) * env(n, 0.001, 0.022) * 0.9
        x = thud + body + slap
        for c in range(int(hr.integers(2, 4))):  # talons clicking just after the weight lands
            ck = biquad(hr.uniform(-1, 1, int(SR * 0.02)), "bp", hr.uniform(3000, 4500), 2.5) \
                * env(int(SR * 0.02), 0.0003, 0.003) * 0.5
            x += at(ck, hr.uniform(0.01, 0.06), L)
        x += biquad(hr.uniform(-1, 1, n) * (hr.uniform(0, 1, n) < 0.05), "hp", 2000) * env(n, 0.015, 0.05) * 0.25
        x = biquad(biquad(x, "hp", HUNTER_STEP_HP_HZ), "hp", HUNTER_STEP_HP_HZ)
        for _ in range(6):  # match the 40-100 Hz share across variants
            err = HUNTER_STEP_LOW_DB - _band_share(x, 40, 100)
            if abs(err) < 0.2:
                break
            x = _peak(x, 65.0, float(np.clip(err, -9.0, 9.0)))
        x *= np.minimum(1.0, (L - np.arange(n) / SR) / 0.03)  # fully silent by the end (no tail)
        out.append(save("hunter_step_%d" % k, x, HUNTER_STEP_RMS))
    return out


if "--only-hunter-steps" in sys.argv:  # regenerate just hunter_step_1..4 (no other file touched)
    print("wrote", monster_steps())
    sys.exit(0)

written = []

# ---------------------------------------------------------------- survivor footsteps
# heel strike + toe roll; the surface sets the colour of the transient, the body and the tail
SURF = {
    #           click band (Hz, Q), click decay, body Hz, body decay, grit, tail decay, modes
    "tile":     dict(cf=3200, cq=1.4, cd=0.006, bf=150, bd=0.018, grit=0.10, td=0.020, modes=[]),
    "concrete": dict(cf=1700, cq=0.9, cd=0.010, bf=105, bd=0.026, grit=0.35, td=0.040, modes=[]),
    "asphalt":  dict(cf=1100, cq=0.7, cd=0.012, bf=90, bd=0.024, grit=0.85, td=0.060, modes=[]),
    "metal":    dict(cf=2400, cq=1.0, cd=0.008, bf=130, bd=0.020, grit=0.20, td=0.030,
                     modes=[(410, 0.09), (980, 0.07), (1530, 0.05), (2650, 0.035)]),
}
SPEED = {  # gap heel->toe, strength, toe share, length, rms target (dB, = the old file's)
    "walk":   dict(gap=(0.045, 0.07), amp=1.0, toe=0.55, L=0.24, rms=-22.2),
    "run":    dict(gap=(0.018, 0.032), amp=1.4, toe=0.35, L=0.20, rms=-18.4),
    "crouch": dict(gap=(0.07, 0.11), amp=0.45, toe=0.8, L=0.26, rms=-28.2),
}


def strike(sp, amp, sec):
    n = int(SR * sec)
    sh = rng.uniform(0.85, 1.18)
    click = biquad(noise(sec), "bp", sp["cf"] * sh, sp["cq"]) * env(n, 0.0006, sp["cd"] * rng.uniform(0.8, 1.25)) * 2.2
    body = np.sin(2 * np.pi * sp["bf"] * sh * t(sec)) * env(n, 0.0015, sp["bd"]) * 0.8
    g = noise(sec) * (rng.uniform(0, 1, n) < 0.12)  # sparse grains = grit / sand under the sole
    grit = biquad(g, "hp", 1500) * env(n, 0.003, sp["td"]) * sp["grit"] * 1.6
    x = click + body + grit
    for f, d in sp["modes"]:
        x += mode(f * rng.uniform(0.97, 1.03), d * rng.uniform(0.8, 1.2), sec, 0.35)
    return x * amp


for speed, sv in SPEED.items():
    for surf, sp in SURF.items():
        for k in range(1, 5):
            L = sv["L"] + (0.08 if surf == "metal" else 0.0)
            heel = strike(sp, sv["amp"] * rng.uniform(0.85, 1.1), L)
            toe = strike(sp, sv["amp"] * sv["toe"] * rng.uniform(0.7, 1.1), L)
            if speed == "crouch":  # rolled, careful: soften the transient
                heel = biquad(heel, "lp", 1800); toe = biquad(toe, "lp", 1600)
            x = at(heel, 0.0, L) + at(toe, rng.uniform(*sv["gap"]), L)
            if speed == "run":  # a bit of scuff as the foot pushes off
                x += at(biquad(noise(0.06), "bp", 2200, 0.8) * env(int(SR * 0.06), 0.01, 0.02) * 0.25, 0.03, L)
            written.append(save("step_%s_%s_%d" % (speed, surf, k), x, sv["rms"]))

# crawl (under covers): hand pat + knee scuff + cloth rustle, quiet
for k in range(1, 5):
    L = 0.42
    pat = biquad(noise(0.05), "bp", 900 * rng.uniform(0.8, 1.2), 0.8) * env(int(SR * 0.05), 0.001, 0.012)
    rustle = biquad(noise(0.3), "bp", 2600 * rng.uniform(0.8, 1.2), 0.6) * np.sin(np.linspace(0, np.pi, int(SR * 0.3))) ** 2 * 0.35
    knee = biquad(noise(0.08), "lp", 500) * env(int(SR * 0.08), 0.004, 0.025) * 1.4
    x = at(pat, 0.0, L) + at(rustle, 0.04, L) + at(knee, rng.uniform(0.14, 0.2), L)
    written.append(save("step_crawl_%d" % k, x, -28.0))

# ---------------------------------------------------------------- monster footsteps
# Re-voiced Nov 23 2026 (see monster_steps): the old 0.5 s pure 58-72 -> 34 Hz sine sweep was
# ~27 dB more bass than highs, two variants sat 6-8.5 dB hotter at 65 Hz and at sprint pace
# (0.29-0.36 s per step) the tails overlapped and beat. This keeps the shared rng sequence of the
# old section so every sound generated after it (dash, beeps, alarm) comes out bit-identical.
for k in range(1, 5):
    _legacy_hunter_step_draws()
written += monster_steps()

# ---------------------------------------------------------------- dash whoosh
L = 0.75; n = int(SR * L); tt = t(L)
shape = np.sin(np.clip(tt / L, 0, 1) * np.pi) ** 1.6
nz = noise(L)
# band-pass whose centre sweeps up then down (air rushing past), done in 30 ms blocks
blk = int(SR * 0.03); y = np.zeros(n)
for s0 in range(0, n, blk):
    u = s0 / n
    fc = 350 + 1700 * np.sin(np.pi * min(1.0, u * 1.1)) ** 2
    seg = biquad(nz[max(0, s0 - 256):s0 + blk], "bp", fc, 0.9)
    y[s0:s0 + blk] = seg[-len(y[s0:s0 + blk]):]
rush = biquad(noise(L), "lp", 180) * 2.0
tear = biquad(noise(L), "hp", 4000) * 0.15
x = (y * 1.6 + rush * 0.8 + tear) * shape
written.append(save("dash", x, -19.0))

# ---------------------------------------------------------------- keycard reader beep
def bl_square(f, sec, harm=(1, 3, 5, 7)):
    return sum(np.sin(2 * np.pi * f * h * t(sec)) / h for h in harm)


def gate(sec, a=0.004, r=0.012):
    n = int(SR * sec); e = np.ones(n)
    na, nr = int(SR * a), int(SR * r)
    e[:na] = np.linspace(0, 1, na); e[-nr:] = np.linspace(1, 0, nr)
    return e

b1 = bl_square(1400, 0.08) * gate(0.08)
b2 = bl_square(1870, 0.1) * gate(0.1)
written.append(save("keycard_beep", at(b1, 0, 0.3) + at(b2, 0.1, 0.3), -12.0, 0.5))

# ---------------------------------------------------------------- exit alarm (same two tones, no clicks)
a1 = biquad(bl_square(620, 0.35, (1, 3, 5, 7, 9)), "lp", 3500) * gate(0.35, 0.006, 0.02)
a2 = biquad(bl_square(470, 0.35, (1, 3, 5, 7, 9)), "lp", 3500) * gate(0.35, 0.006, 0.02)
written.append(save("exit_alarm", at(a1, 0, 0.8) + at(a2, 0.4, 0.8), -9.0, 0.5))

# ---------------------------------------------------------------- sound_set.tres
tres = os.path.join(ROOT, "audio", "sound_set.tres")
src = open(tres).read()
have = set(re.findall(r'path="res://audio/sfx/([^"]+)\.wav"', src))
new = [w for w in sorted(set(written)) if w not in have]
ids = [int(i) for i in re.findall(r'id="s(\d+)"', src)]
nid = max(ids) + 1
ext, ent = [], []
for w in new:
    ext.append('[ext_resource type="AudioStream" path="res://audio/sfx/%s.wav" id="s%d"]' % (w, nid))
    ent.append('"%s": ExtResource("s%d")' % (w, nid))
    nid += 1
if new:
    last_ext = list(re.finditer(r'\[ext_resource[^\n]*\n', src))[-1]
    src = src[:last_ext.end()] + "\n".join(ext) + "\n" + src[last_ext.end():]
    i = src.index("streams = Dictionary")
    j = src.index("\n})", i)
    src = src[:j] + ",\n" + ",\n".join(ent) + src[j:]
    src = re.sub(r"load_steps=\d+", "load_steps=%d" % (len(re.findall(r"\[ext_resource", src)) + 1), src)
    open(tres, "w").write(src)
print("wrote %d sounds, %d new in sound_set.tres" % (len(written), len(new)))
