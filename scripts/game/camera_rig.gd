class_name CameraRig
extends Node3D
## CameraRig in Game.tscn: Yaw -> Pitch -> SpringArm3D -> Camera3D.
##  FIRST_PERSON : player modes, camera at the character's eyes, mouse look (crouch lowers it)
##  AI_EYES      : spectate, see through an AI agent's eyes (its facing / flashlight aim)
##  OVERVIEW     : spectate, high top-down view of the whole airport
## The viewer's own body uses render layers (cull mask): the survivor still hides its torso;
## the monster hides only its skull / horns / eyes and otherwise draws the full current body.
## Sensitivity / pitch limits / overview height come from res://balance/game_rules.tres (Cameras).

enum Mode { FIRST_PERSON, AI_EYES, OVERVIEW }

## Render layer bits used by the project (VisualInstance3D.layers / Camera3D.cull_mask).
const LAYER_HUNTER_BODY := 2
const LAYER_SURVIVOR_BODY := 4
const LAYER_FLASH_BEAM := 8
## Lower body (hips, legs, feet) of each actor: still drawn in its own first-person view.
const LAYER_SURVIVOR_LEGS := 32
const LAYER_HUNTER_LEGS := 64
## First-person monster: skull / horns / eyes (hidden so they do not clip the lens) and the
## spike arms (culled on this camera while the shoulder-anchored viewmodel swipe is up).
const LAYER_HUNTER_HEAD := 128
const LAYER_HUNTER_ARMS := 256
## Every self-view layer of the hunter (night-vision / aura lights skip these).
const LAYER_HUNTER_SELF := LAYER_HUNTER_BODY | LAYER_HUNTER_LEGS | LAYER_HUNTER_HEAD | LAYER_HUNTER_ARMS


## Puts a jointed body's parts on render layers: hips + legs (+ feet) on legs_layer, everything else
## (spine > chest > arms / neck / head) on body_layer. root must contain a "Hips" pivot with a "Spine".
static func split_body_layers(root: Node, body_layer: int, legs_layer: int) -> void:
	var hips := root.find_child("Hips", true, false)
	var spine := hips.get_node_or_null("Spine") if hips else null
	for m in root.find_children("*", "GeometryInstance3D", true, false):
		var low: bool = hips != null and hips.is_ancestor_of(m) and not (spine != null and spine.is_ancestor_of(m))
		(m as VisualInstance3D).layers = legs_layer if low else body_layer


## Hunter first-person layers: legs as usual, then the skull/horns/eyes and the ArmL/ArmR
## subtrees are pulled onto their own bits so the local camera can hide just those parts.
static func split_hunter_self_layers(root: Node, body_layer: int, legs_layer: int, head_layer: int, arms_layer: int) -> void:
	split_body_layers(root, body_layer, legs_layer)
	_assign_subtree_layers(root, "Rig/Hips/Spine/Chest/Neck/Head", head_layer)
	_assign_subtree_layers(root, "Rig/Hips/Spine/Chest/ArmL", arms_layer)
	_assign_subtree_layers(root, "Rig/Hips/Spine/Chest/ArmR", arms_layer)


static func _assign_subtree_layers(root: Node, path: String, layer: int) -> void:
	var n := root.get_node_or_null(path)
	if n == null:
		return
	if n is GeometryInstance3D:
		(n as VisualInstance3D).layers = layer
	for m in n.find_children("*", "GeometryInstance3D", true, false):
		(m as VisualInstance3D).layers = layer

@export var rules: GameRules = preload("res://balance/game_rules.tres")

@onready var yaw_node: Node3D = $Yaw
@onready var pitch_node: Node3D = $Yaw/Pitch
@onready var arm: SpringArm3D = $Yaw/Pitch/SpringArm3D
@onready var camera: Camera3D = $Yaw/Pitch/SpringArm3D/Camera3D

var mode := Mode.FIRST_PERSON
var target: Node3D = null
var yaw := 0.0
var pitch := 0.0
var map_center := Vector3.ZERO
var _eye := 1.6
# the target only moves on physics ticks; the camera renders every frame, so it interpolates between
# the last two physics positions (otherwise it judders whenever fps != physics rate, worse at speed)
var _prev_pos := Vector3.ZERO
var _cur_pos := Vector3.ZERO
var _track: Node3D = null
## First-person monster attack arms (scripts/actors/monster_claw_viewmodel.gd), only while the local player is the monster.
var _viewmodel: Node3D = null
const ClawViewmodel := preload("res://scripts/actors/monster_claw_viewmodel.gd")


func _ready() -> void:
	camera.fov = rules.camera_fov
	camera.near = 0.05
	camera.far = rules.overview_height * 3.0
	arm.spring_length = 0.0
	arm.collision_mask = 0
	process_physics_priority = 100  # sample the target after the actors moved this tick


