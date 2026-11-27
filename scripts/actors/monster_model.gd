@tool
class_name MonsterModel
extends Node3D
## The hunter's body (scenes/prefabs/monster_model.tscn), after Zachary's sketch
## (res://art/reference/monster_sketch.png): tall, gaunt, skeletal and decrepit. Ash / bone-gray
## weathered, cracked bone (procedural textures res://art/textures/monster_bone_*), patchy darker
## staining at the joints, two tall bony HORNS (tapered, curving out/back, growth ridges; the right
## one chipped near the tip), deep hollow eye pits with a faint pale glow far inside, a single solid
## spine column with 4 rib bars (the lowest snapped, its broken piece hanging), a small solid hip
## block, over-long limbs with knobby oversized joints, old healed fractures, a crooked break, a
## backwards-bent elbow, a twisted wrist and a crooked head/spine tilt.
## Built procedurally as real child nodes (Rig/Hips/...) at reference scale; build() measures the
## reference height/eye height and set_height() scales the rig to the hunter's height.
## STATIC for now (no animation yet); the only pose change is a stooped pose for doorways.

@export var body_material: Material = preload("res://art/materials/monster_body.tres")
## Darker, browner bone used for the patchy staining around joints and on healed calluses.
@export var stain_material: Material = preload("res://art/materials/monster_stain.tres")
## Lighter raw bone exposed at breaks / chips, and pale mended scar patches.
@export var raw_bone_material: Material = preload("res://art/materials/monster_raw_bone.tres")
@export var eye_material: Material = preload("res://art/materials/monster_eye.tres")
## Eye material swapped in during the dash wind-up / dash (the "tell").
@export var eye_tell_material: Material = preload("res://art/materials/monster_eye_tell.tres")
## Inner walls of the eye pits (near-black).
@export var eye_socket_material: Material = preload("res://art/materials/monster_eye_socket.tres")
## Shadowed, recessed flesh-bone of the sunken torso behind the ribs (darker than the ribs).
@export var hollow_material: Material = preload("res://art/materials/monster_hollow.tres")
## Upright, neutral stance (both the original and the dark copy): no hyperextended elbow/knee, no twisted
## wrist, no head/neck/chest/spine tilts. Proportions, knobby joints and injuries (incl. the
## crooked healed right-shin break) are unchanged.
@export var upright_pose := true
## Each arm is one spike (the active original): knobby shoulder, a short upper arm, the elbow,
## then the whole forearm is a single long tapering bony spike - no wrist/hand. Off = the older
## long upper arm + forearm ending in a 3-spike cluster (kept for the set-aside dark copy).
@export var single_spike_arms := true
## v9 "freshened" body (the active original): shaped bones instead of plain primitives, a full
## rib cage (sternum, tapering ribs, costal cartilage), vertebrae, segmented neck, clavicles and
## shoulder blades, pelvis, detailed skull, no stray lumps/splinters. Off = the v8 legacy body
## (used only by the set-aside dark copy).
@export var freshened := true
@export_group("Ribs")
## Tube radius shared by all 4 ribs (the spine column is 1.5x this).
@export var rib_thickness := 0.017
## Spacing between ribs and how far they wrap forward from the spine (reference metres).
@export var rib_spacing := 0.12
@export var rib_depth := 0.085
## Ribs sit this far into the sunken torso surface (fraction of their thickness) so only a low
## ridge shows: the rib cage reads sucked-in rather than protruding.
@export var rib_sink := 0.45
@export_group("Horns")
@export var horn_length := 0.38
@export var horn_base_radius := 0.05
## Number of ring-like growth ridges along each horn.
@export var horn_ridges := 7
@export_group("Stoop pose (doorways)")
@export var stoop_lean_deg := 62.0
## Hip drop (reference metres) and knee bend (radians) of the stooped pose.
@export var stoop_hip_drop := 0.2
@export var stoop_knee_bend := 0.9
@export_group("Shape v9b (item 37: taller, elongated, hunched)")
## v9 body only (the dark copy's legacy body ignores all of these). Lengths are multiples of the
## v9 reference bones; the whole rig is then scaled to the hunter's height (height_scale_vs_player).
@export var reshape := true
@export var leg_stretch := 1.08        # thigh + shin
@export var torso_stretch := 1.28      # lumbar column (hips -> rib cage)
@export var neck_stretch := 1.19       # cervical spacing + head offset (was 1.4; -15%, head sits closer to the shoulders)
@export var upper_arm_stretch := 1.25
@export var forearm_stretch := 1.0     # the forearm spike ("claw")
## Arm thickness (shoulder, upper arm, elbow, forearm spike radii); lengths unchanged.
@export var arm_bulk := 1.2
@export_range(0.6, 1.0) var slim := 0.84  # limb / pelvis / shoulder width + bone radii
## Rest hunch (degrees, forward): bend at the hips (lumbar), at the rib cage (rounded upper back)
## and at the neck base (head thrust forward, below the shoulder line).
@export var hunch_spine_deg := 18.0
@export var hunch_chest_deg := 28.0
@export var hunch_neck_deg := 68.0
## Fraction of the total bend the head tilts back so it still looks ahead (1 = level gaze).
@export_range(0.0, 1.2) var head_level := 0.8
## Shoulders pushed forward (reference m) and how much of the trunk bend the arms undo so they
## hang (1 = straight down; less = hanging a little back toward the knees).
@export var shoulder_forward := 0.07
@export_range(0.0, 1.2) var arm_hang := 0.8
## Forward-lean pose offsets (run / dash / wind-up / vent reach / stoop) are scaled by this on the
## hunched body so the extra lean does not fold it in half.
@export_range(0.3, 1.0) var hunch_pose_scale := 0.6
@export_group("Measured (set by build)")
## Hip height at scale 1 (longer legs = higher hips). Legacy body: 1.32.
@export var hip_y := 1.32
## Model-space height to the horn tips and eye height at scale 1 (measured by build()).
@export var ref_height := 2.73
@export var ref_eye := 2.27
@export_group("")
## Click "Rebuild" (toggle) in the inspector to regenerate the body nodes.
@export var rebuild := false:
	set(v):
		if v and is_inside_tree():
			build()

const HIP_Y := 1.32
const SPINE_R := 0.045
## Half-gap (degrees) at the front of each rib, where a sternum would be.
const RIB_GAP_DEG := 22.0
const HEAD_PATH := "Rig/Hips/Spine/Chest/Neck/Head"

var _scale := 1.0
var _stooped := false
var _tell := false
var _rest := {}  # node path -> rest rotation (for the stoop pose)


func _ready() -> void:
	if get_node_or_null("Rig") == null:
		build()


func set_height(h: float) -> void:
	_scale = h / ref_height
	var rig := get_node_or_null("Rig") as Node3D
	if rig:
		rig.scale = Vector3.ONE * _scale


## Current eye height in metres (follows stoop / crouch).
## While animated it is the STABLE eye height (upright / stooped blend, no gait bob) so the
## player's first-person camera never bounces with the walk cycle.
func eye_height() -> float:
	if _animated and _eye_stooped > 0.0:
		return lerpf(ref_eye, _eye_stooped, _stoop_k) * _scale
	var eye := get_node_or_null(HEAD_PATH + "/EyeL") as Node3D
	if eye == null or not eye.is_inside_tree():
		return ref_eye * _scale
	return eye.global_position.y - global_position.y


# ------------------------------------------------------------------ helpers
func _own(n: Node) -> void:
	n.owner = owner if owner else self


func _mi(parent: Node3D, n: String, mesh: Mesh, pos: Vector3, rot_deg := Vector3.ZERO, mat: Material = null, scl := Vector3.ONE) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.name = n
	m.mesh = mesh
	m.position = pos
	m.rotation_degrees = rot_deg
	m.scale = scl
	if mat != null or mesh is PrimitiveMesh:
		m.material_override = mat if mat else body_material
	parent.add_child(m)
	_own(m)
	return m


func _pivot(parent: Node3D, n: String, pos: Vector3, rot_deg := Vector3.ZERO) -> Node3D:
	var p := Node3D.new()
	p.name = n
	p.position = pos
	p.rotation_degrees = rot_deg
	parent.add_child(p)
	_own(p)
	return p


func _cyl(top: float, bottom: float, h: float) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = top
	c.bottom_radius = bottom
	c.height = h
	c.radial_segments = 12
	c.rings = 2
	return c


func _cap(r: float, h: float) -> CapsuleMesh:
	var c := CapsuleMesh.new()
	c.radius = r
	c.height = maxf(h, r * 2.0)
	c.radial_segments = 12
	c.rings = 4
	return c


func _ball(r: float) -> SphereMesh:
	var s := SphereMesh.new()
	s.radius = r
	s.height = r * 2.0
	s.radial_segments = 12
	s.rings = 6
	return s


## Knobby joint: an oversized stained knuckle of bone.
func _knob(parent: Node3D, n: String, r: float, pos: Vector3, scl := Vector3.ONE) -> void:
	_mi(parent, n, _ball(r), pos, Vector3.ZERO, stain_material, scl)


## Healed fracture: a lumpy stained callus (two overlapping squashed lumps) around a bone.
func _callus(parent: Node3D, n: String, r: float, pos: Vector3) -> void:
	_mi(parent, n, _ball(r), pos, Vector3(0, 0, 8), stain_material, Vector3(1.0, 0.7, 0.9))
	_mi(parent, n + "b", _ball(r * 0.8), pos + Vector3(r * 0.35, r * 0.4, -r * 0.2), Vector3.ZERO, stain_material, Vector3(1.0, 0.8, 1.0))
	# a pale seam where it was mended wrong
	_mi(parent, n + "Seam", _ball(r * 1.02), pos + Vector3(0, -r * 0.15, 0), Vector3(0, 0, 14), raw_bone_material, Vector3(1.0, 0.12, 1.0))


## Surface of revolution (unit radius scaled by profile [[y, r], ...]); scale x/z for an oval.
func _lathe(prof: Array, sides := 24) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k in range(prof.size() - 1):
		var y0: float = prof[k][0]
		var r0: float = prof[k][1]
		var y1: float = prof[k + 1][0]
		var r1: float = prof[k + 1][1]
		for i in range(sides):
			var a0 := TAU * i / sides
			var a1 := TAU * (i + 1) / sides
			var q: Array[Vector3] = [Vector3(cos(a0) * r0, y0, sin(a0) * r0), Vector3(cos(a0) * r1, y1, sin(a0) * r1), Vector3(cos(a1) * r1, y1, sin(a1) * r1), Vector3(cos(a1) * r0, y0, sin(a1) * r0)]
			for idx in [0, 2, 1, 0, 3, 2]:
				var v: Vector3 = q[idx]
				var dr := r1 - r0
				var nrm := Vector3(v.x, 0, v.z).normalized() * (y1 - y0) + Vector3(0, -dr, 0)
				st.set_normal(nrm.normalized())
				st.add_vertex(v)
	return st.commit()


