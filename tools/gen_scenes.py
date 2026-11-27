#!/usr/bin/env python3
"""One-time authoring helper (NOT used at runtime) for FacilityBound.

Writes the 3D prefab scenes under res://scenes/prefabs/, res://scenes/game.tscn and the first
version of res://scenes/airport.tscn from tools/map_layout.txt (same 100x72 layout as the 2D
game, 1 tile = 2 m). After that, Airport.tscn is the source of truth: edit it in the Godot
editor (move/resize Wall, LowCover, Door... instances).
Re-running this script OVERWRITES airport.tscn / game.tscn / prefabs.
NOTE (v10 map pass): the prefabs, airport.tscn (styles, cover props, lamps) and door/zone/wall
scripts have moved on since; do not re-run it on the current project.
"""
import math, os
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
T = 2.0           # metres per tile
WALL_H = 6.0
FUSELAGE_H = 3.4
CRATE_H = 2.0
LAMP_H = 3.6

def w(path, text):
    full = os.path.join(ROOT, path)
    os.makedirs(os.path.dirname(full), exist_ok=True)
    open(full, "w").write(text)

def v3(x, y, z):
    return "Vector3(%g, %g, %g)" % (round(x, 4), round(y, 4), round(z, 4))

def mat(name, col, emission=None, unshaded=False):
    s = '[sub_resource type="StandardMaterial3D" id="%s"]\nalbedo_color = Color(%s)\n' % (name, col)
    if emission:
        s += "emission_enabled = true\nemission = Color(%s)\nemission_energy_multiplier = %g\n" % emission
    if unshaded:
        s += "shading_mode = 0\n"
    return s + "\n"

# ------------------------------------------------------------------ simple prefabs
w("scenes/prefabs/wall.tscn", """[gd_scene load_steps=2 format=3]

[ext_resource type="Script" path="res://scripts/props/wall_block.gd" id="1"]

[node name="Wall" type="StaticBody3D"]
script = ExtResource("1")

[node name="CollisionShape3D" type="CollisionShape3D" parent="."]

[node name="Visual" type="MeshInstance3D" parent="."]
""")

w("scenes/prefabs/low_cover.tscn", """[gd_scene load_steps=2 format=3]

[ext_resource type="Script" path="res://scripts/props/low_cover.gd" id="1"]

[node name="LowCover" type="StaticBody3D"]
script = ExtResource("1")

[node name="CollisionShape3D" type="CollisionShape3D" parent="."]

[node name="Top" type="MeshInstance3D" parent="."]

[node name="Support0" type="MeshInstance3D" parent="."]

[node name="Support1" type="MeshInstance3D" parent="."]
""")

w("scenes/prefabs/zone.tscn", """[gd_scene load_steps=2 format=3]

[ext_resource type="Script" path="res://scripts/props/zone.gd" id="1"]

[node name="Zone" type="Node3D"]
script = ExtResource("1")

[node name="Floor" type="MeshInstance3D" parent="."]

[node name="Title" type="Label3D" parent="."]
""")

def door_prefab(fname, name, kind):
    w("scenes/prefabs/%s.tscn" % fname, """[gd_scene load_steps=2 format=3]

[ext_resource type="Script" path="res://scripts/props/door.gd" id="1"]

[node name="%s" type="StaticBody3D"]
script = ExtResource("1")
kind = %d

[node name="CollisionShape3D" type="CollisionShape3D" parent="."]

[node name="Pivot" type="Node3D" parent="."]

[node name="Visual" type="MeshInstance3D" parent="Pivot"]

[node name="FaceFront" type="MeshInstance3D" parent="Pivot"]

[node name="FaceBack" type="MeshInstance3D" parent="Pivot"]

[node name="Planks" type="Node3D" parent="Pivot"]

[node name="Lintel" type="MeshInstance3D" parent="Pivot"]

[node name="Header" type="Node3D" parent="Pivot"]

[node name="ReaderFront" type="MeshInstance3D" parent="Pivot"]

[node name="Led" type="MeshInstance3D" parent="Pivot/ReaderFront"]

[node name="Slot" type="MeshInstance3D" parent="Pivot/ReaderFront"]

[node name="ReaderBack" type="MeshInstance3D" parent="Pivot"]

[node name="Led" type="MeshInstance3D" parent="Pivot/ReaderBack"]

[node name="Slot" type="MeshInstance3D" parent="Pivot/ReaderBack"]

[node name="LedGlow" type="OmniLight3D" parent="Pivot"]

[node name="Label" type="Label3D" parent="Pivot"]

[node name="SignBack" type="Label3D" parent="Pivot"]
""" % (name, kind))

