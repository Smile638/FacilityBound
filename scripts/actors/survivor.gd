class_name Survivor
extends Actor
## Survivor.tscn root. Walk / run (loud) / crouch (silent, fits under low covers),
## SpotLight3D flashlight cone + faint close-range dark vision, leaves a decaying scent trail.
## All numbers live in `stats` (res://balance/survivor_stats.tres).
## Scene children: CollisionShape3D, Model (Body, Head, KeycardIcon, Flashlight), DarkVision, Brain.

@export var stats: SurvivorStats = preload("res://balance/survivor_stats.tres")
@export var body_color := Color(0.95, 0.75, 0.25)
@export var crouch_color := Color(0.6, 0.48, 0.18)
@export var exposed_color := Color(0.3, 0.95, 1.0)

var has_keycard := false
var crouching := false
var running := false
var flashlight_on := true
var exposed := false  # true while hacking a panel
var moving := false

# controls written by the player input or by SurvivorBrain each frame
var move_input := Vector3.ZERO
var want_run := false
var want_crouch := false
var aim_dir := Vector3.FORWARD
var want_interact := false
var interact_choice: Node = null

# hiding limit (see SurvivorStats "Hiding Limit")
var hide_time := 0.0            # seconds concealed in the current session
var hide_cooldown_left := 0.0   # no cover conceals while > 0
var hide_exhausted := false     # overstayed the current cover
var hide_cover: Node = null     # cover of the current session
var hide_uses: Dictionary = {}  # cover -> concealed sessions this run
var _out_of_cover := 0.0

var _step_acc := 0.0
var _flash_was_on := true
var _scent_acc := 0.0
var _radius := 0.4
var _body_mat: StandardMaterial3D
## Jointed body (v2) + procedural animation (scripts/actors/survivor_rig.gd). Visual only.
var rig: SurvivorRig
var _animate := true
var health := 100.0
var hurt_grace_until := -1.0
var last_hurt_time := -1000.0
var last_hurt_kind := ""
var knock_vel := Vector3.ZERO
var _hit_tokens := {}  # attack token -> true, so one swing hits once

@onready var shape: CollisionShape3D = $CollisionShape3D
@onready var model: Node3D = $Model
@onready var body: MeshInstance3D = $Model/Body
@onready var flash_light: SpotLight3D = $Model/Flashlight
@onready var beam: MeshInstance3D = $Model/Flashlight/Beam
var _beam_range := -1.0
@onready var dark_light: OmniLight3D = $DarkVision
@onready var keycard_icon: Node3D = $Model/KeycardIcon
@onready var brain_node: Node = get_node_or_null("Brain")


func setup(p_world: Node, p_player: bool, spawn: Vector3) -> void:
	side = "survivor"
	_init_actor(p_world, p_player)
	global_position = Vector3(spawn.x, 0.0, spawn.z)
	var cap := shape.shape as CapsuleShape3D
	if cap:
		cap = cap.duplicate()
		shape.shape = cap
		_radius = cap.radius
	_body_mat = StandardMaterial3D.new()
	body.material_override = _body_mat
	# v2 body: the old capsule + sphere + torch stay in the scene (hidden) so the user's own scene edits keep working
	if rig == null:
		rig = SurvivorRig.new()
		model.add_child(rig)
		rig.build()
	for n in ["Body", "Head", "Torch"]:
		var old := model.get_node_or_null(n) as Node3D
		if old:
			old.visible = false
	_animate = DisplayServer.get_name() != "headless"
	brain = null if is_player else brain_node
	if brain:
		brain.setup(self)
	flash_light.light_energy = stats.flashlight_energy
	health = stats.max_health
	hurt_grace_until = -1.0
	last_hurt_time = -1000.0
	last_hurt_kind = ""
	knock_vel = Vector3.ZERO
	_hit_tokens.clear()
	flash_light.light_color = stats.flashlight_color
	flash_light.spot_angle = stats.flashlight_half_angle_deg
	dark_light.light_energy = stats.dark_vision_energy
	dark_light.light_color = stats.dark_vision_color
	# own body on its own render layer (hidden from the survivor's first-person camera);
	# the beam cone is only drawn for other viewers (hunter / spectators)
	for m in model.find_children("*", "GeometryInstance3D", true, false):
		(m as VisualInstance3D).layers = CameraRig.LAYER_SURVIVOR_BODY
	if rig:  # hips + legs + boots stay visible in its own first-person view (looking down)
		CameraRig.split_body_layers(rig, CameraRig.LAYER_SURVIVOR_BODY, CameraRig.LAYER_SURVIVOR_LEGS)
	beam.layers = CameraRig.LAYER_FLASH_BEAM
	flash_light.shadow_caster_mask = 0xFFFFF & ~(CameraRig.LAYER_SURVIVOR_BODY | CameraRig.LAYER_SURVIVOR_LEGS)
	_update_mask()
	_update_visuals(0.0)


