#!/usr/bin/env python3
"""Authoring helper: lays out the FREIGHT DEPOT map (scenes/maps/freight_depot.tscn) on the 2 m nav
grid and writes it as a normal editable scene (same prefabs as the airport: Zones, WallBlocks,
LowCovers, Doors, Objectives, Spawns, PowerLamps, CoverProps + Decor set dressing).
Design brief (Nov 2026): heavily survivor-weighted. Every wall has crawl holes, the container
rows have crevices / raised boxes / trailers the survivor slips under while the 4.5 m monster has to
go round, the warehouse racks and the pump-house pipes / ducts are crawl-through, the loading dock
has a crawlspace. NOT balanced to 50/50 on purpose.
Run:  python3 tools/gen_freight_depot.py  (prints an ASCII preview + counts). The airport is untouched."""
import os, random

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "scenes", "maps", "freight_depot.tscn")
W, H = 80, 60  # cells (2 m)
T = 2.0
random.seed(7)
g = [["." for _ in range(W)] for _ in range(H)]


def put(c, r, ch):
    g[r][c] = ch


def hline(r, c0, c1, ch="#"):
    for c in range(c0, c1 + 1):
        g[r][c] = ch


def vline(c, r0, r1, ch="#"):
    for r in range(r0, r1 + 1):
        g[r][c] = ch


def rect(c0, r0, c1, r1, ch):
    for r in range(r0, r1 + 1):
        for c in range(c0, c1 + 1):
            g[r][c] = ch


# ------------------------------------------------------------------ shell + buildings
hline(0, 0, W - 1); hline(H - 1, 0, W - 1); vline(0, 0, H - 1); vline(W - 1, 0, H - 1)
hline(16, 0, W - 1)          # north block south wall
vline(23, 0, 16); vline(52, 0, 16)
hline(42, 0, 44); vline(44, 42, H - 1)   # warehouse
hline(52, 44, W - 1)         # dock building north wall

# OFFICE (cols 1..22, rows 1..15)
vline(15, 1, 15); hline(7, 15, 22)
rect(16, 3, 16, 4, "b") if False else None
for r in (3, 4): put(15, r, "b")          # security office: boarded door
for r in (11, 12): put(15, r, ".")        # break room: open doorway
put(15, 14, "B")                          # crawl hole into the break room
put(18, 7, "B")                           # crawl hole security <-> break room
for c in (7, 8): put(c, 0, "N")           # EXIT N
for c in (4, 5): put(c, 16, "b")          # office -> yard
for c in (18, 19): put(c, 16, ".")        # open doorway to the yard
put(11, 16, "#")  # closed; fewer concrete-wall crawl holes (count, not size)
put(21, 16, "B")  # kept: office south wall, full original size
for r in (3, 4): put(23, r, "k")          # office <-> customs keycard door
for r in (9, 10): put(23, r, ".")         # open doorway
put(23, 13, "#")  # closed; reduced concrete-wall hole count
put(23, 6, "B")   # kept: office <-> customs, full original size
# office polish (batch 1: 12 of 31 catches were in here, mostly by Exit N): mail-sort racks split
# the room (crawl under the bottom bay, monster walks the middle aisle), a parcel conveyor to crawl
# under, and cabinets that screen the exit from the side
rect(1, 8, 5, 8, "K"); rect(10, 8, 14, 8, "K")
rect(3, 11, 10, 11, "Y")

# CUSTOMS SHED (cols 24..51)
rect(28, 5, 45, 6, "X")                   # inspection sorter line (solid)
rect(27, 10, 34, 10, "Y"); rect(38, 10, 47, 10, "Y")   # conveyors (crawl)
hline(4, 46, 51); put(46, 1, "#"); put(46, 2, "#"); put(46, 3, "B")   # customs cage
for c in (48, 49): put(c, 4, ".")
for c in (30, 31): put(c, 16, ".")        # wide-open loading door to the yard
for c in (42, 43): put(c, 16, "b")
put(36, 16, "#"); put(48, 16, "#"); put(26, 16, "#")  # closed; reduced concrete-wall hole count
for r in (8, 9): put(52, r, ".")          # customs <-> pump house
put(52, 3, "B")   # kept: customs <-> pump house north, full original size
put(52, 13, "#")  # closed; reduced concrete-wall hole count

