extends Node3D
## First-person attack view for the LOCAL monster player only. Parented to the local camera by
## CameraRig (no other camera ever renders these meshes). The arm pivots are anchored each frame
## at the real MonsterModel shoulders (Rig/.../ArmL and ArmR) and built at that model's true
## scale (Rig scale = hunter height / ref_height), so they match the current tall body.
## Driven by the hunter's own attack state (attack_kind / attack_phase / phase progress):
##   rest / walk / dash / stun / catch / stoop
##             : these arms stay hidden when the body is drawn (First-person legs on, the
##               default) so the real model arms — and their gait / poses — are not doubled
##   wind-up   : the arm(s) cock back and up (heavy / sprint-heavy: both arms, raised higher)
##   strike    : light = right spike swipes right-to-left across the view; heavy = both spikes
##               slam down through the centre; plus a camera punch (offset kick that decays in
##               ~0.2 s). The real arms are culled on this camera so only these spikes show.
##   recover   : eases back to rest
## When First-person legs is off the body is hidden and these arms stay visible the whole time
## (previous overlay behaviour, now shoulder-anchored and at the tall-body scale).
## Hidden while the monster is in / climbing a duct (the duct camera sits just under the ceiling).

const BONE_MAT := preload("res://art/materials/monster_raw_bone.tres")

var hunter: Hunter = null
var camera: Camera3D = null
var _arm_r: Node3D
var _arm_l: Node3D
var _last_phase := 0
var _punch := 0.0
var _punch_dir := Vector2.ZERO

## Poses: [position (camera space), rotation degrees (pitch, yaw, roll)] of the shoulder pivot; the
## spike runs along the pivot's -Z. Mirrored (x, yaw, roll) for the left arm.
## Positions here are the legacy camera-glued offsets; they are re-anchored to the real shoulders
## each frame (see _process) so only the relative swipe travel is kept.
const REST := [Vector3(0.62, -0.78, -0.05), Vector3(14.0, 12.0, -8.0)]
const HIDDEN := [Vector3(0.75, -1.35, 0.1), Vector3(-10.0, 0.0, -8.0)]
const LIGHT_COCK := [Vector3(0.95, -0.32, 0.18), Vector3(28.0, -48.0, -40.0)]
const LIGHT_END := [Vector3(-0.25, -0.62, -0.1), Vector3(-12.0, 70.0, 25.0)]
const HEAVY_COCK := [Vector3(0.55, 0.05, 0.25), Vector3(70.0, 8.0, -15.0)]
const HEAVY_END := [Vector3(0.22, -0.85, -0.15), Vector3(-35.0, 18.0, 5.0)]


func setup(p_hunter: Hunter, p_camera: Camera3D) -> void:
	hunter = p_hunter
	camera = p_camera
	name = "ClawViewmodel"
	_arm_r = _make_arm()
	_arm_l = _make_arm()
	add_child(_arm_r)
	add_child(_arm_l)
	_arm_l.visible = false
	_pose(_arm_r, HIDDEN, false)
	_pose(_arm_l, HIDDEN, true)


## World-metre scale of the current MonsterModel (4.95 m body / 2.73 m reference ≈ 1.81).
func _model_scale() -> float:
	if hunter and hunter.monster:
		return hunter.height / maxf(0.01, hunter.monster.ref_height)
	return 1.0


