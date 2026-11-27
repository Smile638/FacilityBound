class_name SurvivorRig
extends Node3D
## Survivor body (v2): a jointed humanoid built from parts (hi-vis ground-crew jacket, work trousers,
## boots, gloves, cap, backpack, hand torch) under pivots that the procedural animator below drives.
## Pure visuals: the collision capsule, eye height, flashlight and timings live on Survivor and are
## untouched. Total height 1.78 m (collision 1.8 m standing / 0.8 m crouched).
## Pivots: Hips > Spine > Chest > {Neck > Head, ArmL/ArmR > Elbow > Hand}, Hips > LegL/LegR > Knee > Ankle.
## Rotation convention (model faces -Z): +X swings hanging limbs forward, -X pitches the spine/head forward.

const HIP_Y := 0.95
## Smoothing rate of pose changes (1/s).
@export var blend_rate := 10.0
## Stride length (m) per full gait cycle at walking / running speed.
@export var walk_stride := 1.5
@export var run_stride := 2.3
@export var crouch_stride := 0.9

var jacket_mat: StandardMaterial3D
var _p := {}          # name -> Node3D pivot
var _cur := {}        # name -> current Vector3 rotation
var _hip := Vector3(0, HIP_Y, 0)
var _phase := 0.0
var _t := 0.0
var _caught_t := -1.0
var _won_t := -1.0


func _init() -> void:
	name = "SurvivorRig"


func _ready() -> void:
	if _p.is_empty():
		build()


# ------------------------------------------------------------------ build
func _mat(tex: String, col: Color, rough := 0.85) -> StandardMaterial3D:
	var m: StandardMaterial3D
	if tex != "":
		m = (MeshKit.mat(tex) as StandardMaterial3D).duplicate() as StandardMaterial3D
	else:
		m = StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	return m


func _piv(parent: Node3D, n: String, pos: Vector3) -> Node3D:
	var p := Node3D.new()
	p.name = n
	p.position = pos
	parent.add_child(p)
	return p


func _cap(parent: Node3D, r: float, h: float, pos: Vector3, mat: Material, rot := Vector3.ZERO, scl := Vector3.ONE) -> MeshInstance3D:
	var c := CapsuleMesh.new()
	c.radius = r
	c.height = maxf(h, r * 2.0)
	c.radial_segments = 16
	c.rings = 6
	return _mi(parent, c, pos, mat, rot, scl)


func _box(parent: Node3D, s: Vector3, pos: Vector3, mat: Material, rot := Vector3.ZERO) -> MeshInstance3D:
	var b := BoxMesh.new()
	b.size = s
	return _mi(parent, b, pos, mat, rot)


func _ball(parent: Node3D, r: float, pos: Vector3, mat: Material, scl := Vector3.ONE) -> MeshInstance3D:
	var s := SphereMesh.new()
	s.radius = r
	s.height = r * 2.0
	s.radial_segments = 18
	s.rings = 10
	return _mi(parent, s, pos, mat, Vector3.ZERO, scl)


func _cyl(parent: Node3D, rt: float, rb: float, h: float, pos: Vector3, mat: Material, rot := Vector3.ZERO) -> MeshInstance3D:
	var c := CylinderMesh.new()
	c.top_radius = rt
	c.bottom_radius = rb
	c.height = h
	c.radial_segments = 14
	c.rings = 1
	return _mi(parent, c, pos, mat, rot)


func _mi(parent: Node3D, mesh: Mesh, pos: Vector3, mat: Material, rot := Vector3.ZERO, scl := Vector3.ONE) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.mesh = mesh
	m.position = pos
	m.rotation_degrees = rot
	m.scale = scl
	m.material_override = mat
	parent.add_child(m)
	return m


