class_name Hunter
extends Actor
## Hunter.tscn root. Good night vision with limited range, smells fresh scent, hears in 4 directions.
## Momentum: moving in any direction (W/A/S/D / any AI move intent) starts at
## stats.momentum_start_speed (3.5 m/s) and ramps over stats.momentum_ramp_time s to
## stats.momentum_max_speed (10.5 m/s).
## Turning never costs momentum; a full stop, a dash wind-up, a stun or a catch resets it (a clean
## dash hands over at the cap). The DASH ability (Shift for the player, an explicit
## decision for the AI) is the only way past the cap: 2 s planted, uncancellable wind-up
## (you can still aim), then a dash locked to a straight line (no turning, mouse/camera locked)
## at dash_start_speed ramping to dash_peak_speed, straight on until a wall (head-on hit = stun),
## a catch (swept check, slightly longer reach) or dash_max_duration.
## 15 s cooldown from the trigger. All numbers live in `stats` (res://balance/hunter_stats.tres).
## Scene children: CollisionShape3D, Model (MonsterModel, AuraLight floor glow, lights), StunFx, SpeedFx, Brain.

enum DashState { IDLE = 0, WINDUP = 1, DASHING = 2 }
enum AttackKind { NONE = 0, LIGHT = 1, HEAVY = 2, SPRINT_HEAVY = 3 }
enum AttackPhase { IDLE = 0, WINDUP = 1, ACTIVE = 2, RECOVER = 3 }
enum DuctState { IDLE = 0, ENTERING = 1, TRAVELING = 2, WARNING = 3, DROPPING = 4 }


@export var stats: HunterStats = preload("res://balance/hunter_stats.tres")
## Used to derive the monster's height (stats.height_scale_vs_player x survivor stand height).
@export var survivor_stats: SurvivorStats = preload("res://balance/survivor_stats.tres")
@export var stun_fx_spin_speed := 6.0
## Render layer of the hunter's own meshes (excluded from its night-vision shadows).
const SELF_RENDER_LAYER := CameraRig.LAYER_HUNTER_BODY

# --- input interface (identical for the player and the AI brain) ---
var move_input := Vector3.ZERO
## AI only: heading the body turns toward at stats.ai_turn_rate_deg (the player turns with the mouse).
var look_heading := Vector3.ZERO
var throttle := 1.0
var want_interact := false
var interact_choice: Node = null

var dash_state: int = DashState.IDLE
var dash_timer := 0.0
var dash_ready_at := 0.0
var dash_dir := Vector3.ZERO
var dash_elapsed := 0.0
var dash_distance := 0.0
var dashes := 0

var momentum_time := 0.0
var current_speed := 0.0
var stun_left := 0.0
var wall_hits := 0
var dash_wall_hits := 0
var stooped := false
## Real (measured) ground speed after the last move - pushing into a door from a standstill is ~0.
var real_speed := 0.0
## Sprint (item 33): want_sprint = Shift / L3 held (player) or the brain's choice (AI).
var want_sprint := false
var stamina := 1.0              # 0..1
var stamina_locked := false     # ran dry: no sprint until stamina >= stats.stamina_unlock_frac
var sprint_boost := 0.0         # 0..1 blend from the momentum speed to stats.sprint_speed
var sprinting := false          # actually sprinting this tick (held, moving, stamina left)
var _since_sprint := 99.0
var sprint_time := 0.0          # stats: seconds sprinted this match
var sprint_count := 0           # sprint bursts started this match
var stamina_lockouts := 0       # times it ran dry
var door_busts := 0
## Vent grab (reach into a crawl hole / vent / crawl space): planted reach animation, then catch.
var vent_grab_left := 0.0
var vent_grab_mouth := Vector3.INF
var vent_grabs := 0
var vent_grab_misses := 0
var cmd_attack_seen := 0
var cmd_heavy_seen := 0
var attack_kind: int = AttackKind.NONE
var attack_phase: int = AttackPhase.IDLE
var attack_timer := 0.0
var attack_token := 1
var attack_ready_at := 0.0
var _dash_hit := {}  # survivor instance_id already hit this dash
var land_slow_left := 0.0
var duct_state: int = DuctState.IDLE
var duct_timer := 0.0
var duct_ready_at := 0.0
var duct_from = null
var duct_height := 3.2
var duct_drop_pos := Vector3.ZERO
var _duct_step_acc := 0.0
var _duct_entry_started := false
var _duct_exit_armed := false

var height := 4.5
var _step_acc := 0.0
## Fraction of the running speed a light / heavy swing keeps while the move intent is held
## (code constant, not a balance value: it only stops the wind-up from freezing the chase).
const SWING_CARRY := 0.85
## m/s^2: how fast the body coasts to a stop during a swing with no move key held (not a balance stat).
const SWING_COAST_DECEL := 10.0
## After a regular heavy swing fires: move at 70% speed for this long (light attacks: no penalty).
const HEAVY_AFTER_SLOW_MULT := 0.7
const HEAVY_AFTER_SLOW_SECS := 1.75
var heavy_slow_until := -1.0
signal dash_started(dir: Vector3)
signal dash_triggered()

@onready var model: Node3D = $Model
@onready var monster: MonsterModel = $Model/MonsterModel
const MONSTER_SCENES := {
	HunterStats.MonsterVariant.ORIGINAL: "res://scenes/prefabs/monster_model.tscn",
	HunterStats.MonsterVariant.DARK: "res://scenes/prefabs/monster_model_dark.tscn",
}
@onready var nv_light: OmniLight3D = $NightVision
@onready var nv_forward: SpotLight3D = $Model/NightVisionForward
@onready var aura_light: SpotLight3D = $Model/AuraLight
@onready var stun_fx: Node3D = $StunFx
@onready var speed_fx: GeometryInstance3D = $SpeedFx
@onready var brain_node: Node = get_node_or_null("Brain")


func setup(p_world: Node, p_player: bool, spawn: Vector3) -> void:
	side = "hunter"
	_init_actor(p_world, p_player)
	global_position = Vector3(spawn.x, 0.0, spawn.z)
	collision_mask = LAYER_WALL | LAYER_COVER | LAYER_DOOR
	height = clampf(stats.height_scale_vs_player, 2.0, 3.0) * survivor_stats.stand_height
	_apply_monster_variant()
	monster.set_height(height)
	monster.set_eye_glow(stats.eye_glow_color, stats.eye_glow_energy, stats.eye_halo_size, stats.eye_halo_min_px)
	if monster.freshened and monster.reshape:
		monster.add_spine_spikes(stats.spine_spike_count, stats.spine_spike_scale)
	# item 37: the hunched body hangs its head well ahead of the feet; sit it back over the capsule
	if monster.freshened and monster.reshape:
		_monster_base_pos.z += stats.model_back_offset
		monster.position = _monster_base_pos
	stun_fx.position.y = height + 0.3
	nv_light.position.y = height * 0.9
	nv_forward.position.y = height * 0.9
	brain = null if is_player else brain_node
	if brain:
		brain.setup(self)
	nv_light.omni_range = stats.night_vision_range
	nv_light.light_energy = stats.nv_light_energy
	nv_light.light_color = stats.nv_light_color
	nv_forward.spot_range = stats.night_vision_range * stats.nv_forward_stretch
	nv_forward.spot_angle = stats.nv_forward_angle_deg
	nv_forward.light_energy = stats.nv_light_energy
	nv_forward.light_color = stats.nv_light_color
	set_night_vision(is_player)
	# Body meshes stay on the normal visible layer (1) so other monster players can see this
	# hunter fully. set_self_view() moves only the viewed hunter onto the hidden body/legs layers.
	_monster_base_pos = monster.position
	nv_light.shadow_caster_mask = 0xFFFFF & ~CameraRig.LAYER_HUNTER_SELF
	nv_forward.shadow_caster_mask = 0xFFFFF & ~CameraRig.LAYER_HUNTER_SELF
	_setup_aura()