door_prefab("boarded_door", "BoardedDoor", 0)
door_prefab("keycard_door", "KeycardDoor", 1)
door_prefab("exit", "Exit", 2)

def objective_prefab(fname, name, kind, parts, glow=False):
    """parts: (node, mesh_type, mesh_props, position, color, is_screen)"""
    subs = ""; nodes = ""; n = 2
    for i, (pname, mtype, mprops, pos, col, screen) in enumerate(parts):
        subs += '[sub_resource type="%s" id="mesh%d"]\n%s\n' % (mtype, i, "".join("%s = %s\n" % kv for kv in mprops))
        if not screen:
            subs += mat("mat%d" % i, col)
        n += 2
        nodes += '\n[node name="%s" type="MeshInstance3D" parent="Visual"]\ntransform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, %g, %g, %g)\nmesh = SubResource("mesh%d")\n' % (pname, pos[0], pos[1], pos[2], i)
        if not screen:
            nodes += 'surface_material_override/0 = SubResource("mat%d")\n' % i
    s = """[gd_scene load_steps=%d format=3]

[ext_resource type="Script" path="res://scripts/props/objective.gd" id="1"]

%s
[node name="%s" type="Node3D"]
script = ExtResource("1")
kind = %d

[node name="Visual" type="Node3D" parent="."]
%s""" % (n, subs, name, kind, nodes)
    if glow:
        s += """
[node name="Glow" type="OmniLight3D" parent="."]
visible = false
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 1.4, 0.6)
light_color = Color(0.3, 0.9, 1, 1)
light_energy = 1.5
omni_range = 6.0
"""
    w("scenes/prefabs/%s.tscn" % fname, s)

objective_prefab("breaker", "Breaker", 0, [
    ("Cabinet", "BoxMesh", [("size", v3(1.0, 1.8, 0.5))], (0, 0.9, 0), "0.55, 0.55, 0.2, 1", False),
    ("Lever", "BoxMesh", [("size", v3(0.12, 0.6, 0.12))], (0.25, 1.1, -0.3), "0.1, 0.1, 0.1, 1", False),
    ("Screen", "BoxMesh", [("size", v3(0.4, 0.2, 0.05))], (-0.2, 1.5, -0.27), "", True)])
objective_prefab("keycard", "Keycard", 1, [
    ("Pedestal", "CylinderMesh", [("top_radius", "0.25"), ("bottom_radius", "0.3"), ("height", "0.8")], (0, 0.4, 0), "0.2, 0.2, 0.22, 1", False),
    ("Card", "BoxMesh", [("size", v3(0.5, 0.32, 0.03))], (0, 1.05, 0), "0.9, 0.85, 0.2, 1", False),
    ("Screen", "BoxMesh", [("size", v3(0.14, 0.33, 0.04))], (-0.17, 1.05, 0), "", True)])
objective_prefab("hack_panel", "HackPanel", 2, [
    ("Stand", "BoxMesh", [("size", v3(0.2, 1.1, 0.2))], (0, 0.55, 0), "0.12, 0.12, 0.14, 1", False),
    ("Frame", "BoxMesh", [("size", v3(1.0, 0.75, 0.15))], (0, 1.4, 0), "0.12, 0.12, 0.14, 1", False),
    ("Screen", "BoxMesh", [("size", v3(0.8, 0.55, 0.05))], (0, 1.4, 0.08), "", True)], glow=True)

