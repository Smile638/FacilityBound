#!/usr/bin/env python3
"""Authoring helper: synthesises every sound effect in res://audio/sfx/ with numpy (made here, CC0).
Re-run to regenerate; tweak the recipes below. 22.05 kHz, 16-bit mono WAV.
Sound pass v2: dash / keycard_beep / exit_alarm and the footstep / monster-step variants now come
from tools/gen_sounds_v2.py - run it AFTER this script (this one still writes the old versions)."""
import os, wave
import numpy as np
SR = 22050
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "audio", "sfx")
os.makedirs(OUT, exist_ok=True)
rng = np.random.default_rng(3)

def t(sec): return np.arange(int(SR * sec)) / SR
def noise(sec): return rng.uniform(-1, 1, int(SR * sec))
def env(n_or_sig, attack, decay):
    n = len(n_or_sig); x = np.arange(n) / SR
    a = np.clip(x / max(attack, 1e-4), 0, 1)
    return a * np.exp(-np.maximum(x - attack, 0) / max(decay, 1e-4))
def lowpass(x, k):  # crude moving-average lowpass, k samples
    if k <= 1: return x
    return np.convolve(x, np.ones(k) / k, mode="same")
def highpass(x, k): return x - lowpass(x, k)
def bandpass(x, lo_k, hi_k): return lowpass(highpass(x, lo_k), hi_k)
def tone(freq, sec, kind="sine", phase=0.0):
    tt = t(sec)
    ph = 2 * np.pi * np.cumsum(np.broadcast_to(freq, tt.shape)) / SR + phase if np.ndim(freq) else 2 * np.pi * freq * tt + phase
    if kind == "sine": return np.sin(ph)
    if kind == "square": return np.sign(np.sin(ph))
    if kind == "saw": return 2 * ((ph / (2 * np.pi)) % 1.0) - 1
    if kind == "tri": return 2 * np.abs(2 * ((ph / (2 * np.pi)) % 1.0) - 1) - 1
def pad(x, sec):
    out = np.zeros(int(SR * sec)); out[:min(len(x), len(out))] += x[:len(out)]; return out
def mix(*parts):
    n = max(len(p) for p in parts); out = np.zeros(n)
    for p in parts: out[:len(p)] += p
    return out
def at(x, offset_sec, total_sec):
    out = np.zeros(int(SR * total_sec)); o = int(SR * offset_sec)
    out[o:o + len(x)] += x[:max(0, len(out) - o)]; return out
def save(name, x, peak=0.9):
    x = np.asarray(x, dtype=np.float64)
    m = np.max(np.abs(x)) or 1.0
    x = x / m * peak
    fade = min(len(x), int(SR * 0.004)); x[-fade:] *= np.linspace(1, 0, fade)
    with wave.open(os.path.join(OUT, name + ".wav"), "wb") as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR)
        w.writeframes((x * 32767).astype(np.int16).tobytes())

# footsteps ---------------------------------------------------------------
n = noise(0.16); save("step_walk", lowpass(n, 6) * env(n, 0.003, 0.03) + tone(95, 0.16) * env(n, 0.002, 0.03) * 0.6, 0.55)
n = noise(0.14); save("step_run", lowpass(n, 3) * env(n, 0.002, 0.025) * 1.2 + tone(110, 0.14) * env(n, 0.001, 0.025) * 0.5, 0.75)
n = noise(0.14); save("step_crouch", lowpass(n, 18) * env(n, 0.02, 0.04), 0.25)
n = noise(0.35); save("hunter_step", tone(np.linspace(70, 40, len(n)), 0.35) * env(n, 0.002, 0.08) * 1.4 + lowpass(n, 10) * env(n, 0.002, 0.035), 0.95)
# hunter ------------------------------------------------------------------
n = noise(0.7); sweep = np.sin(np.linspace(0, np.pi, len(n))) ** 2
save("dash", bandpass(n, 3, 2) * sweep * (0.6 + 0.4 * np.sin(np.linspace(0, 18, len(n)))), 0.7)
n = noise(0.9)
save("wall_thud", tone(np.linspace(60, 32, len(n)), 0.9) * env(n, 0.001, 0.18) * 1.5 + lowpass(n, 4) * env(n, 0.001, 0.05) + tone(212, 0.9, "tri") * env(n, 0.001, 0.25) * 0.25, 0.95)
# doors -------------------------------------------------------------------
def crack(sec=0.5):
    n = noise(sec); x = highpass(n, 4) * env(n, 0.0005, 0.02) * 1.6
    for f in (310, 470, 690): x += tone(f * rng.uniform(0.9, 1.1), sec, "tri") * env(n, 0.001, 0.07) * 0.35
    return x + lowpass(noise(sec), 5) * env(n, 0.001, 0.15) * 0.5
