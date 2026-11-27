#!/usr/bin/env python3
"""Authoring helper: procedurally generates the door textures in res://art/textures/ (CC0, made here).
Albedo + normal maps for boarded wood planks, splintered wood, the metal security door and the exit door."""
import os, math, random
import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "art", "textures")
os.makedirs(OUT, exist_ok=True)
rng = np.random.default_rng(7)
random.seed(7)

def noise(w, h, scale, octaves=4):
    out = np.zeros((h, w))
    amp = 1.0
    for o in range(octaves):
        s = max(1, int(scale / (2 ** o)))
        small = rng.random((h // s + 2, w // s + 2))
        img = Image.fromarray((small * 255).astype(np.uint8)).resize((w + 2 * s, h + 2 * s), Image.BICUBIC)
        out += np.asarray(img, dtype=np.float64)[:h, :w] / 255.0 * amp
        amp *= 0.5
    out -= out.min(); out /= max(out.max(), 1e-6)
    return out

def normal_from_height(hgt, strength=3.0):
    gy, gx = np.gradient(hgt)
    nx = -gx * strength; ny = gy * strength; nz = np.ones_like(hgt)
    l = np.sqrt(nx * nx + ny * ny + nz * nz)
    n = np.stack([nx / l, ny / l, nz / l], -1)
    return Image.fromarray(((n * 0.5 + 0.5) * 255).astype(np.uint8))

def save(img, name):
    img.save(os.path.join(OUT, name))

# ------------------------------------------------------------- wood planks (tileable-ish, 2 m per tile)
W, H = 512, 512
y = np.arange(H)[:, None]; x = np.arange(W)[None, :]
warp = noise(W, H, 64) * 18
grain = np.sin((y + warp) * 0.55 + noise(W, H, 16) * 3.0) * 0.5 + 0.5
rings = noise(W, H, 8, 2)
hgt = grain * 0.6 + rings * 0.25
base = np.array([0.42, 0.27, 0.14])
dark = np.array([0.22, 0.13, 0.06])
t = (grain * 0.7 + rings * 0.3)[..., None]
col = dark + (base - dark) * t
# plank seams every 128 px (4 planks per tile) + per-plank tint
for i in range(4):
    y0 = i * 128
    col[y0:y0 + 128] *= 0.85 + 0.3 * random.random()
    col[y0:y0 + 4] *= 0.35; hgt[y0:y0 + 4] -= 0.6
img = Image.fromarray((np.clip(col, 0, 1) * 255).astype(np.uint8))
d = ImageDraw.Draw(img)
hd = Image.fromarray((np.clip(hgt, 0, 1) * 255).astype(np.uint8)); hdd = ImageDraw.Draw(hd)
for i in range(4):  # nails near both ends of each plank
    for nx in (26, W - 26):
        for dy in (40, 88):
            cy = i * 128 + dy
            d.ellipse([nx - 6, cy - 6, nx + 6, cy + 6], fill=(70, 70, 75)); d.ellipse([nx - 3, cy - 4, nx + 2, cy + 1], fill=(150, 150, 155))
            d.ellipse([nx - 12, cy - 12, nx + 12, cy + 12], outline=(45, 28, 14))
            hdd.ellipse([nx - 6, cy - 6, nx + 6, cy + 6], fill=255)
# scratches
for _ in range(40):
    x0, y0 = random.randrange(W), random.randrange(H)
    d.line([x0, y0, x0 + random.randint(-60, 60), y0 + random.randint(-6, 6)], fill=(40, 24, 12), width=1)
save(img, "wood_planks_albedo.png")
save(normal_from_height(np.asarray(hd, dtype=np.float64) / 255.0, 4.0), "wood_planks_normal.png")

# splintered / smashed wood: darker, cracks, raw light wood showing in breaks
sp = np.asarray(img, dtype=np.float64) / 255.0 * 0.55
spi = Image.fromarray((sp * 255).astype(np.uint8)); sd = ImageDraw.Draw(spi)
for _ in range(26):
    x0, y0 = random.randrange(W), random.randrange(H)
    pts = [(x0, y0)]
    for k in range(6):
        pts.append((pts[-1][0] + random.randint(10, 40), pts[-1][1] + random.randint(-14, 14)))
    sd.line(pts, fill=(205, 170, 120), width=random.randint(2, 5))
    sd.line([(p[0], p[1] + 3) for p in pts], fill=(25, 15, 8), width=2)
save(spi, "wood_splintered_albedo.png")
save(normal_from_height(np.asarray(spi.convert("L"), dtype=np.float64) / 255.0, 6.0), "wood_splintered_normal.png")

# ------------------------------------------------------------- metal security door (one texture = whole door face)
def metal_door(name, tint, stencil, stripe_top=False):
    W, H = 512, 512
    brushed = noise(W, H, 4, 2) * 0.3 + np.tile(rng.random((1, W)), (H, 1)) * 0.15 + noise(W, H, 128, 3) * 0.35
    c = np.array(tint)[None, None, :] * (0.75 + 0.35 * brushed[..., None])
    hgt = brushed * 0.2
    img = Image.fromarray((np.clip(c, 0, 1) * 255).astype(np.uint8)); d = ImageDraw.Draw(img)
    hd = Image.fromarray((np.clip(hgt, 0, 1) * 255).astype(np.uint8)); hdd = ImageDraw.Draw(hd)
    # frame + two recessed panels + centre seam
    d.rectangle([0, 0, W - 1, H - 1], outline=(30, 32, 35), width=14); hdd.rectangle([0, 0, W - 1, H - 1], outline=230, width=14)
    for (x0, x1) in ((44, 236), (276, 468)):
        d.rectangle([x0, 40, x1, 330], outline=(40, 42, 46), width=5); hdd.rectangle([x0, 40, x1, 330], outline=40, width=5)
        d.line([x0 + 6, 46, x1 - 6, 46], fill=(200, 205, 210), width=2)
    d.line([W // 2, 14, W // 2, H - 14], fill=(18, 18, 20), width=4); hdd.line([W // 2, 14, W // 2, H - 14], fill=0, width=4)
    for yy in (24, H - 24):  # rivets
        for xx in range(30, W - 20, 40):
            d.ellipse([xx - 4, yy - 4, xx + 4, yy + 4], fill=(170, 172, 178)); hdd.ellipse([xx - 4, yy - 4, xx + 4, yy + 4], fill=255)
    # hazard stripes band
    by0, by1 = (40, 96) if stripe_top else (H - 96, H - 30)
    for k in range(-H, W + H, 44):
        d.polygon([(k, by1), (k + 22, by1), (k + 22 + (by1 - by0), by0), (k + (by1 - by0), by0)], fill=(230, 180, 20))
    band = img.crop((0, by0, W, by1)); bmask = Image.new("L", band.size, 255)
    stripes = Image.new("RGB", band.size, (20, 20, 20)); stripes.paste(band, (0, 0))
    d.rectangle([14, by0, W - 15, by1], fill=None)
    for k in range(-H, W + H, 44):
        d.polygon([(k + 22, by1), (k + 44, by1), (k + 44 + (by1 - by0), by0), (k + 22 + (by1 - by0), by0)], fill=(25, 25, 25))
    d.rectangle([0, 0, 14, H], fill=(30, 32, 35)); d.rectangle([W - 14, 0, W, H], fill=(30, 32, 35))
    # stencil text
    try:
        font = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf", 54)
        small = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf", 22)
    except Exception:
        font = small = ImageFont.load_default()
    tw = d.textlength(stencil, font=font)
    d.text(((W - tw) / 2, 335), stencil, font=font, fill=(235, 235, 225) if not stripe_top else (240, 240, 240))
    sub = "AUTHORIZED PERSONNEL ONLY" if not stripe_top else "EMERGENCY EXIT - KEYCARD + POWER"
    tw2 = d.textlength(sub, font=small)
    d.text(((W - tw2) / 2, 395), sub, font=small, fill=(220, 210, 160))
    # scuffs / grime
    grime = noise(W, H, 48, 3)
    arr = np.asarray(img, dtype=np.float64)
    arr *= (1.0 - 0.35 * np.clip((grime - 0.55) * 3, 0, 1))[..., None]
    img = Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8)); d = ImageDraw.Draw(img)
    for _ in range(70):
        x0, y0 = random.randrange(W), random.randrange(H // 2, H)
        d.line([x0, y0, x0 + random.randint(-40, 40), y0 + random.randint(-3, 3)], fill=(205, 205, 200) if random.random() < 0.5 else (35, 35, 35), width=1)
    save(img, name + "_albedo.png")
    save(normal_from_height(np.asarray(hd, dtype=np.float64) / 255.0, 5.0), name + "_normal.png")

metal_door("metal_door", (0.42, 0.46, 0.52), "SECURITY")
metal_door("exit_door", (0.5, 0.18, 0.15), "EXIT", stripe_top=True)
print("textures written to", OUT)

# ------------------------------------------------------------- one nailed plank (u = length, v = height); used per plank mesh
W, H = 1024, 128
y = np.arange(H)[:, None]
warp = noise(W, H, 96) * 10
grain = np.sin((y + warp) * 0.3 + noise(W, H, 24) * 4.0) * 0.5 + 0.5
grain = grain * 0.6 + noise(W, H, 6, 2) * 0.4
knots = noise(W, H, 40, 2)
hgt = grain * 0.5 + knots * 0.3
base = np.array([0.46, 0.35, 0.24]); dark = np.array([0.22, 0.15, 0.10])
col = dark + (base - dark) * (grain * 0.35 + knots * 0.45 + 0.2)[..., None]
col[:5] *= 0.5; col[-5:] *= 0.5; hgt[:5] -= 0.4; hgt[-5:] -= 0.4  # bevelled edges
col[:, :6] *= 0.55; col[:, -6:] *= 0.55
img = Image.fromarray((np.clip(col, 0, 1) * 255).astype(np.uint8)); d = ImageDraw.Draw(img)
hd = Image.fromarray((np.clip(hgt, 0, 1) * 255).astype(np.uint8)); hdd = ImageDraw.Draw(hd)
for nx in (34, W - 34):
    for cy in (40, 88):
        d.ellipse([nx - 13, cy - 13, nx + 13, cy + 13], fill=(50, 50, 55)); d.ellipse([nx - 8, cy - 9, nx + 4, cy + 3], fill=(175, 175, 180))
        d.ellipse([nx - 15, cy - 15, nx + 15, cy + 15], outline=(60, 35, 15), width=2)
        d.line([nx + 8, cy + 6, nx + 30, cy + 14], fill=(110, 60, 30), width=2)  # rust streak
        hdd.ellipse([nx - 9, cy - 9, nx + 9, cy + 9], fill=255)
for _ in range(25):
    x0, y0 = random.randrange(W), random.randrange(8, H - 8)
    d.line([x0, y0, x0 + random.randint(-90, 90), y0 + random.randint(-3, 3)], fill=(45, 26, 12), width=1)
save(img, "wood_plank_albedo.png")
save(normal_from_height(np.asarray(hd, dtype=np.float64) / 255.0, 4.0), "wood_plank_normal.png")