w("scenes/prefabs/power_lamp.tscn", """[gd_scene load_steps=3 format=3]

[sub_resource type="BoxMesh" id="mesh"]
size = Vector3(0.8, 0.1, 0.3)

[sub_resource type="StandardMaterial3D" id="mat"]
albedo_color = Color(1, 0.95, 0.8, 1)
emission_enabled = true
emission = Color(1, 0.92, 0.75, 1)
emission_energy_multiplier = 3.0

[node name="PowerLamp" type="OmniLight3D" groups=["power_lights"]]
visible = false
light_color = Color(1, 0.92, 0.75, 1)
light_energy = 2.2
omni_range = 16.0
omni_attenuation = 1.2

[node name="Fixture" type="MeshInstance3D" parent="."]
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0.15, 0)
mesh = SubResource("mesh")
surface_material_override/0 = SubResource("mat")
""")

# ------------------------------------------------------------------ actors
w("scenes/prefabs/survivor.tscn", """[gd_scene load_steps=14 format=3]

[ext_resource type="Script" path="res://scripts/actors/survivor.gd" id="1"]
[ext_resource type="Script" path="res://scripts/ai/survivor_brain.gd" id="2"]
[ext_resource type="Shader" path="res://art/flash_beam.gdshader" id="3"]

[sub_resource type="ShaderMaterial" id="beammat"]
shader = ExtResource("3")

[sub_resource type="CapsuleShape3D" id="shape"]
radius = 0.4
height = 1.8

[sub_resource type="CapsuleMesh" id="body"]
radius = 0.34
height = 1.4

[sub_resource type="SphereMesh" id="head"]
radius = 0.2
height = 0.4

[sub_resource type="StandardMaterial3D" id="skin"]
albedo_color = Color(0.85, 0.7, 0.55, 1)

[sub_resource type="BoxMesh" id="card"]
size = Vector3(0.3, 0.2, 0.04)

[sub_resource type="StandardMaterial3D" id="cardmat"]
albedo_color = Color(0.9, 0.85, 0.2, 1)
emission_enabled = true
emission = Color(0.9, 0.85, 0.2, 1)
emission_energy_multiplier = 1.5

[sub_resource type="CylinderMesh" id="torch"]
top_radius = 0.05
bottom_radius = 0.04
height = 0.3

[sub_resource type="StandardMaterial3D" id="torchmat"]
albedo_color = Color(0.15, 0.15, 0.15, 1)

[node name="Survivor" type="CharacterBody3D"]
motion_mode = 1
script = ExtResource("1")

[node name="CollisionShape3D" type="CollisionShape3D" parent="."]
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0.9, 0)
shape = SubResource("shape")

[node name="Model" type="Node3D" parent="."]

[node name="Body" type="MeshInstance3D" parent="Model"]
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0.75, 0)
mesh = SubResource("body")

[node name="Head" type="MeshInstance3D" parent="Model"]
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 1.6, 0)
mesh = SubResource("head")
surface_material_override/0 = SubResource("skin")

[node name="KeycardIcon" type="MeshInstance3D" parent="Model"]
visible = false
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 1.15, 0.36)
mesh = SubResource("card")
surface_material_override/0 = SubResource("cardmat")

[node name="Torch" type="MeshInstance3D" parent="Model"]
transform = Transform3D(1, 0, 0, 0, 0, 1, 0, -1, 0, 0.3, 1.2, -0.35)
mesh = SubResource("torch")
surface_material_override/0 = SubResource("torchmat")

[node name="Flashlight" type="SpotLight3D" parent="Model"]
transform = Transform3D(1, 0, 0, 0, 0.9945, 0.1045, 0, -0.1045, 0.9945, 0.3, 1.2, -0.5)
shadow_enabled = true
spot_range = 24.0
spot_angle = 31.0
spot_attenuation = 0.8

[node name="Beam" type="MeshInstance3D" parent="Model/Flashlight"]
cast_shadow = 0
material_override = SubResource("beammat")

[node name="DarkVision" type="OmniLight3D" parent="."]
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 1.6, 0)
omni_range = 4.5
omni_attenuation = 1.5

[node name="Brain" type="Node" parent="."]
script = ExtResource("2")
""")

stars = ""
for i in range(3):
    a = 2 * math.pi * i / 3
    stars += """
[node name="Star%d" type="MeshInstance3D" parent="StunFx"]
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, %g, 0, %g)
mesh = SubResource("star")
surface_material_override/0 = SubResource("starmat")
""" % (i, round(0.55 * math.cos(a), 3), round(0.55 * math.sin(a), 3))