## Faint red glow on the ground around the feet (HunterStats "Aura"): a dim, shadowed spot light
## pointing straight down, so it pools on the floor and never leaks through walls. No orb.
func _setup_aura() -> void:
	aura_light.light_color = stats.aura_color
	aura_light.light_energy = stats.aura_light_energy
	aura_light.position = Vector3(0, stats.aura_light_height, 0)
	aura_light.rotation = Vector3(-PI * 0.5, 0, 0)  # straight down
	aura_light.spot_range = Vector2(stats.aura_radius, stats.aura_light_height).length() + 0.3
	aura_light.spot_angle = rad_to_deg(atan2(stats.aura_radius, stats.aura_light_height))
	aura_light.spot_angle_attenuation = stats.aura_falloff
	aura_light.spot_attenuation = 0.6
	aura_light.shadow_enabled = true
	aura_light.light_specular = 0.0
	aura_light.light_cull_mask = 0xFFFFF & ~CameraRig.LAYER_HUNTER_SELF  # light the floor, not its own body
	aura_light.shadow_caster_mask = 0xFFFFF & ~CameraRig.LAYER_HUNTER_SELF


## Night-vision lights are only on when the screen shows the hunter's eyes.
func set_night_vision(on: bool) -> void:
	nv_light.visible = on
	nv_forward.visible = on
	# its own aura light would flood the hunter's view red
	aura_light.visible = not on


func eye_height() -> float:
	return stats.eye_height


func hearing_multiplier() -> float:
	var m := stats.hearing_multiplier
	if _blood():
		m *= stats.blood_hear_mult
	return m


func wall_muffle() -> float:
	return stats.wall_muffle


var _monster_base_pos := Vector3.ZERO
## First-person / Watch POV: the camera sits at the model's eyes, so the body stays in its
## normal place. Looking down shows the current tall body under the lens. (The old
## fp_body_back_monster shift was only useful when the torso was hidden and just the legs drew.)
func set_fp_view(_on: bool) -> void:
	if monster:
		monster.position = _monster_base_pos


## on: this hunter is the local camera's first-person / AI-eyes target, so its body (and legs, when
## the camera hides that layer) sit on the hidden self-view layers. off: back on layer 1, fully
## visible to everyone else. NV / aura masks already exclude only those self-view layers.
func set_self_view(on: bool) -> void:
	if model == null:
		return
	var layer := SELF_RENDER_LAYER if on else 1
	for m in model.find_children("*", "VisualInstance3D", true, false):
		if m is GeometryInstance3D:
			(m as VisualInstance3D).layers = layer
	if on and monster:
		CameraRig.split_hunter_self_layers(monster, SELF_RENDER_LAYER, CameraRig.LAYER_HUNTER_LEGS, CameraRig.LAYER_HUNTER_HEAD, CameraRig.LAYER_HUNTER_ARMS)


func set_model_visible(v: bool) -> void:
	model.visible = v


## Ground-plane copy of a vector (y = 0).
static func flat3(v: Vector3) -> Vector3:
	return Vector3(v.x, 0.0, v.z)


## Unstooped momentum speed (m/s): ramps from start to max over momentum_ramp_time.
func momentum_speed() -> float:
	var t := clampf(momentum_time / maxf(0.01, stats.momentum_ramp_time), 0.0, 1.0)
	t = 1.0 - (1.0 - t) * (1.0 - t) if stats.momentum_ease_out else t
	return lerpf(stats.momentum_start_speed, stats.momentum_max_speed, t)


## Unstooped dash speed (m/s): start after the wind-up, then linear ramp to peak.
func dash_speed() -> float:
	return lerpf(stats.dash_start_speed, stats.dash_peak_speed, clampf(dash_elapsed / maxf(0.01, stats.dash_ramp_time), 0.0, 1.0))


## Non-dash ground speed (m/s): the momentum speed, raised toward stats.sprint_speed while sprinting.
func run_speed() -> float:
	var m := momentum_speed()
	var top := stats.sprint_speed
	if _blood():
		top *= stats.blood_speed_mult
		m *= stats.blood_speed_mult
	if sprint_boost <= 0.0:
		m = m
	else:
		m = maxf(m, lerpf(m, top, sprint_boost))
	if land_slow_left > 0.0:
		m *= stats.duct_drop_land_speed_scale
	if now() < heavy_slow_until:
		m *= HEAVY_AFTER_SLOW_MULT  # (Nov 27) 30% slower for a moment after a heavy swing fires
	return m


## Stoop scale: stoop_speed / base_speed (0.75 at defaults), or 1 when standing.
func stoop_scale() -> float:
	if not stooped or stats.stoop_speed <= 0.0:
		return 1.0
	return stats.stoop_speed / maxf(0.01, stats.base_speed)


## Stamina / sprint bookkeeping (item 33). Only plain running sprints: not the dash, a stun,
## an interaction, a vent grab or standing still.
func _update_stamina(delta: float, moving: bool) -> void:
	var can := want_sprint and moving and not stamina_locked and stamina > 0.0
	if can and not sprinting:
		sprint_count += 1
	sprinting = can
	if sprinting:
		var drain := stats.stamina_sprint_seconds
		if _blood():
			drain = drain / maxf(0.01, stats.blood_stamina_drain_mult)
		stamina = maxf(0.0, stamina - delta / maxf(0.1, drain))
		sprint_time += delta
		_since_sprint = 0.0
		sprint_boost = minf(1.0, sprint_boost + delta / maxf(0.01, stats.sprint_rampup))
		if stamina <= 0.0:
			stamina_locked = true
			stamina_lockouts += 1
			sprinting = false
			if world and world.has_method("log_event"):
				world.log_event("hunter", "stamina", "ran out of stamina", global_position)
	else:
		_since_sprint += delta
		sprint_boost = maxf(0.0, sprint_boost - delta / maxf(0.01, stats.sprint_rampdown))
		if _since_sprint >= stats.stamina_regen_delay:
			var refill := stats.stamina_refill_seconds
			if _blood():
				refill = refill / maxf(0.01, stats.blood_stamina_regen_mult)
			stamina = minf(1.0, stamina + delta / maxf(0.1, refill))
	if stamina_locked and stamina >= stats.stamina_unlock_frac:
		stamina_locked = false


## How far under the ceiling the eyes sit while climbing into / travelling in a duct.
const DUCT_EYE_BELOW_CEILING := 0.2


## True while the body is lifted toward / inside / dropping out of a ceiling duct.
func in_duct_view() -> bool:
	return duct_state != DuctState.IDLE or _duct_entry_started


## Hidden from other players while climbing into, traveling in, or warning inside a vent.
## False during the visible drop (DROPPING) and when on the floor. Does not change climb mechanics.
func concealed_in_duct() -> bool:
	if duct_state == DuctState.DROPPING:
		return false
	if _duct_entry_started or duct_state in [DuctState.ENTERING, DuctState.TRAVELING, DuctState.WARNING]:
		return true
	# Clients don't receive _duct_entry_started in snapshots; a climbing body is already off the floor.
	return duct_state == DuctState.IDLE and global_position.y > 0.5


## Caps a LOCAL eye offset (above global_position.y) so the eyes never rise through the ceiling
## while the body is up in a duct (the body itself is already at duct_height - 0.35 there).
func _duct_capped_eye(e: float) -> float:
	if not in_duct_view():
		return e
	return clampf(duct_height - DUCT_EYE_BELOW_CEILING - global_position.y, 0.05, e)


## Camera height for first-person: the model's real eyes (lower while stooping / winding up).
## A local offset added to global_position.y by the CameraRig - in a duct it is capped just under
## the ceiling (it used to add the eye height on top of the raised body: ~10.9 m on the airport).
func camera_eye_height() -> float:
	return _duct_capped_eye(monster.eye_height() if monster else stats.eye_height)


## Highest world Y the first-person camera may sit at right now (just under the duct ceiling).
func camera_max_y() -> float:
	return duct_height - DUCT_EYE_BELOW_CEILING if in_duct_view() else INF


## World-space origin of the hunter's sight rays (capped under the ceiling while in a duct).
func sight_eye() -> Vector3:
	return global_position + Vector3.UP * _duct_capped_eye(stats.eye_height)


func is_dashing() -> bool:
	return dash_state == DashState.DASHING


## Mouse / camera locked (player) and heading locked (AI) while the dash runs.
func heading_locked() -> bool:
	# Attacks (Nov 27): only the heavy charge-up locks the body (no turning, keeps its line and speed).
	# Light attacks never lock; once any swing fires (ACTIVE / RECOVER) the body turns freely again.
	return dash_state == DashState.DASHING or duct_state in [DuctState.WARNING, DuctState.DROPPING] \
		or heavy_charge_locked()


