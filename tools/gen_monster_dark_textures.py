"""Procedural near-black, heavily textured bone for the DARK monster variant (tileable, 2048x2048).
   python3 tools/gen_monster_dark_textures.py
   -> art/textures/monster_dark_bone_{albedo,normal,roughness,ao}.png
Height = multi-octave noise + three scales of Worley crack networks (deep fissures, crazing,
hairline) + directional bone grain + pitting. Albedo = charcoal-to-black with subtle brown-black
discoloration, cracks/pits near pure black and slightly lighter worn high points (strong contrast
within near-black); strong normal from the height; roughness: rough grain, near-matte cracks,
slightly glossy worn patches; AO = deep occlusion in cracks and pits (cavity from height)."""
import numpy as np
from PIL import Image
N = 2048
rng = np.random.default_rng(4242)
yy, xx = np.mgrid[0:N, 0:N].astype(np.float32)


def value_noise(freq):
    g = rng.random((freq, freq)).astype(np.float32)
    x = np.linspace(0, freq, N, endpoint=False, dtype=np.float32)
    xi = np.floor(x).astype(int); xf = x - xi
    xf = xf * xf * (3 - 2 * xf)
    a = g[np.ix_(xi % freq, xi % freq)]; b = g[np.ix_(xi % freq, (xi + 1) % freq)]
    c = g[np.ix_((xi + 1) % freq, xi % freq)]; d = g[np.ix_((xi + 1) % freq, (xi + 1) % freq)]
    fx = xf[None, :]; fy = xf[:, None]
    return (a * (1 - fx) + b * fx) * (1 - fy) + (c * (1 - fx) + d * fx) * fy


def fbm(base, octaves, gain=0.5):
    out = np.zeros((N, N), np.float32); amp = 1.0; tot = 0
    for o in range(octaves):
        f = base * 2 ** o
        if f > N // 2:
            break
        out += amp * value_noise(f); tot += amp; amp *= gain
    return out / tot


def worley_edges(cells, warp_amp, warp_freq):
    """Tileable jittered-grid Worley; returns F2-F1 distance in pixels (small = on a crack)."""
    cs = N / cells
    pts = rng.random((cells, cells, 2)).astype(np.float32) * cs
    wx = xx + (fbm(warp_freq, 4) - 0.5) * 2 * warp_amp
    wy = yy + (fbm(warp_freq, 4) - 0.5) * 2 * warp_amp
    ci = np.floor(wx / cs).astype(int); cj = np.floor(wy / cs).astype(int)
    d1 = np.full((N, N), 1e9, np.float32); d2 = np.full((N, N), 1e9, np.float32)
    for oi in (-1, 0, 1):
        for oj in (-1, 0, 1):
            ni = ci + oi; nj = cj + oj
            p = pts[nj % cells, ni % cells]
            px = ni * cs + p[..., 0]; py = nj * cs + p[..., 1]
            d = np.hypot(wx - px, wy - py)
            m = d < d1
            d2 = np.where(m, d1, np.minimum(d2, d)); d1 = np.where(m, d, d1)
    return d2 - d1


def crack(edge, width):
    return np.clip(1.0 - edge / width, 0, 1) ** 1.6


deep = crack(worley_edges(9, 70.0, 5), 9.0)                      # deep fissures
craze = crack(worley_edges(34, 26.0, 9), 3.2)                    # crazing network
hair = crack(worley_edges(120, 9.0, 24), 1.6) * np.clip((fbm(6, 3) - 0.38) * 5, 0, 1)  # hairline
# directional bone grain (fibrous streaks along one axis, wavy)
grain = value_noise(4)  # reuse shape
gx = (xx + (fbm(4, 4) - 0.5) * 180.0) / N
grain = np.sin(gx * np.pi * 2 * 90 + fbm(16, 4) * 6.0) * 0.5 + 0.5
grain = grain * (0.5 + fbm(32, 4))
# pitting: many small round pits of varying size
pits = np.zeros((N, N), np.float32)
for count, rad in ((900, 2.5), (260, 5.0), (60, 9.0)):
    cx = rng.random(count) * N; cy = rng.random(count) * N
    r = rad * (0.6 + rng.random(count) * 0.8)
    for x0, y0, rr in zip(cx, cy, r):
        x1 = int(x0); y1 = int(y0); k = int(rr * 2) + 2
        xs = np.arange(x1 - k, x1 + k + 1) % N; ys = np.arange(y1 - k, y1 + k + 1) % N
        dx = np.arange(x1 - k, x1 + k + 1) - x0; dy = np.arange(y1 - k, y1 + k + 1) - y0
        v = np.clip(1.0 - (dx[None, :] ** 2 + dy[:, None] ** 2) / (rr * rr), 0, 1)
        sub = pits[np.ix_(ys, xs)]
        pits[np.ix_(ys, xs)] = np.maximum(sub, v)