w("scenes/prefabs/hunter.tscn", """[gd_scene load_steps=16 format=3]

[ext_resource type="Script" path="res://scripts/actors/hunter.gd" id="1"]
[ext_resource type="Script" path="res://scripts/ai/hunter_brain.gd" id="2"]
[ext_resource type="Shader" path="res://art/aura.gdshader" id="3"]

[sub_resource type="SphereMesh" id="auramesh"]
radius = 1.0
height = 2.0
radial_segments = 32
rings = 16

[sub_resource type="ShaderMaterial" id="auramat"]
shader = ExtResource("3")

[sub_resource type="CapsuleShape3D" id="shape"]
radius = 0.45
height = 2.0

[sub_resource type="CapsuleMesh" id="body"]
radius = 0.42
height = 1.95

[sub_resource type="SphereMesh" id="eye"]
radius = 0.06
height = 0.12

[sub_resource type="StandardMaterial3D" id="eyemat"]
shading_mode = 0
albedo_color = Color(0.4, 1, 0.3, 1)

[sub_resource type="SphereMesh" id="star"]
radius = 0.1
height = 0.2

[sub_resource type="StandardMaterial3D" id="starmat"]
shading_mode = 0
albedo_color = Color(1, 1, 0.3, 1)

[sub_resource type="TorusMesh" id="ring"]
inner_radius = 0.55
outer_radius = 0.7

[sub_resource type="StandardMaterial3D" id="ringmat"]
shading_mode = 0
transparency = 1
albedo_color = Color(1, 0.45, 0.1, 1)

[node name="Hunter" type="CharacterBody3D"]
motion_mode = 1
script = ExtResource("1")

[node name="CollisionShape3D" type="CollisionShape3D" parent="."]
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 1, 0)
shape = SubResource("shape")

[node name="Model" type="Node3D" parent="."]

[node name="Body" type="MeshInstance3D" parent="Model"]
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0.98, 0)
mesh = SubResource("body")

[node name="Eye0" type="MeshInstance3D" parent="Model"]
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, -0.14, 1.62, -0.38)
mesh = SubResource("eye")
surface_material_override/0 = SubResource("eyemat")

[node name="Eye1" type="MeshInstance3D" parent="Model"]
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 0.14, 1.62, -0.38)
mesh = SubResource("eye")
surface_material_override/0 = SubResource("eyemat")

[node name="Aura" type="MeshInstance3D" parent="Model"]
cast_shadow = 0
mesh = SubResource("auramesh")
material_override = SubResource("auramat")

[node name="AuraLight" type="OmniLight3D" parent="Model"]
light_color = Color(1, 0.06, 0.03, 1)
omni_range = 7.0

[node name="NightVisionForward" type="SpotLight3D" parent="Model"]
visible = false
transform = Transform3D(1, 0, 0, 0, 0.9962, 0.0872, 0, -0.0872, 0.9962, 0, 1.8, -0.3)
shadow_enabled = true
spot_range = 28.0
spot_angle = 55.0
spot_attenuation = 0.7

[node name="SpeedFx" type="MeshInstance3D" parent="."]
visible = false
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0.1, 0)
cast_shadow = 0
mesh = SubResource("ring")
surface_material_override/0 = SubResource("ringmat")

[node name="StunFx" type="Node3D" parent="."]
visible = false
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 2.3, 0)
%s
[node name="NightVision" type="OmniLight3D" parent="."]
visible = false
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 1.8, 0)
shadow_enabled = true
omni_range = 17.5
omni_attenuation = 0.6

[node name="Brain" type="Node" parent="."]
script = ExtResource("2")
""" % stars)