save("wood_crack", mix(at(crack(0.5), 0, 0.8), at(crack(0.4) * 0.6, 0.09, 0.8), at(crack(0.3) * 0.4, 0.21, 0.8)), 0.95)
n = noise(0.3); save("hammer", tone(185, 0.3, "tri") * env(n, 0.0005, 0.06) + tone(820, 0.3) * env(n, 0.0005, 0.02) * 0.6 + highpass(n, 3) * env(n, 0.0005, 0.008), 0.85)
save("keycard_beep", mix(at(tone(1400, 0.08, "square") * 0.4, 0, 0.3), at(tone(1870, 0.1, "square") * 0.4, 0.1, 0.3)), 0.5)
n = noise(1.0); save("door_hiss", highpass(n, 2) * env(n, 0.03, 0.35) * 0.7 + tone(75, 1.0, "saw") * np.sin(np.linspace(0, np.pi, len(n))) * 0.25, 0.6)
n = noise(0.9); fm = 140 + 25 * np.sin(np.linspace(0, 30, len(n))) + np.linspace(0, 40, len(n))
save("metal_creak", lowpass(tone(fm, 0.9, "saw"), 3) * np.sin(np.linspace(0, np.pi, len(n))) + bandpass(n, 6, 2) * 0.3 * np.sin(np.linspace(0, np.pi, len(n))), 0.7)
save("exit_alarm", mix(at(lowpass(tone(620, 0.35, "square"), 4), 0, 0.8), at(lowpass(tone(470, 0.35, "square"), 4), 0.4, 0.8)), 0.5)
# objectives --------------------------------------------------------------
parts = []
for i in range(7):
    o = i * 0.09 + rng.uniform(0, 0.03); n = noise(0.03)
    parts.append(at(highpass(n, 2) * env(n, 0.0005, 0.006), o, 0.75))
parts.append(at(tone(2200, 0.05) * 0.2, 0.62, 0.75)); parts.append(at(tone(1650, 0.05) * 0.15, 0.32, 0.75))
save("hack_beeps", mix(*parts), 0.4)
x = np.zeros(int(SR * 1.3))
for i, f in enumerate((1046.5, 1318.5, 1568.0, 2093.0)):
    s = tone(f, 1.0) * env(t(1.0), 0.005, 0.3) * 0.5 + tone(f * 2, 1.0) * env(t(1.0), 0.005, 0.12) * 0.15
    x += at(s, i * 0.09, 1.3)
save("hack_success", x, 0.55)
save("keycard_pickup", mix(at(tone(880, 0.5) * env(t(0.5), 0.005, 0.15), 0, 0.7), at(tone(1320, 0.5) * env(t(0.5), 0.005, 0.2), 0.1, 0.7)), 0.5)
parts = []
for i in range(5):
    n = noise(0.04); parts.append(at(bandpass(n, 2, 2) * env(n, 0.0005, 0.008) + tone(900, 0.04) * env(n, 0.0005, 0.01) * 0.4, i * 0.075, 0.45))