## Heavy charge-up: body heading and movement locked (mouse/camera stays free).
func heavy_charge_locked() -> bool:
	return attack_kind == AttackKind.HEAVY and attack_phase == AttackPhase.WINDUP


## Mouse-look lock for the camera: only the dash and the duct drop lock the view.
## Attacks no longer freeze the mouse (Nov 27); the body heading during a swing is unchanged.
func camera_locked() -> bool:
	return dash_state == DashState.DASHING or duct_state in [DuctState.WARNING, DuctState.DROPPING]


func dash_cooldown_left() -> float:
	return maxf(0.0, dash_ready_at - now())


func can_dash() -> bool:
	return dash_state == DashState.IDLE and stun_left <= 0.0 and now() >= dash_ready_at and not interacting \
		and attack_phase == AttackPhase.IDLE and duct_state == DuctState.IDLE


## The only way to start a dash (player Space / RMB / R1, or an AI decision). Uncancellable once accepted.
func request_dash() -> bool:
	if not can_dash():
		return false
	dash_state = DashState.WINDUP
	dash_timer = stats.dash_windup
	dash_ready_at = now() + stats.dash_cooldown * _cd_mult()
	_dash_hit.clear()
	momentum_time = 0.0
	dashes += 1
	# audible tell: everyone in range hears the wind-up (same hearing rules as any sound)
	SoundBus.emit_sound(global_position, stats.dash_tell_noise_radius, "windup", self)
	dash_triggered.emit()
	return true


func _end_dash(stunned := false) -> void:
	var was_dashing := dash_state == DashState.DASHING
	if was_dashing and brain and brain.has_method("on_dash_finished"):
		brain.on_dash_finished(stunned)
	dash_state = DashState.IDLE
	dash_timer = 0.0
	# a clean dash hands over at full passive momentum; a stun (or an unfinished wind-up) resets it
	momentum_time = stats.momentum_ramp_time if (was_dashing and not stunned and stats.dash_keeps_momentum) else 0.0


## Catch range right now (a little longer while dashing).
func catch_range_now() -> float:
	return stats.catch_range + (stats.dash_catch_range_bonus if is_dashing() else 0.0)


## LEGACY (range-based sight, replaced by light-based visibility below):
## func sight_range_for(s: Survivor) -> float:
## 	if s.exposed: return stats.exposed_sight_range            # 20 m
## 	if s.is_concealed(): return stats.under_cover_sight_range # 2.9 m
## 	var r := stats.night_vision_range                          # 12 m
## 	if s.crouching: r *= crouch_moving 0.7 / crouch_still 0.55
## 	if s.flashlight_on: r *= flashlight_sight_factor 1.1
## 	return r


## Survivor visibility from the hunter's point of view - the same rule for the AI hunter, the
## player hunter's view (World._update_visibility) and the HUD. NO range cap: the survivor is seen
## when (a) at least one sight ray from the hunter's eyes reaches their head / torso / hips and
## (b) the light actually falling on them (lamps when powered, panel glow, any other scene light,
## their own torch, the hunter's own night-vision lights), times the stance multipliers and the
## fraction of clear rays, reaches stats.visibility_threshold.
func can_see_actor(a: Actor) -> bool:
	if a == null:
		return false
	var s := a as Survivor
	if s == null:
		return has_line_of_sight(a.global_position)
	return visibility_of(s) >= stats.visibility_threshold


var _vis_cache := {}  # survivor instance id -> {t, val}
var _scene_lights: Array[Light3D] = []


## Perceived visibility (cached ~10x a second, per survivor; the view and the brain call this a lot).
func visibility_of(s: Survivor) -> float:
	var t: float = world.time if world else 0.0
	var id := s.get_instance_id()
	var c: Dictionary = _vis_cache.get(id, {})
	if not c.is_empty() and absf(t - float(c.t)) < 0.1:
		return float(c.val)
	var info := visibility_breakdown(s)
	var val := float(info.value)
	_vis_cache[id] = {"t": t, "val": val, "rays": float(info.rays)}
	return val


## Fraction of clear sight rays to `s` (same ~10 Hz cache as visibility_of).
func sight_fraction_of(s: Survivor) -> float:
	visibility_of(s)
	return float(_vis_cache[s.get_instance_id()].rays)


## Whether a survivor's BODY is drawn on the screen showing this hunter's eyes (World view).
## The AI rule (can_see_actor: light x stance >= visibility_threshold) decides detection, but the
## screen must not pop a body out of existence while its torch beam stays drawn (a floating
## flashlight 9-25 m away). On screen the real 3D lighting already makes dark bodies dark, so the
## body is drawn whenever a sight ray reaches it - except hidden under cover (concealed) or fully
## behind walls / doors, where it stays hidden exactly as before.
func body_visible_in_view(s: Survivor) -> bool:
	if can_see_actor(s):
		return true
	return sight_fraction_of(s) > 0.0 and not s.is_concealed()


## Full breakdown: {value, light, rays, mult, sources: {name: lux}} - used by the test / debug.
func visibility_breakdown(s: Survivor) -> Dictionary:
	var info := {"value": 0.0, "light": 0.0, "rays": 0.0, "mult": 1.0, "sources": {}}
	var rays := _sight_fraction(s)
	info.rays = rays
	if rays <= 0.0:
		return info
	var torso := s.global_position + Vector3.UP * (0.55 if s.crouching else 1.0)
	var src := {}
	var lux := 0.0
	# scene lights: ceiling / pole lamps (powered), panel glow and any other light in the airport
	for l in _lights():
		if not is_instance_valid(l):
			continue
		var e := _light_energy(l)
		if e <= 0.0:
			continue
		var v := e * _light_falloff(l, torso)
		if v > 0.002 and _light_reaches(l.global_position, torso):
			lux += v
			src[l.get_parent().name + "/" + l.name] = snappedf(v, 0.001)
	# the hunter's own night vision (always part of its senses, even when the screen is not its eyes)
	for l in [nv_light, nv_forward]:
		var v: float = stats.nv_light_energy * _light_falloff(l, torso)
		if v > 0.0:
			lux += v
			src["hunter_" + l.name] = snappedf(v, 0.001)
	# the survivor's torch: spill on themselves + glare when the beam points at the hunter's eyes
	if s.flashlight_on and s.flash_light:
		lux += stats.flashlight_spill
		src["torch_spill"] = stats.flashlight_spill
		var eye := sight_eye()
		var g: float = stats.flashlight_glare_mult * s.flash_light.light_energy * _light_falloff(s.flash_light, eye)
		if g > 0.0:
			lux += g
			src["torch_glare"] = snappedf(g, 0.001)
	var mult := 1.0
	if s.is_concealed():
		mult *= stats.concealed_visibility_mult
	elif s.crouching:
		mult *= stats.crouch_moving_visibility_mult if s.moving else stats.crouch_still_visibility_mult
	elif not s.moving:
		mult *= stats.still_visibility_mult
	var d := global_position.distance_to(s.global_position)
	var falloff := 1.0 / (1.0 + stats.distance_brightness_falloff * d)
	info.light = lux
	info.mult = mult
	info.sources = src
	info.value = lux * mult * rays * falloff
	return info


## Fraction (0..1) of sight rays from the hunter's eyes that reach the survivor's head / chest / hips.
## Walls, doors and low covers block rays (the cover the survivor is ducking under does not, so
## hiding is handled by concealed_visibility_mult).
func _sight_fraction(s: Survivor) -> float:
	var eye := sight_eye()
	var hs := [0.4, 0.65, 0.85] if s.crouching else [0.6, 1.1, 1.6]
	var space := get_world_3d().direct_space_state
	var exclude: Array[RID] = []
	var under: Node = s.cover_at(s.global_position) if s.crouching else null
	if under is CollisionObject3D:
		exclude.append((under as CollisionObject3D).get_rid())
	var clear := 0
	for h in hs:
		var q := PhysicsRayQueryParameters3D.create(eye, s.global_position + Vector3.UP * h, SIGHT_MASK | LAYER_COVER)
		q.exclude = exclude
		if space.intersect_ray(q).is_empty():
			clear += 1
	return float(clear) / float(hs.size())


func _lights() -> Array[Light3D]:
	if _scene_lights.is_empty() and world and world.airport:
		for n in world.airport.find_children("*", "Light3D", true, false):
			_scene_lights.append(n as Light3D)
	return _scene_lights