## Visible light cone matching the flashlight range / angle (seen from afar by the hunter).
func _update_beam() -> void:
	var r := flash_range()
	if is_equal_approx(r, _beam_range):
		return
	_beam_range = r
	var cone := CylinderMesh.new()
	cone.height = r
	cone.top_radius = tan(deg_to_rad(stats.flashlight_half_angle_deg)) * r
	cone.bottom_radius = 0.02
	cone.radial_segments = 24
	cone.rings = 1
	cone.cap_top = false
	cone.cap_bottom = false
	beam.mesh = cone
	# cylinder +Y -> light's -Z, apex at the lamp
	beam.transform = Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), Vector3(0, 0, -r * 0.5))


func eye_height() -> float:
	return stats.eye_height * (0.5 if crouching else 1.0)


func hearing_multiplier() -> float:
	return stats.hearing_multiplier


func wall_muffle() -> float:
	return stats.wall_muffle


func _update_mask() -> void:
	collision_mask = LAYER_WALL | LAYER_DOOR | (0 if crouching else LAYER_COVER)
	var cap := shape.shape as CapsuleShape3D
	if cap:
		var hgt := stats.crouch_height if crouching else stats.stand_height
		cap.height = maxf(hgt, cap.radius * 2.0)
		shape.position = Vector3(0, cap.height * 0.5, 0)


## The camera looks through this survivor's eyes (first person / Watch POV): body moved back a bit
## so the legs seen when looking down sit below the camera, not around it.
var _fp_view := false
func set_fp_view(on: bool) -> void:
	_fp_view = on
	_update_fp_offset(0.0)


func _update_fp_offset(delta: float) -> void:
	if rig == null or world == null or world.rules == null:
		return
	var want := 0.0
	if _fp_view:
		want = world.rules.fp_body_back_survivor_crouch if crouching else world.rules.fp_body_back_survivor
	rig.position.z = want if delta <= 0.0 else move_toward(rig.position.z, want, delta * 2.0)


func set_model_visible(v: bool) -> void:
	if rig:
		rig.visible = v
	keycard_icon.visible = v and has_keycard


