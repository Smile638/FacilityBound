#!/usr/bin/env python3
"""Authoring helper: writes the TEST RANGE sandbox map (scenes/maps/test_range.tscn), 120 x 88 m on
the 2 m nav grid, with the same prefabs as the other maps (Zones, WallBlocks, Doors, Objectives,
Spawns, VentSpots, PowerLamps, CoverProps, Decor) plus TestDummy targets and TestRangeMarkings.
Movement in the game is flat (actors stay at y = 0), so steps / stairs / the platform are SOLID
obstacles to bump, slide along and look over - not climbable. Ramps are left out for that reason.
Run:  python3 tools/gen_test_range.py  (prints an ASCII preview)."""
import math, os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "scenes", "maps", "test_range.tscn")
W, H = 60, 44
T = 2.0
g = [["." for _ in range(W)] for _ in range(H)]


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


def mark(x0, z0, x1, z1, ch):
    """Mark nav cells whose centre lies inside the metre rect (how NavGrid stamps)."""
    for r in range(H):
        for c in range(W):
            x, z = c * T + 1, r * T + 1
            if x0 < x < x1 and z0 < z < z1:
                assert g[r][c] == ".", ("overlap", ch, c, r, g[r][c])
                g[r][c] = ch


# ------------------------------------------------------------------ grid walls (6 m)
hline(0, 0, W - 1); hline(H - 1, 0, W - 1); vline(0, 0, H - 1); vline(W - 1, 0, H - 1)
for c in (47, 48): g[0][c] = "N"                 # exit N (x 94..98)
vline(31, 1, 14)                                 # separator field | vent hall (x 62..64)
for r in (7, 8): g[r][31] = "."                  # open doorway z 14..18
hline(15, 31, 58)                                # hall south wall (z 30..32)
for c in (36, 37): g[15][c] = "k"                # keycard door x 72..76
for c in (45, 46): g[15][c] = "."                # open doorway x 90..94
hline(11, 55, 58); vline(55, 11, 14)             # small room (x 112..118, z 24..30)
for r in (13, 14): g[r][55] = "b"                # boarded door into the small room
# corridor stations (z 34..50 = rows 17..24)
vline(33, 17, 24); vline(35, 17, 24)             # 2 m corridor (col 34, x 68..70)
ZZ = ["#.####", "#.####", "#....#", "####.#", "####.#", "#....#", "#.####", "#.####"]
for i, row in enumerate(ZZ):                     # zig-zag / tight corners, cols 43..48
    for j, ch in enumerate(row):
        g[17 + i][43 + j] = ch
vline(50, 17, 24); vline(53, 17, 24)             # low-ceiling passage (cols 51..52, x 102..106)

nodes, counts = [], {}
ext = [("Script", "res://scripts/props/airport.gd", "1"), ("PackedScene", "res://scenes/prefabs/zone.tscn", "2"),
       ("PackedScene", "res://scenes/prefabs/wall.tscn", "3"), ("PackedScene", "res://scenes/prefabs/boarded_door.tscn", "5"),
       ("PackedScene", "res://scenes/prefabs/keycard_door.tscn", "6"), ("PackedScene", "res://scenes/prefabs/exit.tscn", "7"),
       ("PackedScene", "res://scenes/prefabs/breaker.tscn", "8"), ("PackedScene", "res://scenes/prefabs/keycard.tscn", "9"),
       ("PackedScene", "res://scenes/prefabs/hack_panel.tscn", "10"), ("PackedScene", "res://scenes/prefabs/power_lamp.tscn", "11"),
       ("Script", "res://scripts/props/cover_prop.gd", "12"), ("Script", "res://scripts/props/decor.gd", "13"),
       ("Script", "res://scripts/props/test_dummy.gd", "15"), ("Script", "res://scripts/props/test_range_markings.gd", "16")]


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


def xf(x, z, y=0.0, yaw=0):
    m = {0: "1, 0, 0, 0, 1, 0, 0, 0, 1", 90: "0, 0, -1, 0, 1, 0, 1, 0, 0", 180: "-1, 0, 0, 0, 1, 0, 0, 0, -1", 270: "0, 0, 1, 0, 1, 0, -1, 0, 0"}[yaw % 360]
    return "Transform3D(%s, %g, %g, %g)" % (m, round(x, 3), round(y, 3), round(z, 3))