## Flat stump pad: an irregular rounded outline of radius ~r (seeded wobble), height h, flat
## underside at y = 0 and a softly rounded top edge. Built centred on its own origin in x/z.
func _pad_mesh(r: float, h: float, seed: int, n := 16) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var rad: Array = []
	for i in range(n):
		rad.append(r * rng.randf_range(0.88, 1.1))
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var lv := [[0.0, 1.0], [h * 0.7, 1.0], [h, 0.8]]  # (height, radius factor) bottom -> top edge
	var rings: Array = []
	for l in lv:
		var ring: Array = []
		for i in range(n + 1):
			var a := TAU * float(i % n) / n
			ring.append(Vector3(cos(a) * float(rad[i % n]) * float(l[1]), float(l[0]), sin(a) * float(rad[i % n]) * float(l[1])))
		rings.append(ring)
	for k in range(rings.size() - 1):
		for i in range(n):
			var q: Array[Vector3] = [rings[k][i], rings[k + 1][i], rings[k + 1][i + 1], rings[k][i + 1]]
			var nrm: Vector3 = ((q[1] - q[0]).cross(q[3] - q[0])).normalized()
			if nrm.dot(Vector3(q[0].x, 0, q[0].z)) < 0.0:
				nrm = -nrm
			for idx in [0, 1, 2, 0, 2, 3]:
				st.set_normal(nrm)
				st.add_vertex(q[idx])
	var top: Array = rings[rings.size() - 1]
	var bot: Array = rings[0]
	for i in range(n):
		for p in [Vector3(0, h, 0), top[i + 1], top[i]]:
			st.set_normal(Vector3.UP)
			st.add_vertex(p)
		for p in [Vector3.ZERO, bot[i], bot[i + 1]]:
			st.set_normal(Vector3.DOWN)
			st.add_vertex(p)
	var mesh := st.commit()
	mesh.surface_set_material(0, stain_material)
	return mesh


## Pale mended scar patch: a thin flattened plate of lighter bone on a surface.
func _scar(parent: Node3D, n: String, size: float, pos: Vector3, rot_deg: Vector3) -> void:
	_mi(parent, n, _ball(size), pos, rot_deg, raw_bone_material, Vector3(1.0, 0.18, 0.6))


## Splinters at an exposed break: a few thin raw-bone spikes pointing along dir.
func _splinters(parent: Node3D, n: String, at: Vector3, dir: Vector3, r: float) -> void:
	var b := Basis.looking_at(dir.normalized(), Vector3.UP if absf(dir.normalized().y) < 0.9 else Vector3.RIGHT)
	var offs := [Vector3(0.4, 0.3, 0), Vector3(-0.5, 0.1, 0), Vector3(0.0, -0.5, 0)]
	var lens := [1.6, 1.1, 0.8]
	for i in range(3):
		var s := MeshInstance3D.new()
		s.name = "%s%d" % [n, i]
		s.mesh = _cyl(0.0, r * 0.45, r * lens[i])
		s.material_override = raw_bone_material
		# cylinder axis is +Y: rotate it to point along -Z of b (the looking_at forward)
		var tb := b * Basis(Vector3.RIGHT, -PI * 0.5)
		s.transform = Transform3D(tb, at + b * (offs[i] * r) + (b * Vector3.FORWARD) * r * lens[i] * 0.5)
		parent.add_child(s)
		_own(s)


func _surface_tube(st: SurfaceTool, centers: Array, radii: Array, sides: int, ups: Array) -> void:
	var rings: Array = []
	for i in range(centers.size()):
		var c: Vector3 = centers[i]
		var t: Vector3 = ((centers[mini(i + 1, centers.size() - 1)] as Vector3) - (centers[maxi(i - 1, 0)] as Vector3)).normalized()
		var u: Vector3 = ups[i]
		var side := t.cross(u).normalized()
		u = side.cross(t).normalized()
		var pts: Array = []
		for j in range(sides + 1):
			var b := TAU * float(j) / sides
			var n := (side * cos(b) + u * sin(b)).normalized()
			pts.append([c + n * float(radii[i]), n])
		rings.append(pts)
	for i in range(rings.size() - 1):
		for j in range(sides):
			var q := [rings[i][j], rings[i + 1][j], rings[i + 1][j + 1], rings[i][j + 1]]
			for k in [0, 2, 1, 0, 3, 2]:
				st.set_normal(q[k][1])
				st.add_vertex(q[k][0])


## Flat end cap (disc fan) at center c facing dir n, radius r, slightly jagged.
func _surface_cap(st: SurfaceTool, c: Vector3, n: Vector3, r: float, sides: int, jag := 0.0) -> void:
	var side := n.cross(Vector3.UP if absf(n.y) < 0.9 else Vector3.RIGHT).normalized()
	var u := side.cross(n).normalized()
	var tip := c + n * r * jag  # jagged: the center pokes out a little
	for j in range(sides):
		var b0 := TAU * float(j) / sides
		var b1 := TAU * float(j + 1) / sides
		var j0 := 1.0 + (0.18 * jag if j % 2 == 0 else -0.1 * jag)
		var j1 := 1.0 + (0.18 * jag if (j + 1) % 2 == 0 else -0.1 * jag)
		var p0 := c + (side * cos(b0) + u * sin(b0)) * r * j0
		var p1 := c + (side * cos(b1) + u * sin(b1)) * r * j1
		for p in [tip, p1, p0]:
			st.set_normal(n)
			st.add_vertex(p)


## A rib: oval arc around the torso (half-width rx, half-depth rz), from angle a0 to a1 (radians,
## a = PI/2 is at the spine). Full hoop when a1 - a0 == TAU. Open ends get raw-bone break caps.
func _rib_mesh(rx: float, rz: float, r: float, a0 := 0.0, a1 := TAU, broken := false, segs := 40, sides := 10) -> ArrayMesh:
	var n := maxi(4, int(ceil(segs * absf(a1 - a0) / TAU)))
	var centers: Array = []
	var radii: Array = []
	var ups: Array = []
	for i in range(n + 1):
		var a := lerpf(a0, a1, float(i) / n)
		centers.append(_rib_point(rx, rz, a))
		radii.append(r)
		ups.append(Vector3.UP)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_surface_tube(st, centers, radii, sides, ups)
	var mesh := st.commit()
	mesh.surface_set_material(0, body_material)
	if absf(a1 - a0) < TAU - 0.001:
		var cs := SurfaceTool.new()
		cs.begin(Mesh.PRIMITIVE_TRIANGLES)
		var e0: Vector3 = centers[0]
		var e1: Vector3 = centers[n]
		var jag := 0.8 if broken else 0.0
		_surface_cap(cs, e0, (e0 - (centers[1] as Vector3)).normalized(), r, sides, jag)
		_surface_cap(cs, e1, (e1 - (centers[n - 1] as Vector3)).normalized(), r, sides, jag)
		cs.commit(mesh)
		mesh.surface_set_material(1, raw_bone_material if broken else body_material)
	return mesh


## Point on a rib arc; ribs slope slightly down toward the front like real ribs.
func _rib_point(rx: float, rz: float, a: float) -> Vector3:
	return Vector3(cos(a) * rx, -0.05 * (1.0 - sin(a)) * 0.5, sin(a) * rz)


## A bony horn along +Y: tapers from base radius to a point, curving outward (+X * side) and
## backward (+Z), with ring-like growth ridges. chip_at < 1 cuts it off there with a raw-bone break.
func _horn_mesh(side: float, chip_at := 1.0, segs := 70, sides := 14) -> ArrayMesh:
	var centers: Array = []
	var radii: Array = []
	var ups: Array = []
	var n := int(segs * chip_at)
	for i in range(n + 1):
		var t := float(i) / segs
		var c := Vector3(side * (0.035 * t + 0.075 * t * t), horn_length * t, 0.02 * t + 0.11 * t * t)
		var ridge := 1.0 + 0.3 * pow(absf(sin(t * horn_ridges * PI)), 10.0) * (1.0 - 0.5 * t)
		centers.append(c)
		radii.append(maxf(0.0015, horn_base_radius * pow(1.0 - t, 0.9) * ridge))
		ups.append(Vector3.BACK)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_surface_tube(st, centers, radii, sides, ups)
	var mesh := st.commit()
	mesh.surface_set_material(0, body_material)
	var cs := SurfaceTool.new()
	cs.begin(Mesh.PRIMITIVE_TRIANGLES)
	_surface_cap(cs, centers[0], Vector3.DOWN, float(radii[0]), sides)
	if chip_at < 1.0:
		var e: Vector3 = centers[n]
		var dir := (e - (centers[n - 1] as Vector3)).normalized()
		# slanted, jagged break face
		_surface_cap(cs, e, (dir + Vector3(-side * 0.5, 0, 0.3)).normalized(), float(radii[n]) * 1.1, sides, 0.6)
	cs.commit(mesh)
	mesh.surface_set_material(1, raw_bone_material if chip_at < 1.0 else body_material)
	return mesh


# ------------------------------------------------------------------ build
func build() -> void:
	var old := get_node_or_null("Rig")
	if old:
		remove_child(old)
		old.free()
	var rig := _pivot(self, "Rig", Vector3.ZERO)
	hip_y = HIP_Y + ((0.64 + 0.62) * (leg_stretch - 1.0) if (freshened and reshape) else 0.0)
	var hips := _pivot(rig, "Hips", Vector3(0, hip_y, 0))
	if freshened:
		_build_v9(hips)
		if reshape:
			_apply_hunch()
	else:
		_build_legacy(hips)
	_store_rest()
	# measure the reference height (horn tips) and eye height at scale 1
	rig.scale = Vector3.ONE
	ref_height = _local_top()
	ref_eye = _rel(get_node(HEAD_PATH + "/EyeL") as Node3D).origin.y
	set_height(ref_height * _scale)