func _update_visuals(delta: float) -> void:
	flash_light.visible = flashlight_on
	flash_light.spot_range = flash_range()
	_update_beam()
	# the survivor's dark vision only lights the scene for a human survivor / spectator
	dark_light.visible = is_player or Game.is_spectate()
	dark_light.omni_range = dark_vision_range()
	if is_player and world.camera_rig:
		# first person: the torch follows the full mouse look (pitch included)
		model.rotation.y = atan2(-aim_dir.x, -aim_dir.z)
		sync_view(world.camera_rig.camera)
	elif aim_dir.length() > 0.01:
		var target_yaw := atan2(-aim_dir.x, -aim_dir.z)
		model.rotation.y = lerp_angle(model.rotation.y, target_yaw, clampf(delta * stats.body_turn_speed, 0.0, 1.0)) if delta > 0.0 else target_yaw
	_body_mat.albedo_color = exposed_color if exposed else (crouch_color if crouching else body_color)
	if rig and rig.jacket_mat:
		rig.jacket_mat.albedo_color = _body_mat.albedo_color
	# the squash keeps the flashlight / keycard icon where they always were; the jointed body undoes it
	# and crouches / crawls with its own pose instead
	var sq := stats.crouch_height / stats.stand_height if crouching else 1.0
	model.scale = Vector3(1, sq, 1)
	if rig:
		rig.scale = Vector3(1, 1.0 / sq, 1)
		_update_fp_offset(delta)
		if rig.visible:
			keycard_icon.visible = has_keycard


func _process(delta: float) -> void:
	if rig == null or not _animate or world == null:
		return
	var over: bool = world.run_over
	rig.animate({
		"speed": Vector2(velocity.x, velocity.z).length(),
		"run_mult": speed_multiplier(),
		"running": running,
		"crouching": crouching,
		"crawling": crouching and cover_at(global_position) != null,
		"interacting": interacting,
		"caught": over and world.result == "hunter",
		"won": over and world.result == "survivor",
	}, delta)


## First person: the torch follows the camera. Called every rendered frame by the CameraRig (after
## the camera moved) - doing it only on physics ticks made the shadowed beam lag/jitter while turning.
func sync_view(cam: Camera3D) -> void:
	if is_player and flash_light:
		flash_light.global_transform = Transform3D(cam.global_basis, cam.global_position + cam.global_basis * Vector3(0.22, -0.2, -0.1))


## Highest the first-person camera may be right now: just under the deck of the low cover the
## survivor is ducking under (INF in the open).
func view_ceiling() -> float:
	if not crouching:
		return INF
	var c := cover_at(global_position)
	if c == null:
		return INF
	var clr: float = c.clearance if "clearance" in c else 0.95
	return clr - 0.12


func dark_vision_range() -> float:
	return stats.dark_vision_range_powered if world.power_on else stats.dark_vision_range


func flash_range() -> float:
	var r := stats.flashlight_range_powered if world.power_on else stats.flashlight_range
	if world != null and world.get("blood_moon"):
		r *= world.rules.blood_moon_flashlight_scale
	return r


func discover_range() -> float:
	return stats.discover_range_powered if world.power_on else stats.discover_range


## Same rule for the AI and for deciding what the human survivor gets to see.
func can_see_point(p: Vector3) -> bool:
	var d := SoundBus.flat(global_position).distance_to(SoundBus.flat(p))
	if d <= dark_vision_range():
		return has_line_of_sight(p)
	if flashlight_on and d <= flash_range():
		var a := absf(wrapf(SoundBus.flat(p - global_position).angle() - SoundBus.flat(aim_dir).angle(), -PI, PI))
		if a <= deg_to_rad(stats.flashlight_half_angle_deg):
			return has_line_of_sight(p)
	return false


func can_see_actor(a: Actor) -> bool:
	if a == null:
		return false
	# In-vent hunters are hear-only: no flashlight / dark-vision / line-of-sight detection.
	if a is Hunter and (a as Hunter).concealed_in_duct():
		return false
	return can_see_point(a.global_position)


func is_under_cover() -> bool:
	return _touches_cover(global_position)


## The LowCover node the survivor is under (or null).
func cover_at(p: Vector3) -> Node:
	var p2 := Vector2(p.x, p.z)
	for c in world.covers:
		if (c.get_world_rect() as Rect2).grow(_radius * 0.5).has_point(p2):
			return c
	return null


## Could a fresh hiding session start under `cover` right now?
func can_hide_under(cover: Node) -> bool:
	if cover == null or hide_cooldown_left > 0.0:
		return false
	if stats.hide_max_per_cover > 0 and int(hide_uses.get(cover, 0)) >= stats.hide_max_per_cover and cover != hide_cover:
		return false
	return true