save("breaker_crank", mix(*parts), 0.5)
n = noise(0.8); save("breaker_clunk", tone(np.linspace(90, 55, len(n)), 0.8, "tri") * env(n, 0.001, 0.12) + lowpass(n, 3) * env(n, 0.0005, 0.03) + tone(330, 0.8, "tri") * env(n, 0.001, 0.3) * 0.3, 0.95)
tt = t(2.4); f = 40 + 80 * (1 - np.exp(-tt * 1.5))
pu = sum(tone(f * k, 2.4, "sine") / k for k in (1, 2, 3, 5)) * np.clip(tt / 0.4, 0, 1) * np.clip((2.4 - tt) / 0.6, 0, 1)
save("power_up", pu + highpass(noise(2.4), 2) * 0.05 * np.clip(tt / 2.4, 0, 1), 0.7)
n = noise(0.05); save("flashlight_click", highpass(n, 2) * env(n, 0.0002, 0.004) + tone(2600, 0.05) * env(n, 0.0002, 0.006) * 0.5, 0.45)
# stings ------------------------------------------------------------------
tt = t(2.6); e = np.clip(tt / 0.02, 0, 1) * np.exp(-tt / 0.9)
catch = (lowpass(tone(110, 2.6, "saw"), 5) + lowpass(tone(116.5, 2.6, "saw"), 5) + lowpass(tone(55, 2.6, "saw"), 3) + lowpass(tone(164.8 * 1.06, 2.6, "saw"), 6) * 0.6) * e
catch += lowpass(noise(2.6), 3) * np.exp(-tt / 0.12) * 1.5
save("catch_sting", catch, 0.9)
tt = t(3.0); e = np.clip(tt / 0.6, 0, 1) * np.clip((3.0 - tt) / 1.2, 0, 1)
esc = sum(tone(fr, 3.0, "tri") * w for fr, w in ((261.6, 1), (329.6, 0.8), (392.0, 0.8), (523.3, 0.6), (659.3, 0.3)))
save("escape_sting", esc * e * (1 + 0.1 * np.sin(2 * np.pi * 5 * tt)), 0.7)
# loops -------------------------------------------------------------------
L = 12.0; tt = t(L)  # integer cycles over L so the loop is seamless
drone = sum(np.sin(2 * np.pi * fr * tt) * w for fr, w in ((48, 0.5), (96, 0.3), (144.25, 0.12), (61.5, 0.2)))
drone *= 0.75 + 0.25 * np.sin(2 * np.pi * tt / L * 2)
wind = lowpass(noise(L), 40); wind = wind / np.max(np.abs(wind))
xf = int(SR * 1.0); wind[:xf] = wind[:xf] * np.linspace(0, 1, xf) + wind[-xf:] * np.linspace(1, 0, xf)
wind *= 0.6 + 0.4 * np.sin(2 * np.pi * tt / L * 3 + 1.0)
save("ambient_drone", drone * 0.6 + wind * 0.8, 0.6)
L = 6.0; tt = t(L)
hum = sum(np.sin(2 * np.pi * fr * tt) / k for k, fr in enumerate((60, 120, 180, 240, 300), 1))
save("powered_hum", hum + highpass(noise(L), 2) * 0.03, 0.5)
n = noise(0.6)
lub = tone(np.linspace(65, 45, int(SR * 0.15)), 0.15) * env(t(0.15), 0.004, 0.04)
dub = tone(np.linspace(55, 40, int(SR * 0.15)), 0.15) * env(t(0.15), 0.004, 0.05) * 0.7
save("heartbeat", lowpass(mix(at(lub, 0, 0.55), at(dub, 0.2, 0.55)), 3), 0.95)
# roll-up exit shutter: low motor rumble + rattling slats (2.6 s)
L = 2.6; tt = t(L); n = noise(L)
rumble = lowpass(n, 30) * 2.5 + tone(48, L, "saw") * 0.25 + tone(96, L, "saw") * 0.1
clacks = np.zeros(len(tt))
for k in np.arange(0.05, L - 0.1, 0.11):
    c = highpass(noise(0.03), 2) * env(t(0.03), 0.0005, 0.006); o = int(SR * k); clacks[o:o + len(c)] += c[:len(clacks) - o] * 0.5
shape = np.clip(tt / 0.15, 0, 1) * np.clip((L - tt) / 0.35, 0, 1)
save("shutter_rumble", (rumble + clacks) * shape, 0.8)
print("sounds written:", sorted(os.listdir(OUT)))