## Skull with two deep hollow eye pits: a CSG skull minus two deep sockets; the pit walls are
## near-black and a dim, faint pale glow sits far back inside each pit.
func _build_skull(head: Node3D) -> void:
	var csg := CSGCombiner3D.new()
	csg.name = "Skull"
	head.add_child(csg)
	_own(csg)
	var cran := CSGSphere3D.new()
	cran.name = "Cranium"
	cran.radius = 0.155
	cran.radial_segments = 20
	cran.rings = 12
	cran.scale = Vector3(1.0, 1.08, 1.0)
	cran.material = body_material
	csg.add_child(cran)
	_own(cran)
	var jaw := CSGBox3D.new()
	jaw.name = "Jaw"
	jaw.size = Vector3(0.16, 0.1, 0.14)
	jaw.position = Vector3(0, -0.12, -0.05)
	jaw.material = body_material
	csg.add_child(jaw)
	_own(jaw)
	for side in [-1, 1]:
		var nm := "L" if side < 0 else "R"
		var pit := CSGCylinder3D.new()
		pit.name = "EyePit" + nm
		pit.operation = CSGShape3D.OPERATION_SUBTRACTION
		pit.radius = 0.052
		pit.height = 0.2
		pit.cone = false
		pit.sides = 16
		pit.position = Vector3(0.066 * side, 0.0, -0.15)
		pit.rotation_degrees = Vector3(90, 0, 0)
		pit.material = eye_socket_material
		csg.add_child(pit)
		_own(pit)
		var glow := MeshInstance3D.new()
		glow.name = "Eye" + nm
		glow.mesh = _ball(0.016)
		glow.position = Vector3(0.066 * side, -0.004, -0.06)  # ~9 cm deep inside the pit
		glow.material_override = eye_material
		glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		head.add_child(glow)
		_own(glow)


func _store_rest() -> void:
	_rest.clear()
	for p in ["Rig/Hips/Spine", "Rig/Hips/Spine/Chest/Neck/Head", "Rig/Hips/LegL", "Rig/Hips/LegR", "Rig/Hips/LegL/Knee", "Rig/Hips/LegR/Knee", "Rig/Hips/Spine/Chest/ArmL", "Rig/Hips/Spine/Chest/ArmR", HEAD_PATH + "/HornL", HEAD_PATH + "/HornR"]:
		var n := get_node_or_null(p) as Node3D
		if n:
			_rest[p] = n.rotation


func _rot(p: String, add_x: float) -> void:
	var n := get_node_or_null(p) as Node3D
	if n == null:
		return
	if not _rest.has(p):
		_rest[p] = n.rotation
	var r: Vector3 = _rest[p]
	n.rotation = Vector3(r.x + add_x, r.y, r.z)


## Transform of n relative to this node (works outside the scene tree too).
func _rel(n: Node3D) -> Transform3D:
	var t := n.transform
	var p := n.get_parent()
	while p != null and p != self:
		t = (p as Node3D).transform * t
		p = p.get_parent()
	return t


## Highest mesh point (model space, no tree needed); CSG skull approximated by its cranium.
func _local_top() -> float:
	var top := 0.0
	for m in find_children("*", "MeshInstance3D", true, false):
		var mi := m as MeshInstance3D
		if mi.mesh:
			top = maxf(top, (_rel(mi) * mi.mesh.get_aabb()).end.y)
	return top


# ------------------------------------------------------------------ static stoop pose
## Static pose switch (no animation yet): stooped = bent forward at the hips with bent knees so
## the monster fits under a doorway lintel; upright otherwise.
func set_stooped(on: bool) -> void:
	if on == _stooped:
		return
	_stooped = on
	if _animated:
		return  # animate() blends the stoop into the live pose
	var hips := get_node_or_null("Rig/Hips") as Node3D
	if hips == null:
		return
	var lean := deg_to_rad(stoop_lean_deg) if on else 0.0
	hips.position.y = hip_y - (stoop_hip_drop if on else 0.0)
	if _hunched():
		lean *= hunch_pose_scale
	_rot("Rig/Hips/Spine", -lean)
	_rot(HEAD_PATH, lean * 0.7)  # keep looking ahead while bent over
	for side in ["L", "R"]:
		_rot("Rig/Hips/Leg" + side, stoop_knee_bend * 0.5 if on else 0.0)
		_rot("Rig/Hips/Leg%s/Knee" % side, -stoop_knee_bend if on else 0.0)
		_rot("Rig/Hips/Spine/Chest/Arm" + side, lean * 0.8)  # arms keep hanging down
		_rot(HEAD_PATH + "/Horn" + side, -0.6 if on else 0.0)


## Spine spikes: copies of the forearm spike mesh/material bursting out of the back, swept toward the
## tail, largest at mid-back. Parented to Spine / Chest / Neck so they follow the hunch and animations.
func add_spine_spikes(count: int, size := 1.0) -> void:
	var src := get_node_or_null("Rig/Hips/Spine/Chest/ArmL/Elbow/ForearmSpike") as MeshInstance3D
	if src == null or count <= 0 or size <= 0.0:
		return
	var ts := torso_stretch if reshape else 1.0
	var ns := neck_stretch if reshape else 1.0
	# path tail -> neck base: [node path, local y from, local y to, back offset, share of the path]
	var segs := [["Rig/Hips/Spine", 0.06, 0.09 + 5.0 * 0.075 * ts, 0.06, 0.42],
		["Rig/Hips/Spine/Chest", -0.06, 0.42, 0.075, 0.45],
		["Rig/Hips/Spine/Chest/Neck", -0.01, 0.13 * ns, 0.055, 0.13]]
	for i in range(count):
		var t := (i + 0.5) / count  # 0 = tail end, 1 = neck
		var acc := 0.0
		for sg in segs:
			var w: float = sg[4]
			if t <= acc + w or sg == segs[-1]:
				var u := clampf((t - acc) / w, 0.0, 1.0)
				var parent := get_node_or_null(sg[0]) as Node3D
				if parent == null:
					break
				var k := 0.35 + 0.65 * pow(sin(PI * t), 1.5)  # biggest at mid-back
				var ln := 0.2 * k * size  # fraction of the 1.44 reference spike (mid-back ~0.29 ref = ~0.55 m in game)
				var sp := MeshInstance3D.new()
				sp.name = "SpineSpike%d" % i
				sp.mesh = src.mesh
				sp.material_override = src.material_override
				sp.cast_shadow = src.cast_shadow
				sp.position = Vector3(0, lerpf(sg[1], sg[2], u), sg[3])
				sp.rotation_degrees = Vector3(-50.0, 0, 0)  # tip out of the back, swept toward the tail
				sp.scale = Vector3(ln * 2.4, ln, ln * 2.4)
				parent.add_child(sp)
				break
			acc += w


## Resting eye glow (faint red): a new material built in code from eye_material, emissive only, no light.
## Plus a soft additive billboard halo per eye with a minimum on-screen size (art/shaders/eye_halo).
func set_eye_glow(color: Color, energy: float, halo_size := 0.09, min_px := 4.0) -> void:
	var m := (eye_material as StandardMaterial3D).duplicate() as StandardMaterial3D if eye_material is StandardMaterial3D else StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.disable_fog = true
	m.albedo_color = color
	m.emission_enabled = true
	m.emission = color
	m.emission_energy_multiplier = energy
	eye_material = m
	var hm := ShaderMaterial.new()
	hm.shader = preload("res://art/shaders/eye_halo.gdshader")
	hm.set_shader_parameter("glow_color", color)
	hm.set_shader_parameter("energy", energy)
	hm.set_shader_parameter("halo_size", halo_size)
	hm.set_shader_parameter("min_px", min_px)
	for side in ["L", "R"]:
		var e := get_node_or_null(HEAD_PATH + "/Eye" + side) as MeshInstance3D
		if e == null:
			continue
		if not _tell:
			e.material_override = m
		var h := e.get_node_or_null("Halo") as MeshInstance3D
		if h == null:
			h = MeshInstance3D.new()
			h.name = "Halo"
			var q := QuadMesh.new()
			q.size = Vector2.ONE
			h.mesh = q
			h.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			h.extra_cull_margin = 4.0
			e.add_child(h)
		h.material_override = hm


## Dash tell: swap the eye material (faint glow -> burning red). A material switch, not an animation.
func set_tell(on: bool) -> void:
	if on == _tell:
		return
	_tell = on
	for side in ["L", "R"]:
		var e := get_node_or_null(HEAD_PATH + "/Eye" + side) as MeshInstance3D
		if e:
			e.material_override = eye_tell_material if on else eye_material


func is_stooped() -> bool:
	return _stooped


## Top of the model (metres above the floor) in the current pose.
func top_height() -> float:
	var top := 0.0
	for m in find_children("*", "VisualInstance3D", true, false):
		if m is CSGShape3D and not (m as CSGShape3D).is_root_shape():
			continue
		var vi := m as VisualInstance3D
		var aabb := vi.global_transform * vi.get_aabb()
		top = maxf(top, aabb.end.y)
	return top - global_position.y