# ------------------------------------------------------------------ game scene
w("scenes/game.tscn", """[gd_scene load_steps=13 format=3]

[ext_resource type="Script" path="res://scripts/game/world.gd" id="1"]
[ext_resource type="Shader" path="res://art/vignette.gdshader" id="10"]
[ext_resource type="PackedScene" path="res://scenes/airport.tscn" id="2"]
[ext_resource type="Script" path="res://scripts/game/scent_trail.gd" id="3"]
[ext_resource type="PackedScene" path="res://scenes/prefabs/survivor.tscn" id="4"]
[ext_resource type="PackedScene" path="res://scenes/prefabs/hunter.tscn" id="5"]
[ext_resource type="PackedScene" path="res://scenes/ui/hud.tscn" id="6"]
[ext_resource type="Script" path="res://scripts/ui/debug_overlay.gd" id="7"]
[ext_resource type="Script" path="res://scripts/game/camera_rig.gd" id="8"]
[ext_resource type="Environment" path="res://art/env_dark.tres" id="9"]

[sub_resource type="ShaderMaterial" id="vigmat"]
shader = ExtResource("10")

[node name="Game" type="Node3D"]
script = ExtResource("1")

[node name="Airport" parent="." instance=ExtResource("2")]

[node name="ScentTrail" type="MultiMeshInstance3D" parent="."]
script = ExtResource("3")

[node name="Survivor" parent="." instance=ExtResource("4")]
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 11, 0, 121)

[node name="Hunter" parent="." instance=ExtResource("5")]
transform = Transform3D(1, 0, 0, 0, 1, 0, 0, 0, 1, 101, 0, 45)

[node name="CameraRig" type="Node3D" parent="."]
script = ExtResource("8")

[node name="Yaw" type="Node3D" parent="CameraRig"]

[node name="Pitch" type="Node3D" parent="CameraRig/Yaw"]

[node name="SpringArm3D" type="SpringArm3D" parent="CameraRig/Yaw/Pitch"]
spring_length = 5.5
margin = 0.2

[node name="Camera3D" type="Camera3D" parent="CameraRig/Yaw/Pitch/SpringArm3D"]
current = true
fov = 70.0

[node name="WorldEnvironment" type="WorldEnvironment" parent="."]
environment = ExtResource("9")

[node name="Vignette" type="CanvasLayer" parent="."]
layer = 0

[node name="Rect" type="ColorRect" parent="Vignette"]
material = SubResource("vigmat")
anchors_preset = 15
anchor_right = 1.0
anchor_bottom = 1.0
grow_horizontal = 2
grow_vertical = 2
mouse_filter = 2

[node name="DebugOverlay" type="MeshInstance3D" parent="."]
script = ExtResource("7")

[node name="HUD" parent="." instance=ExtResource("6")]
""")

# ------------------------------------------------------------------ airport
rows = open(os.path.join(ROOT, "tools/map_layout.txt")).read().split("\n")
H = len(rows); W = len(rows[0])
g = [list(r) for r in rows]

def merge_rects(chars):
    used = [[False] * W for _ in range(H)]
    rects = []
    for y in range(H):
        x = 0
        while x < W:
            if g[y][x] in chars and not used[y][x]:
                x1 = x
                while x1 + 1 < W and g[y][x1 + 1] in chars and not used[y][x1 + 1]:
                    x1 += 1
                y1 = y
                while y1 + 1 < H and all(g[y1 + 1][i] in chars and not used[y1 + 1][i] for i in range(x, x1 + 1)) \
                        and (x == 0 or g[y1 + 1][x - 1] not in chars or used[y1 + 1][x - 1]) \
                        and (x1 == W - 1 or g[y1 + 1][x1 + 1] not in chars):
                    y1 += 1
                for yy in range(y, y1 + 1):
                    for xx in range(x, x1 + 1):
                        used[yy][xx] = True
                rects.append((x, y, x1, y1))
                x = x1 + 1
            else:
                x += 1
    return rects

def groups_of(ch):
    seen = set(); out = []
    for y in range(H):
        for x in range(W):
            if g[y][x] == ch and (x, y) not in seen:
                stack = [(x, y)]; seen.add((x, y)); cells = []
                while stack:
                    c = stack.pop(); cells.append(c)
                    for d in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                        n = (c[0] + d[0], c[1] + d[1])
                        if 0 <= n[0] < W and 0 <= n[1] < H and n not in seen and g[n[1]][n[0]] == ch:
                            seen.add(n); stack.append(n)
                out.append(cells)
    return out

