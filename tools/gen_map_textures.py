#!/usr/bin/env python3
"""Authoring helper: procedurally generates the map surface textures in res://art/textures/ (CC0, made here).
Same recipe and resolution as the door textures (tools/gen_textures.py, 512 px albedo + normal, hand-drawn
seams/rivets/grime) so walls, floors, ceilings, furniture and props sit at the same detail level as the doors."""
import os, random
import numpy as np
from PIL import Image, ImageDraw, ImageFont
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "art", "textures")
os.makedirs(OUT, exist_ok=True)
rng = np.random.default_rng(11)
random.seed(11)
W = H = 512
try:
    BOLD = "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf"
    ImageFont.truetype(BOLD, 10)
except Exception:
    BOLD = None

def font(sz):
    return ImageFont.truetype(BOLD, sz) if BOLD else ImageFont.load_default()

def noise(w, h, scale, octaves=4):
    """Tileable value noise (wraps at the edges so triplanar tiling shows no seams)."""
    out = np.zeros((h, w)); amp = 1.0
    for o in range(octaves):
        s = max(1, int(scale / (2 ** o)))
        gw, gh = max(1, w // s), max(1, h // s)
        small = rng.random((gh, gw))
        tiled = np.tile(small, (3, 3))
        img = Image.fromarray((tiled * 255).astype(np.uint8)).resize((w * 3, h * 3), Image.BICUBIC)
        out += np.asarray(img, dtype=np.float64)[h:2 * h, w:2 * w] / 255.0 * amp
        amp *= 0.5
    out -= out.min(); out /= max(out.max(), 1e-6)
    return out

def normal_from_height(hgt, strength=3.0):
    gy, gx = np.gradient(hgt)
    nx = -gx * strength; ny = gy * strength; nz = np.ones_like(hgt)
    l = np.sqrt(nx * nx + ny * ny + nz * nz)
    n = np.stack([nx / l, ny / l, nz / l], -1)
    return Image.fromarray(((n * 0.5 + 0.5) * 255).astype(np.uint8))

def to_img(c):
    return Image.fromarray((np.clip(c, 0, 1) * 255).astype(np.uint8))

def save(img, hgt, name, strength):
    img.save(os.path.join(OUT, name + "_albedo.png"))
    if isinstance(hgt, Image.Image):
        hgt = np.asarray(hgt, dtype=np.float64) / 255.0
    normal_from_height(hgt, strength).save(os.path.join(OUT, name + "_normal.png"))

def grime(img, amount=0.35, scale=48, thresh=0.55):
    g = noise(W, H, scale, 3)
    arr = np.asarray(img, dtype=np.float64)
    arr *= (1.0 - amount * np.clip((g - thresh) * 3, 0, 1))[..., None]
    return Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8))

def scratches(d, n, col_a, col_b, y_lo=0, y_hi=H, length=40):
    for _ in range(n):
        x0, y0 = random.randrange(W), random.randrange(y_lo, y_hi)
        d.line([x0, y0, x0 + random.randint(-length, length), y0 + random.randint(-3, 3)],
               fill=col_a if random.random() < 0.5 else col_b, width=1)

