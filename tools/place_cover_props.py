#!/usr/bin/env python3
"""Authoring helper (NOT used at runtime): the hand-picked cover-prop placements for the airport,
checked and written into res://scenes/airport.tscn as ordinary placed prefab instances under
Airport/CoverProps (re-running replaces only that block). After that the props are normal nodes:
move / delete / add them in the editor like any wall or door.

Every placement below was chosen by hand per room. The checker enforces:
  - props only on free floor cells (no walls, doors, objectives, existing cover/obstacles)
  - >= CLEAR tiles free around doors / doorway gaps, objectives, exits and spawns
  - concourse corridors stay clear (props only in rooms, hangars, tower, fuel depot)
  - every floor cell reachable before is still reachable for the hunter (who cannot pass any
    prop) and the survivor (crawls under the low ones) -> no sealed pockets
Cells are map tiles (2 m) of tools/map_layout.txt: x = column, y = row."""
import os, re, sys
from collections import deque
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CLEAR = 2
rows = open(os.path.join(ROOT, "tools/map_layout.txt")).read().split("\n")
H = len(rows); W = len(rows[0])
g = [list(r) for r in rows]

PREFABS = {
    "desk": ("res://scenes/prefabs/props/desk.tscn", True),
    "seats": ("res://scenes/prefabs/props/seat_row.tscn", True),
    "cart": ("res://scenes/prefabs/props/luggage_cart.tscn", True),
    "bench": ("res://scenes/prefabs/props/workbench.tscn", True),
    "cabinets": ("res://scenes/prefabs/props/office_cabinets.tscn", False),
    "boxes": ("res://scenes/prefabs/props/box_stack.tscn", False),
    "crates": ("res://scenes/prefabs/props/crate_stack.tscn", False),
    "pallet": ("res://scenes/prefabs/props/pallet_stack.tscn", False),
    "luggage": ("res://scenes/prefabs/props/luggage_pile.tscn", False),
}

