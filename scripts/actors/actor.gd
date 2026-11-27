class_name Actor
extends CharacterBody3D
## Shared agent code: hearing (4-direction only), line of sight, path following, interactions.
## Both AI and player-controlled agents go through exactly the same senses.

const LAYER_WALL := 1
const LAYER_COVER := 2
const LAYER_DOOR := 4
const SIGHT_MASK := LAYER_WALL | LAYER_DOOR

signal heard_sound(quadrant: int, kind: String, close: bool)

var world: Node = null
var nav: NavGrid = null
var is_player := false
var side := "survivor"
## Item 42: network / roster key ("survivor", "survivor2", "hunter", ...); caught = out of play.
var net_key := ""
var caught := false
var facing := Vector3.RIGHT
var brain: Node = null
## Lobby / network (item 40): net_driven = the host drives this actor from a remote player's input
## commands (net_cmd); net_puppet = a client shows it from the host's snapshots (no local simulation).
const InputCommand := preload("res://scripts/net/input_command.gd")
var net_driven := false
var net_puppet := false
var net_cmd: RefCounted = null
var cmd_dash_seen := 0
var cmd_forward := false

# hearing
var heard: Array[Dictionary] = []
var quadrant_flash := [-100.0, -100.0, -100.0, -100.0]
var quadrant_kind := ["", "", "", ""]
## Whether the last sound heard in each quadrant was "close" (else mid range).
var quadrant_close := [false, false, false, false]

# path following
var path := PackedVector3Array()
var path_idx := 0
var path_goal := Vector3.ZERO

# interaction
var interact_target: Node = null
var interact_progress := 0.0
var interacting := false

## Moving less than this (metres) in a second while trying to move counts as stuck.
@export var stuck_distance := 0.4
var _stuck_timer := 0.0
var _stuck_ref := Vector3.ZERO
var stuck := false


func _init_actor(p_world: Node, p_player: bool) -> void:
	world = p_world
	nav = world.nav
	is_player = p_player
	add_to_group("listeners")
	collision_layer = 0
	motion_mode = CharacterBody3D.MOTION_MODE_FLOATING
	wall_min_slide_angle = 0.0


func now() -> float:
	return world.time if world else 0.0


## Overridden by Survivor / Hunter (read from their stats resource).
func eye_height() -> float:
	return 1.5


func hearing_multiplier() -> float:
	return 1.0


func wall_muffle() -> float:
	return 0.55


func opponent() -> Actor:
	return world.nearest_hunter(global_position) if side == "survivor" else world.nearest_survivor(global_position)


# --------------------------------------------------------------------------- senses
## Physics ray between eye heights (walls and closed doors block; low covers do not).
func has_line_of_sight(to: Vector3, from: Vector3 = Vector3.INF) -> bool:
	var origin := global_position if from == Vector3.INF else from
	var up := Vector3(0, eye_height(), 0)
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(origin + up, Vector3(to.x, 0.0, to.z) + up, SIGHT_MASK)
	q.collide_with_areas = false
	var hit := space.intersect_ray(q)
	return hit.is_empty()


## Called by SoundBus. The listener only learns a quadrant relative to its facing and
## whether it was close or mid range. Never the exact position.
func hear(pos: Vector3, radius: float, kind: String, source: Node) -> void:
	var d := SoundBus.flat(global_position).distance_to(SoundBus.flat(pos))
	var eff := radius * hearing_multiplier()
	if d > eff:
		return
	if not has_line_of_sight(pos):
		eff *= wall_muffle()  # walls muffle
	if d > eff:
		return
	var q := SoundBus.quadrant(global_position, facing, pos)
	var close: bool = d < eff * world.rules.hearing_close_fraction
	var ev := {
		"q": q,
		"dir": SoundBus.quadrant_vector(facing, q),
		"close": close,
		"kind": kind,
		"t": now(),
		"from": global_position,
		"opponent": source == opponent(),
	}
	heard.append(ev)
	while heard.size() > world.rules.hearing_memory_events:
		heard.pop_front()
	quadrant_flash[q] = now()
	quadrant_kind[q] = kind
	quadrant_close[q] = close
	heard_sound.emit(q, kind, close)