# ------------------------------------------------------------- painted concrete block wall (2 m per tile)
def wall():
    base = np.array([0.56, 0.55, 0.51])
    n = noise(W, H, 6, 2) * 0.5 + noise(W, H, 96, 3) * 0.5
    col = base[None, None, :] * (0.88 + 0.14 * n[..., None])
    hgt = noise(W, H, 3, 2) * 0.25
    img = to_img(col); d = ImageDraw.Draw(img)
    hi = to_img(hgt); hd = ImageDraw.Draw(hi)
    bw, bh = 128, 64  # 0.5 x 0.25 m blocks, running bond
    for r in range(H // bh):
        y = r * bh
        d.line([0, y, W, y], fill=(88, 86, 80), width=3); hd.line([0, y, W, y], fill=0, width=4)
        off = 0 if r % 2 == 0 else bw // 2
        for x in range(off, W + bw, bw):
            d.line([x % W, y, x % W, y + bh], fill=(92, 90, 84), width=3); hd.line([x % W, y, x % W, y + bh], fill=0, width=4)
    img = grime(img, 0.16, 64, 0.58)
    d = ImageDraw.Draw(img)
    for _ in range(14):  # water streaks running down
        x = random.randrange(W); y0 = random.randrange(H); ln = random.randint(60, 220)
        for k in range(ln):
            yy = (y0 + k) % H
            a = 1.0 - k / ln
            px = img.getpixel((x, yy))
            img.putpixel((x, yy), tuple(int(c * (1 - 0.25 * a)) for c in px))
            if x + 1 < W:
                px = img.getpixel((x + 1, yy)); img.putpixel((x + 1, yy), tuple(int(c * (1 - 0.15 * a)) for c in px))
    for _ in range(10):  # chipped paint showing grey concrete
        cx, cy = random.randrange(W), random.randrange(H); r = random.randint(4, 12)
        d.ellipse([cx - r, cy - r * 0.6, cx + r, cy + r * 0.6], fill=(118, 116, 112)); hd.ellipse([cx - r, cy - r * 0.6, cx + r, cy + r * 0.6], fill=10)
    scratches(d, 40, (70, 68, 64), (165, 163, 155))
    save(img, hi, "map_wall", 4.0)

# ------------------------------------------------------------- terminal floor: 50 cm vinyl/terrazzo tiles
def floor_terminal():
    tiles = 4; ts = W // tiles
    speck = (rng.random((H, W)) > 0.985).astype(float)
    n = noise(W, H, 4, 2) * 0.6 + noise(W, H, 128, 3) * 0.4
    col = np.zeros((H, W, 3)); hgt = np.full((H, W), 0.5)
    for ty in range(tiles):
        for tx in range(tiles):
            shade = 0.86 + 0.18 * random.random()
            tone = np.array([0.42, 0.40, 0.37]) if (tx + ty) % 2 == 0 else np.array([0.36, 0.35, 0.33])
            col[ty * ts:(ty + 1) * ts, tx * ts:(tx + 1) * ts] = tone * shade
    col *= (0.85 + 0.25 * n[..., None])
    col += speck[..., None] * 0.25
    img = to_img(col); d = ImageDraw.Draw(img); hi = to_img(hgt); hd = ImageDraw.Draw(hi)
    for i in range(tiles + 1):
        p = i * ts
        d.line([p, 0, p, H], fill=(40, 38, 35), width=3); d.line([0, p, W, p], fill=(40, 38, 35), width=3)
        hd.line([p, 0, p, H], fill=0, width=4); hd.line([0, p, W, p], fill=0, width=4)
    for _ in range(3):  # cracked tiles
        tx, ty = random.randrange(tiles), random.randrange(tiles)
        pts = [(tx * ts + random.randint(8, ts - 8), ty * ts + 4)]
        for k in range(5):
            pts.append((pts[-1][0] + random.randint(-18, 18), pts[-1][1] + ts // 5))
        d.line(pts, fill=(30, 28, 26), width=2); hd.line(pts, fill=0, width=2)
    img = grime(img, 0.22, 96, 0.55); d = ImageDraw.Draw(img)
    for _ in range(60):  # shoe scuffs
        x0, y0 = random.randrange(W), random.randrange(H)
        d.arc([x0, y0, x0 + random.randint(10, 40), y0 + random.randint(4, 12)], 0, 180, fill=(28, 27, 25), width=2)
    save(img, hi, "map_floor_terminal", 3.0)

# ------------------------------------------------------------- hangar floor: concrete slab with joints + oil
def floor_hangar():
    n = noise(W, H, 8, 3) * 0.55 + noise(W, H, 160, 3) * 0.45
    col = np.array([0.40, 0.40, 0.39])[None, None, :] * (0.78 + 0.32 * n[..., None])
    hgt = noise(W, H, 2, 2) * 0.3
    img = to_img(col); d = ImageDraw.Draw(img); hi = to_img(hgt); hd = ImageDraw.Draw(hi)
    for p in (0, W // 2):
        d.line([p, 0, p, H], fill=(46, 46, 45), width=4); d.line([0, p, W, p], fill=(46, 46, 45), width=4)
        hd.line([p, 0, p, H], fill=0, width=5); hd.line([0, p, W, p], fill=0, width=5)
    arr = np.asarray(img, dtype=np.float64)
    for _ in range(5):  # oil stains
        cx, cy, r = random.randrange(W), random.randrange(H), random.randint(25, 70)
        yy, xx = np.ogrid[:H, :W]
        dist = np.sqrt(((xx - cx + W / 2) % W - W / 2) ** 2 + ((yy - cy + H / 2) % H - H / 2) ** 2) / r
        stain = np.clip(1.0 - dist + (noise(W, H, 16, 2) - 0.5) * 0.8, 0, 1)
        arr *= (1.0 - 0.55 * stain)[..., None]
    img = Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8)); d = ImageDraw.Draw(img)
    for _ in range(6):  # hairline cracks
        pts = [(random.randrange(W), random.randrange(H))]
        for k in range(8):
            pts.append((pts[-1][0] + random.randint(-25, 25), pts[-1][1] + random.randint(-25, 25)))
        d.line(pts, fill=(36, 36, 35), width=1); hd.line(pts, fill=0, width=2)
    scratches(d, 50, (60, 60, 58), (130, 130, 126), length=60)
    save(img, hi, "map_floor_hangar", 3.0)

# ------------------------------------------------------------- tarmac: asphalt + tar-sealed cracks + faded paint
def floor_tarmac():
    agg = rng.random((H, W))
    n = noise(W, H, 6, 3) * 0.5 + noise(W, H, 200, 3) * 0.5
    col = np.array([0.20, 0.20, 0.21])[None, None, :] * (0.75 + 0.35 * n[..., None] + 0.35 * (agg[..., None] > 0.93))
    hgt = agg * 0.35 + n * 0.2
    img = to_img(col); d = ImageDraw.Draw(img); hi = to_img(hgt); hd = ImageDraw.Draw(hi)
    for _ in range(5):  # tar-sealed cracks
        pts = [(random.randrange(W), random.randrange(H))]
        for k in range(10):
            pts.append((pts[-1][0] + random.randint(-30, 30), pts[-1][1] + random.randint(-30, 30)))
        d.line(pts, fill=(22, 22, 23), width=random.randint(2, 4)); hd.line(pts, fill=40, width=5)
    img = grime(img, 0.3, 64, 0.5)
    save(img, hi, "map_floor_tarmac", 3.0)

# ------------------------------------------------------------- drop ceiling: 60 cm acoustic tiles + T-grid
def ceiling():
    tiles = 4; ts = W // tiles
    pores = (rng.random((H, W)) > 0.9).astype(float)
    n = noise(W, H, 64, 3)
    col = np.array([0.62, 0.61, 0.57])[None, None, :] * (0.9 + 0.12 * n[..., None] - 0.12 * pores[..., None])
    hgt = 0.6 - pores * 0.3
    img = to_img(col); d = ImageDraw.Draw(img); hi = to_img(hgt); hd = ImageDraw.Draw(hi)
    for i in range(tiles + 1):
        p = i * ts
        d.line([p, 0, p, H], fill=(150, 150, 148), width=8); d.line([0, p, W, p], fill=(150, 150, 148), width=8)
        hd.line([p, 0, p, H], fill=255, width=8); hd.line([0, p, W, p], fill=255, width=8)
    tx, ty = 2, 1  # one sagging, older tile (slightly darker) - a black void repeated every 2.4 m read as a grid of holes
    d.rectangle([tx * ts + 5, ty * ts + 5, (tx + 1) * ts - 5, (ty + 1) * ts - 5], fill=(138, 134, 122))
    hd.rectangle([tx * ts + 5, ty * ts + 5, (tx + 1) * ts - 5, (ty + 1) * ts - 5], fill=110)
    arr = np.asarray(img, dtype=np.float64)
    for _ in range(4):  # brown water stains with darker rims
        cx, cy, r = random.randrange(W), random.randrange(H), random.randint(20, 55)
        yy, xx = np.ogrid[:H, :W]
        dist = np.sqrt((xx - cx) ** 2 + (yy - cy) ** 2) / r + (noise(W, H, 12, 2) - 0.5) * 0.5
        ring = np.exp(-((dist - 1.0) ** 2) / 0.01) * 0.35 + np.clip(1 - dist, 0, 1) * 0.15
        arr[..., 0] *= 1 - ring * 0.6; arr[..., 1] *= 1 - ring * 0.8; arr[..., 2] *= 1 - ring
    img = Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8))
    save(img, hi, "map_ceiling", 3.0)