# (room, kind, x, y, w, h, facing)  - north side; SOUTH_* are the south terminal (own picks)
N_ROOMS = [
    # Security office (stash behind the keycard door): desks, chairs, cabinets, boxes
    ("Office N", "desk", 12, 1, 1, 1, 0), ("Office N", "desk", 14, 1, 1, 1, 0),
    ("Office N", "desk", 20, 1, 1, 1, 0), ("Office N", "desk", 22, 1, 1, 1, 0),
    ("Office N", "desk", 13, 4, 1, 1, 2), ("Office N", "desk", 13, 5, 1, 1, 0),
    ("Office N", "desk", 21, 4, 1, 1, 2), ("Office N", "desk", 21, 5, 1, 1, 0),
    ("Office N", "cabinets", 11, 7, 1, 1, 1), ("Office N", "cabinets", 11, 8, 1, 1, 1),
    ("Office N", "cabinets", 24, 3, 1, 1, 3), ("Office N", "cabinets", 24, 4, 1, 1, 3),
    ("Office N", "boxes", 24, 8, 1, 1, 0), ("Office N", "boxes", 24, 9, 1, 1, 0), ("Office N", "boxes", 11, 10, 1, 1, 0),
    # Baggage storage: crates, pallets, carts
    ("Storage N", "crates", 32, 1, 1, 1, 0), ("Storage N", "crates", 33, 1, 1, 1, 0), ("Storage N", "crates", 34, 1, 1, 1, 0),
    ("Storage N", "pallet", 36, 2, 1, 1, 0), ("Storage N", "pallet", 37, 2, 1, 1, 0),
    ("Storage N", "pallet", 31, 5, 1, 1, 0), ("Storage N", "pallet", 32, 5, 1, 1, 0),
    ("Storage N", "crates", 35, 5, 1, 1, 0),
    ("Storage N", "cart", 27, 7, 2, 1, 0),
    ("Storage N", "boxes", 26, 8, 1, 1, 0), ("Storage N", "boxes", 26, 9, 1, 1, 0),
    # Exit hall (gate seating, lost luggage) - centre aisle to the exit stays clear
    ("Exit hall N", "seats", 43, 2, 3, 1, 0), ("Exit hall N", "seats", 43, 5, 3, 1, 0), ("Exit hall N", "seats", 43, 8, 3, 1, 0),
    ("Exit hall N", "seats", 53, 2, 3, 1, 0), ("Exit hall N", "seats", 53, 5, 3, 1, 0), ("Exit hall N", "seats", 53, 8, 3, 1, 0),
    ("Exit hall N", "luggage", 46, 10, 1, 1, 0), ("Exit hall N", "luggage", 56, 10, 1, 1, 0), ("Exit hall N", "luggage", 41, 10, 1, 1, 0),
    # Gate lounge: seating rows, luggage
    ("Gate lounge N", "seats", 68, 3, 3, 1, 0), ("Gate lounge N", "seats", 68, 6, 3, 1, 0), ("Gate lounge N", "seats", 62, 8, 2, 1, 0),
    ("Gate lounge N", "luggage", 73, 1, 1, 1, 0), ("Gate lounge N", "luggage", 73, 9, 1, 1, 0), ("Gate lounge N", "luggage", 60, 10, 1, 1, 0),
    ("Gate lounge N", "cart", 71, 9, 2, 1, 0),
    # Maintenance: storage (workbench, cabinets, crates, pallets, cart, boxes)
    ("Maintenance N", "bench", 76, 1, 2, 1, 0), ("Maintenance N", "cabinets", 75, 3, 1, 1, 1), ("Maintenance N", "cabinets", 75, 4, 1, 1, 1),
    ("Maintenance N", "crates", 79, 1, 1, 1, 0), ("Maintenance N", "crates", 80, 1, 1, 1, 0),
    ("Maintenance N", "pallet", 78, 5, 1, 1, 0), ("Maintenance N", "pallet", 79, 5, 1, 1, 0),
    ("Maintenance N", "cart", 76, 8, 2, 1, 0),
    ("Maintenance N", "boxes", 88, 8, 1, 1, 0), ("Maintenance N", "boxes", 88, 9, 1, 1, 0),
    ("Maintenance N", "crates", 81, 4, 1, 1, 0), ("Maintenance N", "crates", 82, 4, 1, 1, 0),
]
S_ROOMS = [
    ("Office S", "desk", 12, 70, 1, 1, 2), ("Office S", "desk", 14, 70, 1, 1, 2),
    ("Office S", "desk", 20, 70, 1, 1, 2), ("Office S", "desk", 22, 70, 1, 1, 2),
    ("Office S", "desk", 13, 67, 1, 1, 0), ("Office S", "desk", 13, 66, 1, 1, 2),
    ("Office S", "desk", 21, 68, 1, 1, 0), ("Office S", "desk", 21, 67, 1, 1, 2),
    ("Office S", "cabinets", 11, 64, 1, 1, 1), ("Office S", "cabinets", 11, 63, 1, 1, 1),
    ("Office S", "cabinets", 24, 68, 1, 1, 3), ("Office S", "cabinets", 24, 67, 1, 1, 3),
    ("Office S", "boxes", 11, 61, 1, 1, 0), ("Office S", "boxes", 12, 61, 1, 1, 0), ("Office S", "boxes", 24, 70, 1, 1, 0),
    ("Storage S", "crates", 33, 70, 1, 1, 0), ("Storage S", "crates", 34, 70, 1, 1, 0), ("Storage S", "crates", 35, 70, 1, 1, 0),
    ("Storage S", "pallet", 37, 69, 1, 1, 0), ("Storage S", "pallet", 37, 68, 1, 1, 0),
    ("Storage S", "pallet", 26, 70, 1, 1, 0), ("Storage S", "pallet", 27, 70, 1, 1, 0),
    ("Storage S", "crates", 35, 64, 1, 1, 0),
    ("Storage S", "cart", 26, 62, 2, 1, 0),
    ("Storage S", "boxes", 37, 61, 1, 1, 0), ("Storage S", "boxes", 38, 61, 1, 1, 0),
    ("Exit hall S", "seats", 52, 63, 3, 1, 0), ("Exit hall S", "seats", 53, 66, 3, 1, 0), ("Exit hall S", "seats", 53, 69, 3, 1, 0),
    ("Exit hall S", "seats", 41, 69, 3, 1, 0), ("Exit hall S", "seats", 43, 62, 3, 1, 0),
    ("Exit hall S", "luggage", 57, 61, 1, 1, 0), ("Exit hall S", "luggage", 41, 61, 1, 1, 0), ("Exit hall S", "luggage", 58, 70, 1, 1, 0),
    ("Gate lounge S", "seats", 68, 68, 3, 1, 0), ("Gate lounge S", "seats", 68, 65, 3, 1, 0), ("Gate lounge S", "seats", 66, 70, 2, 1, 0),
    ("Gate lounge S", "luggage", 73, 70, 1, 1, 0), ("Gate lounge S", "luggage", 73, 62, 1, 1, 0), ("Gate lounge S", "luggage", 60, 61, 1, 1, 0),
    ("Gate lounge S", "cart", 70, 62, 2, 1, 0),
    ("Maintenance S", "bench", 76, 70, 2, 1, 2), ("Maintenance S", "cabinets", 75, 68, 1, 1, 1), ("Maintenance S", "cabinets", 75, 67, 1, 1, 1),
    ("Maintenance S", "crates", 79, 70, 1, 1, 0), ("Maintenance S", "crates", 80, 70, 1, 1, 0),
    ("Maintenance S", "pallet", 78, 66, 1, 1, 0), ("Maintenance S", "pallet", 79, 66, 1, 1, 0),
    ("Maintenance S", "cart", 87, 62, 2, 1, 0),
    ("Maintenance S", "boxes", 88, 64, 1, 1, 0), ("Maintenance S", "boxes", 87, 64, 1, 1, 0),
    ("Maintenance S", "crates", 82, 67, 1, 1, 0), ("Maintenance S", "crates", 83, 67, 1, 1, 0),
]
OTHER = [
    # West hangar (storage): pallets, crates, workbench, cart
    ("West hangar", "pallet", 9, 29, 1, 1, 0), ("West hangar", "pallet", 10, 29, 1, 1, 0),
    ("West hangar", "crates", 2, 27, 1, 1, 0), ("West hangar", "crates", 3, 27, 1, 1, 0),
    ("West hangar", "bench", 8, 38, 2, 1, 0), ("West hangar", "cart", 9, 42, 2, 1, 0),
    ("West hangar", "boxes", 18, 44, 1, 1, 0), ("West hangar", "crates", 11, 32, 1, 1, 0),
    # East hangar
    ("East hangar", "pallet", 88, 29, 1, 1, 0), ("East hangar", "pallet", 89, 29, 1, 1, 0),
    ("East hangar", "crates", 96, 31, 1, 1, 0), ("East hangar", "crates", 97, 31, 1, 1, 0),
    ("East hangar", "bench", 91, 37, 2, 1, 0), ("East hangar", "cart", 92, 43, 2, 1, 0),
    ("East hangar", "boxes", 81, 44, 1, 1, 0), ("East hangar", "crates", 88, 33, 1, 1, 0),
    # Control tower (office) + fuel depot (storage)
    ("Tower", "desk", 73, 24, 1, 1, 0), ("Tower", "cabinets", 73, 25, 1, 1, 3), ("Tower", "boxes", 73, 26, 1, 1, 0),
    ("Fuel depot", "crates", 27, 41, 1, 1, 0), ("Fuel depot", "pallet", 27, 42, 1, 1, 0), ("Fuel depot", "boxes", 33, 45, 1, 1, 0),
]
PLACEMENTS = N_ROOMS + S_ROOMS + OTHER