func build() -> void:
	for c in get_children():
		c.free()
	_p.clear()
	jacket_mat = _mat("", Color(0.95, 0.75, 0.25), 0.8)
	var trousers := _mat("map_fabric", Color(0.16, 0.18, 0.22))
	var dark := _mat("map_fabric", Color(0.07, 0.07, 0.08))
	var skin := _mat("", Color(0.78, 0.6, 0.47), 0.6)
	var hair := _mat("", Color(0.12, 0.08, 0.06), 0.9)
	var glove := _mat("", Color(0.1, 0.1, 0.1), 0.7)
	var boot := _mat("", Color(0.2, 0.14, 0.09), 0.75)
	var sole := _mat("", Color(0.05, 0.05, 0.05), 0.9)
	var reflect := _mat("", Color(0.82, 0.84, 0.86), 0.25)
	reflect.metallic = 0.6
	var strap := _mat("", Color(0.1, 0.11, 0.12), 0.8)
	var pack := _mat("map_fabric", Color(0.22, 0.27, 0.2))
	var metal := _mat("", Color(0.3, 0.31, 0.33), 0.35)
	metal.metallic = 0.8
	var lens := _mat("", Color(1.0, 0.95, 0.8), 0.2)
	lens.emission_enabled = true
	lens.emission = Color(1.0, 0.92, 0.7)
	lens.emission_energy_multiplier = 1.5
	var eye := _mat("", Color(0.05, 0.05, 0.06), 0.3)

	var hips := _piv(self, "Hips", _hip)
	_cap(hips, 0.15, 0.36, Vector3(0, 0.0, 0), trousers, Vector3(0, 0, 90), Vector3(1, 1, 0.82))  # pelvis
	_box(hips, Vector3(0.33, 0.05, 0.22), Vector3(0, 0.08, 0), strap)  # belt
	_box(hips, Vector3(0.06, 0.045, 0.02), Vector3(0, 0.08, -0.112), metal)  # buckle
	_box(hips, Vector3(0.1, 0.12, 0.06), Vector3(0.17, 0.0, 0.02), dark, Vector3(0, 0, 4))  # radio pouch
	# legs
	for sd in [-1.0, 1.0]:
		var nm := "L" if sd < 0.0 else "R"
		var leg := _piv(hips, "Leg" + nm, Vector3(0.1 * sd, -0.04, 0))
		_cap(leg, 0.085, 0.46, Vector3(0, -0.21, 0), trousers)
		_box(leg, Vector3(0.05, 0.13, 0.11), Vector3(0.085 * sd, -0.24, 0.0), trousers)  # cargo pocket
		var knee := _piv(leg, "Knee", Vector3(0, -0.43, 0))
		_cap(knee, 0.07, 0.44, Vector3(0, -0.2, 0), trousers)
		_box(knee, Vector3(0.12, 0.1, 0.03), Vector3(0, -0.02, -0.065), dark)  # knee pad
		var ankle := _piv(knee, "Ankle", Vector3(0, -0.42, 0))
		_box(ankle, Vector3(0.12, 0.11, 0.26), Vector3(0, -0.035, -0.05), boot)
		_box(ankle, Vector3(0.13, 0.03, 0.28), Vector3(0, -0.095, -0.05), sole)
		_cyl(ankle, 0.065, 0.068, 0.1, Vector3(0, 0.03, 0), boot)  # boot collar
		_p["Leg" + nm] = leg
		_p["Knee" + nm] = knee
		_p["Ankle" + nm] = ankle
	# torso
	var spine := _piv(hips, "Spine", Vector3(0, 0.08, 0))
	_cap(spine, 0.15, 0.32, Vector3(0, 0.12, 0), jacket_mat, Vector3.ZERO, Vector3(1.05, 1, 0.8))  # abdomen
	var chest := _piv(spine, "Chest", Vector3(0, 0.2, 0))
	_cap(chest, 0.18, 0.4, Vector3(0, 0.1, 0), jacket_mat, Vector3.ZERO, Vector3(1.1, 1, 0.75))  # chest
	for yy in [-0.12, 0.06]:  # reflective bands
		_cyl(chest, 0.205, 0.2, 0.035, Vector3(0, yy, 0), reflect).scale = Vector3(1.0, 1, 0.74)
	_box(chest, Vector3(0.012, 0.42, 0.01), Vector3(0, 0.05, -0.137), metal)  # zip
	_box(chest, Vector3(0.09, 0.11, 0.025), Vector3(-0.1, 0.12, -0.13), dark)  # chest pocket
	_box(chest, Vector3(0.05, 0.07, 0.03), Vector3(0.1, 0.17, -0.135), _mat("", Color(0.85, 0.85, 0.2), 0.4))  # ID badge
	_cyl(chest, 0.085, 0.11, 0.09, Vector3(0, 0.3, 0.0), jacket_mat)  # collar
	# backpack + straps
	_box(chest, Vector3(0.3, 0.36, 0.11), Vector3(0, 0.06, 0.18), pack)
	_box(chest, Vector3(0.26, 0.12, 0.05), Vector3(0, -0.06, 0.25), pack)  # front pouch
	_cyl(chest, 0.05, 0.05, 0.3, Vector3(0, 0.27, 0.17), dark, Vector3(0, 0, 90))  # bedroll
	for sd in [-1.0, 1.0]:
		_box(chest, Vector3(0.045, 0.42, 0.02), Vector3(0.1 * sd, 0.07, -0.135), strap)
	var neck := _piv(chest, "Neck", Vector3(0, 0.3, 0))
	_cyl(neck, 0.05, 0.06, 0.1, Vector3(0, 0.04, 0), skin)
	var head := _piv(neck, "Head", Vector3(0, 0.1, 0))
	_ball(head, 0.105, Vector3(0, 0.085, 0), skin, Vector3(0.95, 1.12, 1.02))
	_ball(head, 0.108, Vector3(0, 0.115, 0.012), hair, Vector3(0.97, 0.85, 1.02))  # hair
	_ball(head, 0.112, Vector3(0, 0.135, 0.0), dark, Vector3(1.0, 0.6, 1.02))  # cap crown
	_box(head, Vector3(0.17, 0.015, 0.1), Vector3(0, 0.125, -0.13), dark, Vector3(-8, 0, 0))  # cap visor
	_box(head, Vector3(0.03, 0.04, 0.04), Vector3(0, 0.07, -0.108), skin)  # nose
	for sd in [-1.0, 1.0]:
		_ball(head, 0.009, Vector3(0.036 * sd, 0.095, -0.1), eye)
		_box(head, Vector3(0.035, 0.008, 0.01), Vector3(0.037 * sd, 0.112, -0.102), hair, Vector3(0, 0, -8 * sd))  # brow
		_ball(head, 0.022, Vector3(0.1 * sd, 0.085, 0.0), skin, Vector3(0.5, 1, 0.8))  # ear
	# arms
	for sd in [-1.0, 1.0]:
		var nm := "L" if sd < 0.0 else "R"
		var arm := _piv(chest, "Arm" + nm, Vector3(0.22 * sd, 0.24, 0))
		_ball(arm, 0.075, Vector3(0, -0.01, 0), jacket_mat)  # shoulder
		_cap(arm, 0.06, 0.32, Vector3(0, -0.14, 0), jacket_mat)
		_cyl(arm, 0.063, 0.063, 0.03, Vector3(0, -0.2, 0), reflect)  # sleeve band
		var elbow := _piv(arm, "Elbow", Vector3(0, -0.29, 0))
		_cap(elbow, 0.052, 0.28, Vector3(0, -0.12, 0), jacket_mat)
		_cyl(elbow, 0.05, 0.05, 0.04, Vector3(0, -0.24, 0), dark)  # cuff
		var hand := _piv(elbow, "Hand", Vector3(0, -0.27, 0))
		_box(hand, Vector3(0.07, 0.09, 0.035), Vector3(0, -0.045, 0), glove)
		_box(hand, Vector3(0.022, 0.05, 0.03), Vector3(-0.035 * sd, -0.03, -0.02), glove, Vector3(0, 0, 20 * sd))  # thumb
		if sd > 0.0:  # torch in the right hand, lens forward
			# held in the fist along the forearm, so it points where the forearm points
			_cyl(hand, 0.022, 0.022, 0.2, Vector3(0, -0.09, -0.005), metal)
			_cyl(hand, 0.024, 0.032, 0.05, Vector3(0, -0.21, -0.005), metal)
			_cyl(hand, 0.03, 0.03, 0.006, Vector3(0, -0.237, -0.005), lens)
		_p["Arm" + nm] = arm
		_p["Elbow" + nm] = elbow
		_p["Hand" + nm] = hand
	_p["Hips"] = hips
	_p["Spine"] = spine
	_p["Chest"] = chest
	_p["Neck"] = neck
	_p["Head"] = head
	for k in _p:
		_cur[k] = Vector3.ZERO