rough_bumps = fbm(64, 5)
height = (0.45 * fbm(6, 6) + 0.18 * rough_bumps + 0.08 * grain
          - 0.85 * deep - 0.45 * craze - 0.22 * hair - 0.5 * pits)
cav = np.clip(deep + 0.7 * craze + 0.4 * hair + 0.8 * pits, 0, 1)
wear = np.clip((fbm(5, 4) - 0.55) * 4.0, 0, 1) * np.clip(1 - cav * 2, 0, 1)  # worn, polished highs
stain = np.clip((fbm(3, 5) - 0.48) * 3.0, 0, 1)

# ---- albedo (sRGB): charcoal -> black. grain ~0.08-0.2 sRGB, worn highs up to ~0.28,
# cracks/pits ~0.02 (pure black), subtle brown-black / charcoal discoloration
v = 0.075 + 0.07 * fbm(12, 5) + 0.045 * (grain - 0.5) + 0.05 * (rough_bumps - 0.5) + 0.09 * wear
v = v * (1 - 0.92 * cav)
base = np.stack([v, v * 0.97, v * 0.94], -1)
brown = np.stack([v * 1.12, v * 0.92, v * 0.74], -1)
alb = base * (1 - stain[..., None] * 0.7) + brown * (stain[..., None] * 0.7)
alb = np.clip(alb, 0.012, 1)
Image.fromarray((alb * 255).astype(np.uint8)).save("art/textures/monster_dark_bone_albedo.png")

# ---- normal (OpenGL +Y) - strong
s = 14.0
dx = (np.roll(height, -1, 1) - np.roll(height, 1, 1)) * s
dy = (np.roll(height, -1, 0) - np.roll(height, 1, 0)) * s
nrm = np.stack([-dx, dy, np.ones_like(dx)], -1); nrm /= np.linalg.norm(nrm, axis=-1, keepdims=True)
Image.fromarray(((nrm * 0.5 + 0.5) * 255).astype(np.uint8)).save("art/textures/monster_dark_bone_normal.png")

# ---- roughness: rough grain ~0.85-0.95, cracks 1.0, worn patches 0.32-0.5 (slightly glossy)
rough = 0.88 + 0.07 * (rough_bumps - 0.5) + 0.12 * cav - 0.5 * wear
Image.fromarray((np.clip(rough, 0.3, 1) * 255).astype(np.uint8), "L").save("art/textures/monster_dark_bone_roughness.png")

# ---- AO: deep in cracks and pits (+ broad cavity from blurred height difference)
blur = height.copy()
for _ in range(4):
    blur = (blur + np.roll(blur, 3, 0) + np.roll(blur, -3, 0) + np.roll(blur, 3, 1) + np.roll(blur, -3, 1)) / 5
cavity = np.clip((blur - height) * 4.0, 0, 1)
ao = np.clip(1.0 - 0.85 * cav - 0.5 * cavity, 0.05, 1)
Image.fromarray((ao * 255).astype(np.uint8), "L").save("art/textures/monster_dark_bone_ao.png")
print("ok albedo mean %.3f (sRGB) min %.3f max %.3f, crack cover %.3f, wear %.3f" % (alb.mean(), alb.min(), alb.max(), (cav > 0.3).mean(), (wear > 0.3).mean()))
