"""Procedural weathered-bone textures for the monster (tileable, 512x512).
   python3 tools/gen_monster_textures.py  ->  art/textures/monster_bone_{albedo,normal,roughness}.png
Height = multi-octave noise + Voronoi crack network (crazing) + pitting; albedo = ash / bone-gray
with darker cracks, pits and patchy stains; normal from the height; roughness high, rougher in cracks."""
import numpy as np
from PIL import Image
N = 512
rng = np.random.default_rng(1337)

def value_noise(freq):
    g = rng.random((freq, freq))
    x = np.linspace(0, freq, N, endpoint=False)
    xi = np.floor(x).astype(int); xf = x - xi
    xf = xf * xf * (3 - 2 * xf)
    a = g[np.ix_(xi % freq, xi % freq)]; b = g[np.ix_(xi % freq, (xi + 1) % freq)]
    c = g[np.ix_((xi + 1) % freq, xi % freq)]; d = g[np.ix_((xi + 1) % freq, (xi + 1) % freq)]
    fx = xf[None, :]; fy = xf[:, None]
    return (a * (1 - fx) + b * fx) * (1 - fy) + (c * (1 - fx) + d * fx) * fy

def fbm(base, octaves):
    out = np.zeros((N, N)); amp = 1.0; tot = 0
    for o in range(octaves):
        out += amp * value_noise(base * 2 ** o); tot += amp; amp *= 0.5
    return out / tot

def cracks(cells, width, wamp=22.0):
    pts = rng.random((cells, 2)) * N
    yy, xx = np.mgrid[0:N, 0:N].astype(float)
    xx = xx + (fbm(5, 4) - 0.5) * 2 * wamp
    yy = yy + (fbm(5, 4) - 0.5) * 2 * wamp
    d1 = np.full((N, N), 1e9); d2 = np.full((N, N), 1e9)
    for px, py in pts:
        for ox in (-N, 0, N):
            for oy in (-N, 0, N):
                d = np.hypot(xx - px - ox, yy - py - oy)
                m = d < d1
                d2 = np.where(m, d1, np.minimum(d2, d))
                d1 = np.where(m, d, d1)
    edge = d2 - d1
    return np.clip(1.0 - edge / width, 0, 1) ** 2

warp = fbm(6, 4)
big = cracks(22, 3.0, 30.0)
fine = cracks(160, 1.4, 12.0) * np.clip((fbm(4, 3) - 0.42) * 6, 0, 1)
crack = np.clip(big + 0.6 * fine, 0, 1)
pits = (rng.random((N, N)) > 0.9988).astype(float)
pits = np.clip(np.real(np.fft.ifft2(np.fft.fft2(pits) * np.fft.fft2(np.exp(-((np.mgrid[0:N, 0:N][0] - N // 2) ** 2 + (np.mgrid[0:N, 0:N][1] - N // 2) ** 2) / 4.0)))), 0, None)
pits = np.fft.fftshift(pits); pits = np.clip(pits / (pits.max() + 1e-6) * 1.5, 0, 1)
stain = np.clip((fbm(3, 4) - 0.5) * 3.0, 0, 1)
height = 0.6 * fbm(8, 5) + 0.15 * warp - 0.55 * crack - 0.35 * pits

# albedo: ash / bone-gray, desaturated, darker in cracks, pits and stains
base = np.array([0.50, 0.48, 0.44])
var = 0.75 + 0.5 * fbm(10, 4)
alb = base[None, None, :] * var[..., None]
alb = alb * (1 - 0.65 * crack[..., None]) * (1 - 0.5 * pits[..., None])
stain_col = np.array([0.24, 0.20, 0.16])
alb = alb * (1 - 0.55 * stain[..., None]) + stain_col * 0.55 * stain[..., None] * 0.6
Image.fromarray((np.clip(alb, 0, 1) ** (1 / 1.0) * 255).astype(np.uint8)).save("art/textures/monster_bone_albedo.png")

# normal map (OpenGL style, +Y up) from the height with wrap-around gradients
s = 6.0
dx = (np.roll(height, -1, 1) - np.roll(height, 1, 1)) * s
dy = (np.roll(height, -1, 0) - np.roll(height, 1, 0)) * s
nz = np.ones_like(dx)
nrm = np.stack([-dx, dy, nz], -1); nrm /= np.linalg.norm(nrm, axis=-1, keepdims=True)
Image.fromarray(((nrm * 0.5 + 0.5) * 255).astype(np.uint8)).save("art/textures/monster_bone_normal.png")

rough = np.clip(0.78 + 0.2 * crack + 0.1 * pits - 0.18 * (fbm(5, 3) - 0.5), 0, 1)
Image.fromarray((rough * 255).astype(np.uint8), "L").save("art/textures/monster_bone_roughness.png")
print("ok", alb.mean(), crack.mean())