func set_mode(m: Mode, t: Node3D) -> void:
	mode = m
	if target and target != t:
		if target.has_method("set_fp_view"):
			target.set_fp_view(false)
		if target.has_method("set_self_view"):
			target.set_self_view(false)
	target = t
	if _viewmodel and is_instance_valid(_viewmodel):
		_viewmodel.queue_free()
	_viewmodel = null
	camera.h_offset = 0.0
	camera.v_offset = 0.0
	camera.cull_mask = 0xFFFFF
	match mode:
		Mode.FIRST_PERSON, Mode.AI_EYES:
			camera.fov = rules.camera_fov
			if t is Survivor:
				camera.cull_mask &= ~(LAYER_SURVIVOR_BODY | LAYER_FLASH_BEAM)
				if not rules.fp_show_legs:
					camera.cull_mask &= ~LAYER_SURVIVOR_LEGS
			elif t is Hunter:
				# Always hide the skull / horns / eyes so they do not clip into the lens.
				# "First-person legs" on (default): draw the rest of the current tall body
				# (torso, ribs, arms, legs, spine spikes). Off: previous behaviour — hide
				# the body and leave only the shoulder-anchored attack viewmodel.
				camera.cull_mask &= ~LAYER_HUNTER_HEAD
				if not rules.fp_show_legs:
					camera.cull_mask &= ~(LAYER_HUNTER_BODY | LAYER_HUNTER_LEGS | LAYER_HUNTER_ARMS)
			if t and t.has_method("set_self_view"):
				t.set_self_view(true)
			if t and t.has_method("set_fp_view"):
				t.set_fp_view(rules.fp_show_legs)
			if t:
				_eye = t.camera_eye_height() if t.has_method("camera_eye_height") else t.eye_height()
				var f: Vector3 = t.facing
				yaw = atan2(-f.x, -f.z)
			pitch = deg_to_rad(rules.ai_eyes_pitch_deg)
			if mode == Mode.FIRST_PERSON:
				Game.use_play_mouse()
				if t is Hunter and DisplayServer.get_name() != "headless" and Game.worker_id < 0:
					# local monster player only: its attack arms ride this camera (never AI / workers)
					_viewmodel = ClawViewmodel.new()
					camera.add_child(_viewmodel)
					_viewmodel.setup(t as Hunter, camera)
		Mode.OVERVIEW:
			if t and t.has_method("set_self_view"):
				t.set_self_view(false)
			if t and t.has_method("set_fp_view"):
				t.set_fp_view(false)
			camera.cull_mask &= ~Zone.CEILING_LAYER  # look straight through the ceilings
			yaw = 0.0
			pitch = deg_to_rad(-89.9)
			global_position = map_center + Vector3(0, rules.overview_height, 0)
	_apply()


## Settings changed the FOV (pause menu): apply it unless the overview camera is up.
func refresh_fov() -> void:
	if mode != Mode.OVERVIEW:
		camera.fov = rules.camera_fov


func _unhandled_input(event: InputEvent) -> void:
	if mode != Mode.FIRST_PERSON:
		return
	# Don't look or recapture while the match is over, paused, or the end screen is up
	var w: Node = Game.world
	if w != null and (bool(w.get("run_over")) or (w.get("hud") != null and w.hud.has_method("is_paused") and w.hud.is_paused())):
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		if target is Hunter and (target as Hunter).camera_locked():
			return  # monster dash: mouse and camera locked to the dash line
		yaw -= event.relative.x * rules.mouse_sensitivity
		var inv := -1.0 if bool(Game.settings.get("invert_y", false)) else 1.0
		pitch = clampf(pitch - inv * event.relative.y * rules.mouse_sensitivity, deg_to_rad(rules.pitch_min_deg), deg_to_rad(rules.pitch_max_deg))
	elif event is InputEventMouseButton and event.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		Game.use_play_mouse()


func _physics_process(_delta: float) -> void:
	if target == null:
		return
	if target != _track or _cur_pos.distance_to(target.global_position) > 4.0:
		_track = target  # new target / teleport: no smoothing across it
		_prev_pos = target.global_position
	else:
		_prev_pos = _cur_pos
	_cur_pos = target.global_position


func _process(delta: float) -> void:
	if target and mode != Mode.OVERVIEW:
		var want: float = target.camera_eye_height() if target.has_method("camera_eye_height") else target.eye_height()
		# ducking (crouch / monster stoop) goes 3x faster than standing back up...
		_eye = lerpf(_eye, want, clampf(delta * rules.eye_height_lerp * (3.0 if want < _eye else 1.0), 0.0, 1.0))
		if target.has_method("view_ceiling"):
			_eye = minf(_eye, maxf(want, target.view_ceiling()))  # ...and never sits inside a cover's deck
		if target.has_method("in_duct_view") and target.in_duct_view():
			# monster climbing into / riding / dropping out of a duct: follow the (already smooth) body
			# exactly, so the eased eye neither pokes through the ceiling nor dips to the floor on landing
			_eye = want
		var body_pos := target.global_position
		if target == _track:
			body_pos = _prev_pos.lerp(_cur_pos, clampf(Engine.get_physics_interpolation_fraction(), 0.0, 1.0))
		global_position = body_pos + Vector3(0, _eye, 0)
		if target.has_method("camera_max_y"):
			# the interpolated body can trail the physics body by a tick while rising / dropping
			global_position.y = minf(global_position.y, target.camera_max_y())
		if mode == Mode.AI_EYES:
			var f: Vector3 = target.aim_dir if target is Survivor else target.facing
			if f.length() > 0.01:
				yaw = lerp_angle(yaw, atan2(-f.x, -f.z), clampf(delta * rules.spectate_follow_lerp, 0.0, 1.0))
	_apply()
	if target and mode == Mode.FIRST_PERSON and target.has_method("sync_view"):
		target.sync_view(camera)  # e.g. the survivor's torch, locked to this frame's camera


func _apply() -> void:
	if yaw_node == null:
		return
	yaw_node.rotation = Vector3(0, yaw, 0)
	pitch_node.rotation = Vector3(pitch, 0, 0)


## Camera forward on the ground plane.
func forward_flat() -> Vector3:
	var f := -yaw_node.global_basis.z
	f.y = 0.0
	return f.normalized()


func right_flat() -> Vector3:
	var r := yaw_node.global_basis.x
	r.y = 0.0
	return r.normalized()


## Turn Input.get_vector() (x = right, y = down/back) into a world move direction.
func move_vector(input: Vector2) -> Vector3:
	return (right_flat() * input.x + forward_flat() * -input.y).limit_length(1.0)