# PUMP HOUSE (cols 53..78)
rect(55, 2, 56, 3, "O"); rect(60, 2, 61, 3, "O"); rect(65, 2, 66, 3, "O")   # boilers
rect(54, 6, 61, 6, "P"); rect(63, 6, 71, 6, "P")                            # pipe racks (crawl)
vline(66, 9, 15)                          # control room wall
for r in (11, 12): put(66, r, "k")        # keycard door into the control room
rect(65, 14, 67, 14, "V")                 # duct through the control-room wall
vline(73, 1, 7); put(73, 4, "V"); put(72, 4, "V"); put(74, 4, "V")          # valve-room wall + duct
hline(8, 66, 78)                          # control room north wall (closes the room)
put(76, 8, "B")                           # crawl hole valve room <-> control room
for r in (6, 7): put(73, r, ".")          # valve room doorway (walkable)
for c in (58, 59): put(c, 16, "b")
for c in (71, 72): put(c, 16, ".")
put(63, 16, "B")   # kept: pump-house south wall, full original size
put(77, 16, "#"); put(55, 16, "#")  # closed; reduced concrete-wall hole count

# ------------------------------------------------------------------ container yard (rows 17..41)
def crow(r, spec):
    """spec: list of (c0, c1, ch) with ch C (stack), R (raised), T (tarp crevice), . (aisle)."""
    for c0, c1, ch in spec:
        rect(c0, r, c1, r + 1, ch)

crow(20, [(4, 9, "C"), (10, 10, "T"), (11, 16, "C"), (17, 19, "R"), (20, 25, "C"), (28, 33, "C"), (34, 34, "T"), (35, 40, "C"),
          (41, 43, "R"), (44, 49, "C"), (50, 50, "T"), (51, 56, "C"), (59, 64, "C"), (65, 65, "T"), (66, 71, "C"), (72, 74, "R")])
crow(26, [(1, 6, "C"), (7, 7, "T"), (8, 13, "C"), (16, 21, "C"), (22, 24, "R"), (25, 30, "C"), (31, 31, "T"), (32, 37, "C"),
          (40, 45, "C"), (46, 46, "T"), (47, 52, "C"), (53, 55, "R"), (56, 61, "C"), (62, 62, "T"), (63, 68, "C"), (71, 76, "C"), (77, 77, "T"), (78, 78, "C")])
crow(32, [(4, 9, "C"), (10, 12, "R"), (13, 18, "C"), (19, 19, "T"), (20, 25, "C"), (28, 33, "C"), (34, 36, "R"), (37, 42, "C"),
          (43, 43, "T"), (44, 49, "C"), (52, 57, "C"), (58, 58, "T"), (59, 64, "C"), (65, 67, "R"), (68, 73, "C"), (74, 74, "T")])
crow(38, [(1, 6, "C"), (7, 7, "T"), (8, 13, "C"), (14, 16, "R"), (17, 22, "C"), (25, 30, "C"), (31, 31, "T"), (32, 37, "C"),
          (38, 40, "R"), (41, 46, "C"), (49, 54, "C"), (55, 55, "T"), (56, 61, "C"), (62, 64, "R"), (65, 70, "C"), (71, 71, "T"), (72, 77, "C")])
# trailers parked in the lanes (crawl under)
for (r, c0, c1) in [(23, 30, 36), (24, 60, 66), (29, 8, 14), (30, 44, 50), (35, 22, 28), (36, 66, 72), (23, 5, 11)]:
    rect(c0, r, c1, r, "L")

# ------------------------------------------------------------------ warehouse (cols 1..43, rows 43..58)
for r in (46, 50, 54):
    rect(3, r, 13, r, "K"); rect(16, r, 29, r, "K"); rect(32, r, 41, r, "K")
for c in (8, 9): put(c, 42, ".")
for c in (22, 23): put(c, 42, "b")
for c in (38, 39): put(c, 42, "k")
put(15, 42, "B")   # kept: warehouse north, full original size
put(31, 42, "#"); put(3, 42, "#")  # closed; reduced concrete-wall hole count
put(44, 47, "B")   # kept: warehouse east, full original size
put(44, 56, "#")  # closed; reduced concrete-wall hole count
# POWER ROOM C (item 32): a walled switch room in the warehouse's south-west corner (replaces the
# west end of the bottom rack row): doorway from the aisle, a crawl hole on each side
hline(54, 1, 14); vline(14, 54, 58)
for c in (7, 8): put(c, 54, ".")
put(2, 54, "#")   # closed; reduced concrete-wall hole count
put(14, 57, "B")  # kept: warehouse south utility, full original size
rect(8, 57, 11, 57, "P")                  # cable rack along the floor (crawl under)
for r in (49, 50): put(44, r, "b")