# ---------------------------------------------------------------- protected cells
def cheb_ring(cells, r=CLEAR):
    out = set()
    for (x, y) in cells:
        for dy in range(-r, r + 1):
            for dx in range(-r, r + 1):
                out.add((x + dx, y + dy))
    return out

floor = {(x, y) for y in range(H) for x in range(W) if g[y][x] in ".,"}
special = {(x, y): g[y][x] for y in range(H) for x in range(W) if g[y][x] in "BKNSbkpVH"}
# doorway gaps: floor cells inside a wall line (wall on both sides along one axis)
gaps = set()
for (x, y) in floor:
    if 0 < x < W - 1 and 0 < y < H - 1:
        if (g[y][x - 1] == "#" and g[y][x + 1] == "#") or (g[y - 1][x] == "#" and g[y + 1][x] == "#"):
            gaps.add((x, y))
protect = cheb_ring(set(special) | gaps)
corridors = {(x, y) for y in list(range(12, 20)) + list(range(52, 60)) for x in range(11, 89)}  # concourses
blocked0 = {(x, y) for y in range(H) for x in range(W) if g[y][x] in "#Pxcw"}

def cells_of(p):
    _, _, x, y, w, h, _ = p
    return [(x + i, y + j) for j in range(h) for i in range(w)]

errors = []
occupied = {}
for p in PLACEMENTS:
    for c in cells_of(p):
        if c not in floor:
            errors.append("%s %s at %s: not free floor (%s)" % (p[0], p[1], c, g[c[1]][c[0]]))
        if c in protect:
            errors.append("%s %s at %s: inside the %d-tile clearance of a door/objective/exit/spawn" % (p[0], p[1], c, CLEAR))
        if c in corridors:
            errors.append("%s %s at %s: in a concourse corridor" % (p[0], p[1], c))
        if c in occupied:
            errors.append("%s %s at %s: overlaps %s" % (p[0], p[1], c, occupied[c]))
        occupied[c] = "%s %s" % (p[0], p[1])