def v3(a, b, c):
    return "Vector3(%g, %g, %g)" % (round(a, 3), round(b, 3), round(c, 3))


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


# ------------------------------------------------------------------ zones
zones = [("Range", 0, 0, W - 1, H - 1, "", 0, 0.0),
         ("VentHall", 32, 1, 58, 14, "VENT HALL", 2, 6.0),
         ("SmallRoom", 56, 12, 58, 14, "", 3, 6.0),
         ("LowPassage", 51, 17, 52, 24, "", 4, 4.7)]
for nm, c0, r0, c1, r1, title, style, ceil in zones:
    x, z = centre(c0, r0, c1, r1)
    pr = [("transform", xf(x, z)), ("size", "Vector2(%g, %g)" % ((c1 - c0 + 1) * T, (r1 - r0 + 1) * T)),
          ("color", "Color(0.26, 0.27, 0.29, 1)"), ("title", '"%s"' % title),
          ("floor_offset", "%g" % {"Range": 0.0, "VentHall": 0.01, "SmallRoom": 0.02, "LowPassage": 0.01}[nm]), ("floor_style", str(style))]
    if ceil > 0:
        pr.append(("ceiling_height", "%g" % ceil))
    node(nm, "Zones", "2", props_=pr)

# grid walls
for i, (ch, c0, r0, c1, r1) in enumerate(rects_of("#")):
    x, z = centre(c0, r0, c1, r1)
    node("Wall%03d" % i, "Walls", "3", props_=[("transform", xf(x, z)), ("size", v3((c1 - c0 + 1) * T, 6, (r1 - r0 + 1) * T))])

# ------------------------------------------------------------------ free-placed solids (Obstacles)
obs = []


def solid(name, x, z, sx, sy, sz, color=None, style=None):
    mark(x - sx / 2, z - sz / 2, x + sx / 2, z + sz / 2, "o")
    pr = [("transform", xf(x, z)), ("size", v3(sx, sy, sz))]
    if color:
        pr.append(("color", color))
    if style is not None:
        pr.append(("style", str(style)))
    node(name, "Obstacles", "3", props_=pr)


# sight-line walls (z 34..36) - compare against the monster's 3.96 m eye height
SIGHT = [(8, 1.2), (16, 2.0), (24, 3.4), (32, 4.6), (40, 6.0)]
for x, h in SIGHT:
    solid("SightWall_%sm" % str(h).replace(".", "_"), x, 35, 4, h, 2, "Color(0.55, 0.57, 0.6, 1)", 3)
# 3 m corridor (physically 3 m wide, x 77.5..80.5; nav sees 1 cell)
solid("Corridor3m_W", 76.5, 42, 2, 6, 16)
solid("Corridor3m_E", 81.5, 42, 2, 6, 16)
# wall-crash strip: a 6 m wall across the top of the sprint lane
solid("CrashWall", 55, 5, 10, 6, 2, "Color(0.7, 0.5, 0.15, 1)")
# step cluster (flat movement: solid, not climbable)
solid("StepLedge_0_4m", 69, 59, 4, 0.4, 4, "Color(0.6, 0.6, 0.62, 1)", 3)
for k, h in enumerate((0.3, 0.6, 0.9)):
    solid("Stair%d_%sm" % (k + 1, str(h).replace(".", "_")), 75 + k * 2, 59, 1.98, h, 4, "Color(0.6, 0.6, 0.62, 1)", 3)
solid("Platform_1_0m", 89, 59, 6, 1.0, 6, "Color(0.5, 0.52, 0.56, 1)", 3)
# pillar field (6 m grid) and slalom
for x in (69, 75, 81, 87):
    for z in (69, 75, 81):
        solid("Pillar_%d_%d" % (x, z), x, z, 1.2, 6, 1.2, "Color(0.45, 0.46, 0.5, 1)", 3)
for k, (x, z) in enumerate([(107, 57), (111, 65), (107, 73), (111, 81)]):
    solid("Slalom%d" % (k + 1), x, z, 1.2, 6, 1.2, "Color(0.85, 0.35, 0.2, 1)", 3)