## Rough guess of where a heard sound came from: along the quadrant centre at a
## typical distance for "close" or "mid". Deliberately imprecise.
func guess_sound_position(ev: Dictionary, rng: RandomNumberGenerator) -> Vector3:
	var r: GameRules = world.rules
	var dist := rng.randf_range(r.guess_close_min, r.guess_close_max) if ev["close"] else rng.randf_range(r.guess_mid_min, r.guess_mid_max)
	var spread := deg_to_rad(r.guess_spread_deg)
	var dir: Vector3 = (ev["dir"] as Vector3).rotated(Vector3.UP, rng.randf_range(-spread, spread))
	var p: Vector3 = ev["from"] + dir * dist
	var c := nav.nearest_walkable(side, NavGrid.cell_of(p))
	return NavGrid.center(c)


func latest_heard(max_age: float, opponent_only: bool = true) -> Dictionary:
	for i in range(heard.size() - 1, -1, -1):
		var ev: Dictionary = heard[i]
		if now() - float(ev["t"]) > max_age:
			break
		if opponent_only and not ev["opponent"]:
			continue
		return ev
	return {}


# --------------------------------------------------------------------------- path following
func set_path_to(target: Vector3, extra: Dictionary = {}) -> bool:
	path = nav.find_path(side, global_position, target, extra)
	path_idx = 0
	path_goal = target
	return path.size() > 0


func clear_path() -> void:
	path = PackedVector3Array()
	path_idx = 0


func has_path() -> bool:
	return path_idx < path.size()


func path_remaining() -> float:
	if not has_path():
		return 0.0
	var total := global_position.distance_to(path[path_idx])
	for i in range(path_idx, path.size() - 1):
		total += path[i].distance_to(path[i + 1])
	return total


## Direction toward the next waypoint (advancing / skipping when possible).
func path_direction(reach: float = 0.6) -> Vector3:
	while has_path() and global_position.distance_to(path[path_idx]) <= reach:
		path_idx += 1
	if not has_path():
		return Vector3.ZERO
	# opportunistic skip of the next waypoint if the one after is directly reachable
	if path_idx + 1 < path.size() and nav.segment_clear(side, global_position, path[path_idx + 1]):
		path_idx += 1
	var d := path[path_idx] - global_position
	d.y = 0.0
	return d.normalized()


func next_waypoint() -> Vector3:
	return path[path_idx] if has_path() else global_position


func update_stuck(delta: float, wants_move: bool) -> void:
	_stuck_timer += delta
	if _stuck_timer >= 1.0:
		stuck = wants_move and global_position.distance_to(_stuck_ref) < stuck_distance
		_stuck_ref = global_position
		_stuck_timer = 0.0


# --------------------------------------------------------------------------- interaction
func nearest_interactable(include_blocked: bool = true) -> Node:
	var best: Node = null
	var best_d := INF
	for n in get_tree().get_nodes_in_group("interactables"):
		var d := _interact_distance_to(n)
		if d > n.interact_range():
			continue
		if n is Objective and (not n.active or n.done):
			continue
		if not include_blocked and not n.can_interact(self):
			continue
		# prefer things we can actually use
		if n.can_interact(self):
			d -= 1000.0
		if d < best_d:
			best_d = d
			best = n
	return best


## Distance used for interaction range checks. Interactables may define their own metric
## (ceiling vents measure horizontal distance only, since the climb lifts the hunter).
func _interact_distance_to(n: Node) -> float:
	if n.has_method("interact_distance"):
		return n.interact_distance(global_position)
	return global_position.distance_to(n.interact_point())


## Advance a hold-to-interact action. Returns true while interacting.
func process_interaction(delta: float, holding: bool, target: Node) -> bool:
	if Game.net.is_client_match():
		holding = false  # interactions are decided on the host (the client only sends "use held")
	if not holding or target == null or not is_instance_valid(target) or not target.can_interact(self) \
			or _interact_distance_to(target) > target.interact_range():
		interact_progress = 0.0
		interacting = false
		interact_target = null
		return false
	if target != interact_target:
		interact_target = target
		interact_progress = 0.0
	interacting = true
	interact_progress += delta
	target.interact_tick(self, delta)
	if interact_progress >= target.interact_duration(self):
		interact_progress = 0.0
		interacting = false
		interact_target = null
		target.interact_complete(self)
	return interacting


func interact_fraction() -> float:
	if interact_target == null:
		return 0.0
	return clampf(interact_progress / interact_target.interact_duration(self), 0.0, 1.0)