## Energy a scene light currently emits (lamps only when the power is on - they are hidden in the
## hunter's own view, so visibility can't be used for them).
func _light_energy(l: Light3D) -> float:
	if l.is_in_group("power_lights"):
		if not world.power_on:
			return 0.0
		var base: float = float(l.get_meta("base_energy")) if l.has_meta("base_energy") else l.light_energy
		return base * world.rules.powered_lamp_energy_scale
	return l.light_energy if l.is_visible_in_tree() else 0.0


## Godot's own light falloff (range window + distance decay + spot cone) for light `l` at `p`.
static func _light_falloff(l: Light3D, p: Vector3) -> float:
	var to := p - l.global_position
	var d := to.length()
	var rng := 0.0
	var decay := 1.0
	if l is OmniLight3D:
		rng = (l as OmniLight3D).omni_range
		decay = (l as OmniLight3D).omni_attenuation
	elif l is SpotLight3D:
		var sl := l as SpotLight3D
		rng = sl.spot_range
		decay = sl.spot_attenuation
	else:
		return 0.0
	if d >= rng:
		return 0.0
	var nd := d / rng
	nd = nd * nd
	nd = nd * nd
	var w := maxf(0.0, 1.0 - nd)
	var att := w * w * pow(maxf(d, 0.25), -decay)
	if l is SpotLight3D:
		var sl := l as SpotLight3D
		var c := (-l.global_basis.z).normalized().dot(to / maxf(d, 0.0001))
		var scos := cos(deg_to_rad(sl.spot_angle))
		if c <= scos:
			return 0.0
		var rim := maxf(0.0001, 1.0 - scos)
		att *= 1.0 - pow(maxf(0.0, 1.0 - (c - scos) / rim), sl.spot_angle_attenuation)
	return att


func _light_reaches(from: Vector3, to: Vector3) -> bool:
	var q := PhysicsRayQueryParameters3D.create(from, to, SIGHT_MASK)
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()


## Freshest scent node within smell range: {pos, age} or {}.
func smell() -> Dictionary:
	var rng := stats.smell_range * (stats.blood_detect_mult if _blood() else 1.0)
	return world.scent.freshest_near(global_position, rng, now(), stats.smell_max_age)


func stun(seconds: float, hit_pos: Vector3 = Vector3.INF) -> void:
	stun_left = seconds
	# Monster hit feedback: the only thing that hits the monster is a head-on wall / door crash at
	# dash speed (survivors have no weapons; the monster has no HP), so the number is the stun time.
	# Host-decided: the event is forwarded to clients by Net (floating number in World).
	if world and (not world.has_method("is_authority") or world.is_authority()):
		var p := hit_pos if hit_pos != Vector3.INF else global_position + Hunter.flat3(facing).normalized() * 1.2
		p.y = maxf(p.y, 0.0) + height * 0.75
		Game.events.emit_event("monster_hit", {"key": net_key, "text": "STUN %.1fs" % seconds, "pos": p})
	if _duct_entry_started and duct_state == DuctState.IDLE:
		_cancel_duct_entry()
		interact_progress = 0.0
		interacting = false
		interact_target = null
	if dash_state != DashState.IDLE:
		_end_dash(true)
	momentum_time = 0.0
	current_speed = 0.0
	wall_hits += 1
	SoundBus.emit_sound(global_position, stats.crash_noise_radius, "crash", self)


func _physics_process(delta: float) -> void:
	if world == null or world.run_over or world.net_waiting:
		velocity = Vector3.ZERO
		return
	if stun_left > 0.0:
		_update_stamina(delta, false)
		stun_left -= delta
		velocity = Vector3.ZERO
		current_speed = 0.0
		_update_visuals(delta)
		return
	if is_player:
		_read_player_input()
	elif net_driven:
		if net_cmd != null:
			net_cmd.apply_to(self)
	elif brain:
		brain.drive(delta)
	if net_driven:
		if not heading_locked() and look_heading.length() > 0.01:
			facing = look_heading  # a remote human turns with their mouse, like the local player
	elif not is_player:
		_turn_toward(look_heading, delta)
	if dash_state != DashState.IDLE:
		_update_stamina(delta, false)
		_process_dash(delta)
		return
	if land_slow_left > 0.0:
		land_slow_left -= delta
	if duct_state != DuctState.IDLE:
		_process_duct(delta)
		return
	if attack_phase != AttackPhase.IDLE:
		if _process_attack(delta):
			return

	if want_interact and process_interaction(delta, true, interact_choice):
		velocity = Vector3.ZERO
		momentum_time = 0.0
		current_speed = 0.0
		_update_visuals(delta)
		return
	elif not want_interact:
		process_interaction(delta, false, null)
	if _duct_entry_started and duct_state == DuctState.IDLE:
		_cancel_duct_entry()  # E released / range lost mid-climb: back on the floor, retry from 0
	if duct_state != DuctState.IDLE:
		# the hold just finished the climb this tick: stay up in the duct (falling through to the
		# ground movement below would snap the body back to y = 0 until the first duct move)
		velocity = Vector3.ZERO
		current_speed = 0.0
		_update_visuals(delta)
		return

	var dir := move_input
	dir.y = 0.0
	dir = dir.limit_length(1.0)
	_update_stoop(delta)
	if vent_grab_left > 0.0:
		_process_vent_grab(delta)
		return
	# moving at all (any of W/A/S/D for the player, any nonzero move intent for the AI) builds and
	# keeps momentum through turns / direction switches; only a full stop resets it
	var moving := dir.length() >= 0.1 and (is_player or throttle > 0.05)
	_update_stamina(delta, moving)
	if not moving:
		momentum_time = 0.0  # stopped entirely: momentum back to the start speed
	if dir.length() < 0.1:
		velocity = Vector3.ZERO
	else:
		var nd := dir.normalized()
		momentum_time += delta  # turning / changing direction never costs momentum
		var spd := run_speed() * throttle * stoop_scale()
		velocity = nd * spd * minf(1.0, dir.length() / 0.9)
	current_speed = velocity.length()
	if _try_bust_doors(velocity, delta, false):
		current_speed = velocity.length()
	move_and_slide()
	global_position.y = 0.0
	real_speed = Hunter.flat3(get_real_velocity()).length()
	update_stuck(delta, dir.length() > 0.1)
	if is_player:
		facing = world.camera_rig.forward_flat()  # hearing quadrants follow the camera
	_footsteps(delta, false)
	_update_visuals(delta)


## Wind-up (planted, can aim) then the locked straight-line dash. Cannot be cancelled.
func _process_dash(delta: float) -> void:
	dash_timer -= delta
	if dash_state == DashState.WINDUP:
		velocity = Vector3.ZERO
		current_speed = 0.0
		if is_player:
			facing = world.camera_rig.forward_flat()
		if dash_timer <= 0.0:
			dash_state = DashState.DASHING
			dash_timer = stats.dash_max_duration
			dash_elapsed = 0.0
			dash_distance = 0.0
			dash_dir = Hunter.flat3(facing).normalized()
			if dash_dir == Vector3.ZERO:
				dash_dir = Vector3.FORWARD
			dash_started.emit(dash_dir)
		_update_stoop(delta)
		_update_visuals(delta)
		return
	# DASHING: heading locked, input ignored; straight line until a wall, a catch or the time limit
	facing = dash_dir
	dash_elapsed += delta
	_update_stoop(delta)
	var spd := dash_speed() * stoop_scale()
	current_speed = spd
	# sub-stepped so a 30+ m/s dash can't tunnel through walls / doors or skip past the survivor
	var steps := maxi(1, ceili(spd * delta / maxf(0.05, stats.dash_substep)))
	var surv: Node3D = world.nearest_survivor(global_position) if world else null
	for _i in steps:
		var before := global_position
		velocity = dash_dir * spd / float(steps)
		var pre_vel := velocity
		_try_bust_doors(velocity * float(steps), delta / float(steps), true)
		move_and_slide()
		global_position.y = 0.0
		dash_distance += before.distance_to(global_position)
		if not world.run_over:
			for ss in _melee_targets():
				if ss == null or not is_instance_valid(ss):
					continue
				if _segment_dist(ss.global_position, before, global_position) <= catch_range_now():
					_try_dash_impact(ss)
		for i in range(get_slide_collision_count()):
			var n := get_slide_collision(i).get_normal()
			n.y = 0.0
			if n.length() > 0.01 and pre_vel.normalized().dot(n.normalized()) < stats.stun_head_on_dot:
				var secs := stats.stun_base_seconds + stats.stun_seconds_per_speed_factor * spd / stats.base_speed
				dash_wall_hits += 1
				velocity = Vector3.ZERO
				stun(clampf(secs, stats.stun_min_seconds, stats.stun_max_seconds), get_slide_collision(i).get_position())
				_update_visuals(delta)
				return
	velocity = dash_dir * spd
	_footsteps(delta, true)
	if dash_timer <= 0.0:
		_end_dash()
	_update_visuals(delta)