# ------------------------------------------------------------------ legacy body (v8, dark copy)
func _build_legacy(hips: Node3D) -> void:
	# small solid hip block at the bottom of the spine; the legs hang from it
	var hipbox := BoxMesh.new()
	hipbox.size = Vector3(0.32, 0.13, 0.13)
	_mi(hips, "HipBlock", hipbox, Vector3(0, -0.02, 0))
	_mi(hips, "HipChip", _ball(0.035), Vector3(0.15, -0.07, -0.06), Vector3.ZERO, raw_bone_material, Vector3(1, 0.6, 0.6))
	# --- legs: over-long thighs and shins, knobby stained knees, the left one hyperextended
	for side in [-1, 1]:
		var nm := "L" if side < 0 else "R"
		var leg := _pivot(hips, "Leg" + nm, Vector3(0.11 * side, -0.05, 0), Vector3(0, 0, -2.5 * side))
		_knob(leg, "HipKnob", 0.06, Vector3.ZERO)
		_mi(leg, "Thigh", _cap(0.04, 0.66), Vector3(0, -0.33, 0))
		var knee := _pivot(leg, "Knee", Vector3(0, -0.64, 0), Vector3.ZERO if upright_pose else Vector3(-12.0 if side < 0 else 4.0, 0, 0))
		_knob(knee, "KneeKnob", 0.068, Vector3(0, 0, -0.012), Vector3(1, 1.1, 1.15))
		if side < 0:
			_mi(knee, "Shin", _cyl(0.038, 0.026, 0.62), Vector3(0, -0.31, 0))
		else:
			# crooked break: the shin set badly - lower half offset and angled at a lumpy callus
			_mi(knee, "ShinUpper", _cyl(0.038, 0.032, 0.32), Vector3(0, -0.16, 0))
			var low := _pivot(knee, "ShinLower", Vector3(0.012, -0.31, 0.008), Vector3(5, 0, 7))
			_mi(low, "Shin", _cyl(0.032, 0.026, 0.32), Vector3(0, -0.15, 0))
			_callus(knee, "ShinCallus", 0.05, Vector3(0.004, -0.31, 0))
		# the ankle sits exactly at the end of the shin (for the crooked right shin: its lower piece)
		var ankle: Node3D
		if side < 0:
			ankle = _pivot(knee, "Ankle", Vector3(0, -0.62, 0))
		else:
			ankle = _pivot(knee.get_node("ShinLower") as Node3D, "Ankle", Vector3(0, -0.31, 0))
		_knob(ankle, "AnkleKnob", 0.03, Vector3.ZERO)
		# FOOT = a flat featureless stump pad centred directly under the shin, only a little wider
		# than the leg, nothing reaching forward or back; level on the floor (counter-rotated
		# against the leg's tilt), slightly irregular outline, flat underside
		ankle.basis = _rel(ankle).basis.orthonormalized().inverse() * ankle.basis
		var ay := _rel(ankle).origin.y
		_mi(ankle, "FootPad", _pad_mesh(0.034, 0.03, 11 if side < 0 else 23), Vector3(0, -ay, 0))
	_callus(get_node("Rig/Hips/LegR") as Node3D, "ThighCallus", 0.055, Vector3(0, -0.36, 0))
	_scar(get_node("Rig/Hips/LegL") as Node3D, "ThighScar", 0.05, Vector3(-0.025, -0.25, -0.03), Vector3(0, 0, 75))
	# --- spine: one solid column, crooked (leans one way, the chest back the other)
	var spine := _pivot(hips, "Spine", Vector3.ZERO, Vector3.ZERO if upright_pose else Vector3(0, 0, 4))
	_mi(spine, "SpineColumn", _cyl(SPINE_R, SPINE_R, 0.5), Vector3(0, 0.27, 0))
	_callus(spine, "SpineCallus", 0.055, Vector3(0, 0.5, 0))
	var chest := _pivot(spine, "Chest", Vector3(0, 0.5, 0), Vector3.ZERO if upright_pose else Vector3(-3, 0, -8))
	_mi(chest, "ChestColumn", _cyl(SPINE_R, SPINE_R, 0.46), Vector3(0, 0.21, 0))
	# sunken, hollow torso under the ribs: a narrow, slightly concave shell the ribs hug (they
	# sink rib_sink into it), pinching into a starved waist down to the hip block
	# shell surface passes through the rib tubes: only (1 - rib_sink) of each rib's half stands proud
	var tw := 0.27 * 0.5 + rib_thickness * (1.0 - 2.0 * rib_sink)
	var td := rib_depth + rib_thickness * (1.0 - 2.0 * rib_sink)
	# a full-height shell (not an egg) so every rib lies flush on it, tapering into the waist,
	# with rounded top/bottom caps
	# lathed shell whose outline follows the rib widths, so every rib lies flush on it; it narrows
	# into the starved waist below and rounds off under the collar
	var prof := [[-0.27, 0.0], [-0.245, 0.5], [-0.2, 0.8], [-0.14, 0.92], [-0.08, 0.97], [-0.02, 1.0], [0.1, 1.0], [0.16, 0.97], [0.22, 0.92], [0.27, 0.72], [0.3, 0.0]]
	_mi(chest, "SunkenTorso", _lathe(prof), Vector3(0, -0.01, -rib_depth), Vector3.ZERO, hollow_material, Vector3(tw, 1.0, td))
	_mi(spine, "Waist", _cyl(0.07, 0.055, 0.34), Vector3(0, 0.2, -0.045), Vector3(-6, 0, 0), hollow_material)
	# 4 ribs, same thickness, evenly spaced, wrapping the torso and attached to the spine at the back.
	# Rib0 (lowest) is snapped at the front-left: a jagged raw-bone break, the broken piece hanging.
	var widths := [0.25, 0.27, 0.27, 0.25]
	var ry := 0.0
	for i in range(4):
		var rx: float = widths[i] * 0.5
		var pos := Vector3(0, -0.18 + 0.04 + rib_spacing * i, -rib_depth)
		if i == 0:
			var a_break := deg_to_rad(208.0)  # front-left
			_mi(chest, "Rib0", _rib_mesh(rx, rib_depth, rib_thickness, deg_to_rad(-90.0 + RIB_GAP_DEG), a_break, true), pos)
			var p0 := _rib_point(rx, rib_depth, a_break)
			_splinters(chest, "Rib0Splinter", pos + p0, _rib_point(rx, rib_depth, a_break + 0.05) - p0, rib_thickness)
			# the broken-off piece hangs from a strip of gristle at the break, swung down ~55 deg
			var a_p0 := a_break + deg_to_rad(9.0)
			var a_p1 := deg_to_rad(270.0 - RIB_GAP_DEG)
			var hp := _rib_point(rx, rib_depth, a_p0)
			var hinge := _pivot(chest, "Rib0Broken", pos + hp)
			var radial := Vector3(cos(a_p0), 0, sin(a_p0)).normalized()
			hinge.basis = Basis(radial, deg_to_rad(-32.0)) * Basis(Vector3.UP, deg_to_rad(4.0))
			_mi(hinge, "Piece", _rib_mesh(rx, rib_depth, rib_thickness, a_p0, a_p1, true), -hp)
		else:
			_mi(chest, "Rib%d" % i, _rib_mesh(rx, rib_depth, rib_thickness, deg_to_rad(-90.0 + RIB_GAP_DEG), deg_to_rad(270.0 - RIB_GAP_DEG)), pos)
		ry = pos.y
	# a chipped / missing chunk on rib 2 (raw bone showing) and a pale mended scar on rib 3
	_mi(chest, "Rib2Chip", _ball(rib_thickness * 1.15), Vector3(0, -0.14 + rib_spacing * 2, -rib_depth) + _rib_point(0.135, rib_depth, deg_to_rad(-40.0)), Vector3.ZERO, raw_bone_material, Vector3(1, 0.7, 0.8))
	_scar(chest, "Rib3Scar", 0.03, Vector3(0, ry + 0.005, -rib_depth) + _rib_point(0.125, rib_depth, deg_to_rad(215.0)), Vector3(0, 30, 90))
	_mi(chest, "Shoulders", _cap(0.048, 0.64), Vector3(0, 0.4, 0.0), Vector3(0, 0, 90))
	# --- arms: over-long, knobby; the left elbow bends BACKWARDS, the right wrist is twisted round
	for side in [-1, 1]:
		var nm := "L" if side < 0 else "R"
		var arm := _pivot(chest, "Arm" + nm, Vector3(0.31 * side, 0.4, 0), Vector3(0, 0, -4 * side))
		_knob(arm, "ShoulderKnob", 0.08, Vector3.ZERO)
		var upper_len := 0.38 if single_spike_arms else 0.62
		_mi(arm, "UpperArm", _cap(0.068, upper_len + 0.02), Vector3(0, -upper_len * 0.5, 0))
		var elbow := _pivot(arm, "Elbow", Vector3(0, -upper_len, 0), Vector3(0, 0, 2 * side) if upright_pose else Vector3(-24.0 if side < 0 else 10.0, 0, 3 * side))
		_knob(elbow, "ElbowKnob", 0.08, Vector3(0, 0, 0.015), Vector3(1, 1.1, 1.2))
		if single_spike_arms:
			# the whole forearm: one long bony spike tapering from the elbow to a sharp point
			# (reach ~ as before: upper 0.38 + spike 1.44 vs upper 0.62 + forearm 0.8 + spikes 0.42)
			_mi(elbow, "ForearmSpike", _cyl(0.064, 0.0, 1.44), Vector3(0, -0.72, 0))
			continue
		_mi(elbow, "Forearm", _cyl(0.062, 0.04, 0.8), Vector3(0, -0.4, 0))
		var wrist := _pivot(elbow, "Wrist", Vector3(0, -0.8, 0), Vector3.ZERO if upright_pose else (Vector3(0, 115, -28) if side > 0 else Vector3(8, 0, 6)))
		_knob(wrist, "WristKnob", 0.052, Vector3.ZERO)
		# HANDS = spikes: the forearm ends in three long, tapered bony spikes (no palm, no fingers)
		var spikes := [[0.0, 0.0, 0.0, 0.42], [-0.024, 8.0, -13.0, 0.32], [0.024, -6.0, 14.0, 0.27]]
		for f in range(3):
			var sp: Array = spikes[f]
			var sl: float = sp[3]
			_mi(wrist, "Spike%d" % f, _cyl(0.034 if f == 0 else 0.026, 0.0, sl), Vector3(sp[0], -sl * 0.5 + 0.01, 0.0).rotated(Vector3.FORWARD, deg_to_rad(sp[2])), Vector3(sp[1], 0, sp[2]))
	_callus(get_node("Rig/Hips/Spine/Chest/ArmL") as Node3D, "UpperArmCallus", 0.08, Vector3(0, -0.22 if single_spike_arms else -0.38, 0))
	_scar(get_node("Rig/Hips/Spine/Chest/ArmR") as Node3D, "UpperArmScar", 0.06, Vector3(0.05, -0.16 if single_spike_arms else -0.22, -0.03), Vector3(10, 0, 70))
	_callus(get_node("Rig/Hips/Spine/Chest/ArmR/Elbow") as Node3D, "ForearmCallus", 0.055 if single_spike_arms else 0.06, Vector3(0, -0.4 if single_spike_arms else -0.47, 0))
	# --- neck + head: tilted crookedly; deep eye pits; horns
	var neck := _pivot(chest, "Neck", Vector3(0, 0.45, 0), Vector3.ZERO if upright_pose else Vector3(-6, 0, 7))
	_mi(neck, "NeckBone", _cyl(0.034, 0.04, 0.2), Vector3(0, 0.08, 0))
	var head := _pivot(neck, "Head", Vector3(0, 0.27, 0), Vector3.ZERO if upright_pose else Vector3(4, -6, 12))
	_build_skull(head)
	for side in [-1, 1]:
		var nm := "L" if side < 0 else "R"
		var horn := _pivot(head, "Horn" + nm, Vector3(0.075 * side, 0.1, 0.01), Vector3(0, 0, -10 * side))
		_mi(horn, "HornBone", _horn_mesh(side, 0.86 if side > 0 else 1.0), Vector3.ZERO)
	_scar(head, "SkullScar", 0.06, Vector3(-0.1, 0.07, -0.06), Vector3(0, 40, 50))