# ------------------------------------------------------------------ dock apron + dock building
for c in (50, 56, 62, 68, 74):
    rect(c, 45, c, 50, "L")               # trailers backed onto the dock
rect(45, 51, 78, 51, "Q")                 # dock edge with crawlspace
for c in (53, 54, 65, 66):
    put(c, 51, ".")                       # ramps to the roll-up bays
for c in (53, 54, 65, 66):
    put(c, 52, ".")                       # roll-up bays (open)
for c in (48, 71):
    put(c, 52, "B")                       # kept: dock, full original size (count reduced)
for c in (59, 77):
    put(c, 52, "#")                      # closed; reduced concrete-wall hole count
for c in (61, 62): put(c, H - 1, "S")     # EXIT S
rect(47, 55, 58, 55, "Y"); rect(68, 55, 76, 55, "Y")   # conveyors

# ------------------------------------------------------------------ hand-placed clutter (cells; full-height props block, desks crawl)
props = []  # (type, c0, r0, cw, ch, facing)
def prop(t, c, r, cw=1, ch=1, facing=0):
    for rr in range(r, r + ch):
        for cc in range(c, c + cw):
            assert g[rr][cc] == ".", ("prop on non-floor", t, cc, rr, g[rr][cc])
            g[rr][cc] = "p" if t not in ("DESK", "WORKBENCH", "SEAT_ROW", "LUGGAGE_CART") else "d"
    props.append((t, c, r, cw, ch, facing))

# office: dispatch desks (crawl), cabinets along walls
for c in (3, 6, 9, 12):
    prop("DESK", c, 3); prop("DESK", c, 5)
prop("CABINETS", 1, 1, 2, 1); prop("CABINETS", 13, 1, 2, 1); prop("CABINETS", 1, 9, 1, 2)
prop("CABINETS", 5, 1, 1, 1); prop("CABINETS", 10, 1, 1, 1)   # exit screen
prop("DESK", 4, 12, 2, 1); prop("DESK", 9, 12, 2, 1); prop("BOX_STACK", 13, 14, 1, 1)
prop("DESK", 18, 3); prop("CABINETS", 21, 1, 2, 1); prop("CABINETS", 16, 1, 1, 1)
# POWER ROOM A (item 32, the old break room): switchgear cabinets in the middle, cable rack crawl
prop("CABINETS", 18, 10, 2, 1); prop("CABINETS", 20, 13, 1, 1); prop("BOX_STACK", 22, 9, 1, 1)
# customs
prop("PALLET_STACK", 25, 2); prop("PALLET_STACK", 26, 2); prop("CRATE_STACK", 25, 14); prop("CRATE_STACK", 50, 14)
prop("WORKBENCH", 38, 2, 2, 1); prop("BOX_STACK", 41, 13, 2, 1); prop("DRUMS", 30, 13, 1, 1); prop("PALLET_STACK", 44, 1)
prop("DESK", 49, 2); prop("CABINETS", 51, 1, 1, 1)
rect(16, 14, 18, 14, "P")                 # power room A: cable rack (crawl under)
rect(73, 12, 75, 12, "P")                 # power room B: cable rack (crawl under)
# pump house
prop("DRUMS", 58, 9); prop("DRUMS", 69, 9); prop("WORKBENCH", 75, 10, 2, 1); prop("CABINETS", 77, 13, 1, 2)
prop("TIRES", 54, 14); prop("CRATE_STACK", 62, 13); prop("BOX_STACK", 76, 1); prop("DRUMS", 77, 6)
# yard clutter (between lanes, never closing a lane)
prop("DRUMS", 2, 18); prop("TIRES", 27, 18); prop("PALLET_STACK", 57, 18); prop("DRUMS", 76, 22)
prop("CRATE_STACK", 15, 24); prop("TIRES", 38, 30); prop("DRUMS", 69, 29); prop("PALLET_STACK", 2, 34)
prop("CRATE_STACK", 50, 36); prop("TIRES", 77, 35); prop("DRUMS", 24, 40); prop("PALLET_STACK", 47, 41)
# warehouse
prop("WORKBENCH", 2, 44, 2, 1); prop("CABINETS", 1, 57, 2, 1); prop("BOX_STACK", 42, 57); prop("PALLET_STACK", 42, 44)
prop("PALLET_STACK", 20, 57); prop("CRATE_STACK", 35, 48); prop("DRUMS", 10, 52); prop("BOX_STACK", 27, 52)
# dock building
prop("PALLET_STACK", 46, 57); prop("BOX_STACK", 78, 57); prop("CRATE_STACK", 63, 57); prop("DESK", 72, 57, 2, 1)
prop("DRUMS", 46, 53); prop("TIRES", 78, 53); prop("PALLET_STACK", 58, 44); prop("DRUMS", 77, 44)