## Speed (m/s) at or above which a running monster busts a sealed wooden door (dash: always).
func bust_speed() -> float:
	return stats.sprint_speed * stats.door_bust_speed_frac


## Charging into a sealed WOODEN (boarded) door fast enough (or dashing) bursts it open this tick.
## Only doors we are moving into through the doorway count (not ones we brush past). Running costs
## some speed (stats.door_bust_speed_keep); no stun. Returns true when a door was busted.
func _try_bust_doors(vel: Vector3, delta: float, dashing: bool) -> bool:
	if Game.net.is_client_match():
		return false  # doors are the host's call; the snapshot opens them here
	var v := Hunter.flat3(vel)
	var spd := v.length()
	if spd < 0.1 or world == null:
		return false
	# real ground speed: velocity we ask for, capped by what we actually managed last tick (+ slack).
	# The doorway stoop slowdown (near every doorway) is not counted: it is the
	# charge speed that matters, otherwise a run at the cap would read 10.5 x 0.75 at the door.
	var unstoop := 1.0 / stoop_scale() if stooped and stoop_scale() > 0.0 else 1.0
	var eff := spd if dashing else minf(spd * unstoop, real_speed * unstoop + 0.75)
	if not dashing and eff < bust_speed():
		return false
	var hit := false
	for d in world.doors():
		if not d.can_bust():
			continue
		var depth_axis := Vector3(1, 0, 0) if d.size.x < d.size.z else Vector3(0, 0, 1)
		var lat_axis := Vector3(0, 0, 1) if d.size.x < d.size.z else Vector3(1, 0, 0)
		var half_w := maxf(d.size.x, d.size.z) * 0.5
		var half_d := minf(d.size.x, d.size.z) * 0.5
		var to_d := Hunter.flat3(d.global_position - global_position)
		if absf(to_d.dot(lat_axis)) > half_w + 0.2:
			continue
		var along := to_d.dot(depth_axis)
		if absf(along) > half_d + 0.45 + spd * delta + stats.door_bust_probe:
			continue
		if v.dot(depth_axis) * signf(along) < 0.5 * spd:
			continue  # not heading through it
		d.bust(self, v)
		door_busts += 1
		hit = true
		print("[door] bust %s at %.2f m/s (%s, threshold %.3f m/s) pos %s" % [d.name, eff, "dash" if dashing else "run", bust_speed(), d.global_position])
		if world.has_method("log_event"):
			world.log_event("hunter", "door", "charged through a wooden door at %.1f m/s" % eff, d.global_position)
	if hit and not dashing:
		_slow_after_bust()
	return hit


func _slow_after_bust() -> void:
	var keep := stats.door_bust_speed_keep
	if keep >= 1.0:
		return
	var m := maxf(stats.momentum_start_speed, momentum_speed() * keep)
	var t := clampf((m - stats.momentum_start_speed) / maxf(0.001, stats.momentum_max_speed - stats.momentum_start_speed), 0.0, 1.0)
	if stats.momentum_ease_out:
		t = 1.0 - sqrt(1.0 - t)
	momentum_time = t * stats.momentum_ramp_time
	velocity *= keep


# --------------------------------------------------------------------------- vent grab
## Where the monster could reach a survivor who is only part-way into a vent / crawl hole / crawl
## space: {"mouth": Vector3, "depth": float} for the opening nearest the monster within
## stats.vent_reach_depth of the survivor, or {} (not crawling under cover, or deeper than the reach
## = safe). Fully out the other side = not under cover, so only the normal catch range applies.
func vent_reach_info(s: Node3D = null) -> Dictionary:
	if s == null:
		s = world.nearest_survivor(global_position) if world else null
	if s == null or not s.has_method("cover_at") or s.cover_at(s.global_position) == null:
		return {}
	var sp := Hunter.flat3(s.global_position)
	var space := get_world_3d().direct_space_state
	var best := {}
	var best_hd := INF
	const DIRS := 24
	for i in DIRS:
		var a := TAU * float(i) / float(DIRS)
		var dv := Vector3(cos(a), 0.0, sin(a))
		var r := 0.1
		while r <= stats.vent_reach_depth + 0.001:
			var q := sp + dv * r
			if not _in_any_cover(q):
				# the opening: monster-standable floor (not a wall cell) and no wall between
				if world.nav.is_blocking(world.nav.tile(NavGrid.cell_of(q))):
					break
				var rq := PhysicsRayQueryParameters3D.create(sp + Vector3(0, 0.3, 0), q + Vector3(0, 0.3, 0), LAYER_WALL)
				if not space.intersect_ray(rq).is_empty():
					break
				var hd := Hunter.flat3(global_position).distance_to(q)
				if hd < best_hd:
					best_hd = hd
					best = {"mouth": q, "depth": r}
				break
			r += 0.1
	return best


func _in_any_cover(q: Vector3) -> bool:
	var q2 := Vector2(q.x, q.z)
	for c in world.covers:
		if (c.get_world_rect() as Rect2).has_point(q2):
			return true
	return false


## True when the monster stands at the mouth of the vent the survivor is part-way into.
func can_vent_grab() -> bool:
	if world == null or world.run_over or stun_left > 0.0 or dash_state != DashState.IDLE or vent_grab_left > 0.0 \
			or duct_state != DuctState.IDLE or attack_phase != AttackPhase.IDLE:
		return false
	var s: Node3D = world.nearest_survivor(global_position)
	if s == null or global_position.distance_to(s.global_position) > stats.vent_reach_depth + stats.vent_mouth_range + 0.5:
		return false
	var info := vent_reach_info(s)
	if info.is_empty():
		return false
	return Hunter.flat3(global_position).distance_to(info["mouth"]) <= stats.vent_mouth_range


## Start the reach (planted, short animation). World._physics_process calls this.
func start_vent_grab() -> void:
	var info := vent_reach_info()
	vent_grab_mouth = info.get("mouth", Vector3.INF)
	vent_grab_left = stats.vent_grab_time
	momentum_time = 0.0
	velocity = Vector3.ZERO
	current_speed = 0.0
	if vent_grab_mouth != Vector3.INF:
		var to := Hunter.flat3(vent_grab_mouth - global_position)
		if to.length() > 0.05 and not is_player:
			facing = to.normalized()
	print("[vent] grab started: survivor depth %.2f m, monster %.2f m from the mouth" % [info.get("depth", -1.0), Hunter.flat3(global_position).distance_to(vent_grab_mouth) if vent_grab_mouth != Vector3.INF else -1.0])


func _process_vent_grab(delta: float) -> void:
	velocity = Vector3.ZERO
	current_speed = 0.0
	vent_grab_left -= delta
	if vent_grab_left > 0.0:
		_update_visuals(delta)
		return
	vent_grab_left = 0.0
	# lands only if the survivor is still within reach (crawling deeper in time = escape)
	var s: Node3D = world.nearest_survivor(global_position)
	var info := vent_reach_info(s)
	if not info.is_empty() and Hunter.flat3(global_position).distance_to(info["mouth"]) <= stats.vent_mouth_range:
		vent_grabs += 1
		print("[vent] GRAB: hit the survivor %.2f m inside the opening" % info["depth"])
		if world.has_method("log_event"):
			world.log_event("hunter", "hit", "reached into the crawl space", s.global_position)
		if s.has_method("apply_damage"):
			s.apply_damage(_scaled_damage(stats.vent_grab_damage, "vent_grab"), self, "vent_grab", attack_token)
			attack_token += 1
			var kb := Hunter.flat3(s.global_position - global_position)
			if kb.length() > 0.01 and s.has_method("apply_knockback"):
				s.apply_knockback(kb, 4.0)
	else:
		vent_grab_misses += 1
		print("[vent] grab missed (survivor got deeper / out of reach)")
	_update_visuals(delta)