# ------------------------------------------------------------------ v9 body (active original)
## Shaped bone along -Y from the parent origin: knobby flared ends, a thinner shaft with a slight
## mid bulge and taper (no plain cylinder). r0 = top end radius, r1 = bottom end radius.
func _bone_mesh(length: float, r0: float, r1: float, shaft := 0.62, tip := false, sides := 14) -> ArrayMesh:
	var prof: Array = []
	var n := 14
	for i in range(n + 1):
		var t := float(i) / n  # 0 = bottom, 1 = top
		var y := -length + length * t
		var r := lerpf(r1, r0, t)
		if tip:
			r = r0 * pow(t, 0.85) * (1.0 + 0.08 * sin(t * PI * 3.0))  # spike: taper to a point
		else:
			var endf := pow(absf(t - 0.5) * 2.0, 3.0)  # 0 mid, 1 at the ends
			r *= lerpf(shaft, 1.0, endf) * (1.0 + 0.06 * sin(t * PI))
		prof.append([y, maxf(r, 0.0005)])
	prof[0][1] = 0.0 if tip else float(prof[0][1]) * 0.55
	prof.append([0.0 + length * 0.0 + 0.002, 0.0])
	var m := _lathe(prof, sides)
	m.surface_set_material(0, body_material)
	return m


func _bone(parent: Node3D, n: String, length: float, r0: float, r1: float, shaft := 0.62, tip := false, mat: Material = null) -> MeshInstance3D:
	var mi := _mi(parent, n, _bone_mesh(length, r0, r1, shaft, tip), Vector3.ZERO)
	if mat:
		mi.material_override = mat
	return mi


## Tube along a polyline with per-point radius (ribs, clavicles), capped ends.
func _tube(parent: Node3D, n: String, pts: Array, radii: Array, mat: Material, up := Vector3.UP, pos := Vector3.ZERO, jag_end := false) -> MeshInstance3D:
	var ups: Array = []
	for i in range(pts.size()):
		ups.append(up)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_surface_tube(st, pts, radii, 10, ups)
	var mesh := st.commit()
	mesh.surface_set_material(0, mat)
	var cs := SurfaceTool.new()
	cs.begin(Mesh.PRIMITIVE_TRIANGLES)
	var k := pts.size() - 1
	_surface_cap(cs, pts[0], ((pts[0] as Vector3) - (pts[1] as Vector3)).normalized(), float(radii[0]), 10)
	_surface_cap(cs, pts[k], ((pts[k] as Vector3) - (pts[k - 1] as Vector3)).normalized(), float(radii[k]), 10, 0.5 if jag_end else 0.0)
	cs.commit(mesh)
	mesh.surface_set_material(1, raw_bone_material if jag_end else mat)
	return _mi(parent, n, mesh, pos)


## Joint: two overlapping condyle lobes + a slimmer collar (reads as a bone end, not a ball).
func _joint(parent: Node3D, n: String, r: float, pos: Vector3, across := Vector3.RIGHT) -> void:
	_mi(parent, n + "A", _ball(r * 0.78), pos + across * r * 0.32, Vector3.ZERO, stain_material, Vector3(1.0, 0.9, 1.05))
	_mi(parent, n + "B", _ball(r * 0.74), pos - across * r * 0.32, Vector3.ZERO, stain_material, Vector3(1.0, 0.92, 1.0))


## One vertebra: a spool-shaped body + a small backward spinous ridge (+Z is the back).
func _vertebra(parent: Node3D, n: String, r: float, h: float, pos: Vector3, mat: Material) -> void:
	var prof := [[-h * 0.5, 0.0], [-h * 0.5, r * 0.92], [-h * 0.3, r], [0.0, r * 0.8], [h * 0.3, r], [h * 0.5, r * 0.92], [h * 0.5, 0.0]]
	var m := _lathe(prof, 12)
	m.surface_set_material(0, mat)
	_mi(parent, n, m, pos)
	_mi(parent, n + "Spine", _ball(r * 0.55), pos + Vector3(0, -h * 0.1, r * 1.05), Vector3(-25, 0, 0), mat, Vector3(0.45, 0.6, 1.0))


func _hunched() -> bool:
	return freshened and reshape


