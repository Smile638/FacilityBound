@tool
extends Node3D
## Test Range target dummy (scenes/maps/test_range.tscn). Survivor-sized (capsule r 0.4, 1.8 m tall
## standing / 0.8 m crouched, from survivor_stats) with its hitbox drawn as a translucent capsule +
## floor ring. The monster's melee (light / heavy / sprint-heavy) and dash impacts hit it exactly like
## a survivor (Hunter._melee_targets). It takes the same damage, counts hits, shows HP, flashes, and
## resets after a few seconds - it never catches, never ends the round and is invisible to the AI.
## Host-authoritative: hits are decided on the host and sent to clients as a "dummy_hit" event.
## Moving dummies ping-pong between track_a and track_b (map-space) on the world clock, so every
## machine shows the same position; `velocity` is exposed for the swing carry / AI prediction.

enum Track { STATIC, WALK, RUN }

@export var label_text := "DUMMY"
@export var crouched := false
@export var track: Track = Track.STATIC
## Track ends in map space (only for WALK / RUN).
@export var track_a := Vector3.ZERO
@export var track_b := Vector3.ZERO
## Show the monster's point-blank sense readout (distance + SENSED / not) above the dummy.
@export var sense_readout := false
@export var survivor_stats: SurvivorStats = preload("res://balance/survivor_stats.tres")
## Seconds after the last hit (or after a knock-down) before it heals back to full.
@export var reset_after := 4.0

const RADIUS := 0.4
var health := 100.0
var hits := 0
var velocity := Vector3.ZERO
var caught := false  # never true: duck-types with Survivor for code that skips caught targets
var _last_hit_t := -100.0
var _down_t := -100.0
var _flash := 0.0
var _tokens := {}
var _label: Label3D
var _sense_label: Label3D
var _body_mat: StandardMaterial3D
var _body: MeshInstance3D


func _ready() -> void:
	add_to_group("melee_dummy")
	health = survivor_stats.max_health
	_build()
	if not Engine.is_editor_hint():
		if Game.events and not Game.events.event.is_connected(_on_game_event):
			Game.events.event.connect(_on_game_event)
		if track != Track.STATIC:
			global_position = track_a


func _exit_tree() -> void:
	if not Engine.is_editor_hint() and Game.events and Game.events.event.is_connected(_on_game_event):
		Game.events.event.disconnect(_on_game_event)


## Host (emitted locally) and clients (forwarded by Net): apply the hit if it names this dummy.
func _on_game_event(kind: String, data: Dictionary) -> void:
	if kind != "dummy_hit":
		return
	var w := _world()
	if w == null or w.airport == null or str(data.get("path", "")) != str(w.airport.get_path_to(self)):
		return
	show_hit(float(data.get("hp", health)))


func body_height() -> float:
	return survivor_stats.crouch_height if crouched else survivor_stats.stand_height