static func _segment_dist(p: Vector3, a: Vector3, b: Vector3) -> float:
	var ab := Vector2(b.x - a.x, b.z - a.z)
	var ap := Vector2(p.x - a.x, p.z - a.z)
	var t := clampf(ap.dot(ab) / maxf(ab.length_squared(), 0.000001), 0.0, 1.0)
	return (ap - ab * t).length()


## AI body turn: bounded rate toward the decided heading, no easing / drift.
func _turn_toward(heading: Vector3, delta: float) -> void:
	if heading_locked():
		return
	var hd := Hunter.flat3(heading)
	if hd.length() < 0.01:
		return
	hd = hd.normalized()
	var cur := Hunter.flat3(facing).normalized()
	var ang := cur.signed_angle_to(hd, Vector3.UP)
	var step := deg_to_rad(stats.ai_turn_rate_deg) * delta
	facing = cur.rotated(Vector3.UP, clampf(ang, -step, step)).normalized()


## Doorways are lower than the monster: switch to the stooped pose (static) near one it is
## too tall for. Collision is a 2 m capsule (horizontal-only movement), so it always fits.
func _update_stoop(_delta := 0.0) -> void:
	var need := false
	for d in world.doors():
		if height > d.size.y - 0.1:
			var edge := global_position.distance_to(d.global_position) - maxf(d.size.x, d.size.z) * 0.5
			if edge < stats.stoop_distance:
				need = true
				break
	if need != stooped:
		stooped = need
		monster.set_stooped(need)


func _footsteps(delta: float, dashing: bool) -> void:
	if velocity.length() > stats.base_speed * 0.1:
		_step_acc += velocity.length() * delta
		if _step_acc >= stats.step_distance:
			_step_acc = 0.0
			SoundBus.emit_sound(global_position, stats.dash_step_noise_radius if dashing else stats.step_noise_radius, "footstep", self)


func _update_visuals(delta: float) -> void:
	if is_player:
		model.rotation.y = atan2(-facing.x, -facing.z)
	elif facing.length() > 0.01:
		model.rotation.y = atan2(-facing.x, -facing.z)  # body faces exactly where the AI decided
	# wind-up tell (static model, no animation): eyes burn red and the aura flares
	var tell := dash_state != DashState.IDLE
	monster.set_tell(tell)
	aura_light.light_energy = stats.aura_light_energy * (stats.dash_tell_aura_boost if tell else 1.0)
	stun_fx.visible = stun_left > 0.0 and model.visible
	stun_fx.rotate_y(delta * stun_fx_spin_speed)
	speed_fx.visible = dash_state == DashState.DASHING and model.visible
	speed_fx.transparency = 0.3


## Procedural monster animation (MonsterModel.animate) every rendered frame; visual only.
func _process(delta: float) -> void:
	if monster == null or world == null or not monster.has_method("animate") or DisplayServer.get_name() == "headless":
		return
	monster.animate({
		"speed_ratio": current_speed / maxf(0.01, stats.base_speed) if dash_state != DashState.DASHING else 1.5,
		"windup": (1.0 - dash_timer / maxf(0.01, stats.dash_windup)) if dash_state == DashState.WINDUP else -1.0,
		"dashing": dash_state == DashState.DASHING and not world.run_over,
		"stunned": stun_left,
		"reach": (1.0 - vent_grab_left / maxf(0.01, stats.vent_grab_time)) if vent_grab_left > 0.0 else (1.0 if (world.run_over and world.result == "hunter" and vent_grabs > 0) else -1.0),
		"caught": world.run_over and world.result == "hunter",
		"attack_kind": attack_kind,
		"attack_phase": attack_phase,
		"attack_u": _attack_phase_u(),
		"duct": duct_state,
		"sprint_heavy": attack_kind == AttackKind.SPRINT_HEAVY,
	}, delta)


func _read_player_input() -> void:
	var cmd: RefCounted = InputCommand.from_keyboard(self)  # same command path as a remote player
	cmd.apply_to(self)
	Game.net.on_local_command(self, cmd)


## stats.monster_variant: swap the body in Model for the chosen variant (same shape/rig, only the
## materials differ). ORIGINAL keeps the scene's own MonsterModel.
func _apply_monster_variant() -> void:
	var v: int = stats.monster_variant
	var look := Game.look_override if Game.lobby_match else int(Game.setup.get("monster_look", -1))
	if look >= 0 and Game.worker_id < 0:
		v = look  # lobby / match setup "Monster look" (visual only)
	if v == HunterStats.MonsterVariant.ORIGINAL:
		return
	var path: String = MONSTER_SCENES.get(v, "")
	if path == "" or not ResourceLoader.exists(path):
		push_warning("monster variant scene missing: %s" % path)
		return
	var nm: MonsterModel = (load(path) as PackedScene).instantiate()
	var old := monster
	var parent := old.get_parent()
	var idx := old.get_index()
	nm.transform = old.transform
	parent.remove_child(old)
	old.queue_free()
	nm.name = "MonsterModel"
	parent.add_child(nm)
	parent.move_child(nm, idx)
	monster = nm


func apply_blood_moon_look(hunter_view: bool) -> void:
	if monster == null or stats == null:
		return
	if hunter_view and world != null and world.get("blood_moon"):
		monster.set_eye_glow(Color(1.0, 0.12, 0.08), stats.eye_glow_energy * stats.blood_eye_energy_mult, stats.eye_halo_size * 1.35, stats.eye_halo_min_px)
		if aura_light:
			aura_light.light_energy = stats.aura_light_energy * stats.blood_aura_mult
			aura_light.light_color = Color(0.85, 0.08, 0.06)
	else:
		monster.set_eye_glow(stats.eye_glow_color, stats.eye_glow_energy, stats.eye_halo_size, stats.eye_halo_min_px)
		if aura_light:
			aura_light.light_energy = stats.aura_light_energy
			aura_light.light_color = stats.aura_color if "aura_color" in stats else aura_light.light_color


func _blood() -> bool:
	return world != null and bool(world.get("blood_moon"))


func _cd_mult() -> float:
	return stats.blood_cooldown_mult if _blood() else 1.0


func _scaled_damage(base: float, kind: String) -> float:
	if not _blood():
		return base
	if kind == "sprint_heavy":
		return base * stats.blood_damage_mult * stats.blood_sprint_heavy_damage_mult
	if kind == "dash" or kind == "dash_impact":
		return base * stats.blood_dash_damage_mult
	if kind == "duct_crush" or kind == "duct_splash":
		return base  # crush is already a one-shot; splash must stay non-lethal from full HP
	return base * stats.blood_damage_mult


func is_attacking() -> bool:
	return attack_phase != AttackPhase.IDLE


func attack_cooldown_left(heavy := false) -> float:
	return maxf(0.0, attack_ready_at - now())


func can_attack() -> bool:
	return attack_phase == AttackPhase.IDLE and dash_state == DashState.IDLE and duct_state == DuctState.IDLE \
		and stun_left <= 0.0 and vent_grab_left <= 0.0 and not interacting and now() >= attack_ready_at


## Light (false) or heavy (true). Heavy while sprinting at speed becomes the grounded sprint-heavy.
func request_attack(heavy: bool) -> bool:
	if not can_attack():
		return false
	var kind := AttackKind.HEAVY if heavy else AttackKind.LIGHT
	var sprinting_heavy := heavy and sprinting and current_speed >= stats.sprint_speed * stats.sprint_heavy_min_speed_frac * (0.85 if _blood() else 1.0)
	# During Blood Moon sprint_speed is scaled; compare against unboosted fraction of current run cap.
	if heavy and sprinting and current_speed >= stats.sprint_heavy_min_speed_frac * (stats.sprint_speed * (stats.blood_speed_mult if _blood() else 1.0)):
		sprinting_heavy = true
	if sprinting_heavy:
		kind = AttackKind.SPRINT_HEAVY
	attack_kind = kind
	attack_phase = AttackPhase.WINDUP
	attack_timer = _atk(kind, "windup")
	attack_token += 1
	var noise := _atk(kind, "noise_radius")
	SoundBus.emit_sound(global_position, noise * 0.55, "windup", self)
	Game.events.emit_event("attack", {"key": net_key, "kind": kind, "phase": "windup"})
	return true