# doors
for i, (ch, c0, r0, c1, r1) in enumerate(rects_of("bkN")):
    x, z = centre(c0, r0, c1, r1)
    sz = "Vector3(2, 3.2, 4)" if (c1 == c0 and r1 > r0) else "Vector3(4, 3.2, 2)"
    if ch == "b":
        node("BoardedDoor_SmallRoom", "Doors", "5", props_=[("transform", xf(x, z)), ("size", sz)])
    elif ch == "k":
        node("KeycardDoor_Hall", "Doors", "6", props_=[("transform", xf(x, z)), ("size", sz)])
    else:
        node("ExitN", "Doors", "7", props_=[("transform", xf(x, z)), ("size", "Vector3(4, 3.6, 2)"), ("exit_name", '"N"')])
# header beam over the open doorways (decor)
DOORWAY_HEADERS = [(63, 16, 90), (92, 31, 0)]


# ------------------------------------------------------------------ objectives / spawns
def wall_side(c, r):
    for d, (dc, dr) in (("N", (0, -1)), ("S", (0, 1)), ("W", (-1, 0)), ("E", (1, 0))):
        if g[r + dr][c + dc] in "#bkN":
            return d
    return "N"


def obj_xf(c, r, kind):
    side = wall_side(c, r)
    x, z = (c + 0.5) * T, (r + 0.5) * T
    face = {"N": 0, "S": 180, "W": 90, "E": 270}[side]
    if kind == "breaker":
        face = (face + 180) % 360
    dx, dz = {"N": (0, -0.55), "S": (0, 0.55), "W": (-0.55, 0), "E": (0.55, 0)}[side]
    return xf(x + dx, z + dz, yaw=face)


breakers = [(32, 3), (32, 12), (58, 5)]
panels = [(37, 1), (53, 1), (40, 14), (50, 14)]
keycards = [(17, 10), (38, 7)]
for lst in (breakers, panels, keycards):
    for c, r in lst:
        assert g[r][c] == ".", (c, r, g[r][c])
for k, (c, r) in enumerate(breakers):
    node("Breaker%d" % k, "Objectives/Breakers", "8", props_=[("transform", obj_xf(c, r, "breaker"))])
for k, (c, r) in enumerate(keycards):
    node("KeycardSpot%d" % k, "Objectives/KeycardSpots", "9", props_=[("transform", xf((c + 0.5) * T, (r + 0.5) * T))])
for k, (c, r) in enumerate(panels):
    node("PanelSpot%d" % k, "Objectives/PanelSpots", "10", props_=[("transform", obj_xf(c, r, "panel"))])

SURV = (113, 83)
HUNT = [("HunterSpawnA_ReachPad", 17, 75), ("HunterSpawnB_ArcPad", 45, 75), ("HunterSpawnC_VentHall", 81, 15)]
node("SurvivorEntrance", "Spawns", typ="Marker3D", groups=["survivor_spawn"], props_=[("transform", xf(*SURV))])
for nm, x, z in HUNT:
    assert math.hypot(x - SURV[0], z - SURV[1]) >= 40.0
    node(nm, "Spawns", typ="Marker3D", groups=["hunter_spawn"], props_=[("transform", xf(x, z))])
VENTS = [("V01_HallWest", 73, 11), ("V02_HallEast", 101, 11), ("V03_HallSouth", 87, 21)]
for nm, x, z in VENTS:
    node(nm, "VentSpots", typ="Marker3D", groups=["vent_spot"], props_=[("transform", xf(x, z))])

# lamps: grid in the hall + one in the small room (ceiling 6)
k = 0
for (x, z) in [(70, 6), (82, 6), (94, 6), (106, 6), (70, 18), (82, 26), (94, 18), (106, 18), (115, 27)]:
    node("Lamp%02d" % k, "PowerLamps", "11", props_=[("transform", xf(x, z, 4.9))])
    k += 1