## Render layer for every part (the survivor's own body is hidden from its first-person camera).
func set_layers(layer: int) -> void:
	for m in find_children("*", "GeometryInstance3D", true, false):
		(m as VisualInstance3D).layers = layer


# ------------------------------------------------------------------ animation
## Drives the pose. s: {speed, run_mult, running, crouching, crawling, interacting, caught, won,
## flashlight_aim (bool)}. delta = render frame time.
func animate(s: Dictionary, delta: float) -> void:
	if _p.is_empty():
		return
	_t += delta
	var spd: float = s.get("speed", 0.0)
	var crouch: bool = s.get("crouching", false)
	var crawl: bool = s.get("crawling", false)
	var run: bool = s.get("running", false)
	var stride := crouch_stride * (0.7 if crawl else 1.0) if crouch else (run_stride if run else walk_stride) * (0.85 + 0.15 * float(s.get("run_mult", 1.0)))
	_phase = fmod(_phase + spd * delta / maxf(0.1, stride) * TAU, TAU)
	var moving := spd > 0.3
	var amp := clampf(spd / (6.0 if not crouch else 2.5), 0.0, 1.0) if moving else 0.0
	var tgt := {}
	var hip := Vector3(0, HIP_Y, 0)
	var sn := sin(_phase)
	var cs := cos(_phase)
	var breathe := sin(_t * 1.6) * 0.025
	if s.get("caught", false):
		if _caught_t < 0.0:
			_caught_t = 0.0
		_caught_t += delta
		var k := clampf(_caught_t / 0.7, 0.0, 1.0)
		hip = Vector3(0, lerpf(HIP_Y, 0.4, k), lerpf(0.0, 0.15, k))
		tgt = {"LegL": Vector3(1.4 * k, 0, 0.1 * k), "LegR": Vector3(1.3 * k, 0, -0.1 * k), "KneeL": Vector3(-2.2 * k, 0, 0), "KneeR": Vector3(-2.1 * k, 0, 0),
			"AnkleL": Vector3(0.6 * k, 0, 0), "AnkleR": Vector3(0.6 * k, 0, 0),
			"Spine": Vector3(0.35 * k, 0, 0), "Chest": Vector3(0.15 * k, 0, 0), "Head": Vector3(0.3 * k, 0, 0),
			"ArmL": Vector3(2.4 * k, 0, -0.35 * k), "ArmR": Vector3(2.3 * k, 0, 0.35 * k), "ElbowL": Vector3(1.4 * k, 0, 0), "ElbowR": Vector3(1.5 * k, 0, 0)}
	elif s.get("won", false):
		if _won_t < 0.0:
			_won_t = 0.0
		_won_t += delta
		var w := sin(_won_t * 9.0) * 0.25
		tgt = {"ArmL": Vector3(0.3, 0, -2.6 + w), "ArmR": Vector3(0.3, 0, 2.6 - w), "ElbowL": Vector3(0.4, 0, 0), "ElbowR": Vector3(0.4, 0, 0), "Head": Vector3(0.25, 0, 0)}
		hip.y = HIP_Y + absf(sin(_won_t * 6.0)) * 0.06
	elif crawl:
		# under a low cover: hands and knees, alternating limbs, body ~0.6 m tall
		hip = Vector3(0, 0.42, 0.05)
		var c := sn * amp
		tgt = {"Spine": Vector3(-1.5, 0, 0), "Chest": Vector3(-0.05, 0, 0), "Head": Vector3(1.15, 0, 0), "Neck": Vector3(0.3, 0, 0),
			"LegL": Vector3(0.08 + 0.35 * c, 0, 0), "LegR": Vector3(0.08 - 0.35 * c, 0, 0), "KneeL": Vector3(-1.62 + 0.2 * c, 0, 0), "KneeR": Vector3(-1.62 - 0.2 * c, 0, 0),
			"AnkleL": Vector3(0.55, 0, 0), "AnkleR": Vector3(0.55, 0, 0),
			"ArmL": Vector3(1.2 - 0.35 * c, 0, -0.05), "ArmR": Vector3(1.2 + 0.35 * c, 0, 0.05), "ElbowL": Vector3(0.45 + 0.25 * maxf(0.0, c), 0, 0), "ElbowR": Vector3(0.45 + 0.25 * maxf(0.0, -c), 0, 0)}
		hip.y += absf(cs) * 0.025 * amp
	elif crouch:
		# low crouch (fits the 0.8 m crouch capsule); crouch-walk = short careful steps
		hip = Vector3(0, 0.38 - absf(cs) * 0.03 * amp, 0.04)
		tgt = {"Spine": Vector3(-1.0, 0, 0), "Chest": Vector3(-0.25, 0, 0), "Neck": Vector3(0.45, 0, 0), "Head": Vector3(0.7, 0, 0),
			"LegL": Vector3(1.35 + 0.4 * sn * amp, 0, 0.08), "LegR": Vector3(1.35 - 0.4 * sn * amp, 0, -0.08),
			"KneeL": Vector3(-2.2 + 0.3 * maxf(0.0, -sn) * amp, 0, 0), "KneeR": Vector3(-2.2 + 0.3 * maxf(0.0, sn) * amp, 0, 0),
			"AnkleL": Vector3(0.85, 0, 0), "AnkleR": Vector3(0.85, 0, 0),
			"ArmL": Vector3(0.9 - 0.25 * sn * amp, 0, -0.15), "ArmR": Vector3(1.1, 0, 0.1), "ElbowL": Vector3(0.6, 0, 0), "ElbowR": Vector3(0.9, 0, 0)}
	elif s.get("interacting", false):
		# hacking / prying / picking up: arms forward at chest height, quick alternating taps
		var tap := sin(_t * 13.0)
		hip.y = HIP_Y - 0.03
		tgt = {"Spine": Vector3(-0.18, 0, 0), "Head": Vector3(-0.3, 0, 0), "Chest": Vector3(breathe, 0, 0),
			"ArmL": Vector3(1.05 + 0.12 * tap, 0, -0.25), "ArmR": Vector3(1.05 - 0.12 * tap, 0, 0.25),
			"ElbowL": Vector3(0.75 + 0.15 * tap, -0.3, 0), "ElbowR": Vector3(0.75 - 0.15 * tap, 0.3, 0),
			"HandL": Vector3(0.3, 0, 0), "HandR": Vector3(0.3, 0, 0), "LegL": Vector3(0.05, 0, 0), "LegR": Vector3(-0.05, 0, 0)}
	elif moving:
		# walk -> run: stride / arm swing / lean grow with speed (and the speed meter)
		var r := clampf(spd / 8.0, 0.0, 1.0) if run else 0.0
		var leg_a := lerpf(0.42, 0.75, r) * amp
		var lean := -lerpf(0.05, 0.28, r) * amp
		hip.y = HIP_Y - lerpf(0.02, 0.06, r) + absf(cs) * lerpf(0.035, 0.07, r) * amp
		tgt = {"LegL": Vector3(leg_a * sn, 0, 0), "LegR": Vector3(-leg_a * sn, 0, 0),
			"KneeL": Vector3(-(0.15 + lerpf(0.55, 1.35, r) * maxf(0.0, -cs)) * amp, 0, 0), "KneeR": Vector3(-(0.15 + lerpf(0.55, 1.35, r) * maxf(0.0, cs)) * amp, 0, 0),
			"AnkleL": Vector3(0.2 * maxf(0.0, -sn) * amp, 0, 0), "AnkleR": Vector3(0.2 * maxf(0.0, sn) * amp, 0, 0),
			"Spine": Vector3(lean, sn * 0.08 * amp, 0), "Chest": Vector3(0, -sn * 0.12 * amp, 0), "Head": Vector3(-lean * 0.8, 0, 0),
			"ArmL": Vector3(-leg_a * sn * 0.9, 0, -0.08), "ArmR": Vector3(0.55 + lerpf(0.0, 0.25, r) + leg_a * sn * 0.35, 0, 0.08),
			"ElbowL": Vector3(lerpf(0.25, 1.3, r), 0, 0), "ElbowR": Vector3(lerpf(0.65, 1.2, r), 0, 0)}
	else:
		# idle: breathing, weight shift, torch held forward, slow look-around
		var sway := sin(_t * 0.7)
		hip = Vector3(sway * 0.015, HIP_Y - 0.01, 0)
		tgt = {"Chest": Vector3(breathe, 0, 0), "Spine": Vector3(-0.03, 0, sway * 0.02), "Head": Vector3(0.05 + sin(_t * 0.43) * 0.05, sin(_t * 0.31) * 0.35, 0),
			"ArmL": Vector3(0.05 + breathe, 0, -0.1), "ArmR": Vector3(0.6, 0, 0.1), "ElbowL": Vector3(0.2, 0, 0), "ElbowR": Vector3(0.75, 0, 0),
			"LegL": Vector3(0.02, 0, -0.04), "LegR": Vector3(-0.02, 0, 0.04)}
	if not s.get("caught", false):
		_caught_t = -1.0
	if not s.get("won", false):
		_won_t = -1.0
	var k2 := clampf(delta * blend_rate, 0.0, 1.0)
	for n in _p:
		var want: Vector3 = tgt.get(n, Vector3.ZERO)
		var cur: Vector3 = _cur.get(n, Vector3.ZERO)
		cur = cur.lerp(want, k2)
		_cur[n] = cur
		if n != "Hips":
			(_p[n] as Node3D).rotation = cur
	_hip = _hip.lerp(hip, k2)
	(_p["Hips"] as Node3D).position = _hip


## Highest point of the posed body above the model origin (tests: must fit under covers when crawling).
func pose_top() -> float:
	var top := 0.0
	for m in find_children("*", "MeshInstance3D", true, false):
		var vi := m as MeshInstance3D
		top = maxf(top, (vi.global_transform * vi.get_aabb()).end.y)
	return top - global_position.y
