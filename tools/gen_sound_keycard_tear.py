#!/usr/bin/env python3
"""Authoring helper (Nov 2026, item 31): the monster TEARING OPEN a keycard door.
Old: "pry" played metal_creak (a raw saw-wave creak: buzzy highs, hard peaks). metal_creak.wav is
left untouched; the pry now plays its own family keycard_tear_<n> (3 variants):
  low impact thump (pitch-dropping sine body + low-passed noise burst)
  + metal groan / bend (inharmonic partials bending down, gentle saturation, band-limited)
  + short debris rattle (sparse filtered grains, decaying).
Smooth envelopes, everything low-passed (~5 kHz) to drop the harsh highs, soft-clipped peaks,
RMS-matched so in-game loudness (with its trim) sits at the old pry level minus ~1 dB.
22.05 kHz 16-bit mono, made here (CC0). Patches res://audio/sound_set.tres (streams + trim + jitter)."""
import os, re, wave
import numpy as np

SR = 22050
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "audio", "sfx")


def biquad(x, kind, f0, q=0.707):
    w0 = 2 * np.pi * f0 / SR
    c, s = np.cos(w0), np.sin(w0)
    al = s / (2 * q)
    if kind == "lp":
        b = [(1 - c) / 2, 1 - c, (1 - c) / 2]
    elif kind == "hp":
        b = [(1 + c) / 2, -(1 + c), (1 + c) / 2]
    else:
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


def tear(seed, L=1.05):
    rng = np.random.default_rng(seed)
    n = int(SR * L); tt = np.arange(n) / SR
    # 1) low impact thump: 58 -> 38 Hz body with a short low-passed noise punch
    f = 38 + 22 * np.exp(-tt / 0.06) * rng.uniform(0.9, 1.1)
    body = np.sin(2 * np.pi * np.cumsum(f) / SR) * env(n, 0.004, 0.16)
    punch = biquad(rng.uniform(-1, 1, n), "lp", 260) * env(n, 0.002, 0.05) * 3.0
    thump = body * 0.9 + punch
    # 2) metal groan: inharmonic partials bending down, slow wobble, swelling then fading
    base = rng.uniform(95, 125)
    groan = np.zeros(n)
    bend = 1.0 - 0.18 * np.clip((tt - 0.05) / 0.7, 0, 1) ** 1.5
    wob = 1.0 + 0.012 * np.sin(2 * np.pi * rng.uniform(5, 8) * tt)
    for ratio, amp in [(1.0, 1.0), (1.47, 0.6), (2.31, 0.45), (3.12, 0.3), (4.4, 0.18)]:
        ph = np.cumsum(base * ratio * bend * wob) / SR * 2 * np.pi + rng.uniform(0, 6.28)
        groan += np.sin(ph) * amp
    g_env = np.clip((tt - 0.02) / 0.12, 0, 1) * np.exp(-np.maximum(tt - 0.25, 0) / 0.32)
    groan = np.tanh(groan * 0.9) * g_env
    groan = biquad(biquad(groan, "lp", 2600), "hp", 70)
    # a little scrape texture riding the groan
    scrape = biquad(biquad(rng.uniform(-1, 1, n), "bp", base * 6, 2.0), "lp", 2500) * g_env * 0.6
    # 3) debris rattle: sparse grains after the hit
    rattle = np.zeros(n)
    for _ in range(rng.integers(12, 18)):
        t0 = rng.uniform(0.06, 0.6)
        gl = int(SR * rng.uniform(0.008, 0.025))
        g = rng.uniform(-1, 1, gl) * np.hanning(gl) * np.exp(-(t0 - 0.06) / 0.25)
        i0 = int(SR * t0)
        rattle[i0:i0 + gl] += g[:max(0, n - i0)] * rng.uniform(0.3, 1.0)
    rattle = biquad(biquad(rattle, "bp", rng.uniform(1600, 2400), 1.2), "lp", 4500) * 3.5
    x = thump * 0.8 + groan * 1.0 + scrape + rattle
    x = biquad(x, "lp", 5000)            # cut the harsh top
    x = np.tanh(x * 1.2) / 1.2            # soft-clip the peaks
    fo = int(SR * 0.08); x[-fo:] *= np.linspace(1, 0, fo) ** 2
    fi = int(SR * 0.002); x[:fi] *= np.linspace(0, 1, fi)
    return x


def save(name, x, rms_db, peak=0.8):
    x = np.asarray(x, dtype=np.float64); x -= np.mean(x)
    r = np.sqrt(np.mean(x ** 2)) or 1.0
    x = x * (10 ** (rms_db / 20) / r)
    m = np.max(np.abs(x)) or 1.0
    if m > peak:
        x = x / m * peak
    with wave.open(os.path.join(OUT, name + ".wav"), "wb") as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR)
        w.writeframes((x * 32767).astype(np.int16).tobytes())
    return x


if __name__ == "__main__":
    names = []
    for k, seed in enumerate([71, 72, 73], 1):
        save("keycard_tear_%d" % k, tear(seed), -15.5)
        names.append("keycard_tear_%d" % k)
    tres = os.path.join(ROOT, "audio", "sound_set.tres")
    src = open(tres).read()
    have = set(re.findall(r'path="res://audio/sfx/([^"]+)\.wav"', src))
    new = [w for w in names if w not in have]
    nid = max(int(i) for i in re.findall(r'id="s(\d+)"', src)) + 1
    ext, ent = [], []
    for w in new:
        ext.append('[ext_resource type="AudioStream" path="res://audio/sfx/%s.wav" id="s%d"]' % (w, nid))
        ent.append('"%s": ExtResource("s%d")' % (w, nid)); nid += 1
    if new:
        last = list(re.finditer(r'\[ext_resource[^\n]*\n', src))[-1]
        src = src[:last.end()] + "\n".join(ext) + "\n" + src[last.end():]
        i = src.index("streams = Dictionary"); j = src.index("\n})", i)
        src = src[:j] + ",\n" + ",\n".join(ent) + src[j:]
        src = re.sub(r"load_steps=\d+", "load_steps=%d" % (len(re.findall(r"\[ext_resource", src)) + 1), src)
    for key, val in (("volume_db", "-2.0"), ("pitch_jitter", "0.05")):
        i = src.index(key + " = Dictionary"); j = src.index("\n})", i)
        if '"keycard_tear":' not in src[i:j]:
            src = src[:j] + ',\n"keycard_tear": ' + val + src[j:]
    open(tres, "w").write(src)
    print("wrote", names, "new in tres:", new)