# ------------------------------------------------------------------ objectives / spawns (cell, wall side)
def wall_side(c, r):
    for d, (dc, dr) in (("N", (0, -1)), ("S", (0, 1)), ("W", (-1, 0)), ("E", (1, 0))):
        if g[r + dr][c + dc] in "#BbkNS":
            return d
    return "N"

# breakers live in three POWER ROOMS (item 32): World picks the live room each match (GameRules.breaker_mode)
POWER_ROOMS = [("A", 16, 8, 22, 15, [(16, 9), (19, 8), (22, 12)]),
               ("B", 67, 9, 78, 15, [(77, 10), (72, 9), (70, 15)]),
               ("C", 1, 55, 13, 58, [(5, 55), (13, 56), (6, 58)])]
breakers = [sp for room in POWER_ROOMS for sp in room[5]]
breaker_room = [room[0] for room in POWER_ROOMS for sp in room[5]]
keycards = [(20, 2), (50, 3), (59, 14), (19, 48), (75, 56), (6, 24), (21, 14)]
panels = [(13, 11), (24, 12), (47, 12), (54, 9), (70, 10), (1, 52), (37, 58), (51, 58), (40, 29)]
s_spawns = [(5, 14), (40, 13), (76, 3), (40, 24), (10, 35), (70, 30), (24, 57), (60, 56)]
h_spawns = [(40, 18), (40, 41), (2, 30), (77, 24), (60, 47), (30, 8)]
for lst in (breakers, keycards, panels, s_spawns, h_spawns):
    for c, r in lst:
        assert g[r][c] == ".", ("objective/spawn on non-floor", c, r, g[r][c])

# ------------------------------------------------------------------ zones (rect in cells, title, style, ceiling, beams, sign offset)
zones = [
    ("Yard", 0, 0, W - 1, H - 1, "CONTAINER YARD", 0, 0.0, False, (0, 0, 0)),
    ("Office", 1, 1, 22, 15, "DISPATCH OFFICE", 1, 6.0, False, (0, 0, 4)),
    ("Customs", 24, 1, 51, 15, "CUSTOMS SHED", 2, 6.0, True, (0, 0, 5)),
    ("PumpHouse", 53, 1, 78, 15, "PUMP HOUSE", 4, 6.0, True, (-4, 0, 4)),
    ("ControlRoom", 67, 9, 78, 15, "POWER ROOM B", 1, 6.0, False, (0, 0, -2)),
    ("PowerRoomA", 16, 8, 22, 15, "POWER ROOM A", 1, 6.0, False, (0, 0, 0)),
    ("Warehouse", 1, 43, 43, 58, "WAREHOUSE B", 2, 6.0, True, (0, 0, -6)),
    ("DockHall", 45, 53, 78, 58, "DOCK HALL", 2, 6.0, True, (0, 0, 2)),
    ("PowerRoomC", 1, 55, 13, 58, "POWER ROOM C", 1, 6.0, False, (0, 0, 0)),
    ("Apron", 45, 43, 78, 51, "DOCK APRON", 0, 0.0, False, (0, 0, 0)),
]
INDOOR = [z for z in zones if z[7] > 0]


def indoor_at(c, r):
    for z in INDOOR[::-1]:
        if z[1] <= c <= z[3] and z[2] <= r <= z[4]:
            return z
    return None


# ------------------------------------------------------------------ group cells into rects
def rects_of(chars):
    seen = [[False] * W for _ in range(H)]
    out = []
    for r in range(H):
        for c in range(W):
            ch = g[r][c]
            if ch not in chars or seen[r][c]:
                continue
            c1 = c
            while c1 + 1 < W and g[r][c1 + 1] == ch and not seen[r][c1 + 1]:
                c1 += 1
            r1 = r
            while r1 + 1 < H and all(g[r1 + 1][k] == ch and not seen[r1 + 1][k] for k in range(c, c1 + 1)):
                r1 += 1
            for rr in range(r, r1 + 1):
                for cc in range(c, c1 + 1):
                    seen[rr][cc] = True
            out.append((ch, c, r, c1, r1))
    return out