# ------------------------------------------------------------- aircraft / cabinet panel metal with rivet seams
def metal_panel(name, tint, seam_every=128, stencil=None):
    brushed = noise(W, H, 4, 2) * 0.3 + noise(W, H, 128, 3) * 0.4
    c = np.array(tint)[None, None, :] * (0.78 + 0.32 * brushed[..., None])
    img = to_img(c); d = ImageDraw.Draw(img); hi = to_img(brushed * 0.2); hd = ImageDraw.Draw(hi)
    for p in range(0, W, seam_every):
        d.line([0, p, W, p], fill=(40, 42, 46), width=3); hd.line([0, p, W, p], fill=0, width=3)
        for xx in range(8, W, 24):
            d.ellipse([xx - 3, p + 7, xx + 3, p + 13], fill=(185, 188, 192)); hd.ellipse([xx - 3, p + 7, xx + 3, p + 13], fill=255)
    for p in range(0, W, seam_every * 2):
        d.line([p, 0, p, H], fill=(44, 46, 50), width=3); hd.line([p, 0, p, H], fill=0, width=3)
    if stencil:
        f = font(34); tw = d.textlength(stencil, font=f)
        d.text(((W - tw) / 2, 300), stencil, font=f, fill=(225, 225, 215))
    img = grime(img, 0.35, 48, 0.55); d = ImageDraw.Draw(img)
    scratches(d, 70, (210, 210, 205), (35, 35, 35))
    save(img, hi, name, 5.0)