## True while crouched under a low cover that still hides the survivor (hunter sight is tiny).
func is_concealed() -> bool:
	return crouching and hide_cover != null and not hide_exhausted and hide_time > 0.0


func hide_time_left() -> float:
	return maxf(0.0, stats.hide_max_duration - hide_time)


func _update_hiding(delta: float) -> void:
	hide_cooldown_left = maxf(0.0, hide_cooldown_left - delta)
	var cover: Node = cover_at(global_position) if crouching else null
	if cover != null and (cover == hide_cover or (hide_cover == null and can_hide_under(cover))):
		if hide_cover == null:
			hide_cover = cover
			hide_time = 0.0
			hide_exhausted = false
			hide_uses[cover] = int(hide_uses.get(cover, 0)) + 1
		_out_of_cover = 0.0
		hide_time += delta
		if hide_time >= stats.hide_max_duration:
			hide_exhausted = true
	elif hide_cover != null:
		_out_of_cover += delta
		if _out_of_cover > 0.4:
			if hide_time >= stats.hide_cooldown_min_session or hide_exhausted:
				hide_cooldown_left = stats.hide_cooldown
			hide_cover = null
			hide_time = 0.0
			hide_exhausted = false


func _touches_cover(p: Vector3) -> bool:
	var r := _radius
	for off in [Vector3(-r, 0, -r), Vector3(r, 0, -r), Vector3(-r, 0, r), Vector3(r, 0, r), Vector3.ZERO]:
		if nav.is_cover_at(p + off):
			return true
	return false


## Speed meter:  -1 = unset, else 0..1 progress from start speeds to max speeds (shared walk/run ramp).
var speed_meter := -1.0


## 0 at rest, 1 at the cap. Kept as a 0..1 ramp so walk and run stay in lockstep (6 s).
func speed_meter_t() -> float:
	return 0.0 if speed_meter < 0.0 else speed_meter


## Animation / HUD ratio: 1 at rest, run_speed_max/run_speed at the cap (1.5 at defaults).
func speed_multiplier() -> float:
	var cap := stats.run_speed_max / maxf(0.01, stats.run_speed)
	return lerpf(1.0, cap, speed_meter_t())


func _update_speed_meter(delta: float, forward_held: bool) -> void:
	var rate := 1.0 / maxf(0.01, stats.survivor_speed_ramp_time)
	if speed_meter < 0.0:
		speed_meter = 0.0
	speed_meter = clampf(speed_meter + (rate if forward_held else -rate) * delta, 0.0, 1.0)


## Current gait speed (m/s). Crouch is a flat crouch_speed (no meter).
func gait_speed() -> float:
	if crouching:
		return stats.crouch_speed
	var t := speed_meter_t()
	if running:
		return lerpf(stats.run_speed, stats.run_speed_max, t)
	return lerpf(stats.walk_speed, stats.walk_speed_max, t)