# cover props: box stack beside the crouched dummy, some cover in the hall
props = [("BOX_STACK", 4, 24, 1, 1), ("CRATE_STACK", 40, 4, 1, 1), ("CABINETS", 56, 12, 1, 1), ("PALLET_STACK", 46, 11, 1, 1)]
TYPES = {"BOX_STACK": 5, "CRATE_STACK": 6, "CABINETS": 4, "PALLET_STACK": 7}
for k, (t, c, r, cw, ch) in enumerate(props):
    assert g[r][c] == ".", (t, c, r, g[r][c])
    g[r][c] = "p"
    nm = "Prop_%s%02d" % (t.title().replace("_", ""), k)
    node(nm, "CoverProps", typ="StaticBody3D", props_=[("transform", xf((c + cw / 2) * T, (r + ch / 2) * T)), ("script", 'ExtResource("12")'),
         ("prop_type", str(TYPES[t])), ("cells", "Vector2i(%d, %d)" % (cw, ch))])
    nodes.append('[node name="CollisionShape3D" type="CollisionShape3D" parent="CoverProps/%s"]\n' % nm)

# decor: hazard floor in front of the crash wall, doorway headers, signs
dk = 0


def decor(kind, x, z, size, yaw=0, y=0.0, text=None):
    global dk
    pr = [("transform", xf(x, z, y, yaw)), ("script", 'ExtResource("13")'), ("kind", str(kind)), ("size", v3(*size))]
    if text:
        pr.append(("text", '"%s"' % text))
    node("Decor%03d" % dk, "Decor", typ="Node3D", props_=pr)
    dk += 1


decor(2, 55, 7.0, (10, 0.01, 2.0))                  # hazard band at the crash wall
for (x, z, yaw) in DOORWAY_HEADERS:
    decor(0, x, z, (4, 1.2, 2), yaw=yaw)

# ------------------------------------------------------------------ dummies
dummies = []


def dummy(name, x, z, label, **kw):
    pr = [("transform", xf(x, z)), ("script", 'ExtResource("15")'), ("label_text", '"%s"' % label)]
    for k2, v in kw.items():
        pr.append((k2, v))
    node(name, "Dummies", typ="Node3D", props_=pr)
    dummies.append((name, x, z, label))


def at(cx, cz, d, deg):
    a = math.radians(deg)
    return cx + d * math.sin(a), cz - d * math.cos(a)


PAD_A, PAD_B = (17, 75), (45, 75)
for d, deg in [(1.0, -24), (2.0, -12), (2.4, 0), (3.0, 12), (4.0, 24)]:
    x, z = at(*PAD_A, d, deg)
    dummy("Reach_%sm" % str(d).replace(".", "_"), x, z, "REACH %.1f m%s" % (d, "  (light edge)" if d == 2.4 else ""))
for deg in [0, 30, 45, 60, 80, 180, -45]:
    x, z = at(*PAD_B, 2.0, deg)
    dummy("Arc_%s" % (("m%d" % -deg) if deg < 0 else str(deg)), x, z, "ANGLE %d° @ 2 m" % deg)
for x, h in SIGHT:
    dummy("Sight_%sm" % str(h).replace(".", "_"), x, 37.6, "BEHIND %.1f m WALL" % h)
dummy("Crouched_Cover", 11, 49, "CROUCHED", crouched="true", sense_readout="true")
dummy("Walker", 8, 59, "WALKER 3.2 m/s", track="1", track_a=v3(8, 0, 59), track_b=v3(56, 0, 59))
dummy("Runner", 8, 65, "RUNNER 8.3 m/s", track="2", track_a=v3(8, 0, 65), track_b=v3(56, 0, 65))
dummy("Corridor2m", 69, 46, "IN 2 m CORRIDOR")
dummy("Corridor3m", 79, 46, "IN 3 m CORRIDOR")
dummy("ZigZagCorner", 95, 39, "CORNER")
dummy("LowPassage", 104, 44, "LOW CEILING 4.7 m")
dummy("SmallRoom", 116, 28, "SMALL ROOM", crouched="false")
dummy("PillarField", 78, 72, "PILLARS")

# ------------------------------------------------------------------ markings
mk = 0


def marking(name, x, z, mode, yaw=0, **kw):
    pr = [("transform", xf(x, z, yaw=yaw)), ("script", 'ExtResource("16")'), ("mode", str(mode))]
    for k2, v in kw.items():
        pr.append((k2, v))
    node(name, "Markings", typ="Node3D", props_=pr)