func _build_v9(hips: Node3D) -> void:
	var on := reshape
	var ls := leg_stretch if on else 1.0
	var ts := torso_stretch if on else 1.0
	var ns := neck_stretch if on else 1.0
	var us := upper_arm_stretch if on else 1.0
	var fs := forearm_stretch if on else 1.0
	var sl := slim if on else 1.0
	# --- pelvis: two flared iliac wings + a sacrum wedge, solid (no hoop)
	for side in [-1, 1]:
		var wing := _mi(hips, "Ilium" + ("L" if side < 0 else "R"), _ball(0.075), Vector3(0.085 * side * sl, 0.03, 0.01), Vector3(0, 0, -30 * side), body_material, Vector3(sl, 0.7, 0.34))
		wing.rotation_degrees.y = 18 * side
	_mi(hips, "Sacrum", _lathe([[-0.11, 0.0], [-0.1, 0.03], [0.0, 0.055], [0.06, 0.06], [0.07, 0.0]], 10), Vector3(0, -0.01, 0.025), Vector3(-12, 0, 0), null, Vector3(1.0, 1.0, 0.7))
	(hips.get_node("Sacrum") as MeshInstance3D).material_override = body_material
	_mi(hips, "PubicArch", _ball(0.05), Vector3(0, -0.07, -0.05), Vector3.ZERO, stain_material, Vector3(1.4, 0.55, 0.6))
	# --- legs: shaped femur / tibia, condyle knees, the right shin's healed crooked break kept
	for side in [-1, 1]:
		var nm := "L" if side < 0 else "R"
		var leg := _pivot(hips, "Leg" + nm, Vector3(0.11 * side * sl, -0.05, 0), Vector3(0, 0, -2.5 * side))
		_mi(leg, "HipKnob", _ball(0.05 * sl), Vector3.ZERO, Vector3.ZERO, stain_material, Vector3(1, 0.95, 1))
		_bone(leg, "Thigh", 0.64 * ls, 0.05 * sl, 0.055 * sl, 0.66)
		var knee := _pivot(leg, "Knee", Vector3(0, -0.64 * ls, 0), Vector3.ZERO if upright_pose else Vector3(-12.0 if side < 0 else 4.0, 0, 0))
		_joint(knee, "KneeKnob", 0.07 * lerpf(1.0, sl, 0.6), Vector3(0, 0, -0.008))
		_mi(knee, "Kneecap", _ball(0.03), Vector3(0, 0.005, -0.055), Vector3.ZERO, body_material, Vector3(1.0, 1.2, 0.55))
		var ankle: Node3D
		if side < 0:
			_bone(knee, "Shin", 0.62 * ls, 0.046 * sl, 0.032 * sl, 0.62)
			ankle = _pivot(knee, "Ankle", Vector3(0, -0.62 * ls, 0))
		else:
			# crooked healed break: lower half set slightly offset/angled, a smooth collar of callus
			var up := _bone(knee, "ShinUpper", 0.32 * ls, 0.046 * sl, 0.036 * sl, 0.75)
			var low := _pivot(knee, "ShinLower", Vector3(0.012, -0.31 * ls, 0.008), Vector3(5, 0, 7))
			_bone(low, "Shin", 0.32 * ls, 0.036 * sl, 0.032 * sl, 0.75)
			var collar := _lathe([[-0.03, 0.036], [-0.012, 0.047], [0.012, 0.047], [0.03, 0.036]], 14)
			collar.surface_set_material(0, stain_material)
			_mi(knee, "ShinCallus", collar, Vector3(0.006, -0.31 * ls, 0.004), Vector3(3, 0, 4), null, Vector3(sl, 1.0, sl))
			ankle = _pivot(low, "Ankle", Vector3(0, -0.31 * ls, 0))
		_mi(ankle, "AnkleKnob", _ball(0.034), Vector3.ZERO, Vector3.ZERO, stain_material, Vector3(1.1, 0.8, 1.0))
		# hoof-like flat pad centred under the shin, level, flat underside
		ankle.basis = _rel(ankle).basis.orthonormalized().inverse() * ankle.basis
		var ay := _rel(ankle).origin.y
		_mi(ankle, "FootPad", _pad_mesh(0.036, 0.032, 11 if side < 0 else 23), Vector3(0, -ay, 0))
	_fracture_ring(get_node("Rig/Hips/LegL") as Node3D, "ThighFracture", 0.04 * sl, Vector3(0, -0.27 * ls, 0), Vector3(0, 0, 9))
	# --- spine: lumbar vertebrae from the pelvis up to the rib cage
	var spine := _pivot(hips, "Spine", Vector3.ZERO, Vector3.ZERO if upright_pose else Vector3(0, 0, 4))
	for i in range(6):
		var r := lerpf(0.05, 0.042, i / 5.0)
		_vertebra(spine, "Lumbar%d" % i, r, 0.07, Vector3(0, 0.09 + i * 0.075 * ts, 0.0), stain_material if i % 2 == 0 else body_material)
		if on and i < 5:  # longer column: a small disc between the spread-out vertebrae
			_mi(spine, "Disc%d" % i, _cyl(r * 0.7, r * 0.7, 0.075 * ts - 0.066), Vector3(0, 0.09 + (i + 0.5) * 0.075 * ts, 0.0), Vector3.ZERO, stain_material)
	# starved waist: a thin dark hollow shell in front of the lumbar column
	_mi(spine, "Waist", _lathe([[-0.16, 0.0], [-0.14, 0.6], [-0.06, 0.82], [0.06, 0.78], [0.15, 0.92], [0.17, 0.0]], 18), Vector3(0, 0.3 * ts, -0.045), Vector3.ZERO, hollow_material, Vector3(0.085 * sl, ts, 0.06))
	var chest := _pivot(spine, "Chest", Vector3(0, 0.5 * ts, 0), Vector3.ZERO if upright_pose else Vector3(-3, 0, -8))
	# thoracic vertebrae (back of the cage)
	for i in range(8):
		_vertebra(chest, "Thoracic%d" % i, lerpf(0.04, 0.036, i / 7.0), 0.066, Vector3(0, -0.08 + i * 0.072, 0.0), body_material if i % 2 == 0 else stain_material)
	# --- sunken chest shell behind the ribs
	var tw := 0.27 * 0.5 + rib_thickness * (1.0 - 2.0 * rib_sink)
	var td := rib_depth + rib_thickness * (1.0 - 2.0 * rib_sink)
	var prof := [[-0.27, 0.0], [-0.245, 0.5], [-0.2, 0.8], [-0.14, 0.92], [-0.08, 0.97], [-0.02, 1.0], [0.1, 1.0], [0.16, 0.97], [0.22, 0.92], [0.27, 0.72], [0.3, 0.0]]
	_mi(chest, "SunkenTorso", _lathe(prof), Vector3(0, -0.01, -rib_depth), Vector3.ZERO, hollow_material, Vector3(tw, 1.0, td * 0.96))
	# --- sternum: a narrow flat breastbone down the front (manubrium wider at the top)
	var sz := -2.0 * rib_depth - 0.004
	_mi(chest, "Sternum", _lathe([[-0.2, 0.0], [-0.19, 0.012], [-0.05, 0.02], [0.12, 0.022], [0.17, 0.034], [0.22, 0.03], [0.235, 0.0]], 10), Vector3(0, 0.0, sz), Vector3(4, 0, 0), body_material, Vector3(1.0, 1.0, 0.35))
	# --- ribs: 4 pairs, each curving from its vertebra round the side and down to the sternum,
	# tapering from the spine to a stained costal-cartilage end. Lowest left rib snapped, its
	# broken piece hanging close to the body (clean jagged break, no splinters).
	var widths := [0.25, 0.27, 0.27, 0.25]
	for i in range(4):
		var rx: float = widths[i] * 0.5
		var y0 := -0.14 + rib_spacing * i
		for side in [-1, 1]:
			var nm := ("L" if side < 0 else "R")
			var bone_pts: Array = []
			var bone_r: Array = []
			var cart_pts: Array = []
			var cart_r: Array = []
			var steps := 16
			for k in range(steps + 1):
				var t := float(k) / steps  # 0 = spine (back), 1 = front
				var a := lerpf(PI * 0.5, PI * 0.5 + side * -1.0 * (PI - deg_to_rad(16.0)), t)
				var p := Vector3(cos(a) * rx * (1.0 - 0.1 * pow(t, 3.0)), y0 - 0.075 * t * t, sin(a) * rib_depth - rib_depth)
				var rr := rib_thickness * lerpf(1.25, 0.75, t)
				if t <= 0.8:
					bone_pts.append(p)
					bone_r.append(rr)
				if t >= 0.8:
					cart_pts.append(p)
					cart_r.append(rr * 0.85)
			# end the costal cartilage at the sternum edge
			cart_pts.append(Vector3(0.022 * side, y0 - 0.085, sz + 0.004))
			cart_r.append(rib_thickness * 0.55)
			if i == 0 and side < 0:
				var cut := 10
				_tube(chest, "Rib0" + nm, bone_pts.slice(0, cut + 1), bone_r.slice(0, cut + 1), body_material, Vector3.UP, Vector3.ZERO, true)
				var hp: Vector3 = bone_pts[cut]
				var hinge := _pivot(chest, "Rib0Broken", hp)
				var radial := Vector3(hp.x, 0, hp.z + rib_depth).normalized()
				hinge.basis = Basis(radial, deg_to_rad(-16.0))
				var piece_pts: Array = []
				for q in bone_pts.slice(cut + 1):
					piece_pts.append((q as Vector3) - hp)
				_tube(hinge, "Piece", piece_pts, bone_r.slice(cut + 1), body_material, Vector3.UP, Vector3.ZERO, false)
				# its cartilage hangs with it
				var cp: Array = []
				for q in cart_pts.slice(0, cart_pts.size() - 1):
					cp.append((q as Vector3) - hp)
				_tube(hinge, "PieceCartilage", cp, cart_r.slice(0, cart_r.size() - 1), stain_material)
			else:
				_tube(chest, "Rib%d%s" % [i, nm], bone_pts, bone_r, body_material)
				_tube(chest, "Cartilage%d%s" % [i, nm], cart_pts, cart_r, stain_material)
	# --- shoulder girdle: S-curved clavicles from the sternum top + flat shoulder blades on the back
	for side in [-1, 1]:
		var nm := "L" if side < 0 else "R"
		var cl: Array = []
		var clr: Array = []
		for k in range(9):
			var t := k / 8.0
			cl.append(Vector3(side * lerpf(0.03, 0.29, t), 0.215 + 0.03 * sin(t * PI) + 0.05 * t, sz + 0.01 + (rib_depth * 1.9) * t * t - 0.012 * sin(t * TAU)))
			clr.append(lerpf(0.017, 0.022, t) * (1.0 - 0.25 * sin(t * PI)))
		_tube(chest, "Clavicle" + nm, cl, clr, body_material)
		_mi(chest, "Scapula" + nm, _ball(0.085), Vector3(0.085 * side, 0.17, 0.07), Vector3(8, -10 * side, 8 * side), body_material, Vector3(0.6, 1.0, 0.12))
		_mi(chest, "ScapulaRidge" + nm, _cap(0.012, 0.16), Vector3(0.09 * side, 0.21, 0.082), Vector3(0, 0, 70 * side), stain_material)
	# --- arms: knobby shoulder, short humerus, elbow, then the whole forearm one long bony spike
	for side in [-1, 1]:
		var nm := "L" if side < 0 else "R"
		var ab := arm_bulk if on else 1.0
		var arm := _pivot(chest, "Arm" + nm, Vector3(0.31 * side, 0.4 - 0.12, 0.0), Vector3(0, 0, -4 * side))
		_mi(arm, "ShoulderKnob", _ball(0.07 * lerpf(1.0, sl, 0.5) * ab), Vector3(0, 0.0, 0.0), Vector3.ZERO, stain_material, Vector3(1.1, 0.95, 1.0))
		_bone(arm, "UpperArm", 0.38 * us, 0.06 * sl * ab, 0.058 * sl * ab, 0.68)
		var elbow := _pivot(arm, "Elbow", Vector3(0, -0.38 * us, 0), Vector3(0, 0, 2 * side) if upright_pose else Vector3(-24.0 if side < 0 else 10.0, 0, 3 * side))
		_joint(elbow, "ElbowKnob", 0.072 * lerpf(1.0, sl, 0.6) * ab, Vector3(0, 0, 0.01))
		_mi(elbow, "Olecranon", _ball(0.03 * ab), Vector3(0, 0.01, 0.055 * ab), Vector3.ZERO, stain_material, Vector3(0.9, 1.2, 0.8))
		# forearm spike: slight swell below the elbow, then a long taper with faint growth ridges
		var sp: Array = []
		var n := 22
		for k in range(n + 1):
			var t := float(k) / n  # 0 = tip, 1 = elbow
			var r := 0.062 * sl * ab * pow(t, 0.8) * (1.0 + 0.12 * exp(-pow((t - 0.85) * 8.0, 2.0))) * (1.0 + 0.05 * pow(absf(sin(t * 9.0 * PI)), 8.0))
			sp.append([(-1.44 + 1.44 * t) * fs, maxf(r, 0.0004)])
		sp.append([0.004, 0.0])
		var spike := _lathe(sp, 14)
		spike.surface_set_material(0, body_material)
		_mi(elbow, "ForearmSpike", spike, Vector3.ZERO)
	_fracture_ring(get_node("Rig/Hips/Spine/Chest/ArmR") as Node3D, "UpperArmFracture", 0.047 * sl * (arm_bulk if on else 1.0), Vector3(0, -0.17 * us, 0), Vector3(0, 0, -11))
	# --- neck: four cervical vertebrae of varied size, narrowing and tilting into the skull base
	var neck := _pivot(chest, "Neck", Vector3(0, 0.45, 0), Vector3.ZERO if upright_pose else Vector3(-6, 0, 7))
	var cr := [0.042, 0.036, 0.031, 0.034]
	for i in range(4):
		_vertebra(neck, "Cervical%d" % i, cr[i], 0.058, Vector3(0, -0.02 + i * 0.066 * ns, 0.006 * i), stain_material if i == 3 else body_material)
		if on and i < 3:  # stretched neck: a disc in each gap
			_mi(neck, "NeckDisc%d" % i, _cyl(cr[i] * 0.62, cr[i + 1] * 0.62, 0.066 * ns - 0.05), Vector3(0, -0.02 + (i + 0.5) * 0.066 * ns, 0.006 * (i + 0.5)), Vector3.ZERO, stain_material)
	_mi(neck, "NeckCore", _lathe([[-0.05, 0.0], [-0.04, 0.026], [0.06, 0.02], [0.17, 0.024], [0.2, 0.0]], 10), Vector3(0, 0.0, -0.004), Vector3.ZERO, hollow_material, Vector3(1.0, ns, 1.0))
	var head := _pivot(neck, "Head", Vector3(0, 0.27 * ns, 0), Vector3.ZERO if upright_pose else Vector3(4, -6, 12))
	_build_skull(head)
	_detail_skull(head)
	for side in [-1, 1]:
		var nm := "L" if side < 0 else "R"
		var horn := _pivot(head, "Horn" + nm, Vector3(0.075 * side, 0.1, 0.01), Vector3(0, 0, -10 * side))
		_mi(horn, "HornBone", _horn_mesh(side, 0.86 if side > 0 else 1.0), Vector3.ZERO)
		_mi(horn, "HornBase", _lathe([[-0.02, 0.0], [-0.015, horn_base_radius * 1.25], [0.012, horn_base_radius * 1.08], [0.02, 0.0]], 14), Vector3.ZERO, Vector3.ZERO, stain_material)


## Item 37: the rest hunch, baked into the pivots' rest rotations (animations add on top of them).
## Hips bend the lumbar column forward, the rib cage bends further (rounded upper back), the neck
## bends forward again so the skull hangs in front of and below the shoulder line; the head tilts
## back to look ahead; the shoulders come forward and the arms swing to hang toward the knees.
func _apply_hunch() -> void:
	var sp := get_node("Rig/Hips/Spine") as Node3D
	var ch := get_node("Rig/Hips/Spine/Chest") as Node3D
	var nk := get_node("Rig/Hips/Spine/Chest/Neck") as Node3D
	var hd := get_node(HEAD_PATH) as Node3D
	var a_sp := deg_to_rad(hunch_spine_deg)
	var a_ch := deg_to_rad(hunch_chest_deg)
	var a_nk := deg_to_rad(hunch_neck_deg)
	sp.rotation.x -= a_sp
	ch.rotation.x -= a_ch
	nk.rotation.x -= a_nk
	nk.position += Vector3(0, -0.07, -0.035)  # neck rooted lower and forward, out of the front of the hump
	hd.rotation.x += (a_sp + a_ch + a_nk) * head_level
	for nm in ["L", "R"]:
		var arm := get_node("Rig/Hips/Spine/Chest/Arm" + nm) as Node3D
		arm.position.z -= shoulder_forward
		arm.position.y += 0.05  # shoulders hunched up round the neck
		arm.position.x *= lerpf(1.0, slim, 0.5)
		arm.rotation.x += (a_sp + a_ch) * arm_hang
		var el := arm.get_node("Elbow") as Node3D
		el.rotation.x += 0.3  # forearm spike carried slightly forward (clear of the shins)
	for nm in ["L", "R"]:
		for part in ["Clavicle", "Scapula", "ScapulaRidge"]:
			var n := ch.get_node_or_null(part + nm) as Node3D
			if n:
				n.position.z -= shoulder_forward * 0.6
				n.position.x *= lerpf(1.0, slim, 0.5)