func _build() -> void:
	for c in get_children():
		if c.has_meta("dummy_part"):
			c.queue_free()
	var h := body_height()
	_body_mat = StandardMaterial3D.new()
	_body_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_body_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_body_mat.albedo_color = _base_color()
	_body_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_body = MeshInstance3D.new()
	var cap := CapsuleMesh.new()
	cap.radius = RADIUS
	cap.height = maxf(h, RADIUS * 2.0)
	_body.mesh = cap
	_body.material_override = _body_mat
	_body.position.y = cap.height * 0.5
	_part(_body)
	# solid core so it reads from far away, and a wire-like floor ring at the hitbox radius
	var core := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.08
	cm.bottom_radius = 0.08
	cm.height = h
	core.mesh = cm
	core.position.y = h * 0.5
	var core_mat := StandardMaterial3D.new()
	core_mat.albedo_color = Color(0.15, 0.15, 0.17)
	core.material_override = core_mat
	_part(core)
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = RADIUS - 0.035
	tm.outer_radius = RADIUS + 0.035
	ring.mesh = tm
	ring.scale = Vector3(1, 0.3, 1)
	ring.position.y = 0.03
	var ring_mat := StandardMaterial3D.new()
	ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring_mat.albedo_color = Color(1.0, 0.9, 0.2)
	ring.material_override = ring_mat
	_part(ring)
	_label = Label3D.new()
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.font_size = 40
	_label.outline_size = 10
	_label.pixel_size = 0.006
	_label.position.y = h + 0.55
	_label.modulate = Color(1, 1, 1)
	_part(_label)
	if sense_readout:
		_sense_label = Label3D.new()
		_sense_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		_sense_label.font_size = 34
		_sense_label.outline_size = 10
		_sense_label.pixel_size = 0.006
		_sense_label.position.y = h + 1.05
		_part(_sense_label)
	for m in find_children("*", "GeometryInstance3D", true, false):
		(m as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_refresh_label()


func _part(n: Node) -> void:
	n.set_meta("dummy_part", true)
	add_child(n)


func _base_color() -> Color:
	return Color(0.35, 0.75, 1.0, 0.32) if crouched else Color(1.0, 0.55, 0.15, 0.32)


func _world() -> Node:
	return Game.world if not Engine.is_editor_hint() else null


func _now() -> float:
	var w := _world()
	return float(w.time) if w else 0.0


func _refresh_label() -> void:
	if _label == null:
		return
	var down := health <= 0.0
	_label.text = "%s\n%s  ·  hits %d" % [label_text, "DOWN" if down else "HP %d" % roundi(health), hits]
	_label.modulate = Color(1.0, 0.35, 0.3) if down else Color(1, 1, 1)


## Same signature / rules as Survivor.apply_damage (one hit per swing token), minus the catch.
func apply_damage(amount: float, from: Node, kind: String, token: int = 0) -> bool:
	var w := _world()
	if w == null or amount <= 0.0 or health <= 0.0:
		return false
	if w.has_method("is_authority") and not w.is_authority():
		return false
	if token != 0:
		if _tokens.has(token):
			return false
		_tokens[token] = true
		if _tokens.size() > 64:
			_tokens.clear()
			_tokens[token] = true
	var hp := maxf(0.0, health - amount)
	var by := str(from.get("net_key")) if from != null and from.get("net_key") != null else ""
	Game.events.emit_event("dummy_hit", {"path": str(w.airport.get_path_to(self)), "by": by, "dmg": amount,
		"hp": hp, "kind": kind, "pos": global_position + Vector3(0, body_height() + 0.2, 0)})
	return hp <= 0.0


## Host and clients (via _on_game_event): show the hit.
func show_hit(hp: float) -> void:
	health = hp
	hits += 1
	_last_hit_t = _now()
	_flash = 1.0
	if health <= 0.0:
		_down_t = _now()
	_refresh_label()


func apply_knockback(_dir: Vector3, _force: float) -> void:
	pass  # bolted to the floor (moving dummies stay on their track)


func _physics_process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	var t := _now()
	if track != Track.STATIC:
		var spd := survivor_stats.walk_speed if track == Track.WALK else survivor_stats.run_speed
		var span := track_a.distance_to(track_b)
		if span > 0.1:
			var u := pingpong(t * spd / span, 1.0)
			var p := track_a.lerp(track_b, u)
			var prev := global_position
			global_position = Vector3(p.x, 0.0, p.z)
			velocity = (global_position - prev) / maxf(delta, 0.0001)
	if health < survivor_stats.max_health and t - _last_hit_t > reset_after:
		health = survivor_stats.max_health
		hits = 0
		_tokens.clear()
		_refresh_label()


func _process(delta: float) -> void:
	if Engine.is_editor_hint() or _body_mat == null:
		return
	_flash = maxf(0.0, _flash - delta * 4.0)
	var base := _base_color()
	if health <= 0.0:
		base = Color(0.6, 0.6, 0.6, 0.18)
	_body_mat.albedo_color = base.lerp(Color(1, 1, 1, 0.75), _flash)
	if _sense_label:
		_update_sense()


## Mirrors HunterBrain._point_blank: within POINT_BLANK_SENSE (flat), not concealed, and at least one
## sight ray from the monster's eyes reaches the body (walls / doors / low covers block).
func _update_sense() -> void:
	var w := _world()
	if w == null or w.hunter == null or not is_instance_valid(w.hunter):
		_sense_label.text = ""
		return
	var h: Node3D = w.hunter
	var flat := Vector2(h.global_position.x - global_position.x, h.global_position.z - global_position.z).length()
	var limit := float(HunterBrain.POINT_BLANK_SENSE)
	var clear := false
	if flat <= limit + 4.0 and h.has_method("sight_eye"):
		var eye: Vector3 = h.sight_eye()
		var space := get_world_3d().direct_space_state
		for y in ([0.4, 0.65] if crouched else [0.6, 1.1, 1.6]):
			var q := PhysicsRayQueryParameters3D.create(eye, global_position + Vector3(0, y, 0), Actor.SIGHT_MASK | Actor.LAYER_COVER)
			if space.intersect_ray(q).is_empty():
				clear = true
				break
	var sensed := flat <= limit and clear
	_sense_label.text = "%.1f m  ·  %s" % [flat, "POINT-BLANK: SENSED" if sensed else ("in range, ray blocked" if flat <= limit else "out of point-blank range (%.0f m)" % limit)]
	_sense_label.modulate = Color(0.4, 1.0, 0.45) if sensed else Color(0.85, 0.85, 0.85)