def reach(blocked):
    start = next(c for c in sorted(floor) if c not in blocked and c not in special)
    comps = []
    seen = set()
    for s in sorted(floor):
        if s in blocked or s in seen:
            continue
        q = deque([s]); seen.add(s); comp = {s}
        while q:
            x, y = q.popleft()
            for d in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                n = (x + d[0], y + d[1])
                if 0 <= n[0] < W and 0 <= n[1] < H and n not in seen and n not in blocked and g[n[1]][n[0]] not in "#Px":
                    seen.add(n); comp.add(n); q.append(n)
        comps.append(comp)
    return comps

full = {c for p in PLACEMENTS if not PREFABS[p[1]][1] for c in cells_of(p)}
low = {c for p in PLACEMENTS if PREFABS[p[1]][1] for c in cells_of(p)}
# all doors treated open here: we only care that no floor pocket gets sealed by props
walls = {(x, y) for y in range(H) for x in range(W) if g[y][x] in "#Px"}
before_h = reach(walls | {(x, y) for (x, y) in blocked0 if g[y][x] in "cw"})
after_h = reach(walls | {(x, y) for (x, y) in blocked0 if g[y][x] in "cw"} | full | low)
after_s = reach(walls | full)
def comp_count(comps, min_size=1):
    return len([c for c in comps if len(c) >= min_size])
if comp_count(after_h) > comp_count(before_h):
    small = sorted([c for c in after_h if len(c) < 30], key=len)
    errors.append("hunter grid: %d -> %d regions (sealed pocket(s): %s)" % (comp_count(before_h), comp_count(after_h), [sorted(c)[:4] for c in small]))
if comp_count(after_s) > comp_count(reach(walls)):
    errors.append("survivor grid gained regions")

if errors:
    print("\n".join(errors))
    sys.exit(1)

# ---------------------------------------------------------------- summary + ascii check
from collections import Counter, defaultdict
per_room = defaultdict(Counter)
for p in PLACEMENTS:
    per_room[p[0]][p[1]] += 1
for room, cnt in per_room.items():
    print("%-16s %s" % (room, ", ".join("%s x%d" % kv for kv in sorted(cnt.items()))))
print("total props:", len(PLACEMENTS), "| full-height:", sum(1 for p in PLACEMENTS if not PREFABS[p[1]][1]),
      "| crawl-under:", sum(1 for p in PLACEMENTS if PREFABS[p[1]][1]))
if "--ascii" in sys.argv:
    for c in full: g[c[1]][c[0]] = "F"
    for c in low: g[c[1]][c[0]] = "L"
    print("\n".join("%3d %s" % (y, "".join(r)) for y, r in enumerate(g)))
if "--write" not in sys.argv:
    sys.exit(0)

# ---------------------------------------------------------------- write into airport.tscn
T = 2.0
path = os.path.join(ROOT, "scenes/airport.tscn")
s = open(path).read()
s = re.sub(r'\n\[node name="CoverProps" parent="\."\]\n(?:.|\n)*?(?=\n\[node name="(?!Prop_)|\Z)', "\n", s)
s = re.sub(r'\n\[node name="Prop_[^\n]*\n(?:[a-z_]+ = [^\n]*\n)*', "\n", s)
s = re.sub(r'\[ext_resource type="PackedScene" path="res://scenes/prefabs/props/[^"]*" id="p\d+"\]\n', "", s)
ids = {}
ext_lines = ""
for i, (k, (rp, _)) in enumerate(sorted(PREFABS.items())):
    ids[k] = "p%d" % (i + 1)
    ext_lines += '[ext_resource type="PackedScene" path="%s" id="%s"]\n' % (rp, ids[k])
s = re.sub(r'(\[ext_resource [^\n]*\n)(?!\[ext_resource)', lambda m: m.group(1) + ext_lines, s, count=1)
n_ext = len(re.findall(r'^\[ext_resource ', s, re.M))
s = re.sub(r'load_steps=\d+', "load_steps=%d" % (n_ext + 1), s, count=1)
block = '\n[node name="CoverProps" type="Node3D" parent="."]\n'
counter = Counter()
for (room, kind, x, y, w, h, facing) in PLACEMENTS:
    counter[kind] += 1
    cx = (x + w / 2.0) * T; cz = (y + h / 2.0) * T
    nm = "Prop_%s_%s%02d" % (room.replace(" ", ""), kind.capitalize(), counter[kind])
    block += '\n[node name="%s" parent="CoverProps" instance=ExtResource("%s")]\n' % (nm, ids[kind])
    block += "transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, %g, 0, %g)\n" % (cx, cz)
    block += "cells = Vector2i(%d, %d)\n" % (w, h)
    if facing:
        block += "facing = %d\n" % facing
s = s.rstrip("\n") + "\n" + block
open(path, "w").write(s)
print("wrote", len(PLACEMENTS), "props into", path)