## Extra skull shaping: brow ridge over the pits, cheekbones, a nasal cavity, a narrower jaw
## with a row of worn teeth, and a ridge at the skull base.
func _detail_skull(head: Node3D) -> void:
	var csg := head.get_node("Skull") as CSGCombiner3D
	var jaw := csg.get_node("Jaw") as CSGBox3D
	jaw.size = Vector3(0.135, 0.075, 0.13)
	jaw.position = Vector3(0, -0.125, -0.045)
	var chin := CSGSphere3D.new()
	chin.name = "Chin"
	chin.radius = 0.07
	chin.radial_segments = 14
	chin.rings = 8
	chin.scale = Vector3(1.0, 0.55, 1.0)
	chin.position = Vector3(0, -0.15, -0.07)
	chin.material = body_material
	csg.add_child(chin)
	_own(chin)
	var brow := CSGSphere3D.new()
	brow.name = "Brow"
	brow.radius = 0.1
	brow.radial_segments = 16
	brow.rings = 8
	brow.scale = Vector3(1.25, 0.2, 0.42)
	brow.position = Vector3(0, 0.05, -0.105)
	brow.material = stain_material
	csg.add_child(brow)
	_own(brow)
	csg.move_child(brow, 1)  # before the pit subtractions so the pits cut through it
	csg.move_child(chin, 1)
	var nose := CSGCylinder3D.new()
	nose.name = "NasalCavity"
	nose.operation = CSGShape3D.OPERATION_SUBTRACTION
	nose.radius = 0.022
	nose.height = 0.12
	nose.sides = 3
	nose.position = Vector3(0, -0.06, -0.15)
	nose.rotation_degrees = Vector3(90, 0, 180)
	nose.material = eye_socket_material
	csg.add_child(nose)
	_own(nose)
	for side in [-1, 1]:
		_mi(head, "Cheek" + ("L" if side < 0 else "R"), _ball(0.035), Vector3(0.1 * side, -0.055, -0.1), Vector3(0, 0, 20 * side), body_material, Vector3(1.0, 0.55, 0.8))
	for k in range(6):
		var x := -0.05 + k * 0.02
		_mi(head, "Tooth%d" % k, _cap(0.008, 0.03 - 0.004 * (k % 2)), Vector3(x, -0.108, -0.117 + absf(x) * 0.35), Vector3.ZERO, stain_material)
	_mi(head, "Occipital", _ball(0.08), Vector3(0, -0.07, 0.07), Vector3(-20, 0, 0), stain_material, Vector3(1.0, 0.45, 0.6))


## Old healed fracture: a slightly swollen, stained, tilted ring flush around the shaft.
func _fracture_ring(parent: Node3D, n: String, r: float, pos: Vector3, rot_deg: Vector3) -> void:
	var m := _lathe([[-0.018, r * 0.9], [-0.006, r * 1.06], [0.006, r * 1.06], [0.018, r * 0.9]], 14)
	m.surface_set_material(0, stain_material)
	_mi(parent, n, m, pos, rot_deg)


# ------------------------------------------------------------------ procedural animation
## Monster animation (procedural, pivots of the v9 rig): idle breathing / head sweep, walk ->
## momentum run (stride, lean and arm swing grow with the momentum multiple), dash wind-up
## (coil down, arms swept back, trembling), dash (low forward lunge), wall stun (stagger wobble),
## catch (arms up and slam). Visual only: collision, speeds and timings are on Hunter.
var _animated := false
var _stoop_k := 0.0
var _eye_stooped := -1.0
var _anim_t := 0.0
var _gait := 0.0
var _catch_t := -1.0
var _apiv := {}  # key -> Node3D
var _acur := {}  # key -> Vector3 offset
var _hip_off := Vector3.ZERO
const _ANIM_PATHS := {
	"Spine": "Rig/Hips/Spine", "Chest": "Rig/Hips/Spine/Chest", "Neck": "Rig/Hips/Spine/Chest/Neck", "Head": HEAD_PATH,
	"ArmL": "Rig/Hips/Spine/Chest/ArmL", "ArmR": "Rig/Hips/Spine/Chest/ArmR",
	"ElbowL": "Rig/Hips/Spine/Chest/ArmL/Elbow", "ElbowR": "Rig/Hips/Spine/Chest/ArmR/Elbow",
	"LegL": "Rig/Hips/LegL", "LegR": "Rig/Hips/LegR", "KneeL": "Rig/Hips/LegL/Knee", "KneeR": "Rig/Hips/LegR/Knee",
}


func _anim_init() -> void:
	_apiv.clear()
	for k in _ANIM_PATHS:
		var n := get_node_or_null(_ANIM_PATHS[k]) as Node3D
		if n:
			_apiv[k] = n
			if not _rest.has(_ANIM_PATHS[k]):
				_rest[_ANIM_PATHS[k]] = n.rotation
			_acur[k] = Vector3.ZERO
	# stable stooped eye height: apply the static stoop pose once, measure, restore
	var was := _stooped
	_stooped = false
	set_stooped(true)
	_eye_stooped = _rel(get_node(HEAD_PATH + "/EyeL") as Node3D).origin.y / maxf(0.001, (get_node("Rig") as Node3D).scale.y)
	set_stooped(false)
	_stooped = was
	_animated = true