# ------------------------------------------------------------- shipping crate: slats + frame + stencils
def crate():
    y = np.arange(H)[:, None]
    warp = noise(W, H, 64) * 14
    grain = np.sin((y + warp) * 0.5 + noise(W, H, 16) * 3.0) * 0.5 + 0.5
    base = np.array([0.55, 0.42, 0.26]); dark = np.array([0.30, 0.21, 0.12])
    col = dark + (base - dark) * (grain * 0.7 + 0.3 * noise(W, H, 8, 2))[..., None]
    hgt = grain * 0.4
    for i in range(5):  # 5 horizontal slats with gaps
        y0 = i * 102
        col[y0:y0 + 102] *= 0.88 + 0.22 * random.random()
        col[y0:y0 + 5] *= 0.3; hgt[y0:y0 + 5] -= 0.6
    img = to_img(col); d = ImageDraw.Draw(img); hi = to_img(np.clip(hgt, 0, 1)); hd = ImageDraw.Draw(hi)
    fr = (110, 82, 48)
    for (a, b) in (([0, 0, 40, H]), ([W - 40, 0, W, H])), (([0, 0, W, 40]), ([0, H - 40, W, H])):
        pass
    d.rectangle([0, 0, 38, H], fill=fr); d.rectangle([W - 38, 0, W, H], fill=fr)
    d.rectangle([0, 0, W, 38], fill=fr); d.rectangle([0, H - 38, W, H], fill=fr)
    hd.rectangle([0, 0, 38, H], fill=255); hd.rectangle([W - 38, 0, W, H], fill=255)
    hd.rectangle([0, 0, W, 38], fill=255); hd.rectangle([0, H - 38, W, H], fill=255)
    d.line([38, 38, W - 38, H - 38], fill=fr, width=34); hd.line([38, 38, W - 38, H - 38], fill=255, width=34)
    for (nx, ny) in ((19, 19), (W - 19, 19), (19, H - 19), (W - 19, H - 19), (W // 2, 19), (W // 2, H - 19)):
        d.ellipse([nx - 5, ny - 5, nx + 5, ny + 5], fill=(60, 60, 64)); hd.ellipse([nx - 5, ny - 5, nx + 5, ny + 5], fill=255)
    f = font(40)
    d.text((70, 150), "FRAGILE", font=f, fill=(25, 18, 12)); d.text((300, 330), "AX-307", font=font(30), fill=(25, 18, 12))
    d.polygon([(380, 120), (410, 80), (440, 120)], fill=(25, 18, 12)); d.rectangle([402, 120, 418, 160], fill=(25, 18, 12))
    img = grime(img, 0.3, 48, 0.55); d = ImageDraw.Draw(img)
    scratches(d, 40, (45, 28, 14), (190, 160, 110))
    save(img, hi, "map_crate", 4.0)

# ------------------------------------------------------------- cardboard box: corrugation + tape + label
def cardboard():
    x = np.arange(W)[None, :]
    corr = (np.sin(x * 0.9) * 0.5 + 0.5) * 0.08
    n = noise(W, H, 32, 3)
    col = np.array([0.62, 0.47, 0.30])[None, None, :] * (0.85 + 0.2 * n[..., None] + corr[..., None])
    img = to_img(col); d = ImageDraw.Draw(img)
    hi = to_img(np.tile(corr * 4, (H, 1)) + n * 0.1); hd = ImageDraw.Draw(hi)
    d.rectangle([W // 2 - 36, 0, W // 2 + 36, H], fill=(150, 125, 90)); hd.rectangle([W // 2 - 36, 0, W // 2 + 36, H], fill=200)
    d.line([0, H // 2, W, H // 2], fill=(110, 82, 52), width=3); hd.line([0, H // 2, W, H // 2], fill=0, width=3)
    d.rectangle([60, 320, 200, 410], fill=(225, 222, 210)); d.rectangle([60, 320, 200, 410], outline=(80, 80, 80), width=2)
    for k in range(6):
        d.line([72, 336 + k * 12, 72 + random.randint(60, 115), 336 + k * 12], fill=(40, 40, 40), width=3)
    d.text((300, 80), "THIS SIDE UP", font=font(26), fill=(60, 40, 25))
    img = grime(img, 0.25, 40, 0.6); d = ImageDraw.Draw(img)
    for _ in range(25):
        x0, y0 = random.randrange(W), random.randrange(H)
        d.line([x0, y0, x0 + random.randint(-30, 30), y0 + random.randint(-30, 30)], fill=(105, 78, 48), width=2)
    save(img, hi, "map_cardboard", 3.0)

# ------------------------------------------------------------- seat fabric (worn blue-grey weave)
def fabric():
    x = np.arange(W)[None, :]; y = np.arange(H)[:, None]
    weave = (np.sin(x * 1.6) * np.sin(y * 1.6)) * 0.5 + 0.5
    n = noise(W, H, 48, 3)
    col = np.array([0.20, 0.25, 0.34])[None, None, :] * (0.8 + 0.2 * weave[..., None] + 0.25 * n[..., None])
    img = to_img(col); d = ImageDraw.Draw(img)
    for _ in range(6):  # stains / worn patches
        cx, cy, r = random.randrange(W), random.randrange(H), random.randint(15, 45)
        d.ellipse([cx - r, cy - r * 0.7, cx + r, cy + r * 0.7], fill=(38, 42, 50))
    for _ in range(4):  # tears with foam showing
        cx, cy = random.randrange(40, W - 40), random.randrange(40, H - 40)
        d.line([cx, cy, cx + random.randint(-30, 30), cy + random.randint(10, 30)], fill=(200, 185, 120), width=4)
    img = grime(img, 0.3, 64, 0.55)
    save(img, weave * 0.3 + n * 0.2, "map_fabric", 2.5)

# ------------------------------------------------------------- desk / counter laminate (wood-grain + chips)
def laminate():
    y = np.arange(H)[:, None]
    warp = noise(W, H, 96) * 20
    grain = np.sin((y + warp) * 0.25 + noise(W, H, 24) * 2.0) * 0.5 + 0.5
    base = np.array([0.52, 0.40, 0.28]); dark = np.array([0.36, 0.26, 0.17])
    col = dark + (base - dark) * grain[..., None]
    img = to_img(col); d = ImageDraw.Draw(img)
    for _ in range(18):  # cup rings, chips, pen marks
        cx, cy = random.randrange(W), random.randrange(H)
        r = random.randint(12, 22)
        if random.random() < 0.5:
            d.ellipse([cx - r, cy - r, cx + r, cy + r], outline=(70, 50, 32), width=2)
        else:
            d.line([cx, cy, cx + random.randint(-50, 50), cy + random.randint(-8, 8)], fill=(30, 30, 60), width=1)
    for _ in range(8):
        cx, cy = random.randrange(W), random.randrange(H)
        d.polygon([(cx, cy), (cx + 9, cy + 2), (cx + 4, cy + 8)], fill=(200, 185, 160))
    img = grime(img, 0.25, 64, 0.6)
    save(img, grain * 0.2, "map_laminate", 2.0)

# ------------------------------------------------------------- dark painted steel (cabinets, frames, carts)
def steel(name, tint):
    n = noise(W, H, 4, 2) * 0.3 + noise(W, H, 96, 3) * 0.5
    col = np.array(tint)[None, None, :] * (0.8 + 0.3 * n[..., None])
    img = to_img(col); d = ImageDraw.Draw(img); hi = to_img(n * 0.15); hd = ImageDraw.Draw(hi)
    for _ in range(14):  # chipped paint -> bare metal + rust halo
        cx, cy = random.randrange(W), random.randrange(H); r = random.randint(3, 9)
        d.ellipse([cx - r - 4, cy - r - 3, cx + r + 4, cy + r + 3], fill=(95, 55, 30))
        d.ellipse([cx - r, cy - r, cx + r, cy + r], fill=(160, 160, 165)); hd.ellipse([cx - r, cy - r, cx + r, cy + r], fill=0)
    img = grime(img, 0.35, 48, 0.5); d = ImageDraw.Draw(img)
    scratches(d, 80, (190, 190, 195), (30, 30, 30))
    save(img, hi, name, 4.0)

# ------------------------------------------------------------- sign panel (backlit wayfinding board, text drawn per sign)
def sign_board():
    n = noise(W, H, 64, 3)
    col = np.array([0.08, 0.09, 0.11])[None, None, :] * (0.85 + 0.3 * n[..., None])
    img = to_img(col); d = ImageDraw.Draw(img); hi = to_img(n * 0.1); hd = ImageDraw.Draw(hi)
    d.rectangle([0, 0, W - 1, H - 1], outline=(70, 72, 76), width=18); hd.rectangle([0, 0, W - 1, H - 1], outline=255, width=18)
    d.rectangle([18, H - 70, W - 18, H - 52], fill=(200, 150, 20))
    for xx in (40, W - 40):
        for yy in (40, H - 40):
            d.ellipse([xx - 6, yy - 6, xx + 6, yy + 6], fill=(160, 160, 165)); hd.ellipse([xx - 6, yy - 6, xx + 6, yy + 6], fill=255)
    img = grime(img, 0.4, 48, 0.5); d = ImageDraw.Draw(img)
    scratches(d, 40, (120, 120, 120), (10, 10, 10))
    save(img, hi, "map_sign_board", 3.0)

# ------------------------------------------------------------- roll-up exit shutter: slats + hazard bottom + EXIT stencil
def shutter():
    brushed = noise(W, H, 4, 2) * 0.3 + noise(W, H, 128, 3) * 0.35
    c = np.array([0.5, 0.18, 0.15])[None, None, :] * (0.75 + 0.35 * brushed[..., None])
    img = to_img(c); d = ImageDraw.Draw(img); hgt = brushed * 0.2
    y = np.arange(H)
    slat = ((y % 32) / 32.0)
    hgt = hgt + (np.sin(slat * np.pi) * 0.6)[:, None]
    hi = to_img(np.clip(hgt, 0, 1)); hd = ImageDraw.Draw(hi)
    for yy in range(0, H, 32):
        d.line([0, yy, W, yy], fill=(28, 10, 8), width=3); d.line([0, yy + 3, W, yy + 3], fill=(170, 90, 80), width=1)
    by0, by1 = H - 70, H - 14
    for k in range(-H, W + H, 44):
        d.polygon([(k, by1), (k + 22, by1), (k + 22 + (by1 - by0), by0), (k + (by1 - by0), by0)], fill=(230, 180, 20))
        d.polygon([(k + 22, by1), (k + 44, by1), (k + 44 + (by1 - by0), by0), (k + 22 + (by1 - by0), by0)], fill=(25, 25, 25))
    d.rectangle([0, H - 14, W, H], fill=(30, 30, 32)); hd.rectangle([0, H - 14, W, H], fill=255)
    f = font(80); tw = d.textlength("EXIT", font=f)
    d.text(((W - tw) / 2, 150), "EXIT", font=f, fill=(240, 240, 235))
    s = font(22); sub = "EMERGENCY EXIT - KEYCARD + POWER"; tw2 = d.textlength(sub, font=s)
    d.text(((W - tw2) / 2, 260), sub, font=s, fill=(225, 215, 160))
    img = grime(img, 0.35, 48, 0.55); d = ImageDraw.Draw(img)
    scratches(d, 70, (205, 205, 200), (35, 35, 35), H // 3, H)
    save(img, hi, "exit_shutter", 5.0)

wall(); floor_terminal(); floor_hangar(); floor_tarmac(); ceiling()
metal_panel("map_fuselage", (0.62, 0.64, 0.68), 128, None)
metal_panel("map_metal_panel", (0.44, 0.46, 0.50), 64, None)
crate(); cardboard(); fabric(); laminate()
steel("map_steel_dark", (0.20, 0.22, 0.25)); steel("map_steel_yellow", (0.62, 0.50, 0.12))
sign_board(); shutter()
print("map textures written to", OUT)