marking("ReachPadRings", *PAD_A, 0, radii="PackedFloat32Array(1, 2, 2.15, 2.4, 3, 3.2, 4)", angles="PackedFloat32Array(0, 35, -35, 55, -55)")
marking("ArcPadRings", *PAD_B, 0, radii="PackedFloat32Array(2)", angles="PackedFloat32Array(0, 30, 45, 60, 80, -45, -55, 55, 35, -35)")
marking("FieldGrid", 26, 16, 1, size="Vector2(48, 28)", spacing="4.0", color="Color(0.75, 0.8, 0.85, 1)")
marking("SprintLane", 55, 6, 2, length="44.0", spacing="5.0", color="Color(1, 0.6, 0.2, 1)")
marking("WalkerTrack", 8, 60.2, 2, yaw=270, length="48.0", spacing="4.0", color="Color(0.5, 0.9, 1, 1)")
marking("RunnerTrack", 8, 66.2, 2, yaw=270, length="48.0", spacing="4.0", color="Color(0.5, 0.9, 1, 1)")
for nm, x, z, txt in [("Label_Reach", 17, 68, "REACH PAD  (stand on the white ring, face north)"),
                      ("Label_Arc", 45, 68, "ARC PAD  (light arc ±55°, heavy ±35°)"),
                      ("Label_Sight", 24, 32, "SIGHT WALLS 1.2 / 2.0 / 3.4 / 4.6 / 6.0 m  (monster eye 3.96 m)"),
                      ("Label_Crouch", 11, 52, "CROUCHED DUMMY + COVER  (point-blank sense)"),
                      ("Label_Tracks", 32, 62, "MOVING DUMMIES: WALK z 59  /  RUN z 65"),
                      ("Label_Sprint", 55, 10, "SPRINT LANE -> CRASH WALL  (dash stun number)"),
                      ("Label_Corridors", 88, 33, "CORRIDORS: 2 m  |  3 m  |  ZIG-ZAG  |  LOW CEILING 4.7 m"),
                      ("Label_Steps", 79, 53, "STEP 0.4 / STAIRS 0.3-0.6-0.9 / PLATFORM 1.0  (solid - movement is flat)"),
                      ("Label_Pillars", 78, 66, "PILLAR FIELD"), ("Label_Slalom", 109, 53, "SLALOM"),
                      ("Label_Hall", 90, 26, "VENT HALL: 3 ceiling vents, keycard door, boarded room")]:
    marking(nm, x, z, 3, text='"%s"' % txt, height="3.0")

# ------------------------------------------------------------------ write
with open(OUT, "w") as f:
    f.write("[gd_scene load_steps=%d format=3]\n\n" % (len(ext) + 1))
    for typ, path, idd in ext:
        f.write('[ext_resource type="%s" path="%s" id="%s"]\n' % (typ, path, idd))
    f.write('\n[node name="TestRange" type="Node3D"]\nscript = ExtResource("1")\nsize_tiles = Vector2i(%d, %d)\ntile_size = 2\n\n' % (W, H))
    for grp in ["Zones", "Walls", "Obstacles", "LowCovers", "Doors", "Objectives", "Spawns", "PowerLamps", "CoverProps", "Decor", "PowerRooms", "VentSpots", "Dummies", "Markings"]:
        f.write('[node name="%s" type="Node3D" parent="."]\n\n' % grp)
    for grp in ["Breakers", "KeycardSpots", "PanelSpots"]:
        f.write('[node name="%s" type="Node3D" parent="Objectives"]\n\n' % grp)
    f.write('[node name="RangeSun" type="DirectionalLight3D" parent="."]\n'
            'transform = Transform3D(0.866, -0.354, 0.354, 0, 0.707, 0.707, -0.5, -0.612, 0.612, 60, 30, 44)\n'
            'light_energy = 1.1\nshadow_enabled = false\n\n')
    f.write("\n".join(nodes))

for r in range(H):
    print("".join(g[r]))
print(counts)
print("dummies:", len(dummies))
print("wrote", OUT)