func _make_arm() -> Node3D:
	var pivot := Node3D.new()
	var mon: MonsterModel = hunter.monster if hunter else null
	var body_mat: Material = mon.body_material if mon and mon.body_material is Material else BONE_MAT
	var raw_mat: Material = mon.raw_bone_material if mon and mon.raw_bone_material is Material else BONE_MAT
	# Same reference bones as MonsterModel's single-spike arm, then scaled to the live body.
	var sc := _model_scale()
	var on := mon != null and mon.reshape
	var us := mon.upper_arm_stretch if on else 1.0
	var fs := mon.forearm_stretch if on else 1.0
	var sl := mon.slim if mon else 0.84
	var ab := mon.arm_bulk if on else 1.0
	var upper_len := 0.38 * us * sc
	var spike_len := 1.44 * fs * sc
	var knob_r := 0.07 * lerpf(1.0, sl, 0.5) * ab * sc
	var upper_top := 0.058 * sl * ab * sc
	var upper_bot := 0.06 * sl * ab * sc
	var spike_r := 0.062 * sl * ab * sc
	# knobby shoulder, short upper arm along -Z, then the long tapering spike
	var knob := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = knob_r
	sm.height = knob_r * 2.0
	knob.mesh = sm
	knob.material_override = body_mat
	pivot.add_child(knob)
	var root := MeshInstance3D.new()
	var rc := CylinderMesh.new()
	rc.top_radius = upper_top
	rc.bottom_radius = upper_bot
	rc.height = upper_len
	root.mesh = rc
	root.material_override = body_mat
	root.rotation_degrees = Vector3(-90, 0, 0)
	root.position = Vector3(0, 0, -upper_len * 0.5)
	pivot.add_child(root)
	var spike := MeshInstance3D.new()
	var scyl := CylinderMesh.new()
	scyl.top_radius = 0.0
	scyl.bottom_radius = spike_r
	scyl.height = spike_len
	scyl.radial_segments = 10
	spike.mesh = scyl
	spike.material_override = raw_mat
	spike.rotation_degrees = Vector3(-90, 0, 0)
	spike.position = Vector3(0, 0, -upper_len - spike_len * 0.5)
	pivot.add_child(spike)
	for m in pivot.find_children("*", "GeometryInstance3D", true, false):
		(m as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return pivot


func _shoulder_local(right: bool) -> Vector3:
	var path := "Rig/Hips/Spine/Chest/ArmR" if right else "Rig/Hips/Spine/Chest/ArmL"
	var n: Node3D = hunter.monster.get_node_or_null(path) if hunter and hunter.monster else null
	if n == null or camera == null or not n.is_inside_tree():
		var fallback: Vector3 = REST[0]
		if not right:
			fallback.x = -fallback.x
		return fallback
	return camera.to_local(n.global_position)


func _pose(arm: Node3D, p: Array, mirror: bool) -> void:
	var pos: Vector3 = p[0]
	var rot: Vector3 = p[1]
	if mirror:
		pos.x = -pos.x
		rot.y = -rot.y
		rot.z = -rot.z
	arm.position = pos
	arm.rotation_degrees = rot


func _pose_at(arm: Node3D, pos: Vector3, rot: Vector3, mirror: bool) -> void:
	if mirror:
		rot.y = -rot.y
		rot.z = -rot.z
	arm.position = pos
	arm.rotation_degrees = rot


func _blend(a: Array, b: Array, k: float) -> Array:
	return [(a[0] as Vector3).lerp(b[0], k), (a[1] as Vector3).lerp(b[1], k)]


func _body_drawn() -> bool:
	return hunter != null and hunter.world != null and hunter.world.rules != null and hunter.world.rules.fp_show_legs


func _set_cull_model_arms(hide: bool) -> void:
	if camera == null:
		return
	if hide:
		camera.cull_mask &= ~CameraRig.LAYER_HUNTER_ARMS
	else:
		camera.cull_mask |= CameraRig.LAYER_HUNTER_ARMS


func _process(delta: float) -> void:
	if hunter == null or not is_instance_valid(hunter) or camera == null or not is_instance_valid(camera):
		return
	var in_duct := hunter.in_duct_view()
	var phase := hunter.attack_phase
	var u := clampf(hunter._attack_phase_u(), 0.0, 1.0)
	var heavy := hunter.attack_kind == Hunter.AttackKind.HEAVY or hunter.attack_kind == Hunter.AttackKind.SPRINT_HEAVY
	var attacking := phase != Hunter.AttackPhase.IDLE
	var show_body := _body_drawn()
	# Body on: only swap in these arms for the swipe, so walk / dash / stun / catch poses stay on
	# the real model. Body off: keep the overlay up the whole time (previous first-person look).
	var show_arms := not in_duct and not hunter.caught and (attacking or not show_body)
	if show_body:
		_set_cull_model_arms(show_arms)
	if phase == Hunter.AttackPhase.ACTIVE and _last_phase != Hunter.AttackPhase.ACTIVE:
		_punch = 1.0 if heavy else 0.6
		_punch_dir = Vector2(0.0, -1.0) if heavy else Vector2(-1.0, -0.35)
	_last_phase = phase
	var cock: Array = HEAVY_COCK if heavy else LIGHT_COCK
	var end: Array = HEAVY_END if heavy else LIGHT_END
	var p: Array = REST
	match phase:
		Hunter.AttackPhase.WINDUP:
			p = _blend(REST, cock, _ease_out(u))
		Hunter.AttackPhase.ACTIVE:
			p = _blend(cock, end, _ease_out(minf(1.0, u * 1.6)))
		Hunter.AttackPhase.RECOVER:
			p = _blend(end, REST, _smooth(u))
	var shoulder_r := _shoulder_local(true)
	var shoulder_l := _shoulder_local(false)
	# Re-anchor: keep the old swipe's travel and rotation, but start from the real shoulder
	# instead of the legacy camera-glued REST offset (0.62, -0.78, -0.05).
	var motion: Vector3 = (p[0] as Vector3) - (REST[0] as Vector3)
	var rot: Vector3 = p[1]
	_arm_r.visible = show_arms
	_arm_l.visible = show_arms and heavy and phase != Hunter.AttackPhase.IDLE
	if show_arms:
		_pose_at(_arm_r, shoulder_r + motion, rot, false)
		if _arm_l.visible:
			var motion_l := motion
			motion_l.x = -motion_l.x
			_pose_at(_arm_l, shoulder_l + motion_l, rot, true)
		# idle sway with the stride so the resting spike does not look glued to the lens
		if phase == Hunter.AttackPhase.IDLE:
			var t := Time.get_ticks_msec() / 1000.0
			var sw := clampf(hunter.current_speed / 10.0, 0.0, 1.0)
			_arm_r.position += Vector3(sin(t * 6.0) * 0.02, absf(cos(t * 6.0)) * 0.03, 0.0) * sw
	# camera punch on the strike (Camera3D offsets: CameraRig never writes them)
	if in_duct:
		_punch = 0.0
		camera.h_offset = 0.0
		camera.v_offset = 0.0
		return
	_punch = maxf(0.0, _punch - delta / 0.22)
	var amp := _punch * _punch * 0.09
	var t2 := Time.get_ticks_msec() / 1000.0
	camera.h_offset = _punch_dir.x * amp + sin(t2 * 70.0) * amp * 0.35
	camera.v_offset = _punch_dir.y * amp + cos(t2 * 63.0) * amp * 0.35


func _ease_out(x: float) -> float:
	return 1.0 - (1.0 - x) * (1.0 - x)


func _smooth(x: float) -> float:
	return x * x * (3.0 - 2.0 * x)


func _exit_tree() -> void:
	if camera and is_instance_valid(camera):
		camera.h_offset = 0.0
		camera.v_offset = 0.0
		if _body_drawn():
			camera.cull_mask |= CameraRig.LAYER_HUNTER_ARMS