def centre(c0, r0, c1, r1):
    return ((c0 + c1 + 1) * T / 2, (r0 + r1 + 1) * T / 2)


def xf(x, z, y=0.0, yaw=0):
    m = {0: "1, 0, 0, 0, 1, 0, 0, 0, 1", 90: "0, 0, -1, 0, 1, 0, 1, 0, 0", 180: "-1, 0, 0, 0, 1, 0, 0, 0, -1", 270: "0, 0, 1, 0, 1, 0, -1, 0, 0"}[yaw % 360]
    return "Transform3D(%s, %g, %g, %g)" % (m, x, y, z)


L = []
ext = [("Script", "res://scripts/props/airport.gd", "1"), ("PackedScene", "res://scenes/prefabs/zone.tscn", "2"),
       ("PackedScene", "res://scenes/prefabs/wall.tscn", "3"), ("PackedScene", "res://scenes/prefabs/low_cover.tscn", "4"),
       ("PackedScene", "res://scenes/prefabs/boarded_door.tscn", "5"), ("PackedScene", "res://scenes/prefabs/keycard_door.tscn", "6"),
       ("PackedScene", "res://scenes/prefabs/exit.tscn", "7"), ("PackedScene", "res://scenes/prefabs/breaker.tscn", "8"),
       ("PackedScene", "res://scenes/prefabs/keycard.tscn", "9"), ("PackedScene", "res://scenes/prefabs/hack_panel.tscn", "10"),
       ("PackedScene", "res://scenes/prefabs/power_lamp.tscn", "11"), ("Script", "res://scripts/props/cover_prop.gd", "12"),
       ("Script", "res://scripts/props/decor.gd", "13"), ("Script", "res://scripts/props/power_room.gd", "14")]
nodes = []
counts = {}


def node(name, parent, inst=None, typ=None, groups=None, props_=()):
    s = '[node name="%s"' % name
    if typ:
        s += ' type="%s"' % typ
    s += ' parent="%s"' % parent
    if groups:
        s += " groups=[%s]" % ", ".join('"%s"' % x for x in groups)
    if inst:
        s += ' instance=ExtResource("%s")' % inst
    s += "]"
    nodes.append(s + "\n" + "".join("%s = %s\n" % kv for kv in props_))
    counts[parent] = counts.get(parent, 0) + 1


# zones
for nm, c0, r0, c1, r1, title, style, ceil, beams, so in zones:
    x, z = centre(c0, r0, c1, r1)
    pr = [("transform", xf(x, z)), ("size", "Vector2(%g, %g)" % ((c1 - c0 + 1) * T, (r1 - r0 + 1) * T)),
          ("color", "Color(0.2, 0.2, 0.21, 1)"), ("title", '"%s"' % title), ("floor_offset", "%g" % (0.0 if nm == "Yard" else (0.02 if nm in ("ControlRoom", "PowerRoomA", "PowerRoomC") else 0.01))),
          ("floor_style", str(style))]
    if ceil > 0:
        pr.append(("ceiling_height", "%g" % ceil))
    if beams:
        pr.append(("roof_beams", "true"))
    if so != (0, 0, 0):
        pr.append(("sign_offset", "Vector3(%g, %g, %g)" % so))
    node(nm, "Zones", "2", props_=pr)

# walls (indoor walls 6 m, perimeter 6 m; style WALL)
i = 0
for ch, c0, r0, c1, r1 in rects_of("#"):
    x, z = centre(c0, r0, c1, r1)
    node("Wall%03d" % i, "Walls", "3", props_=[("transform", xf(x, z)), ("size", "Vector3(%g, 6, %g)" % ((c1 - c0 + 1) * T, (r1 - r0 + 1) * T))])
    i += 1

# containers (split long runs into 12 m / 6 m stacks, heights 2-3 tiers)
i = 0
for ch, c0, r0, c1, r1 in rects_of("C"):
    c = c0
    while c <= c1:
        n = min(6, c1 - c + 1)
        x, z = centre(c, r0, c + n - 1, r1)
        tiers = 3 if random.random() < 0.35 else 2
        node("Containers%02d" % i, "Obstacles", "3", props_=[("transform", xf(x, z)), ("size", "Vector3(%g, %g, %g)" % (n * T, tiers * 2.6, (r1 - r0 + 1) * T)), ("style", "5")])
        i += 1
        c += n
