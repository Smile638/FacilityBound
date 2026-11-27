#!/usr/bin/env python3
"""Authoring helper (map pass v2, Freight Depot): generates ONLY the new surface textures the
Freight Depot map adds (the airport textures from gen_map_textures.py are untouched).
Same recipe / resolution as gen_map_textures.py (512 px tileable albedo + normal, hand-drawn
seams, rust, grime) so the new map sits at the same detail level as the doors and the airport.
  map_container      : corrugated container siding (neutral, tinted per container), rust streaks, dents
  map_concrete       : poured concrete with form-tie holes, board marks, oil stains
  map_floor_grating  : diamond tread plate with welded seams, scuffs and rust at the edges
  map_corrugated     : galvanised trapezoidal cladding (warehouse / pump-house walls, trailer bodies)
Writes art/textures/<name>_{albedo,normal}.png and art/materials/<name>.tres (CC0, made here)."""
import os, random
import numpy as np
from PIL import Image, ImageDraw, ImageFilter
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "art", "textures")
MAT = os.path.join(ROOT, "art", "materials")
rng = np.random.default_rng(2611)
random.seed(2611)
W = H = 512


def noise(w, h, scale, octaves=4):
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
    # wrap-around gradient so the tiling has no seam
    gx = (np.roll(hgt, -1, 1) - np.roll(hgt, 1, 1)) * 0.5
    gy = (np.roll(hgt, -1, 0) - np.roll(hgt, 1, 0)) * 0.5
    nx = -gx * strength; ny = gy * strength; nz = np.ones_like(hgt)
    l = np.sqrt(nx * nx + ny * ny + nz * nz)
    n = np.stack([nx / l, ny / l, nz / l], -1)
    return Image.fromarray(((n * 0.5 + 0.5) * 255).astype(np.uint8))


def to_img(c):
    return Image.fromarray((np.clip(c, 0, 1) * 255).astype(np.uint8))


def save(img, hgt, name, strength):
    img.save(os.path.join(OUT, name + "_albedo.png"))
    normal_from_height(hgt, strength).save(os.path.join(OUT, name + "_normal.png"))


def write_mat(name, scale, rough, metallic=0.0, world=True, extra=""):
    with open(os.path.join(MAT, name + ".tres"), "w") as f:
        f.write('[gd_resource type="StandardMaterial3D" load_steps=3 format=3]\n\n')
        f.write('[ext_resource type="Texture2D" path="res://art/textures/%s_albedo.png" id="1"]\n' % name)
        f.write('[ext_resource type="Texture2D" path="res://art/textures/%s_normal.png" id="2"]\n\n' % name)
        f.write('[resource]\nresource_name = "%s"\nalbedo_texture = ExtResource("1")\n' % name)
        if metallic:
            f.write("metallic = %s\n" % metallic)
        f.write("roughness = %s\nnormal_enabled = true\nnormal_scale = 1\nnormal_texture = ExtResource(\"2\")\n" % rough)
        f.write("uv1_triplanar = true\n")
        if world:
            f.write("uv1_world_triplanar = true\n")
        f.write("uv1_scale = Vector3(%s, %s, %s)\nuv1_triplanar_sharpness = 4.0\ntexture_filter = 5\n" % (scale, scale, scale))
        f.write(extra)


def rust_streaks(arr, hgt, n, col=(0.42, 0.22, 0.1), from_top=True):
    for _ in range(n):
        x = random.randrange(W); y0 = random.randrange(H); ln = random.randint(40, 220); w = random.randint(2, 7)
        for k in range(ln):
            yy = (y0 + k) % H
            a = (1 - k / ln) * random.uniform(0.25, 0.6)
            xs = slice(max(0, x - w // 2), min(W, x + w // 2 + 1))
            arr[yy, xs] = arr[yy, xs] * (1 - a) + np.array(col) * a


# ------------------------------------------------------------- container siding (2 m per tile, vertical corrugation)
def container():
    x = np.arange(W)[None, :].repeat(H, 0) / W
    ribs = 8  # 8 corrugations per 2 m tile
    ph = (x * ribs) % 1.0
    prof = np.clip(np.abs(ph - 0.5) * 4 - 0.6, 0, 1)  # trapezoid profile 0..1
    hgt = prof * 0.7 + noise(W, H, 6, 2) * 0.05
    dents = noise(W, H, 160, 2)
    hgt += np.clip(dents - 0.75, 0, 1) * 0.8
    base = 0.78 + 0.12 * noise(W, H, 96, 3)
    shade = 0.86 + 0.14 * prof  # faces of the ribs catch the light differently
    col = np.stack([base * shade] * 3, -1) * np.array([0.98, 0.98, 1.0])
    rust_streaks(col, hgt, 26)
    # chipped paint spots -> rust
    img = to_img(col); d = ImageDraw.Draw(img)
    for _ in range(22):
        cx, cy = random.randrange(W), random.randrange(H); r = random.randint(1, 3)
        d.ellipse([cx - r, cy - r, cx + r + 2, cy + r], fill=(120, 78, 50))
    g = noise(W, H, 48, 3)
    arr = np.asarray(img, dtype=np.float64) * (1.0 - 0.16 * np.clip((g - 0.55) * 3, 0, 1))[..., None]
    # bottom dirt band (the lower 15 % of a tile reads as road grime when tiles line up)
    save(Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8)), hgt, "map_container", 6.0)
    write_mat("map_container", 0.5, 0.6, 0.35, world=False)


