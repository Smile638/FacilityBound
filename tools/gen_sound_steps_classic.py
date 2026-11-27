#!/usr/bin/env python3
"""Authoring helper (Nov 2026, item 36): the survivor's CLASSIC walk / sprint footstep.
One sound on every floor (no per-surface flavour): a short heel-strike thud + a crisp toe / sole
click ~30 ms later, ~150 ms envelope, body in the low mids (150-400 Hz), little high-end snap,
no noise tail.
Source: Kenney "Impact Sounds" 1.0 (CC0, www.kenney.nl) footstep_concrete_000/001/003/004.ogg,
kept in tools/assets_src/kenney_impact_sounds/ with its License.txt. Each variant = the Kenney
step (heel) + a toe click made from the same step (high-passed ~1.1 kHz, pitched up, lowered),
then a gentle low-pass (~6 kHz) and a short exponential fade so nothing rings on.
  step_classic_walk_1..4 : heel + toe click 32 ms later at -11 dB
  step_classic_run_1..4  : the same steps, toe 24 ms later at -7 dB, a light 2-4 kHz lift,
                           trimmed shorter; ~2 dB louder than the walk (plus the run trim)
Loudness is matched to the old step_walk_concrete / step_run_concrete families (first 150 ms RMS)
so gameplay audibility does not change. 22.05 kHz 16-bit mono. Needs ffmpeg (decodes the ogg).
Patches res://audio/sound_set.tres (streams + trims + jitter). Sfx alternates L/R pitch itself.
Bass fix (Nov 23 2026): the heel is high-passed at HEEL_HP_HZ (two 2nd-order passes) before the
toe click is mixed in - the raw Kenney heels carried 2-4 dB more sub-100 Hz rumble on some variants
(walk_2 / walk_3 / run_2), so alternate steps sounded boomy. Then each variant's 40-100 Hz share is
nudged to the same LOW_TARGET_DB (peaking EQ at 70 Hz) so the four variants match within < 1.5 dB."""
import os, re, subprocess, wave, glob
import numpy as np

SR = 22050
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "audio", "sfx")
SRC = os.path.join(ROOT, "tools", "assets_src", "kenney_impact_sounds")
HEEL_HP_HZ = 110.0
LOW_TARGET_DB = -16.0  # 40-100 Hz energy relative to the whole step (dB)
FILES = ["footstep_concrete_000.ogg", "footstep_concrete_001.ogg", "footstep_concrete_003.ogg", "footstep_concrete_004.ogg"]


def biquad(x, kind, f0, q=0.707, gain_db=0.0):
    w0 = 2 * np.pi * f0 / SR
    c, s = np.cos(w0), np.sin(w0)
    al = s / (2 * q)
    if kind == "lp":
        b = [(1 - c) / 2, 1 - c, (1 - c) / 2]; a = [1 + al, -2 * c, 1 - al]
    elif kind == "hp":
        b = [(1 + c) / 2, -(1 + c), (1 + c) / 2]; a = [1 + al, -2 * c, 1 - al]
    else:  # peaking
        A = 10 ** (gain_db / 40)
        b = [1 + al * A, -2 * c, 1 - al * A]; a = [1 + al / A, -2 * c, 1 - al / A]
    b = [v / a[0] for v in b]; a1, a2 = a[1] / a[0], a[2] / a[0]
    y = np.zeros(len(x)); x1 = x2 = y1 = y2 = 0.0
    for i, v in enumerate(x):
        o = b[0] * v + b[1] * x1 + b[2] * x2 - a1 * y1 - a2 * y2
        x2, x1, y2, y1 = x1, v, y1, o
        y[i] = o
    return y


def decode(path):
    raw = subprocess.run(["ffmpeg", "-v", "error", "-i", path, "-ac", "1", "-ar", str(SR), "-f", "s16le", "-"],
                         check=True, capture_output=True).stdout
    return np.frombuffer(raw, np.int16).astype(np.float64) / 32768.0


def read_wav(path):
    w = wave.open(path)
    return np.frombuffer(w.readframes(w.getnframes()), np.int16).astype(np.float64) / 32768.0


def rms150(x):
    seg = x[: int(0.15 * SR)]
    return 20 * np.log10(np.sqrt(np.mean(seg ** 2)) + 1e-12)