for ch, c0, r0, c1, r1 in rects_of("O"):
    x, z = centre(c0, r0, c1, r1)
    node("Boiler%02d" % i, "Obstacles", "3", props_=[("transform", xf(x, z)), ("size", "Vector3(%g, 5.2, %g)" % ((c1 - c0 + 1) * T, (r1 - r0 + 1) * T)), ("style", "6")])
    i += 1
for ch, c0, r0, c1, r1 in rects_of("X"):
    x, z = centre(c0, r0, c1, r1)
    node("InspectionLine%02d" % i, "Obstacles", "3", props_=[("transform", xf(x, z)), ("size", "Vector3(%g, 3.4, %g)" % ((c1 - c0 + 1) * T, (r1 - r0 + 1) * T)), ("color", "Color(0.62, 0.64, 0.68, 1)"), ("style", "4")])
    i += 1

# low covers (crawl spaces)
LC = {"R": ("RaisedContainer", 7, 3.6, 1.0), "T": ("Crevice", 11, 5.2, 1.0), "L": ("Trailer", 6, 3.7, 1.0), "K": ("Rack", 12, 4.4, 1.0),
      "P": ("PipeRack", 9, 2.2, 1.0), "V": ("Duct", 10, 1.35, 1.0), "Q": ("DockEdge", 8, 1.4, 1.0), "Y": ("Conveyor", 5, 1.25, 1.0), "B": ("CrawlHole", 13, 6.0, 1.0)}
i = 0
for ch, c0, r0, c1, r1 in rects_of("RTLKPVQYB"):
    nm, style, hgt, clr = LC[ch]
    x, z = centre(c0, r0, c1, r1)
    dz = 0.0
    if ch == "B" and r0 > 0 and r1 < H - 1 and g[r0 - 1][c0] in "#bkB" and g[r1 + 1][c0] in "#bkB":
        dz = 0.02  # hole in a N-S wall: a hair deeper than wide so the kit turns it (nav stamps by cell centre)
    node("%s%02d" % (nm, i), "LowCovers", "4", props_=[("transform", xf(x, z)), ("size", "Vector3(%g, %g, %g)" % ((c1 - c0 + 1) * T, hgt, (r1 - r0 + 1) * T + dz)), ("clearance", "%g" % clr), ("style", str(style))])
    i += 1

# doors
i = 0
headers = []
for ch, c0, r0, c1, r1 in rects_of("bkNS"):
    x, z = centre(c0, r0, c1, r1)
    vertical = (c1 == c0 and r1 > r0)
    yaw = 0  # doors are never rotated: a door in a N-S wall is sized (2, 3.2, 4) like the airport's
    sz = "Vector3(2, 3.2, 4)" if vertical else "Vector3(4, 3.2, 2)"
    if ch == "b":
        node("Boarded%02d" % i, "Doors", "5", props_=[("transform", xf(x, z, yaw=yaw)), ("size", sz)])
    elif ch == "k":
        node("Keycard%02d" % i, "Doors", "6", props_=[("transform", xf(x, z, yaw=yaw)), ("size", sz)])
    else:
        node("Exit%s" % ch, "Doors", "7", props_=[("transform", xf(x, z, yaw=yaw)), ("size", "Vector3(4, 3.6, 2)"), ("exit_name", '"%s"' % ch)])
    i += 1

# open doorways in walls get a header beam (find '.' runs of 2 cells flanked by wall on both sides along a wall line)
for r in range(1, H - 1):
    for c in range(1, W - 2):
        if g[r][c] == "." and g[r][c + 1] == "." and g[r][c - 1] in "#B" and g[r][c + 2] in "#B" and g[r - 1][c] != "#" and \
           (r in (16, 42, 52) or (g[r][c - 2] in "#B" if c >= 2 else False)):
            headers.append((c, r, False))
for c in range(1, W - 1):
    for r in range(1, H - 2):
        if g[r][c] == "." and g[r + 1][c] == "." and g[r - 1][c] in "#B" and g[r + 2][c] in "#B" and c in (15, 23, 52, 66, 44):
            headers.append((c, r, True))
for k, (c, r, vert) in enumerate(headers):
    if vert:
        x, z = centre(c, r, c, r + 1); yaw = 90
    else:
        x, z = centre(c, r, c + 1, r); yaw = 0
    node("Header%02d" % k, "Decor", typ="Node3D", props_=[("transform", xf(x, z, yaw=yaw)), ("script", 'ExtResource("13")'), ("kind", "0"), ("size", "Vector3(4, 1.2, 2)")])