## s: {speed_ratio (current speed / base speed), windup (0..1, -1 = none), dashing, stunned (s left),
## caught (bool)}. delta = render frame time. Call every rendered frame.
func animate(s: Dictionary, delta: float) -> void:
	if not _animated:
		_anim_init()
		if _apiv.is_empty():
			return
	_anim_t += delta
	var r: float = s.get("speed_ratio", 0.0)
	var windup: float = s.get("windup", -1.0)
	var dashing: bool = s.get("dashing", false)
	var stun: float = s.get("stunned", 0.0)
	var t := _anim_t
	var hl := hunch_pose_scale if _hunched() else 1.0  # forward-lean offsets on the hunched rest pose
	_stoop_k = move_toward(_stoop_k, 1.0 if _stooped else 0.0, delta * 3.0)
	var stride := (1.0 + 0.9 * clampf(r, 0.0, 1.5)) * (3.0 if dashing else 1.0)
	_gait = fmod(_gait + r * delta * 2.2 / stride * TAU * (1.0 if not dashing else 2.6), TAU)
	var sn := sin(_gait)
	var cs := cos(_gait)
	var o := {}
	var hip := Vector3.ZERO
	var rate := 9.0
	if s.get("caught", false):
		if _catch_t < 0.0:
			_catch_t = 0.0
		_catch_t += delta
		var up := clampf(_catch_t / 0.3, 0.0, 1.0)
		var slam := clampf((_catch_t - 0.3) / 0.2, 0.0, 1.0)
		o = {"Spine": Vector3(-0.15 * up - 0.45 * slam, 0, 0), "Head": Vector3(0.2 * up - 0.3 * slam, 0, 0),
			"ArmL": Vector3(2.5 * up - 1.4 * slam, 0, -0.25), "ArmR": Vector3(2.5 * up - 1.4 * slam, 0, 0.25),
			"ElbowL": Vector3(0.6 * up - 0.4 * slam, 0, 0), "ElbowR": Vector3(0.6 * up - 0.4 * slam, 0, 0),
			"LegL": Vector3(0.5 * slam, 0, 0), "KneeL": Vector3(-0.6 * slam, 0, 0), "LegR": Vector3(-0.2 * slam, 0, 0)}
		hip.y = -0.12 * slam
		rate = 18.0
	else:
		_catch_t = -1.0
		var reach: float = s.get("reach", -1.0)
		var ak: int = int(s.get("attack_kind", 0))
		var ap: int = int(s.get("attack_phase", 0))
		var au: float = float(s.get("attack_u", -1.0))
		var duct: int = int(s.get("duct", 0))
		if duct != 0:
			var crawl := 0.7 if duct == 2 else 1.0
			o = {"Spine": Vector3(-0.35 * crawl * hl, 0, 0), "Chest": Vector3(-0.1 * hl, 0, 0), "Head": Vector3(0.25 * hl, 0, 0),
				"ArmL": Vector3(1.1 * crawl, 0, -0.2), "ArmR": Vector3(1.1 * crawl, 0, 0.2),
				"ElbowL": Vector3(0.4, 0, 0), "ElbowR": Vector3(0.4, 0, 0),
				"LegL": Vector3(0.4 + 0.2 * sn, 0, 0), "LegR": Vector3(0.4 - 0.2 * sn, 0, 0),
				"KneeL": Vector3(-0.7, 0, 0), "KneeR": Vector3(-0.7, 0, 0)}
			hip.y = -0.25
			rate = 10.0
		elif ak != 0 and ap != 0:
			var k := clampf(au if au >= 0.0 else 0.5, 0.0, 1.0)
			if ap == 1:
				if bool(s.get("sprint_heavy", false)):
					o = {"Spine": Vector3(-0.28 * hl, 0.12, 0), "Chest": Vector3(-0.08 * hl, 0, 0.1), "Head": Vector3(0.18 * hl, 0, 0),
						"ArmR": Vector3(-1.05 * k, 0, 0.55 * k), "ArmL": Vector3(0.35 * k + 0.2 * sn, 0, -0.15),
						"ElbowR": Vector3(0.55 * k, 0, 0), "ElbowL": Vector3(0.25, 0, 0),
						"LegL": Vector3(0.45 * sn, 0, 0), "LegR": Vector3(-0.45 * sn, 0, 0),
						"KneeL": Vector3(-0.5 * maxf(0.0, -cs), 0, 0), "KneeR": Vector3(-0.5 * maxf(0.0, cs), 0, 0)}
					hip.y = -0.08
					rate = 8.0
				elif ak == 2:
					o = {"Spine": Vector3(-0.2 * k * hl, 0, 0), "Chest": Vector3(-0.08 * k, 0, 0), "Head": Vector3(0.15 * k, 0, 0),
						"ArmL": Vector3(0.25 * k, 0, -0.2 * k), "ArmR": Vector3(0.25 * k, 0, 0.2 * k),
						"LegR": Vector3(-0.15 * k, 0, 0), "KneeR": Vector3(-0.2 * k, 0, 0),
						"LegL": Vector3(0.85 * k, 0, 0), "KneeL": Vector3(-0.35 * k, 0, 0)}
					hip.y = 0.04 * k
					rate = 8.0
				else:
					o = {"Spine": Vector3(-0.12 * k * hl, 0, 0.08 * k), "Chest": Vector3(0, 0, 0.12 * k),
						"ArmR": Vector3(-0.7 * k, 0, 0.6 * k), "ElbowR": Vector3(0.45 * k, 0, 0),
						"ArmL": Vector3(0.2 * k, 0, -0.15 * k), "Head": Vector3(0.08 * k, 0, 0)}
					hip.y = 0.0
					rate = 10.0
			elif ap == 2:
				if bool(s.get("sprint_heavy", false)):
					o = {"Spine": Vector3(-0.42 * hl, -0.08, 0), "Chest": Vector3(-0.12 * hl, 0, -0.08), "Head": Vector3(0.22 * hl, 0, 0),
						"ArmR": Vector3(1.15, 0, -0.2), "ArmL": Vector3(0.35, 0, -0.2),
						"ElbowR": Vector3(0.15, 0, 0), "LegL": Vector3(0.55, 0, 0), "LegR": Vector3(-0.15, 0, 0),
						"KneeL": Vector3(-0.4, 0, 0)}
					hip.y = -0.12
					rate = 14.0
				elif ak == 2:
					o = {"Spine": Vector3(0.08, 0, 0), "Head": Vector3(-0.1, 0, 0),
						"LegL": Vector3(1.05, 0, 0), "KneeL": Vector3(-0.15, 0, 0),
						"ArmL": Vector3(0.3, 0, -0.15), "ArmR": Vector3(0.3, 0, 0.15)}
					hip.y = -0.06
					rate = 16.0
				else:
					o = {"Spine": Vector3(-0.18 * hl, 0, -0.12), "Chest": Vector3(0, 0, -0.16),
						"ArmR": Vector3(1.05, 0, -0.35), "ElbowR": Vector3(0.1, 0, 0),
						"ArmL": Vector3(0.25, 0, -0.2), "Head": Vector3(0.1, 0, -0.08)}
					hip.y = -0.04
					rate = 16.0
			else:
				o = {"Spine": Vector3(-0.08 * hl, 0, 0), "ArmR": Vector3(0.2, 0, 0.08), "ArmL": Vector3(0.15, 0, -0.08),
					"LegL": Vector3(0.15, 0, 0), "LegR": Vector3(0.1, 0, 0)}
				hip.y = -0.03
				rate = 8.0
		elif reach >= 0.0:
			# vent grab: drop low, spine down, both arms shoot forward/down into the opening
			var k := clampf(reach * 2.5, 0.0, 1.0)
			var jab := clampf((reach - 0.35) / 0.4, 0.0, 1.0)
			o = {"Spine": Vector3(-0.85 * k * hl, 0, 0), "Chest": Vector3(-0.25 * k * hl, 0, 0), "Head": Vector3(0.7 * k * hl, 0, 0), "Neck": Vector3(0.2 * k, 0, 0),
				"ArmL": Vector3(0.9 * k + 0.5 * jab, 0, -0.15), "ArmR": Vector3(1.1 * k + 0.6 * jab, 0, 0.15),
				"ElbowL": Vector3(0.5 * k - 0.45 * jab, 0, 0), "ElbowR": Vector3(0.5 * k - 0.45 * jab, 0, 0),
				"LegL": Vector3(0.9 * k, 0, 0), "LegR": Vector3(0.7 * k, 0, 0), "KneeL": Vector3(-1.3 * k, 0, 0), "KneeR": Vector3(-1.2 * k, 0, 0)}
			hip.y = -0.55 * k
			rate = 16.0
		elif windup >= 0.0:
			var k := clampf(windup * 1.6, 0.0, 1.0)
			var tr := sin(t * 47.0) * 0.035 * k
			o = {"Spine": Vector3(-0.55 * k * hl + tr, 0, 0), "Chest": Vector3(-0.15 * k * hl, 0, tr), "Head": Vector3(0.55 * k * hl, 0, 0), "Neck": Vector3(0.15 * k, 0, 0),
				"ArmL": Vector3(-0.9 * k, 0, -0.45 * k), "ArmR": Vector3(-0.9 * k, 0, 0.45 * k), "ElbowL": Vector3(0.5 * k, 0, 0), "ElbowR": Vector3(0.5 * k, 0, 0),
				"LegL": Vector3(0.75 * k, 0, 0), "LegR": Vector3(0.35 * k, 0, 0), "KneeL": Vector3(-1.1 * k, 0, 0), "KneeR": Vector3(-0.8 * k, 0, 0)}
			hip.y = -0.24 * k
			rate = 6.0
		elif dashing:
			var a := 0.85
			o = {"Spine": Vector3(-0.8 * hl, 0, 0), "Chest": Vector3(-0.1 * hl, sn * 0.1, 0), "Head": Vector3(0.75 * hl, 0, 0), "Neck": Vector3(0.2, 0, 0),
				"ArmL": Vector3(1.2, 0, -0.22), "ArmR": Vector3(1.2, 0, 0.22), "ElbowL": Vector3(0.15, 0, 0), "ElbowR": Vector3(0.15, 0, 0),
				"LegL": Vector3(0.55 + a * sn, 0, 0), "LegR": Vector3(0.55 - a * sn, 0, 0),
				"KneeL": Vector3(-0.4 - 1.2 * maxf(0.0, -cs), 0, 0), "KneeR": Vector3(-0.4 - 1.2 * maxf(0.0, cs), 0, 0)}
			hip.y = -0.18 + absf(cs) * 0.06
			rate = 16.0
		elif stun > 0.0:
			var w := sin(t * 7.5) * minf(1.0, stun)
			o = {"Spine": Vector3(0.22 + 0.12 * w, 0, 0.18 * w), "Head": Vector3(-0.45, 0.3 * w, 0.35 * w), "Neck": Vector3(-0.2, 0, 0),
				"ArmL": Vector3(0.2 * w, 0, -0.5 - 0.2 * w), "ArmR": Vector3(-0.2 * w, 0, 0.5 + 0.2 * w), "ElbowL": Vector3(0.2, 0, 0), "ElbowR": Vector3(0.2, 0, 0),
				"LegL": Vector3(0.3, 0, -0.1), "KneeL": Vector3(-0.5, 0, 0), "LegR": Vector3(-0.15, 0, 0.12)}
			hip.y = -0.1 + 0.03 * w
		elif r > 0.05:
			# walk -> momentum run: start (0.5x) is a prowl, cap (1.5x) a bounding lope
			var m := clampf((r - 0.5) / 1.0, 0.0, 1.0)
			var spr := clampf((r - 1.5) / 0.33, 0.0, 1.0)  # item 33 sprint (12.8 m/s = 1.83x): longer, lower stride
			var leg := lerpf(0.32, 0.72, m) + 0.1 * spr
			o = {"LegL": Vector3(leg * sn, 0, 0), "LegR": Vector3(-leg * sn, 0, 0),
				"KneeL": Vector3(-(0.2 + lerpf(0.5, 1.25, m) * maxf(0.0, -cs)), 0, 0), "KneeR": Vector3(-(0.2 + lerpf(0.5, 1.25, m) * maxf(0.0, cs)), 0, 0),
				"Spine": Vector3(-(lerpf(0.08, 0.42, m) + 0.1 * spr) * hl, sn * 0.1, 0), "Chest": Vector3(0, -sn * 0.12, sn * 0.04), "Head": Vector3((lerpf(0.06, 0.38, m) + 0.1 * spr) * hl, -sn * 0.06, 0),
				"ArmL": Vector3(-leg * 0.9 * sn + 0.3 * m, 0, -0.08), "ArmR": Vector3(leg * 0.9 * sn + 0.3 * m, 0, 0.08),
				"ElbowL": Vector3(lerpf(0.15, 0.7, m), 0, 0), "ElbowR": Vector3(lerpf(0.15, 0.7, m), 0, 0)}
			hip.y = -lerpf(0.02, 0.12, m) + absf(cs) * lerpf(0.04, 0.1, m)
		else:
			var b := sin(t * 1.1)
			o = {"Chest": Vector3(0.05 * b, 0, 0), "Spine": Vector3(-0.08, 0, 0.02 * sin(t * 0.5)), "Neck": Vector3(0.04 * b, 0, 0),
				"Head": Vector3(0.05 + 0.06 * sin(t * 0.7), 0.45 * sin(t * 0.37), 0.05 * sin(t * 0.29)),
				"ArmL": Vector3(0.06 * sin(t * 0.9), 0, -0.05 - 0.04 * b), "ArmR": Vector3(-0.06 * sin(t * 0.83), 0, 0.05 + 0.04 * b),
				"ElbowL": Vector3(0.12, 0, 0), "ElbowR": Vector3(0.12, 0, 0)}
			hip.y = 0.012 * b
	var k2 := clampf(delta * rate, 0.0, 1.0)
	var lean := deg_to_rad(stoop_lean_deg) * _stoop_k * hl
	var stoop := {"Spine": Vector3(-lean, 0, 0), "Head": Vector3(lean * 0.7, 0, 0), "LegL": Vector3(stoop_knee_bend * 0.5 * _stoop_k, 0, 0),
		"LegR": Vector3(stoop_knee_bend * 0.5 * _stoop_k, 0, 0), "KneeL": Vector3(-stoop_knee_bend * _stoop_k, 0, 0), "KneeR": Vector3(-stoop_knee_bend * _stoop_k, 0, 0),
		"ArmL": Vector3(lean * 0.8, 0, 0), "ArmR": Vector3(lean * 0.8, 0, 0)}
	for k in _apiv:
		var cur: Vector3 = _acur.get(k, Vector3.ZERO)
		cur = cur.lerp(o.get(k, Vector3.ZERO), k2)
		_acur[k] = cur
		var rest: Vector3 = _rest[_ANIM_PATHS[k]]
		(_apiv[k] as Node3D).rotation = rest + cur + stoop.get(k, Vector3.ZERO)
	_hip_off = _hip_off.lerp(hip, k2)
	var hips := get_node_or_null("Rig/Hips") as Node3D
	if hips:
		hips.position = Vector3(0, hip_y - stoop_hip_drop * _stoop_k, 0) + _hip_off