func _physics_process(delta: float) -> void:
	if world == null or world.run_over or world.net_waiting:
		velocity = Vector3.ZERO
		return
	if is_player:
		_read_player_input()
	elif net_driven:
		if net_cmd != null:
			net_cmd.apply_to(self)
	elif brain:
		brain.drive(delta)

	# interaction freezes movement
	if want_interact and process_interaction(delta, true, interact_choice):
		velocity = Vector3.ZERO
		_update_speed_meter(delta, false)
		exposed = interact_target is Objective and interact_target.kind == Objective.Kind.PANEL
		moving = false
		_update_visuals(delta)
		return
	elif not want_interact:
		process_interaction(delta, false, null)
	exposed = false

	# crouch handling: only while crouch is held (player key / AI brain). A standing survivor collides
	# with low covers (LAYER_COVER in _update_mask), so it can't walk in standing. The one exception:
	# letting go of crouch while already under something keeps the crouch until there is headroom.
	var dir := move_input
	dir.y = 0.0
	dir = dir.limit_length(1.0)
	crouching = want_crouch or (crouching and is_under_cover())
	running = want_run and not crouching and dir != Vector3.ZERO
	_update_mask()
	_update_hiding(delta)

	# speed meter: W held (player) / forward-move intent (AI) climbs; released decays (no carry-over:
	# velocity is always dir * speed, so letting go of W stops the survivor at once)
	var forward_held := (cmd_forward if (is_player or net_driven) else true) and dir.length() >= 0.1
	_update_speed_meter(delta, forward_held)
	var speed := gait_speed()
	knock_vel = knock_vel.move_toward(Vector3.ZERO, delta * 14.0)
	if knock_vel.length() < 0.15:
		knock_vel = Vector3.ZERO
	velocity = dir * speed + knock_vel
	move_and_slide()
	global_position.y = 0.0
	moving = velocity.length() > speed * 0.1 and dir != Vector3.ZERO
	if is_player or net_driven:
		facing = aim_dir
	elif moving:
		facing = facing.lerp(Vector3(velocity.x, 0, velocity.z).normalized(), 0.25).normalized()
	update_stuck(delta, dir != Vector3.ZERO)

	if moving:
		_step_acc += velocity.length() * delta
		if _step_acc >= stats.step_distance:
			_step_acc = 0.0
			var noise := stats.crouch_noise_radius if crouching else (stats.run_noise_radius if running else stats.walk_noise_radius)
			SoundBus.emit_sound(global_position, noise, "footstep", self)
	if flashlight_on != _flash_was_on:
		_flash_was_on = flashlight_on
	# scent trail (crouching does not hide smell)
	_scent_acc += delta
	var scent_div := stats.hide_exhausted_scent_factor if hide_exhausted else 1.0
	if _scent_acc >= (stats.scent_interval_moving if moving else stats.scent_interval_still) / scent_div:
		_scent_acc = 0.0
		world.scent.drop(global_position, now())
	_update_visuals(delta)


func _read_player_input() -> void:
	var cmd: RefCounted = InputCommand.from_keyboard(self)  # same command path as a remote player
	cmd.apply_to(self)
	Game.net.on_local_command(self, cmd)


## Host-authoritative damage. token ties a hit to one swing / dash / drop so it cannot multi-hit.
## Returns true if this blow eliminated the survivor (HP reached 0).
func apply_damage(amount: float, from: Node, kind: String, token: int = 0) -> bool:
	if caught or world == null or world.run_over or amount <= 0.0:
		return false
	if world.has_method("is_authority") and not world.is_authority():
		return false
	if token != 0 and _hit_tokens.has(token):
		return false
	var grace := 0.35
	if from != null and from.get("stats") != null and from.stats.get("hurt_grace") != null:
		grace = float(from.stats.hurt_grace)
	if world.time < hurt_grace_until and token == 0:
		return false
	if token != 0:
		_hit_tokens[token] = true
	hurt_grace_until = world.time + grace
	health = maxf(0.0, health - amount)
	last_hurt_time = world.time
	last_hurt_kind = kind
	Game.events.emit_event("hurt", {
		"key": net_key, "hp": health, "dmg": amount, "kind": kind,
		"pos": global_position, "max": stats.max_health,
		"by": str(from.get("net_key")) if from != null and from.get("net_key") != null else "",
	})
	if world.has_method("log_event"):
		world.log_event("hunter", "hit", "%s hit for %.0f (%.0f HP left)" % [kind, amount, health], global_position)
	if health <= 0.0:
		world.catch_survivor(self)
		return true
	return false


func apply_knockback(dir: Vector3, force: float) -> void:
	dir.y = 0.0
	if dir.length() < 0.01:
		return
	knock_vel += dir.normalized() * force