ext = [
    ("zone", "res://scenes/prefabs/zone.tscn"),
    ("wall", "res://scenes/prefabs/wall.tscn"),
    ("cover", "res://scenes/prefabs/low_cover.tscn"),
    ("boarded", "res://scenes/prefabs/boarded_door.tscn"),
    ("keycard_door", "res://scenes/prefabs/keycard_door.tscn"),
    ("exit", "res://scenes/prefabs/exit.tscn"),
    ("breaker", "res://scenes/prefabs/breaker.tscn"),
    ("keycard", "res://scenes/prefabs/keycard.tscn"),
    ("panel", "res://scenes/prefabs/hack_panel.tscn"),
    ("lamp", "res://scenes/prefabs/power_lamp.tscn"),
]
ids = {k: str(i + 2) for i, (k, _) in enumerate(ext)}
out = ["[gd_scene load_steps=%d format=3]\n" % (len(ext) + 2)]
out.append('[ext_resource type="Script" path="res://scripts/props/airport.gd" id="1"]')
for k, p in ext:
    out.append('[ext_resource type="PackedScene" path="%s" id="%s"]' % (p, ids[k]))
out.append("")
out.append('[node name="Airport" type="Node3D"]\nscript = ExtResource("1")\nsize_tiles = Vector2i(%d, %d)\ntile_size = %g\n' % (W, H, T))
for grp in ["Zones", "Walls", "Obstacles", "LowCovers", "Doors", "Objectives", "Spawns", "PowerLamps"]:
    out.append('[node name="%s" type="Node3D" parent="."]\n' % grp)
for sub in ["Breakers", "KeycardSpots", "PanelSpots"]:
    out.append('[node name="%s" type="Node3D" parent="Objectives"]\n' % sub)

def tf(x, y, z, yaw=0.0):
    c = math.cos(yaw); s = math.sin(yaw)
    return "Transform3D(%g, 0, %g, 0, 1, 0, %g, 0, %g, %g, %g, %g)" % (round(c, 4), round(s, 4), round(-s, 4), round(c, 4), round(x, 4), round(y, 4), round(z, 4))

def inst(name, parent, key, props):
    s = '[node name="%s" parent="%s" instance=ExtResource("%s")]\n' % (name, parent, ids[key])
    for k, v in props:
        s += "%s = %s\n" % (k, v)
    out.append(s)

zones = [
    ("Tarmac", 0, 0, W - 1, H - 1, "0.16, 0.17, 0.18, 1", "", 0.0),
    ("NorthTerminal", 10, 0, 89, 20, "0.3, 0.27, 0.24, 1", "NORTH TERMINAL", 0.01),
    ("SouthTerminal", 10, 51, 89, 71, "0.3, 0.27, 0.24, 1", "SOUTH TERMINAL", 0.01),
    ("WestHangar", 1, 26, 20, 45, "0.24, 0.26, 0.3, 1", "WEST HANGAR", 0.01),
    ("EastHangar", 79, 26, 98, 45, "0.24, 0.26, 0.3, 1", "EAST HANGAR", 0.01),
    ("ControlTower", 66, 23, 74, 31, "0.26, 0.24, 0.3, 1", "TOWER", 0.02),
    ("FuelDepot", 26, 38, 34, 46, "0.3, 0.26, 0.2, 1", "FUEL", 0.02),
]
for (n, x0, y0, x1, y1, col, title, off) in zones:
    inst(n, "Zones", "zone", [("transform", tf((x0 + x1 + 1) * T / 2, 0, (y0 + y1 + 1) * T / 2)),
                              ("size", "Vector2(%g, %g)" % ((x1 - x0 + 1) * T, (y1 - y0 + 1) * T)),
                              ("color", "Color(%s)" % col), ("title", '"%s"' % title), ("floor_offset", "%g" % off)])

def rect_props(r, height):
    x0, y0, x1, y1 = r
    return [("transform", tf((x0 + x1 + 1) * T / 2, 0, (y0 + y1 + 1) * T / 2)),
            ("size", v3((x1 - x0 + 1) * T, height, (y1 - y0 + 1) * T))]

for i, r in enumerate(merge_rects("#")):
    inst("Wall%03d" % i, "Walls", "wall", rect_props(r, WALL_H))