func _atk(kind: int, field: String) -> float:
	match kind:
		AttackKind.LIGHT:
			return float(stats.get("light_" + field))
		AttackKind.HEAVY:
			return float(stats.get("heavy_" + field))
		AttackKind.SPRINT_HEAVY:
			return float(stats.get("sprint_heavy_" + field))
	return 0.0


func _attack_phase_u() -> float:
	if attack_phase == AttackPhase.IDLE:
		return -1.0
	var dur := 0.2
	match attack_phase:
		AttackPhase.WINDUP: dur = _atk(attack_kind, "windup")
		AttackPhase.ACTIVE: dur = _atk(attack_kind, "active")
		AttackPhase.RECOVER: dur = _atk(attack_kind, "recover")
	return 1.0 - clampf(attack_timer / maxf(0.01, dur), 0.0, 1.0)


## Returns true if normal locomotion should be skipped (planted attack).
func _process_attack(delta: float) -> bool:
	attack_timer -= delta
	var planted := attack_kind != AttackKind.SPRINT_HEAVY or attack_phase == AttackPhase.RECOVER
	if attack_kind == AttackKind.SPRINT_HEAVY and attack_phase == AttackPhase.WINDUP:
		# Grounded: keep stride, carry momentum, dip into the swing — no freeze.
		var dir := Hunter.flat3(facing)
		if dir.length() < 0.01:
			dir = Vector3.FORWARD
		dir = dir.normalized()
		var spd := maxf(current_speed, run_speed()) * stats.sprint_heavy_windup_speed_keep
		velocity = dir * spd
		current_speed = spd
		_try_bust_doors(velocity, delta, false)
		move_and_slide()
		global_position.y = 0.0
		_footsteps(delta, false)
		planted = false
	elif attack_kind == AttackKind.SPRINT_HEAVY and attack_phase == AttackPhase.ACTIVE:
		var dir := Hunter.flat3(facing).normalized()
		var spd := current_speed * 0.7
		velocity = dir * spd
		current_speed = spd
		move_and_slide()
		global_position.y = 0.0
		planted = false
	elif heavy_charge_locked():
		# Heavy charge-up: locked to the facing line at the speed it had when the charge began;
		# no turning and no stopping (input ignored until the swing fires).
		var dir := Hunter.flat3(facing).normalized()
		velocity = dir * current_speed
		if current_speed > 0.05:
			_try_bust_doors(velocity, delta, false)
			move_and_slide()
			global_position.y = 0.0
			_footsteps(delta, false)
			planted = false
	else:
		# Light / heavy swing. Wind-up and strike carry the body along the move intent (W held /
		# AI chasing) at SWING_CARRY of its running speed, so a swing started on a moving survivor can
		# still connect (a planted wind-up let even a WALKING survivor step out of reach before the
		# strike). No move intent = planted, as before. Recovery is always planted.
		# (Nov 27) No more stopping dead: move intent carries the body through wind-up, strike AND
		# recovery; with no move intent the body coasts down (SWING_COAST_DECEL) instead of planting.
		var mv := Hunter.flat3(move_input).limit_length(1.0)
		var carry := mv.length() >= 0.1
		if carry:
			var spd := swing_carry_speed(mv.normalized(), run_speed() * SWING_CARRY * mv.length(),
				attack_timer if attack_phase == AttackPhase.WINDUP else 0.1)
			velocity = mv.normalized() * spd
			current_speed = spd
		else:
			var vdir := Hunter.flat3(velocity)
			if vdir.length() < 0.01:
				vdir = Hunter.flat3(facing)
			current_speed = move_toward(current_speed, 0.0, SWING_COAST_DECEL * delta)
			if attack_phase == AttackPhase.ACTIVE:  # slight follow-through step on a standing swing, not a hop
				vdir = Hunter.flat3(facing) if current_speed < 0.05 else vdir
				current_speed = maxf(current_speed, 1.6 if attack_kind == AttackKind.HEAVY else 0.8)
			velocity = vdir.normalized() * current_speed if vdir.length() > 0.01 else Vector3.ZERO
		if current_speed > 0.05:
			_try_bust_doors(velocity, delta, false)
			move_and_slide()
			global_position.y = 0.0
			_footsteps(delta, false)
			planted = false
	if is_player and not heading_locked():
		facing = world.camera_rig.forward_flat()
	if attack_timer <= 0.0:
		match attack_phase:
			AttackPhase.WINDUP:
				attack_phase = AttackPhase.ACTIVE
				attack_timer = _atk(attack_kind, "active")
				if attack_kind == AttackKind.HEAVY:
					heavy_slow_until = now() + HEAVY_AFTER_SLOW_SECS
				_resolve_attack_hits()
				SoundBus.emit_sound(global_position, _atk(attack_kind, "noise_radius"), "smash", self)
			AttackPhase.ACTIVE:
				attack_phase = AttackPhase.RECOVER
				attack_timer = _atk(attack_kind, "recover")
				# natural deceleration after the sprint-heavy follow-through
				if attack_kind == AttackKind.SPRINT_HEAVY:
					momentum_time = stats.momentum_ramp_time * 0.35
			AttackPhase.RECOVER:
				attack_ready_at = now() + _atk(attack_kind, "cooldown") * _cd_mult()
				attack_phase = AttackPhase.IDLE
				attack_kind = AttackKind.NONE
	_update_visuals(delta)
	return planted or attack_phase != AttackPhase.IDLE


## Swing carry speed along dir (capped at cap): keeps pace with the nearest survivor ahead and
## closes to ~1 m of it by the strike, so the carry never runs the monster through / past a
## standing target (which would put it behind the arc). No survivor ahead: the full cap.
func swing_carry_speed(dir: Vector3, cap: float, time_left: float) -> float:
	var best := INF
	var along := 0.0
	for ss in _melee_targets():
		if ss == null or not is_instance_valid(ss):
			continue
		var to := Hunter.flat3(ss.global_position - global_position)
		var d := to.length()
		if d > 6.0 or d < 0.01 or dir.angle_to(to / d) > deg_to_rad(70.0):
			continue
		if d < best:
			best = d
			along = Hunter.flat3(ss.velocity).dot(dir)
	if best == INF:
		return cap
	return clampf(along + (best - 1.0) / maxf(time_left, 0.05), 0.0, cap)


## Everything the monster's melee / dash / duct-drop can hit: the survivors plus any Test Range
## target dummies (group "melee_dummy"; they take damage like a survivor but never catch).
func _melee_targets() -> Array:
	var out: Array = world.survivors.duplicate() if world else []
	if is_inside_tree():
		out.append_array(get_tree().get_nodes_in_group("melee_dummy"))
	return out


func _resolve_attack_hits() -> void:
	var reach := _atk(attack_kind, "range")
	var arc := _atk(attack_kind, "arc_deg")
	var dmg := 0.0
	var kb := _atk(attack_kind, "knockback")
	var kind_name := "light"
	match attack_kind:
		AttackKind.LIGHT:
			dmg = _scaled_damage(stats.light_damage, "light")
			kind_name = "light"
		AttackKind.HEAVY:
			dmg = _scaled_damage(stats.heavy_damage, "heavy")
			kind_name = "heavy"
		AttackKind.SPRINT_HEAVY:
			dmg = _scaled_damage(stats.sprint_heavy_damage, "sprint_heavy")
			kind_name = "sprint_heavy"
	for ss in _melee_targets():
		if ss == null or not is_instance_valid(ss):
			continue
		if not _in_attack_arc(ss.global_position, reach, arc):
			continue
		if ss.has_method("apply_damage"):
			ss.apply_damage(dmg, self, kind_name, attack_token)
		if ss.has_method("apply_knockback"):
			var dir := Hunter.flat3(ss.global_position - global_position)
			if dir.length() < 0.01:
				dir = facing
			ss.apply_knockback(dir, kb)


func _in_attack_arc(pos: Vector3, reach: float, arc_deg: float) -> bool:
	var to := Hunter.flat3(pos - global_position)
	var d := to.length()
	if d > reach or d < 0.01:
		return d <= 0.35  # overlapping bodies still count
	var fwd := Hunter.flat3(facing)
	if fwd.length() < 0.01:
		fwd = Vector3.FORWARD
	return fwd.normalized().angle_to(to / d) <= deg_to_rad(arc_deg * 0.5)