def obj_xf(c, r, kind):
    side = wall_side(c, r)
    x, z = (c + 0.5) * T, (r + 0.5) * T
    off = 0.55
    # yaw so the front faces away from the wall (panel front +Z, breaker front -Z)
    face = {"N": 0, "S": 180, "W": 90, "E": 270}[side]
    if kind == "breaker":
        face = (face + 180) % 360
    dx, dz = {"N": (0, -off), "S": (0, off), "W": (-off, 0), "E": (off, 0)}[side]
    return xf(x + dx, z + dz, yaw=face)


for k, (c, r) in enumerate(breakers):
    node("Breaker%d" % k, "Objectives/Breakers", "8", props_=[("transform", obj_xf(c, r, "breaker")), ("room", '"%s"' % breaker_room[k])])
for (rid, c0, r0, c1, r1, _sp) in POWER_ROOMS:
    x, z = centre(c0, r0, c1, r1)
    node("PowerRoom%s" % rid, "PowerRooms", typ="Node3D", props_=[("transform", xf(x, z)), ("script", 'ExtResource("14")'), ("room_id", '"%s"' % rid),
         ("size", "Vector2(%g, %g)" % ((c1 - c0 + 1) * T, (r1 - r0 + 1) * T))])
for k, (c, r) in enumerate(keycards):
    node("KeycardSpot%d" % k, "Objectives/KeycardSpots", "9", props_=[("transform", xf((c + 0.5) * T, (r + 0.5) * T))])
for k, (c, r) in enumerate(panels):
    node("PanelSpot%d" % k, "Objectives/PanelSpots", "10", props_=[("transform", obj_xf(c, r, "panel"))])
for k, (c, r) in enumerate(s_spawns):
    node("SurvivorSpawn%d" % k, "Spawns", typ="Marker3D", groups=["survivor_spawn"], props_=[("transform", xf((c + 0.5) * T, (r + 0.5) * T))])
for k, (c, r) in enumerate(h_spawns):
    node("HunterSpawn%d" % k, "Spawns", typ="Marker3D", groups=["hunter_spawn"], props_=[("transform", xf((c + 0.5) * T, (r + 0.5) * T))])

# ceiling lamps: a grid per indoor zone, only over free floor; pole lamps along the yard lanes
k = 0
for z in INDOOR:
    nm, c0, r0, c1, r1 = z[:5]
    if z[5].startswith("POWER ROOM"):
        continue  # power rooms have their own lights (PowerRoom: dark unless live)
    for r in range(r0 + 2, r1, 5):
        for c in range(c0 + 2, c1, 6):
            if g[r][c] in ".pd" and indoor_at(c, r) is z:
                node("Lamp%02d" % k, "PowerLamps", "11", props_=[("transform", xf((c + 0.5) * T, (r + 0.5) * T, 4.9))])
                k += 1
for (c, r) in [(15, 22), (45, 22), (70, 22), (5, 31), (35, 31), (60, 31), (20, 37), (50, 37), (76, 37), (47, 43), (59, 43), (71, 43), (28, 19), (62, 19)]:
    assert g[r][c] == ".", ("pole on non-floor", c, r, g[r][c])
    g[r][c] = "o"
    node("Lamp%02d" % k, "PowerLamps", "11", props_=[("transform", xf((c + 0.5) * T, (r + 0.5) * T + 0.45, 5.6)), ("mount", "1")])
    k += 1

# cover props
TYPES = {"DESK": 0, "SEAT_ROW": 1, "LUGGAGE_CART": 2, "WORKBENCH": 3, "CABINETS": 4, "BOX_STACK": 5, "CRATE_STACK": 6, "PALLET_STACK": 7, "LUGGAGE_PILE": 8, "DRUMS": 9, "TIRES": 10}
for k, (t, c, r, cw, ch, facing) in enumerate(props):
    x, z = (c + cw / 2) * T, (r + ch / 2) * T
    node("Prop_%s%02d" % (t.title().replace("_", ""), k), "CoverProps", typ="StaticBody3D", props_=[("transform", xf(x, z)), ("script", 'ExtResource("12")'),
         ("prop_type", str(TYPES[t])), ("cells", "Vector2i(%d, %d)" % (cw, ch))])
    nodes.append('[node name="CollisionShape3D" type="CollisionShape3D" parent="CoverProps/Prop_%s%02d"]\n' % (t.title().replace("_", ""), k))