for i, r in enumerate(merge_rects("P")):
    inst("Fuselage%02d" % i, "Obstacles", "wall", rect_props(r, FUSELAGE_H) + [("color", "Color(0.62, 0.64, 0.68, 1)")])
for i, r in enumerate(merge_rects("x")):
    inst("Crate%02d" % i, "Obstacles", "wall", rect_props(r, CRATE_H) + [("color", "Color(0.45, 0.33, 0.2, 1)")])
for i, r in enumerate(merge_rects("c")):
    inst("Bench%02d" % i, "LowCovers", "cover", rect_props(r, 1.2))
for i, r in enumerate(merge_rects("w")):
    inst("Wing%02d" % i, "LowCovers", "cover", rect_props(r, 1.3) + [("color", "Color(0.5, 0.52, 0.56, 1)"), ("clearance", "1.0")])

def cells_rect(cells):
    xs = [c[0] for c in cells]; ys = [c[1] for c in cells]
    return (min(xs), min(ys), max(xs), max(ys))

for i, cells in enumerate(groups_of("B")):
    inst("Boarded%02d" % i, "Doors", "boarded", rect_props(cells_rect(cells), 3.2))
for i, cells in enumerate(groups_of("K")):
    inst("KeycardDoor%02d" % i, "Doors", "keycard_door", rect_props(cells_rect(cells), 3.2))
for ch in "NS":
    for cells in groups_of(ch):
        inst("Exit" + ch, "Doors", "exit", rect_props(cells_rect(cells), 3.6) + [("exit_name", '"%s"' % ch)])

def letters(ch):
    return [(x, y) for y in range(H) for x in range(W) if g[y][x] == ch]

def cpos(c, y=0.0):
    return (c[0] * T + T / 2, y, c[1] * T + T / 2)

def face_open_yaw(c):
    """Turn objectives so their front (+Z of the prefab) faces the most open neighbour."""
    best = 0.0; best_n = -1
    for (dx, dy, yaw) in ((0, 1, 0.0), (1, 0, math.pi / 2), (0, -1, math.pi), (-1, 0, -math.pi / 2)):
        n = 0
        for k in range(1, 4):
            x, y = c[0] + dx * k, c[1] + dy * k
            if 0 <= x < W and 0 <= y < H and g[y][x] not in "#Px":
                n += 1
            else:
                break
        if n > best_n:
            best_n = n; best = yaw
    return best

for i, c in enumerate(letters("b")):
    inst("Breaker%d" % i, "Objectives/Breakers", "breaker", [("transform", tf(*cpos(c), face_open_yaw(c) + math.pi))])
for i, c in enumerate(letters("k")):
    inst("KeycardSpot%d" % i, "Objectives/KeycardSpots", "keycard", [("transform", tf(*cpos(c)))])
for i, c in enumerate(letters("p")):
    inst("PanelSpot%d" % i, "Objectives/PanelSpots", "panel", [("transform", tf(*cpos(c), face_open_yaw(c)))])
for i, c in enumerate(letters("V")):
    out.append('[node name="SurvivorSpawn%d" type="Marker3D" parent="Spawns" groups=["survivor_spawn"]]\ntransform = %s\n' % (i, tf(*cpos(c))))
for i, c in enumerate(letters("H")):
    out.append('[node name="HunterSpawn%d" type="Marker3D" parent="Spawns" groups=["hunter_spawn"]]\ntransform = %s\n' % (i, tf(*cpos(c))))

lamps = [(18, 15), (34, 15), (50, 15), (66, 15), (82, 15), (18, 6), (33, 6), (50, 6), (66, 6), (82, 6),
         (18, 56), (34, 56), (50, 56), (66, 56), (82, 56), (18, 65), (33, 65), (50, 65), (66, 65), (82, 65),
         (10, 35), (89, 35), (70, 27), (30, 42), (50, 24), (50, 47), (25, 30), (75, 40)]
for i, c in enumerate(lamps):
    inst("Lamp%02d" % i, "PowerLamps", "lamp", [("transform", tf(*cpos(c, LAMP_H)))])

w("scenes/airport.tscn", "\n".join(out))
print("wrote prefabs + game.tscn + airport.tscn")