func _try_dash_impact(ss: Node) -> void:
	var id := ss.get_instance_id()
	if _dash_hit.has(id):
		return
	_dash_hit[id] = true
	if ss.has_method("apply_damage"):
		ss.apply_damage(_scaled_damage(stats.dash_impact_damage, "dash"), self, "dash", attack_token)
	if ss.has_method("apply_knockback"):
		ss.apply_knockback(dash_dir if dash_dir.length() > 0.01 else facing, stats.dash_impact_knockback)
	attack_token += 1


func can_enter_duct() -> bool:
	if world == null or world.get("ducts") == null:
		return false
	if now() < duct_ready_at or duct_state != DuctState.IDLE or dash_state != DashState.IDLE:
		return false
	if stun_left > 0.0 or attack_phase != AttackPhase.IDLE or vent_grab_left > 0.0:
		return false
	return true


func begin_duct_entry(vent) -> void:
	if vent == null:
		return
	if not _duct_entry_started:
		_duct_entry_started = true
		SoundBus.emit_sound(vent.floor_point(), 14.0, "duct", self)
	duct_from = vent
	duct_height = vent.ceiling
	# Rise with the 2 s interact hold; do not switch duct_state until finish_duct_entry
	# or process_interaction would be skipped and the climb would never complete.
	var u := interact_fraction()
	global_position.y = lerpf(0.0, duct_height - 0.35, u * u)
	velocity = Vector3.ZERO
	current_speed = 0.0
	momentum_time = 0.0


## Abort a climb that never reached finish_duct_entry (released early, stunned, out of range).
func _cancel_duct_entry() -> void:
	_duct_entry_started = false
	global_position.y = 0.0
	velocity = Vector3.ZERO


func finish_duct_entry(vent) -> void:
	_duct_entry_started = false
	if vent == null:
		vent = duct_from
	if vent == null:
		_end_duct(false)
		return
	duct_from = vent
	duct_state = DuctState.TRAVELING
	duct_height = vent.ceiling
	global_position = Vector3(vent.global_position.x, duct_height - 0.35, vent.global_position.z)
	collision_mask = 0  # travel above the walls
	_duct_step_acc = 0.0
	_duct_exit_armed = false


func request_duct_exit() -> bool:
	if duct_state != DuctState.TRAVELING:
		return false
	var land := Vector3(global_position.x, 0.0, global_position.z)
	if world.nav:
		land = NavGrid.center(world.nav.nearest_walkable("hunter", NavGrid.cell_of(land)))
	duct_drop_pos = land
	duct_state = DuctState.WARNING
	var warn := stats.blood_duct_warning if _blood() else stats.duct_exit_warning
	duct_timer = warn
	var nv = world.ducts.nearest_vent(land, 8.0) if world.ducts else null
	if nv:
		nv.warn(warn)
	SoundBus.emit_sound(land, 30.0, "duct_warn", self)
	return true


func _process_duct(delta: float) -> void:
	match duct_state:
		DuctState.ENTERING:
			# The interact hold also counts entry; this keeps the body rising if entry was forced.
			duct_timer = maxf(0.0, duct_timer - delta)
			var u := 1.0 - clampf(duct_timer / maxf(0.01, stats.duct_entry_time), 0.0, 1.0)
			var dest_y := duct_height - 0.35
			global_position.y = lerpf(0.0, dest_y, u * u)
			velocity = Vector3.ZERO
			current_speed = 0.0
			_update_visuals(delta)
		DuctState.TRAVELING:
			var dir := move_input
			dir.y = 0.0
			dir = dir.limit_length(1.0)
			var spd := stats.duct_travel_speed * (stats.blood_duct_travel_mult if _blood() else 1.0)
			if dir.length() >= 0.1:
				if is_player:
					facing = world.camera_rig.forward_flat()
				elif dir.length() > 0.01:
					facing = dir.normalized()
				var nd := (facing if is_player and Hunter.flat3(facing).length() > 0.01 else dir).normalized()
				# prefer stick direction for both
				nd = dir.normalized()
				velocity = nd * spd
				current_speed = spd
				global_position += nd * spd * delta
			else:
				velocity = Vector3.ZERO
				current_speed = 0.0
			global_position.y = duct_height - 0.35  # up in the duct whether moving or not
			_duct_step_acc += delta
			if _duct_step_acc >= stats.duct_step_interval and dir.length() >= 0.1:
				_duct_step_acc = 0.0
				SoundBus.emit_sound(Vector3(global_position.x, 0.0, global_position.z), stats.duct_step_noise_radius, "duct", self)
			if not want_interact:
				_duct_exit_armed = true
			elif _duct_exit_armed:
				_duct_exit_armed = false
				request_duct_exit()
			_update_visuals(delta)
		DuctState.WARNING:
			velocity = Vector3.ZERO
			current_speed = 0.0
			duct_timer -= delta
			if duct_timer <= 0.0:
				duct_state = DuctState.DROPPING
				duct_timer = 0.28
			_update_visuals(delta)
		DuctState.DROPPING:
			duct_timer -= delta
			var u := 1.0 - clampf(duct_timer / 0.28, 0.0, 1.0)
			global_position = Vector3(duct_drop_pos.x, lerpf(duct_height - 0.35, 0.0, u * u), duct_drop_pos.z)
			if duct_timer <= 0.0:
				perform_duct_drop_attack(duct_drop_pos)
				_end_duct(true)
			_update_visuals(delta)


func _end_duct(_landed: bool) -> void:
	duct_state = DuctState.IDLE
	duct_timer = 0.0
	_duct_entry_started = false
	collision_mask = LAYER_WALL | LAYER_COVER | LAYER_DOOR
	global_position.y = 0.0
	velocity = Vector3.ZERO
	current_speed = 0.0
	duct_ready_at = now() + stats.duct_cooldown * _cd_mult()
	# No landing slow after a duct drop: the monster moves at full speed right after the crush
	# (the duct cooldown above is the only cost). Also clears any leftover slow on a cancelled entry.
	land_slow_left = 0.0


func perform_duct_drop_attack(land: Vector3) -> void:
	attack_token += 1
	SoundBus.emit_sound(land, 22.0, "smash", self)
	# Visual only: splash radius is the real landing impact area. Host event is forwarded to clients.
	Game.events.emit_event("duct_land", {"pos": land, "radius": stats.duct_drop_splash_radius, "inner": stats.duct_drop_direct_radius})
	if world == null:
		return
	for ss in _melee_targets():
		if ss == null or not is_instance_valid(ss):
			continue
		var dmg := duct_drop_damage_at(land, ss.global_position)
		if dmg <= 0.0:
			continue
		var kind := "duct_crush" if Hunter.flat3(ss.global_position - land).length() <= stats.duct_drop_direct_radius else "duct_splash"
		if ss.has_method("apply_damage"):
			ss.apply_damage(dmg, self, kind, attack_token)
		if ss.has_method("apply_knockback"):
			var dir := Hunter.flat3(ss.global_position - land)
			if dir.length() < 0.01:
				dir = Vector3.FORWARD
			ss.apply_knockback(dir, stats.duct_drop_knockback)


func duct_drop_damage_at(land: Vector3, target: Vector3) -> float:
	var d := Hunter.flat3(target - land).length()
	if d <= stats.duct_drop_direct_radius:
		return stats.duct_drop_direct_damage
	if d >= stats.duct_drop_splash_radius:
		return 0.0
	if not _drop_los(land, target):
		return 0.0
	var t := (d - stats.duct_drop_direct_radius) / maxf(0.01, stats.duct_drop_splash_radius - stats.duct_drop_direct_radius)
	return lerpf(stats.duct_drop_splash_max, stats.duct_drop_splash_min, t)


func _drop_los(land: Vector3, target: Vector3) -> bool:
	var space := get_world_3d().direct_space_state
	if space == null:
		return true
	var q := PhysicsRayQueryParameters3D.create(land + Vector3(0, 0.6, 0), target + Vector3(0, 0.8, 0), LAYER_WALL | LAYER_DOOR)
	q.exclude = [get_rid()]
	var hit := space.intersect_ray(q)
	return hit.is_empty()