# set dressing: floor lane lines + hazard bands at the dock edge and crawl holes, wall signs, cable trays, chains
k = 0
def decor(kind, x, z, size, yaw=0, y=0.0, text=None):
    global k
    pr = [("transform", xf(x, z, y, yaw)), ("script", 'ExtResource("13")'), ("kind", str(kind)), ("size", "Vector3(%g, %g, %g)" % size)]
    if text:
        pr.append(("text", '"%s"' % text))
    node("Decor%03d" % k, "Decor", typ="Node3D", props_=pr)
    k += 1

for r in (22.5, 28.5, 34.5, 40.5):  # yard lane centre lines (dashed)
    for c in range(3, 77, 4):
        if g[int(r)][c] == "." and g[int(r)][c + 1] == ".":
            decor(1, (c + 1) * T, r * T + 1.0, (3.0, 0.01, 0.15))
decor(2, 124, 101.2, (66, 0.01, 0.5))     # hazard band in front of the dock edge
decor(2, 22, 87.2, (40, 0.01, 0.4))       # warehouse door threshold
for c in (3, 8, 13, 18, 24, 29, 35, 40):  # warehouse aisle lines
    decor(1, 44, (47.5 + 0) * T + 0.0 if False else 0, (0.1, 0.01, 0.1)) if False else None
for zz in (95.5, 103.5, 111.5):
    decor(1, 44, zz, (78, 0.01, 0.12))
decor(3, 60, 31.0, (30, 3.2, 1.0))        # wall pipes in the customs shed (south wall face)
decor(3, 130, 31.0, (40, 3.6, 1.0))       # pump house pipes
decor(3, 22, 115.0, (36, 3.4, 1.0))       # warehouse
decor(4, 76, 16, (44, 5.4, 0.4))          # customs cable tray
decor(4, 22, 100, (36, 5.4, 0.4))         # warehouse cable tray
for (x, z) in [(40, 20), (58, 26), (84, 18), (120, 108), (140, 112)]:
    decor(6, x, z, (0.2, 3.0, 0.2))       # hanging chains (bottom 3 m)
SIGNS = [(24, 1.4, "DISPATCH  -  AUTHORISED STAFF"), (76, 1.4, "CUSTOMS INSPECTION"), (130, 1.4, "PUMP HOUSE - EAR DEFENDERS"),
         (22, 85.4, "WAREHOUSE B  -  FORKLIFTS"), (124, 105.4, "DOCK HALL  -  BAYS 1-2"),
         (39, 15.4, "POWER ROOM A  -  HIGH VOLTAGE"), (146, 17.4, "POWER ROOM B  -  HIGH VOLTAGE"), (14, 109.4, "POWER ROOM C  -  HIGH VOLTAGE")]
decor(4, 39, 22, (12, 5.4, 0.4)); decor(4, 146, 24, (22, 5.4, 0.4)); decor(4, 14, 114, (24, 5.4, 0.4))   # power room cable trays
for (x, z, t) in SIGNS:
    decor(5, x, z + 1.2, (3.6, 0.6, 0.05), y=3.0, text=t)

# ------------------------------------------------------------------ write
with open(OUT, "w") as f:
    f.write("[gd_scene load_steps=%d format=3]\n\n" % (len(ext) + 1))
    for typ, path, idd in ext:
        f.write('[ext_resource type="%s" path="%s" id="%s"]\n' % (typ, path, idd))
    f.write('\n[node name="FreightDepot" type="Node3D"]\nscript = ExtResource("1")\nsize_tiles = Vector2i(%d, %d)\ntile_size = 2\n\n' % (W, H))
    for grp in ["Zones", "Walls", "Obstacles", "LowCovers", "Doors", "Objectives", "Spawns", "PowerLamps", "CoverProps", "Decor", "PowerRooms"]:
        f.write('[node name="%s" type="Node3D" parent="."]\n\n' % grp)
    for grp in ["Breakers", "KeycardSpots", "PanelSpots"]:
        f.write('[node name="%s" type="Node3D" parent="Objectives"]\n\n' % grp)
    f.write("\n".join(nodes))

# ASCII preview
for r in range(H):
    print("".join(g[r]))
print({k: v for k, v in counts.items()})
cov = sum(1 for r in range(H) for c in range(W) if g[r][c] in "RTLKPVQYBd")
flo = sum(1 for r in range(H) for c in range(W) if g[r][c] == ".")
print("crawl-space cells:", cov, " open floor cells:", flo, " crawl holes:", sum(1 for r in range(H) for c in range(W) if g[r][c] == "B"))
print("wrote", OUT)