def resample(x, ratio):  # ratio > 1 = higher pitch / shorter
    n = int(len(x) / ratio)
    return np.interp(np.arange(n) * ratio, np.arange(len(x)), x)


def make(heel, run, k):
    heel = heel - np.mean(heel)
    start = int(np.argmax(np.abs(heel) > 0.02 * np.max(np.abs(heel))))
    heel = heel[max(0, start - 20):]
    toe = biquad(heel, "hp", 1100.0)  # toe click from the raw heel (high-passed anyway)
    toe = biquad(toe, "hp", 1100.0)
    toe = resample(toe, 1.18 + 0.03 * k)[: int(0.05 * SR)]
    toe *= np.exp(-np.arange(len(toe)) / (0.012 * SR))
    L = int((0.13 if run else 0.16) * SR)
    y = np.zeros(L)
    h = biquad(biquad(heel, "hp", HEEL_HP_HZ), "hp", HEEL_HP_HZ)[:L]  # tame the sub-100 Hz heel rumble
    y[: len(h)] += h
    d = int((0.024 if run else 0.032) * SR)
    g = 10 ** ((-7.0 if run else -11.0) / 20) * np.max(np.abs(h)) / (np.max(np.abs(toe)) + 1e-9)
    t = toe[: max(0, L - d)] * g
    y[d: d + len(t)] += t
    if run:
        y = biquad(y, "peak", 3000.0, q=0.9, gain_db=3.0)
    y = biquad(y, "lp", 6000.0)
    # envelope: no tail - fade the last 60 % exponentially, 3 ms in
    n = np.arange(L)
    env = np.ones(L)
    f0 = int(L * 0.4)
    env[f0:] = np.exp(-(n[f0:] - f0) / (0.022 * SR))
    env[: int(0.003 * SR)] = np.linspace(0, 1, int(0.003 * SR))
    return balance_low(y * env)


def low_share(x):
    """40-100 Hz energy relative to the whole sound, dB (FFT zero-padded to 1 s)."""
    n = max(len(x), SR)
    p = np.abs(np.fft.rfft(x, n)) ** 2
    f = np.fft.rfftfreq(n, 1.0 / SR)
    return 10 * np.log10(p[(f >= 40) & (f < 100)].sum() + 1e-20) - 10 * np.log10(p.sum() + 1e-20)


def balance_low(y):
    """Peaking EQ at 70 Hz until the 40-100 Hz share sits at LOW_TARGET_DB (+-0.25 dB)."""
    for _ in range(6):
        err = LOW_TARGET_DB - low_share(y)
        if abs(err) < 0.25:
            break
        y = biquad(y, "peak", 70.0, q=0.7, gain_db=float(np.clip(err, -9.0, 9.0)))
    return y


def save(name, x, target_db, peak=0.92):
    x = x * 10 ** ((target_db - rms150(x)) / 20)
    m = np.max(np.abs(x))
    if m > peak:
        x = x / m * peak
    with wave.open(os.path.join(OUT, name + ".wav"), "wb") as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR)
        w.writeframes((x * 32767).astype(np.int16).tobytes())


if __name__ == "__main__":
    ref_walk = np.mean([rms150(read_wav(f)) for f in glob.glob(os.path.join(OUT, "step_walk_concrete_*.wav"))])
    ref_run = np.mean([rms150(read_wav(f)) for f in glob.glob(os.path.join(OUT, "step_run_concrete_*.wav"))])
    names = []
    for k, fn in enumerate(FILES, 1):
        src = decode(os.path.join(SRC, fn))
        save("step_classic_walk_%d" % k, make(src, False, k), ref_walk)
        save("step_classic_run_%d" % k, make(src, True, k), ref_run + 2.0)
        names += ["step_classic_walk_%d" % k, "step_classic_run_%d" % k]
    print("reference rms150 walk %.1f dB run %.1f dB" % (ref_walk, ref_run))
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
    for key, fam, val in (("volume_db", "step_classic_walk", "-10.0"), ("volume_db", "step_classic_run", "-4.0"),
                          ("pitch_jitter", "step_classic_walk", "0.03"), ("pitch_jitter", "step_classic_run", "0.03")):
        i = src.index(key + " = Dictionary"); j = src.index("\n})", i)
        if '"%s":' % fam not in src[i:j]:
            src = src[:j] + ',\n"%s": %s' % (fam, val) + src[j:]
    open(tres, "w").write(src)
    print("wrote", names, "new in tres:", new)