# ------------------------------------------------------------- poured concrete (4 m per tile)
def concrete():
    n = noise(W, H, 64, 5)
    fine = noise(W, H, 3, 2)
    v = 0.52 + 0.16 * n + 0.06 * fine
    col = np.stack([v, v * 0.99, v * 0.96], -1)
    hgt = n * 0.2 + fine * 0.15
    img = to_img(col); d = ImageDraw.Draw(img); hi = to_img(hgt); hd = ImageDraw.Draw(hi)
    for yy in range(0, H, 128):  # form-board lines
        d.line([0, yy, W, yy], fill=(105, 104, 100), width=2); hd.line([0, yy, W, yy], fill=20, width=2)
    for yy in range(64, H, 128):  # form-tie holes
        for xx in range(64, W, 128):
            d.ellipse([xx - 5, yy - 5, xx + 5, yy + 5], fill=(70, 70, 68)); hd.ellipse([xx - 5, yy - 5, xx + 5, yy + 5], fill=0)
    for _ in range(6):  # oil / water stains
        cx, cy = random.randrange(W), random.randrange(H); r = random.randint(20, 60)
        st = Image.new("L", (W, H), 0); ImageDraw.Draw(st).ellipse([cx - r, cy - r * 0.7, cx + r, cy + r * 0.7], fill=90)
        st = st.filter(ImageFilter.GaussianBlur(14))
        a = np.asarray(st, dtype=np.float64)[..., None] / 255.0
        img = Image.fromarray(np.clip(np.asarray(img, dtype=np.float64) * (1 - a * 0.55), 0, 255).astype(np.uint8))
        d = ImageDraw.Draw(img)
    for _ in range(9):  # hairline cracks
        x0, y0 = random.randrange(W), random.randrange(H)
        pts = [(x0, y0)]
        for k in range(random.randint(3, 8)):
            x0 += random.randint(-6, 18); y0 += random.randint(-4, 10); pts.append((x0, y0))
        d.line(pts, fill=(112, 111, 107), width=1); hd.line(pts, fill=60, width=1)
    save(img, np.asarray(hi, dtype=np.float64) / 255.0, "map_concrete", 3.0)
    write_mat("map_concrete", 0.25, 0.9)


# ------------------------------------------------------------- diamond tread plate (1.25 m per tile)
def grating():
    yy, xx = np.mgrid[0:H, 0:W]
    p = 32  # lug pitch
    u = (xx % p) - p / 2; v = (yy % p) - p / 2
    flip = ((xx // p + yy // p) % 2) * 2 - 1
    a = (u + flip * v) / np.sqrt(2); b = (u - flip * v) / np.sqrt(2)
    lug = np.clip(1 - (np.abs(a) / 11) ** 2 - (np.abs(b) / 2.6) ** 2, 0, 1)
    hgt = np.sqrt(lug) * 0.9 + noise(W, H, 5, 2) * 0.06
    base = 0.46 + 0.1 * noise(W, H, 80, 3)
    col = np.stack([base, base * 1.01, base * 1.04], -1) * (0.85 + 0.3 * lug[..., None])
    worn = noise(W, H, 120, 3)
    col = col * (1 - 0.25 * np.clip((worn - 0.6) * 3, 0, 1))[..., None] + np.array([0.6, 0.6, 0.62]) * (0.25 * lug * np.clip((worn - 0.5) * 2, 0, 1))[..., None]
    img = to_img(col); d = ImageDraw.Draw(img); hi = to_img(hgt); hd = ImageDraw.Draw(hi)
    for q in (0, 256):  # plate seams with weld beads
        d.line([0, q, W, q], fill=(55, 55, 58), width=3); hd.line([0, q, W, q], fill=0, width=3)
        d.line([q, 0, q, H], fill=(55, 55, 58), width=3); hd.line([q, 0, q, H], fill=0, width=3)
        for k in range(0, W, 6):
            d.ellipse([k - 2, q + 3, k + 2, q + 7], fill=(95, 90, 85)); hd.ellipse([k - 2, q + 3, k + 2, q + 7], fill=200)
    arr = np.asarray(img, dtype=np.float64) / 255.0
    rust_streaks(arr, hgt, 10, (0.4, 0.24, 0.12))
    save(to_img(arr), np.asarray(hi, dtype=np.float64) / 255.0, "map_floor_grating", 5.0)
    write_mat("map_floor_grating", 0.8, 0.55, 0.6)


# ------------------------------------------------------------- galvanised trapezoidal cladding (2 m per tile, vertical)
def corrugated():
    x = np.arange(W)[None, :].repeat(H, 0) / W
    ph = (x * 5) % 1.0
    prof = np.clip(np.abs(ph - 0.5) * 5 - 0.9, 0, 1)
    spangle = noise(W, H, 10, 2)
    base = 0.6 + 0.1 * noise(W, H, 128, 3) + 0.05 * spangle
    col = np.stack([base, base * 1.01, base * 1.03], -1) * (0.85 + 0.15 * prof[..., None])
    hgt = prof * 0.8 + spangle * 0.03
    for yy in (0, 256):  # sheet laps with screws
        col[yy:yy + 3] *= 0.6
        hgt[yy:yy + 3] -= 0.3
        for xs in range(0, W, 51):
            col[yy + 8:yy + 13, xs:xs + 5] = 0.85
            hgt[yy + 8:yy + 13, xs:xs + 5] += 0.5
    rust_streaks(col, hgt, 14, (0.36, 0.22, 0.12))
    g = noise(W, H, 48, 3)
    col *= (1.0 - 0.15 * np.clip((g - 0.55) * 3, 0, 1))[..., None]
    save(to_img(col), hgt, "map_corrugated", 5.0)
    write_mat("map_corrugated", 0.5, 0.45, 0.55, world=True)


container(); concrete(); grating(); corrugated()
print("written: map_container, map_concrete, map_floor_grating, map_corrugated")
