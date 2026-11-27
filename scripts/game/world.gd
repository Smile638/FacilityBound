class_name World
extends Node3D
## Root of Game.tscn. Wires the placed nodes together and runs the match:
## mode setup, power / keycard / hack state, win conditions, lighting per viewer,
## heat-map sampling and the end-of-run learning update.
## Children (all editable in the scene): Map (the active map: Airport or Freight Depot), ScentTrail,
## Survivor, Hunter, CameraRig, WorldEnvironment (swapped per viewer: dark / powered / hunter
## night vision / spectate / reveal), HUD, DebugOverlay.
const DuctNetScript = preload("res://scripts/game/duct_network.gd")
const PulseScript = preload("res://scripts/ui/monster_heartbeat_pulse.gd")
const WallBlockScript = preload("res://scripts/props/wall_block.gd")
const CoverPropScript = preload("res://scripts/props/cover_prop.gd")
const DuctLandBurstScript = preload("res://scripts/game/duct_land_burst.gd")

signal run_finished(result: String, info: Dictionary)

@export var rules: GameRules = preload("res://balance/game_rules.tres")
@export var props: PropStats = preload("res://balance/prop_stats.tres")

@onready var airport: Airport = $Map
@onready var scent: ScentTrail = $ScentTrail
## The FOCUS survivor / hunter: this machine's own actor of that side, else the first one still in
## play (item 42). HUD, camera, viewer lighting and sounds use these; rules / brains use the rosters.
## A side with nobody in it keeps its scene node "benched" (hidden, disabled, off the map).
@onready var survivor: Survivor = $Survivor
@onready var hunter: Hunter = $Hunter
## Item 42 rosters: actors still in play (caught survivors leave `survivors`).
var survivors: Array = []
var hunters: Array = []
var all_survivors: Array = []
var escaped_count := 0
var escaped_exit := ""
## AI survivors reserve an objective so 4 teammates don't all run to the same panel.
var _ai_claims := {}
var blood_moon := false
var blood_moon_warned := false
## Blood Moon, monster view only: beat-stamped frozen heartbeat dots (exact world pos at the beat).
var heartbeat_pulses: Array = []  # {pos, t, key, fade}
var _hb_beat_acc := {}  # survivor net_key -> seconds since last beat
var _pulse_nodes: Array = []
var actors_by_key := {}
@onready var camera_rig: CameraRig = $CameraRig
@onready var world_env: WorldEnvironment = $WorldEnvironment
@onready var vignette: ColorRect = get_node_or_null("Vignette/Rect")
@onready var hud: Node = $HUD

var nav: NavGrid
var ducts
var time := 0.0
var power_on := false
var hacks_done := 0
var run_over := false
var result := ""
var result_info: Dictionary = {}
var objectives: Array[Objective] = []
var _doors: Array[Door] = []
## LowCover nodes of the airport (hiding limit bookkeeping).
var covers: Array[Node] = []
var _checked: Dictionary = {}
var _heat_acc := 0.0
var _restart_at := -1.0
var _spectate_follow := 0  # 0 survivor, 1 hunter, 2 overview
var rng := RandomNumberGenerator.new()
## Run timeline for the post-game reflection: {t, side, kind, text, pos, zone, goal?}.
var timeline: Array[Dictionary] = []
## Latest reflections of this run (shown on the end screen).
var reflections: Array = []
var _zones: Array = []
## Hunter spawn markers nearer than this (m, ground plane) to the survivor entrance are not used.
const MIN_HUNTER_SPAWN_DIST := 40.0
## Extra survivors (lobby 2-4) stand on these offsets around the fixed entrance spot (1.5 m apart).
const ENTRANCE_HUDDLE: Array[Vector3] = [Vector3(1.5, 0, 0), Vector3(-1.5, 0, 0), Vector3(0, 0, 1.5), Vector3(0, 0, -1.5), Vector3(1.5, 0, 1.5), Vector3(-1.5, 0, 1.5), Vector3(1.5, 0, -1.5), Vector3(-1.5, 0, -1.5)]


## Map selection (Game.map_id): replace the placed Map child with the selected map scene
## before the @onready lookups run. Every map uses the Airport script (size_tiles / tile_size),
## so the rest of the game (nav grid, lights, zones, spawns) works the same on any map.
## Maps are loaded by path here, not preloaded on this script: preloading both map PackedScenes
## made LoadingScreen's parallel game.tscn + map request hang the ResourceLoader forever.
func _enter_tree() -> void:
	var cur := get_node_or_null("Map")
	if cur == null:
		cur = get_node_or_null("Airport")
	var want: String = Game.map_scene_path()
	if cur == null or cur.scene_file_path == want:
		if cur and cur.name != "Map":
			cur.name = "Map"
		return
	var ps := load(want) as PackedScene
	if ps == null:
		push_warning("map %s missing, staying on the current map" % want)
		return
	var nm := ps.instantiate()
	var idx := cur.get_index()
	remove_child(cur)
	cur.free()
	nm.name = "Map"
	add_child(nm)
	move_child(nm, idx)


func _ready() -> void:
	# authoring tools (e.g. the screenshot helpers) can pin the layout/spawns with a fixed seed
	if Engine.has_meta("aih_seed"):
		rng.seed = int(Engine.get_meta("aih_seed"))
	elif Game.lobby_match and Game.match_seed != 0:
		rng.seed = Game.match_seed  # lobby: the host's seed -> every machine builds the same layout
	else:
		rng.randomize()
	Game.world = self
	LearningMemory.use_map(Game.map_id)
	LearningMemory.configure(airport.size_px())
	LearningMemory.begin_run()
	nav = NavGrid.new()
	nav.build(airport, props)
	_nudge_placed_items_out_of_walls()
	ducts = DuctNetScript.new()
	add_child(ducts)
	ducts.setup(self)
	for d in get_tree().get_nodes_in_group("doors"):
		if airport.is_ancestor_of(d):
			d.world = self
			_doors.append(d)
	for c in get_tree().get_nodes_in_group("nav_cover"):
		if airport.is_ancestor_of(c):
			covers.append(c)
	for o in get_tree().get_nodes_in_group("objectives"):
		if airport.is_ancestor_of(o):
			o.world = self
			objectives.append(o)
	if Game.lobby_match and Game.match_seed != 0:
		seed(Game.match_seed)  # Array.shuffle in the spot picks uses the global RNG
	_pick_active_spots()
	scent.world = self

	var s_spawn := _survivor_entrance()
	var h_spawn := _pick_hunter_spawn(s_spawn)
	_spawn_roster(s_spawn, h_spawn)
	_apply_net_roles()
	update_survivor_nav()
	_apply_lighting()
	camera_rig.map_center = map_center()
	if Game.is_spectate() and Game.spectate_follow_pref >= 0:
		_spectate_follow = clampi(Game.spectate_follow_pref, 0, 2)
	_update_camera_mode()
	Game.reveal_changed.connect(func(_on: bool) -> void: _apply_lighting())
	if hud.has_method("setup"):
		hud.setup(self)
	Game.events.event.connect(_on_game_event)
	if Game.lobby_match:
		# lobby match: everything holds still until every player's machine has loaded the map
		net_waiting = true
		Game.net.report_loaded(self)



## After nav.build: push panels, terminals, keycards and loose CoverProp clutter out of
## painted walls / fuselage so they never spawn behind or inside a wall (Airport and Freight
## Depot). LowCover crawl spaces (including Freight Depot concrete-wall holes) stay put.
## Ceiling vents are placed later on walkable indoor floors.
func _nudge_placed_items_out_of_walls() -> void:
	var wall_rects: Array[Rect2] = []
	for n in get_tree().get_nodes_in_group("nav_blocker"):
		if airport.is_ancestor_of(n) and n.get_script() == WallBlockScript and n.has_method("get_world_rect"):
			wall_rects.append(n.get_world_rect())
	if wall_rects.is_empty():
		return
	for o in get_tree().get_nodes_in_group("objectives"):
		if airport.is_ancestor_of(o) and o is Node3D:
			_nudge_point_out_of_walls(o, wall_rects)
	var covers_moved := false
	for n in get_tree().get_nodes_in_group("nav_cover"):
		if airport.is_ancestor_of(n) and n.get_script() == CoverPropScript:
			if _nudge_point_out_of_walls(n, wall_rects):
				covers_moved = true
	for n in get_tree().get_nodes_in_group("nav_blocker"):
		if airport.is_ancestor_of(n) and n.get_script() == CoverPropScript:
			if _nudge_point_out_of_walls(n, wall_rects):
				covers_moved = true
	if covers_moved:
		nav.build(airport, props)


func _point_in_wall_rects(xz: Vector2, rects: Array[Rect2]) -> bool:
	for r in rects:
		if r.has_point(xz):
			return true
	return false


func _nudge_point_out_of_walls(n: Node3D, rects: Array[Rect2]) -> bool:
	var p: Vector3 = n.global_position
	var xz := Vector2(p.x, p.z)
	var c := NavGrid.cell_of(p)
	var in_wall := _point_in_wall_rects(xz, rects)
	if not in_wall:
		var ctr := NavGrid.center(c)
		var tile := nav.tile(c)
		in_wall = (tile == NavGrid.WALL or tile == NavGrid.FUSELAGE) and _point_in_wall_rects(Vector2(ctr.x, ctr.z), rects)
	if not in_wall:
		return false
	var dest_c := nav.nearest_walkable("survivor", c, 10)
	if not nav.is_walkable("survivor", dest_c):
		dest_c = nav.nearest_walkable("survivor", c, 16)
	if not nav.is_walkable("survivor", dest_c):
		return false
	var dest := NavGrid.center(dest_c)
	if _point_in_wall_rects(Vector2(dest.x, dest.z), rects):
		return false
	n.global_position = Vector3(dest.x, p.y, dest.z)
	return true


# --------------------------------------------------------------------------- roster (item 42)
## Classic (outside the lobby, training, watch): exactly the scene's Survivor + Hunter, as before.
## Lobby: Game.match_roster keys ("survivor", "survivor2", "hunter", ...). The first of each side is
## the scene node; extras are instanced from the same prefab. Spawns: the usual pick for the first of
## each side, then other markers of that group, then spots offset around them when markers run out.
func _spawn_roster(s_spawn: Vector3, h_spawn: Vector3) -> void:
	var keys: Array = Game.match_roster if (Game.lobby_match or Game.match_roster.size() > 0) else ["survivor", "hunter"]
	var s_keys: Array = keys.filter(func(k: String) -> bool: return k.begins_with("survivor"))
	var h_keys: Array = keys.filter(func(k: String) -> bool: return k.begins_with("hunter"))
	var s_pts := _spawn_points("survivor_spawn", s_spawn, s_keys.size(), "survivor")
	var h_pts := _spawn_points("hunter_spawn", h_spawn, h_keys.size(), "hunter")
	for side_keys in [[s_keys, s_pts, survivor], [h_keys, h_pts, hunter]]:
		var ks: Array = side_keys[0]
		var first: Actor = side_keys[2]
		if ks.is_empty():
			first.setup(self, false, side_keys[1][0] if not side_keys[1].is_empty() else map_center())
			first.net_key = first.side
			_bench(first)
			continue
		for i in ks.size():
			var a: Actor = first
			if i > 0:
				a = (load(first.scene_file_path) as PackedScene).instantiate()
				a.name = "%s%d" % [first.name, i + 1]
				add_child(a)
			a.net_key = ks[i]
			var mine := false
			if Game.lobby_match:
				mine = ks[i] == Game.local_key
			elif Game.match_roster.is_empty():
				mine = Game.player_is_survivor() if a == survivor else Game.player_is_hunter()
			a.setup(self, mine, side_keys[1][i])
			actors_by_key[ks[i]] = a
			if a is Survivor:
				survivors.append(a)
				all_survivors.append(a)
			else:
				hunters.append(a)
	_refocus()


func _spawn_points(group: String, first: Vector3, n: int, kind: String) -> Array:
	var out: Array = [first]
	if n <= 1:
		return out
	if kind == "survivor":
		# 2-4 survivors: a tight huddle on open floor around the one entrance spot, never other rooms
		for off in ENTRANCE_HUDDLE:
			if out.size() >= n:
				break
			if _spawn_floor_ok(first + off):
				out.append(first + off)
		var k := 0
		while out.size() < n:
			out.append(first + ENTRANCE_HUDDLE[k % ENTRANCE_HUDDLE.size()] * 0.5)
			k += 1
		return out
	var markers: Array = []
	for m in get_tree().get_nodes_in_group(group):
		if airport.is_ancestor_of(m) and m.global_position.distance_to(first) > 0.5:
			markers.append(m.global_position)
	markers.sort_custom(func(a: Vector3, b: Vector3) -> bool: return a.x < b.x or (a.x == b.x and a.z < b.z))
	for i in range(1, n):
		if not markers.is_empty():
			out.append(markers.pop_at(rng.randi() % markers.size()))
			continue
		var base: Vector3 = out[(i - 1) % out.size()]
		var ang := float(i) * 2.39996
		var c := nav.nearest_walkable(kind, NavGrid.cell_of(base + Vector3(cos(ang), 0.0, sin(ang)) * 1.6))
		out.append(NavGrid.center(c))
	return out


## Open floor tile (no wall, cover, door or prop) at p. Reads the rasterised tiles: the A* solids
## are not filled yet while the roster spawns.
func _spawn_floor_ok(p: Vector3) -> bool:
	var t: int = nav.tile(NavGrid.cell_of(p))
	return t == NavGrid.FLOOR_OUT or t == NavGrid.FLOOR_IN


## Out of the match: hidden, not processed, deaf, far below the map (keeps old code paths non-null).
func _bench(a: Actor) -> void:
	a.caught = true
	a.remove_from_group("listeners")
	a.visible = false
	a.process_mode = Node.PROCESS_MODE_DISABLED
	a.global_position = Vector3(0.0, -200.0, 0.0)


## Focus refs follow this machine's actor, else the first actor still in play.
func _refocus() -> void:
	var mine: Actor = actors_by_key.get(Game.local_key) if Game.lobby_match and Game.local_key != "" else null
	if mine is Survivor and not mine.caught:
		survivor = mine
	elif not survivors.is_empty() and (survivor == null or survivor.caught or not survivors.has(survivor)):
		survivor = survivors[0]
	if mine is Hunter:
		hunter = mine
	elif not hunters.is_empty() and not hunters.has(hunter):
		hunter = hunters[0]


## One survivor vs one monster: the old rules + the learning memory (training, watch, 1v1 lobby).
func is_classic() -> bool:
	return all_survivors.size() == 1 and hunters.size() == 1


func actor_by_key(key: String) -> Actor:
	return actors_by_key.get(key)


## Every actor of the match (caught survivors included: they keep their key for the network).
func all_actors() -> Array:
	return all_survivors + hunters


func nearest_survivor(from: Vector3) -> Actor:
	var best: Actor = null
	var bd := INF
	for a in survivors:
		var d: float = from.distance_squared_to(a.global_position)
		if d < bd:
			bd = d
			best = a
	return best if best else survivor


func nearest_hunter(from: Vector3) -> Actor:
	var best: Actor = null
	var bd := INF
	for a in hunters:
		var d: float = from.distance_squared_to(a.global_position)
		if d < bd:
			bd = d
			best = a
	return best if best else hunter


# --------------------------------------------------------------------------- lobby / network roles (item 40)
## Game.net_roles side -> local (this machine's human) | ai (brain) | remote (host: a client's inputs
## drive it) | puppet (client: positions come from the host's snapshots). Empty = old single-player rules.
var net_waiting := false
func _apply_net_roles() -> void:
	if not Game.lobby_match:
		return
	for a in all_actors():
		var role := str(Game.net_roles.get(a.net_key, "ai"))
		if role in ["remote", "puppet"] and a is Hunter and a.brain_node and a.dash_started.is_connected(a.brain_node._on_dash_started):
			a.dash_started.disconnect(a.brain_node._on_dash_started)  # the unused brain stays out of it (AI takeover re-runs setup)
		match role:
			"remote":
				a.brain = null
				a.net_driven = true
			"puppet":
				a.brain = null
				a.net_puppet = true
				a.set_physics_process(false)


func net_go() -> void:
	net_waiting = false


## Outcome logic (catches, time-up, objectives, doors) runs only on the host machine.
func is_authority() -> bool:
	return not Game.net.is_client_match()


## Central event bus -> HUD (the network layer listens on the same bus).
func _on_game_event(kind: String, data: Dictionary) -> void:
	if kind == "announce" and hud.has_method("announce"):
		hud.announce(str(data.get("text", "")))
	if kind == "blood_moon" and bool(data.get("on", true)):
		if not blood_moon:
			blood_moon = true
			_apply_lighting()
			if hud.has_method("on_blood_moon"):
				hud.on_blood_moon()
	if kind == "heartbeat_pulse" and data.has("pos"):
		_accept_heartbeat_pulse(data)
	if kind == "hurt" and data.has("key"):
		var a = actor_by_key(str(data["key"]))
		if a is Survivor and data.has("hp"):
			a.health = float(data["hp"])
			a.last_hurt_time = time
			a.last_hurt_kind = str(data.get("kind", ""))
	if kind == "duct_land" and data.get("pos") is Vector3:
		DuctLandBurstScript.spawn(self, data["pos"], float(data.get("radius", 2.3)))


func _exit_tree() -> void:
	if Game.world == self:
		Game.world = null
	if Game.events.event.is_connected(_on_game_event):
		Game.events.event.disconnect(_on_game_event)


func _pick_active_spots() -> void:
	var keys: Array[Objective] = []
	var panels: Array[Objective] = []
	for o in objectives:
		match o.kind:
			Objective.Kind.KEYCARD:
				if o.can_be_active:
					keys.append(o)
				o.active = false
			Objective.Kind.PANEL:
				if o.can_be_active:
					panels.append(o)
				o.active = false
			_:
				o.active = true
	_pick_power_rooms()
	keys.shuffle()
	panels.shuffle()
	for i in range(mini(rules.active_keycards, keys.size())):
		keys[i].active = true
	for i in range(mini(rules.active_panels, panels.size())):
		panels[i].active = true
	# item 43: more hacks required than panels actually live would make the exit impossible
	rules.hacks_required = mini(rules.hacks_required, mini(rules.active_panels, panels.size()))


## Power rooms (Freight Depot): which breakers are live this match. No room breakers = no-op.
var active_power_rooms: PackedStringArray = []
func _pick_power_rooms() -> void:
	var by_room := {}
	for o in objectives:
		if o.kind == Objective.Kind.BREAKER and o.room != "":
			o.active = false
			o.discovered = false
			if o.can_be_active:
				if not by_room.has(o.room):
					by_room[o.room] = []
				by_room[o.room].append(o)
	if by_room.is_empty():
		return
	var rooms: Array = by_room.keys()
	rooms.sort()
	active_power_rooms = []
	if rules.breaker_mode == "per_breaker":
		var pool: Array = []
		for r in rooms:
			pool.append_array(by_room[r])
		pool.shuffle()
		for i in range(mini(rules.active_breakers, pool.size())):
			pool[i].active = true
			if not active_power_rooms.has(pool[i].room):
				active_power_rooms.append(pool[i].room)
	else:
		var pick: String = rooms[randi() % rooms.size()]
		for o in by_room[pick]:
			o.active = true
		active_power_rooms.append(pick)
	for pr in get_tree().get_nodes_in_group("power_rooms"):
		if airport.is_ancestor_of(pr):
			pr.set_active(active_power_rooms.has(pr.room_id))
	print("[power] breaker mode %s: live room(s) %s" % [rules.breaker_mode, ", ".join(active_power_rooms)])


## Every breaker spot in a power room (live or not): what the AIs know about the map's power rooms.
func breaker_spots() -> Array[Objective]:
	var out: Array[Objective] = []
	for o in objectives:
		if o.kind == Objective.Kind.BREAKER:
			out.append(o)
	return out


## Survivors always start at the map's one fixed entrance spot: the first marker (by name) in group
## survivor_spawn (Map/Spawns/SurvivorEntrance). Never randomised; extra survivors huddle around it.
func _survivor_entrance() -> Vector3:
	var markers := _map_markers("survivor_spawn")
	if markers.is_empty():
		return map_center()
	return markers[0].global_position


## The monster starts at one of the map's variable hunter_spawn markers (three per map, in separate
## sectors far from the entrance), picked with the world rng: the lobby seed keeps every machine on
## the same pick, single player re-rolls each match. Markers closer than MIN_HUNTER_SPAWN_DIST to
## the survivor entrance are skipped unless nothing else is left.
func _pick_hunter_spawn(away_from: Vector3) -> Vector3:
	var markers := _map_markers("hunter_spawn")
	if markers.is_empty():
		return map_center()
	var far: Array[Node3D] = markers.filter(func(m: Node3D) -> bool: return Vector2(m.global_position.x - away_from.x, m.global_position.z - away_from.z).length() >= MIN_HUNTER_SPAWN_DIST)
	if far.is_empty():
		far = markers
	return far[rng.randi() % far.size()].global_position


## Markers of a spawn group inside this map, sorted by node name (stable on every machine).
func _map_markers(group: String) -> Array[Node3D]:
	var markers: Array[Node3D] = []
	for m in get_tree().get_nodes_in_group(group):
		if m is Node3D and airport.is_ancestor_of(m):
			markers.append(m)
	markers.sort_custom(func(a: Node3D, b: Node3D) -> bool: return String(a.name) < String(b.name))
	return markers


# --------------------------------------------------------------------------- queries
func breakers() -> Array[Objective]:
	var out: Array[Objective] = []
	for o in objectives:
		if o.kind == Objective.Kind.BREAKER and o.active:
			out.append(o)
	return out


func exits() -> Array[Door]:
	var out: Array[Door] = []
	for d in _doors:
		if d.kind == Door.Kind.EXIT:
			out.append(d)
	return out


func doors() -> Array[Door]:
	return _doors


func map_center() -> Vector3:
	var sz := airport.size_px()
	return Vector3(sz.x * 0.5, 0.0, sz.y * 0.5)


func is_checked(o: Objective) -> bool:
	return _checked.has(o)


func player_actor() -> Actor:
	if Game.lobby_match:
		var mine: Actor = actors_by_key.get(Game.local_key) if Game.local_key != "" else null
		return mine if mine and not mine.caught else null
	if Game.player_is_survivor():
		return survivor
	if Game.player_is_hunter():
		return hunter
	return null


# --------------------------------------------------------------------------- state changes
func update_survivor_nav() -> void:
	var ctx := {
		"survivor_keycard_ok": survivor.has_keycard and power_on,
		"smash_cost": survivor.stats.boarded_door_base_cost / LearningMemory.tactic("survivor", "smash"),
	}
	if not survivor.is_player:
		var catch_g := LearningMemory.normalized_grid("catch_heat")
		var sight_g := LearningMemory.normalized_grid("sighting_heat")
		var danger := PackedFloat32Array()
		danger.resize(catch_g.size())
		for i in range(catch_g.size()):
			danger[i] = clampf(catch_g[i] + 0.5 * sight_g[i], 0.0, 1.0)
		ctx["danger"] = danger
		ctx["avoid_danger"] = survivor.stats.danger_path_weight * LearningMemory.tactic("survivor", "avoid_danger")
	nav.refresh(ctx)


func refresh_navigation() -> void:
	update_survivor_nav()


# --------------------------------------------------------------------------- reflection timeline
func log_event(side: String, kind: String, text: String, pos: Vector3, extra: Dictionary = {}) -> void:
	var e := {"t": snappedf(time, 0.1), "side": side, "kind": kind, "text": text, "pos": pos, "zone": zone_name(pos)}
	e.merge(extra)
	timeline.append(e)
	if timeline.size() > 600:
		timeline.pop_front()


## Name of the airport area containing pos (smallest Zone wins), e.g. "WEST HANGAR".
func zone_name(pos: Vector3) -> String:
	if _zones.is_empty():
		for z in find_children("*", "Zone", true, false):
			if z.title != "":
				_zones.append(z)
	var best := "tarmac"
	var best_a := INF
	for z in _zones:
		var r := Rect2(Vector2(z.global_position.x, z.global_position.z) - z.size * 0.5, z.size)
		if r.has_point(Vector2(pos.x, pos.z)) and z.size.x * z.size.y < best_a:
			best_a = z.size.x * z.size.y
			best = z.title
	return best


func _build_reflections(p_result: String, exit_used: String, catch_pos: Variant) -> Array:
	var out: Array = []
	var step: float = LearningMemory.config.reflection_step
	var base := {"result": p_result, "duration": time, "exit": exit_used}
	if catch_pos is Vector3:
		base["catch_pos"] = catch_pos
		base["catch_zone"] = zone_name(catch_pos)
	for e in exits():
		if e.exit_name == exit_used:
			base["exit_pos"] = e.global_position
	if hunter.brain:
		var hi := base.duplicate()
		hi["usage"] = hunter.brain.usage
		out.append(Reflection.hunter(timeline, hi, step))
	if survivor.brain:
		var si := base.duplicate()
		si["usage"] = survivor.brain.usage
		out.append(Reflection.survivor(timeline, si, step))
	return out


func restore_power(source: Node) -> void:
	if power_on:
		return
	power_on = true
	log_event("survivor", "objective", "got the power back on", (source as Node3D).global_position if source is Node3D else survivor.global_position)
	if source is Node3D:
		LearningMemory.add_run_heat("objective_heat", source.global_position, LearningMemory.config.objective_heat_amount)
	for d in _doors:
		d.refresh_visuals()
	update_survivor_nav()
	_apply_lighting()
	for pr in get_tree().get_nodes_in_group("power_rooms"):
		if airport.is_ancestor_of(pr):
			pr.set_powered(true)
	_announce("POWER RESTORED")
	Game.events.emit_event("power", {})


func on_keycard_taken(o: Objective) -> void:
	for s2 in all_survivors:
		s2.has_keycard = true  # item 42: objectives are shared by the survivor team
	log_event("survivor", "objective", "got the keycard", o.global_position)
	LearningMemory.add_run_heat("objective_heat", o.global_position, LearningMemory.config.objective_heat_amount)
	update_survivor_nav()
	_announce("Keycard taken")


func on_panel_hacked(o: Objective) -> void:
	hacks_done += 1
	log_event("survivor", "objective", "got a hack done (%d)" % hacks_done, o.global_position)
	LearningMemory.add_run_heat("objective_heat", o.global_position, LearningMemory.config.objective_heat_amount)
	_announce("Panel hacked (%d/%d)" % [hacks_done, rules.hacks_required])


func on_door_changed(_d: Door, what: String) -> void:
	update_survivor_nav()
	if what in ["smashed", "reboarded", "pried", "busted"]:
		if what == "reboarded" and _d.busts > 0:
			what = "closed again"
		log_event("survivor" if what == "smashed" else "hunter", "door", "door " + what, _d.global_position)
		_announce("Door " + what)


## One escape no longer ends a multi-survivor match: that player is out (escaped) and the
## others keep playing. The survivor team wins if anyone got out before the last person
## is caught or time expires with no one left in play.
func on_survivor_escaped(exit_name: String, s: Node = null) -> void:
	if run_over or not is_authority():
		return
	if s == null or not survivors.has(s):
		s = _closest_in_play(exit_name)
	if s == null or not survivors.has(s):
		if survivors.is_empty():
			_end_run("survivor", exit_name, null)
		return
	escaped_count += 1
	if escaped_exit == "":
		escaped_exit = exit_name
	log_event("survivor", "escaped", "escaped through " + exit_name, s.global_position)
	_announce("A survivor escaped - %d left" % (survivors.size() - 1))
	_release_claims(s)
	survivors.erase(s)
	var was_mine: bool = Game.lobby_match and s.net_key == Game.local_key
	_bench(s)
	_refocus()
	if was_mine:
		Game.mode = Game.Mode.SPECTATE
		Game.net_roles[s.net_key] = "out"
		Game.local_key = ""
		Game.use_menu_mouse()
		_spectate_follow = 0
		_update_camera_mode()
	if survivors.is_empty():
		_end_run("survivor", exit_name, s.global_position)


func _closest_in_play(exit_name: String) -> Node:
	var exit_pos := Vector3.ZERO
	var found := false
	for e in exits():
		if e.exit_name == exit_name:
			exit_pos = e.global_position
			found = true
			break
	var best: Node = null
	var best_d := INF
	for s2 in survivors:
		var d: float = s2.global_position.distance_to(exit_pos) if found else 0.0
		if d < best_d:
			best_d = d
			best = s2
	return best


func claim_objective(o: Node, who: Node, hold: float = 16.0) -> void:
	if o == null or who == null:
		return
	_ai_claims[o.get_instance_id()] = {"who": who, "until": time + hold}


func claimed_by_other(o: Node, who: Node) -> bool:
	if o == null:
		return false
	var id := o.get_instance_id()
	var c: Dictionary = _ai_claims.get(id, {})
	if c.is_empty():
		return false
	var holder: Node = c.get("who")
	if holder == null or not is_instance_valid(holder) or not survivors.has(holder) or time > float(c.get("until", 0.0)):
		_ai_claims.erase(id)
		return false
	return holder != who


func _release_claims(who: Node) -> void:
	var drop: Array = []
	for id in _ai_claims:
		if _ai_claims[id].get("who") == who:
			drop.append(id)
	for id in drop:
		_ai_claims.erase(id)


func record_sighting(pos: Vector3) -> void:
	log_event("survivor", "spotted_hunter", "spotted the hunter", pos)
	LearningMemory.add_run_heat("sighting_heat", pos, LearningMemory.config.sighting_heat_amount)


func _announce(text: String) -> void:
	Game.events.emit_event("announce", {"text": text})


# --------------------------------------------------------------------------- loop
func _physics_process(delta: float) -> void:
	if net_waiting:
		return
	if not is_authority():
		time += delta  # client: the host decides catches / time-up; snapshots correct the clock
		return
	if run_over:
		if _restart_at > 0.0 and Time.get_ticks_msec() / 1000.0 >= _restart_at:
			Game.start_game(Game.mode)
		return
	time += delta
	_update_blood_moon(delta)
	_heat_acc += delta
	if _heat_acc >= rules.heat_sample_interval and not survivors.is_empty():
		_heat_acc = 0.0
		LearningMemory.add_run_heat("survivor_heat", survivor.global_position)
	_update_discovery()
	for hh in hunters:
		# Walking into a survivor no longer catches them — attacks must land.
		# Survivor only part-way into a vent / crawl hole, monster at its mouth: reach in (deals damage).
		if hh.has_method("can_vent_grab") and hh.can_vent_grab():
			hh.start_vent_grab()
	# Time-up removed (Nov 27): the round clock never ends the match; only a catch or an escape does.


func _process(_delta: float) -> void:
	_update_visibility()
	_update_camera()
	_refresh_heartbeat_visuals()


func _update_discovery() -> void:
	for sv in survivors:
		_update_discovery_for(sv)


func _update_discovery_for(sv: Survivor) -> void:
	var r := sv.discover_range()
	for o in objectives:
		if not o.is_hidden_kind() or o.discovered or _checked.has(o):
			continue
		var d := sv.global_position.distance_to(o.global_position)
		if d > r:
			continue
		if d <= o.interact_range() or sv.can_see_point(o.global_position):
			if o.active:
				o.discovered = true
				if o.kind == Objective.Kind.PANEL:
					_announce("Found a hack panel")
				elif o.kind == Objective.Kind.KEYCARD:
					_announce("Found the keycard")
				elif o.kind == Objective.Kind.BREAKER:
					_announce("Found the live power room")
			else:
				_checked[o] = true


func _update_visibility() -> void:
	# Whoever's eyes we look through only sees the other body when that character could.
	# Only the body is hidden; lights (flashlight beam, lamps) stay part of the world.
	# Use the camera's actor (not just the focus refs) so a player monster's sight is what
	# actually shows or hides each survivor, and check each survivor on their own.
	var reveal := Game.reveal_all
	var vs := viewer_side()
	var cam_t: Node3D = camera_rig.target if camera_rig else null
	var vh: Hunter = (cam_t as Hunter) if cam_t is Hunter else hunter
	var vsv: Survivor = (cam_t as Survivor) if cam_t is Survivor else survivor
	for hh in hunters:
		# Inside a vent the third-person body (and its shadows / aura, parented under Model)
		# is hidden from everyone except this hunter's own camera, so first-person stays as-is.
		if hh.concealed_in_duct() and not reveal:
			hh.set_model_visible(cam_t == hh)
		else:
			hh.set_model_visible(vs != "survivor" or reveal or (vsv != null and vsv.can_see_actor(hh)))
	for ss in survivors:
		ss.set_model_visible(vs != "hunter" or reveal or (vh != null and vh.body_visible_in_view(ss)))


## Which side's eyes the screen currently shows ("survivor", "hunter" or "" for overview).
func viewer_side() -> String:
	if Game.player_is_survivor():
		return "survivor"
	if Game.player_is_hunter():
		return "hunter"
	match _eff_follow():
		0: return "survivor"
		1: return "hunter"
	return ""


## Spectate view actually shown (falls back when a side has nobody in play).
func _eff_follow() -> int:
	var f := _spectate_follow
	if f == 0 and survivors.is_empty():
		f = 1 if not hunters.is_empty() else 2
	if f == 1 and hunters.is_empty():
		f = 0 if not survivors.is_empty() else 2
	return f


func _apply_lighting() -> void:
	var side := viewer_side()
	var env: Environment
	var vig := 0.0
	if Game.reveal_all:
		env = rules.reveal_environment
	elif side == "hunter":
		env = rules.hunter_environment  # hunter night vision is unchanged by power
	elif side == "survivor":
		env = _survivor_environment()
		vig = rules.powered_vignette if power_on else rules.survivor_vignette
	else:
		env = rules.spectate_environment
	world_env.environment = env
	if vignette:
		vignette.visible = vig > 0.0
		var mat := vignette.material as ShaderMaterial
		if mat:
			mat.set_shader_parameter("strength", vig)
			mat.set_shader_parameter("softness", rules.survivor_vignette_softness)
	for l in get_tree().get_nodes_in_group("power_lights"):
		if l is Light3D:
			if not l.has_meta("base_energy"):
				l.set_meta("base_energy", l.light_energy)
			l.light_energy = float(l.get_meta("base_energy")) * rules.powered_lamp_energy_scale
			# Blood Moon forces a full building blackout; turning power on cannot restore lights.
			l.visible = power_on and side != "hunter" and not blood_moon
	_blackout_map_lights(blood_moon)
	# the hunter's night-vision lights only exist in the hunter's own view (kept on in Blood Moon)
	for hh in hunters:
		hh.set_night_vision(side == "hunter" and hh == hunter)
		if blood_moon and hh.has_method("apply_blood_moon_look"):
			hh.apply_blood_moon_look(side == "hunter")


## Oppressive survivor view built from rules (Survivor Darkness groups in game_rules.tres).
func _survivor_environment() -> Environment:
	var env: Environment = rules.dark_environment.duplicate()
	env.ambient_light_color = rules.survivor_ambient_color
	env.ambient_light_energy = rules.powered_ambient_energy if power_on else rules.survivor_ambient_energy
	if blood_moon:
		env.ambient_light_color = rules.blood_moon_fog_color
		env.ambient_light_energy = rules.blood_moon_ambient_energy
		env.fog_enabled = true
		env.fog_light_color = rules.blood_moon_fog_color
		env.fog_light_energy = 0.7
		env.fog_density = rules.blood_moon_fog_density
		env.fog_sky_affect = 0.0
		env.tonemap_exposure = rules.blood_moon_exposure
		var fp_bm := RenderingServer.get_current_rendering_method() == "forward_plus"
		env.volumetric_fog_enabled = fp_bm
		if env.volumetric_fog_enabled:
			env.volumetric_fog_density = rules.blood_moon_volumetric_density
			env.volumetric_fog_albedo = rules.blood_moon_volumetric_albedo
			env.volumetric_fog_emission = rules.blood_moon_fog_color * 0.15
			env.volumetric_fog_length = 12.0
		return env
	env.fog_enabled = rules.survivor_depth_fog  # off: darkness only from lighting
	env.fog_light_color = rules.survivor_fog_color
	env.fog_light_energy = 1.0
	env.fog_density = rules.powered_fog_density if power_on else rules.survivor_fog_density
	env.fog_sky_affect = 0.0
	env.tonemap_exposure = rules.powered_exposure if power_on else rules.survivor_exposure
	var forward_plus := RenderingServer.get_current_rendering_method() == "forward_plus"
	env.volumetric_fog_enabled = rules.survivor_volumetric_fog and forward_plus
	if env.volumetric_fog_enabled:
		env.volumetric_fog_density = rules.powered_volumetric_density if power_on else rules.survivor_volumetric_density
		env.volumetric_fog_albedo = rules.survivor_volumetric_albedo
		env.volumetric_fog_emission = Color.BLACK
		env.volumetric_fog_length = 48.0
	return env


func _update_camera() -> void:
	pass  # CameraRig follows its target by itself


func _update_camera_mode() -> void:
	if not Game.is_spectate():
		camera_rig.set_mode(CameraRig.Mode.FIRST_PERSON, player_actor())
		return
	match _eff_follow():  # nobody left on a side: next best view
		0: camera_rig.set_mode(CameraRig.Mode.AI_EYES, survivor)
		1: camera_rig.set_mode(CameraRig.Mode.AI_EYES, hunter)
		_: camera_rig.set_mode(CameraRig.Mode.OVERVIEW, null)
	_apply_lighting()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("back_to_menu"):
		if Game.worker_id < 0:  # training workers are controlled by the dashboard
			if not run_over and hud.has_method("toggle_pause"):
				hud.toggle_pause()  # Esc = pause menu (resume / restart / settings / main menu)
			else:
				Game.leave_match()
	elif event.is_action_pressed("restart_run") and run_over:
		Game.rematch()
	elif event.is_action_pressed("toggle_reveal") and Game.is_spectate():
		Game.set_reveal(not Game.reveal_all)
	elif event.is_action_pressed("switch_camera") and Game.is_spectate():
		if Game.watch_live:
			toggle_watch_pov()
		else:
			set_spectate_camera((_spectate_follow + 1) % 3)
	elif event is InputEventKey and event.pressed and not event.echo and Game.is_spectate():
		match event.physical_keycode:
			KEY_V: toggle_watch_pov()
			KEY_1: Engine.time_scale = 1.0
			KEY_2: Engine.time_scale = 2.0
			KEY_3: Engine.time_scale = 4.0
			KEY_4: Engine.time_scale = 8.0


## 0 = follow survivor, 1 = follow hunter, 2 = overview (spectate only).
func set_spectate_camera(i: int) -> void:
	_spectate_follow = clampi(i, 0, 2)
	Game.spectate_follow_pref = _spectate_follow  # kept for the next auto-restarted run
	_update_camera_mode()


## Live watch: switch between the monster's and the survivor's eyes. Only the camera and the
## viewer lighting change; the match itself (AIs, clock, learning) is untouched.
func toggle_watch_pov() -> void:
	set_spectate_camera(0 if _spectate_follow == 1 else 1)
	print("[watch] POV -> %s | run clock %.1f s | run over %s" % ["monster" if _spectate_follow == 1 else "survivor", time, str(run_over)])


## 1 = monster eyes, 0 = survivor eyes, 2 = overview.
func spectate_follow() -> int:
	return _spectate_follow


# --------------------------------------------------------------------------- end of run
## The dash's swept catch check (Hunter._process_dash) ends the run through here.
func hunter_caught_survivor(s: Node = null) -> void:
	catch_survivor(s if s != null else survivor)


## Item 42: the last survivor caught = the monsters win (classic 1v1 = straight to the end, as
## before). Otherwise that survivor is out (spectates the others) and the match goes on.
func catch_survivor(s: Node) -> void:
	if run_over or not is_authority() or s == null or not survivors.has(s):
		return
	if survivors.size() <= 1:
		# Last one down: the team still wins if anyone already escaped.
		if escaped_count > 0:
			mark_caught(s)
			_end_run("survivor", escaped_exit, s.global_position)
		else:
			_end_run("hunter", "", s.global_position)
		return
	log_event("hunter", "catch", "caught a survivor (%d left)" % (survivors.size() - 1), s.global_position)
	_announce("A survivor was caught - %d left" % (survivors.size() - 1))
	_release_claims(s)
	mark_caught(s)


## Host and clients (clients from the snapshot flag): take a caught survivor out of play.
func mark_caught(s: Node) -> void:
	if s.caught:
		return
	survivors.erase(s)
	var was_mine: bool = Game.lobby_match and s.net_key == Game.local_key
	_bench(s)
	_refocus()
	if was_mine:
		Game.mode = Game.Mode.SPECTATE  # caught: watch the survivors still in play
		Game.net_roles[s.net_key] = "out"
		Game.local_key = ""
		Game.use_menu_mouse()
		_spectate_follow = 0
		_update_camera_mode()


## Host's pause menu "End match" (and the only end with no survivors / no monsters).
func host_end_match() -> void:
	_end_run("ended", "", null)


func _end_run(p_result: String, exit_name: String, catch_pos: Variant) -> void:
	if run_over or not is_authority():
		return
	run_over = true
	result = p_result
	if hunter.brain and hunter.brain.has_method("finalize_dashes"):
		hunter.brain.finalize_dashes(p_result)
	var h_usage: Dictionary = hunter.brain.usage if hunter.brain else {}
	var s_usage: Dictionary = survivor.brain.usage if survivor.brain else {}
	var exit_used := exit_name
	if not is_classic():
		# item 42: N-vs-M / free-roam matches don't feed the 1v1 learning memory
		result_info = {"exit": exit_used, "duration": time, "players": all_survivors.size() + hunters.size()}
		_finish_end(p_result, exit_used)
		return
	if exit_used == "" and p_result == "hunter" and power_on and survivor.has_keycard:
		# caught while heading out: count the nearest exit as the one attempted
		var best := INF
		for e in exits():
			var d := survivor.global_position.distance_to(e.global_position)
			if d < best:
				best = d
				exit_used = e.exit_name
	log_event("all", "end", p_result, catch_pos if catch_pos is Vector3 else survivor.global_position)
	reflections = _build_reflections(p_result, exit_used, catch_pos)
	for r in reflections:
		print("[reflect] %s: %s" % [str(r["side"]).to_upper(), r["text"]])
	var dash_outcomes: Array = hunter.brain.dash_outcomes if hunter.brain else []
	result_info = LearningMemory.record_run(p_result, exit_used, h_usage, s_usage, time, catch_pos, reflections, dash_outcomes)
	result_info["reflections"] = reflections
	result_info["exit"] = exit_used
	result_info["duration"] = time
	result_info["wall_hits"] = hunter.wall_hits
	result_info["sprint_time"] = hunter.sprint_time
	result_info["sprints"] = hunter.sprint_count
	result_info["stamina_lockouts"] = hunter.stamina_lockouts
	_finish_end(p_result, exit_used)


func _finish_end(p_result: String, exit_used: String) -> void:
	run_finished.emit(p_result, result_info)
	Game.events.emit_event("end", {"result": p_result, "info": {"exit": exit_used, "duration": time, "wall_hits": hunter.wall_hits,
		"sprint_time": hunter.sprint_time, "sprints": hunter.sprint_count, "stamina_lockouts": hunter.stamina_lockouts}})
	Game.use_menu_mouse()  # every end path (win, loss, time-up, END MATCH), including spectate
	if hud.has_method("show_result"):
		hud.show_result(p_result, result_info)
	if Game.is_spectate() and Game.spectate_auto_restart:
		var delay := rules.training_restart_delay if Game.worker_id >= 0 else rules.spectate_restart_delay
		_restart_at = Time.get_ticks_msec() / 1000.0 + delay


func is_blood_moon() -> bool:
	return blood_moon


func _update_blood_moon(delta: float) -> void:
	if run_over:
		return
	# Lobby "Blood Moon" off: the clock can still reach the time limit, but nothing starts and
	# the HUD just holds at 0:00. Solo play keeps blood_moon_enabled true (current behaviour).
	if is_authority() and Game.blood_moon_enabled:
		var warn_at := rules.round_time - rules.blood_moon_warn
		# Skip the 20 s warning when the countdown itself is 20 s or shorter, so a short
		# "Time limit" value does not shout the warning as the match begins.
		if not blood_moon and not blood_moon_warned and warn_at > 0.0 and time >= warn_at:
			blood_moon_warned = true
			_announce("BLOOD MOON in %d seconds — get out" % int(rules.blood_moon_warn))
			Game.events.emit_event("blood_moon_warn", {"in": rules.blood_moon_warn})
		if not blood_moon and time >= rules.round_time:
			trigger_blood_moon()
	_tick_heartbeat_pulses(delta)


func trigger_blood_moon() -> void:
	if blood_moon or run_over:
		return
	blood_moon = true
	blood_moon_warned = true
	_announce("BLOOD MOON — the building goes dark")
	Game.events.emit_event("blood_moon", {"on": true})
	_apply_lighting()
	if hud.has_method("on_blood_moon"):
		hud.on_blood_moon()


func _blackout_map_lights(off: bool) -> void:
	if airport == null:
		return
	for l in airport.find_children("*", "Light3D", true, false):
		if l is Light3D:
			if not l.has_meta("base_visible"):
				l.set_meta("base_visible", l.visible)
			# Leave hunter night-vision lights alone (they live on the hunter, not the map).
			if l.owner != null and str(l.owner.name).to_lower().contains("hunter"):
				continue
			l.visible = false if off else bool(l.get_meta("base_visible"))


## Blood Moon, monster only: stamp a frozen through-wall dot on each survivor's heartbeat beat.
## No radar, dial, or sweep is drawn. Off completely in regular play.
func _tick_heartbeat_pulses(delta: float) -> void:
	if not blood_moon:
		heartbeat_pulses.clear()
		_hb_beat_acc.clear()
		return
	if not is_authority():
		return
	var hh = hunter if hunter != null else (hunters[0] if not hunters.is_empty() else null)
	if hh == null:
		return
	var live_keys := {}
	for s in survivors:
		if s == null or not is_instance_valid(s):
			continue
		var key := str(s.net_key)
		live_keys[key] = true
		_hb_beat_acc[key] = float(_hb_beat_acc.get(key, 0.0)) + delta
		var interval := blood_beat_interval(s.global_position.distance_to(hh.global_position))
		if _hb_beat_acc[key] >= interval:
			_hb_beat_acc[key] -= interval
			# Stamp the exact 3D world position at this beat — never a live lock.
			var hs = hh.stats
			var fade: float = hs.blood_beat_fade if hs else 3.2
			var rec := {"pos": s.global_position, "t": time, "key": key, "fade": fade}
			Game.events.emit_event("heartbeat_pulse", rec)
	# drop accumulators for survivors who left play
	var drop: Array = []
	for k in _hb_beat_acc.keys():
		if not live_keys.has(k):
			drop.append(k)
	for k in drop:
		_hb_beat_acc.erase(k)


## Distance curve: inside game_rules.heartbeat_range this matches the survivor's audio
## (lerpf(slow, fast, 1 - d/range)). Beyond that it eases out to blood_beat_far_interval at blood_beat_range.
func blood_beat_interval(distance: float) -> float:
	var r = rules
	var hs = hunter.stats if hunter != null and hunter.stats else (hunters[0].stats if not hunters.is_empty() and hunters[0].stats else null)
	var near: float = hs.blood_beat_near_interval if hs else r.heartbeat_fast_interval
	var mid: float = r.heartbeat_slow_interval
	var far: float = hs.blood_beat_far_interval if hs else 3.0
	var r_mid: float = r.heartbeat_range
	var r_far: float = hs.blood_beat_range if hs else 96.0
	if distance <= r_mid:
		var k := 1.0 - distance / maxf(r_mid, 0.01)
		return lerpf(mid, near, k)
	var t := clampf((distance - r_mid) / maxf(r_far - r_mid, 0.01), 0.0, 1.0)
	return lerpf(mid, far, t)


func _accept_heartbeat_pulse(data: Dictionary) -> void:
	if not blood_moon:
		return
	var key := str(data.get("key", ""))
	# One frozen stamp per survivor: the new beat replaces the previous snapshot.
	var kept: Array = []
	for p in heartbeat_pulses:
		if str(p.get("key", "")) != key:
			kept.append(p)
	heartbeat_pulses = kept
	heartbeat_pulses.append(data)
	# Drop any previous 3D node for this survivor so the new one stays pinned at the new beat spot.
	var live: Array = []
	for n in _pulse_nodes:
		if is_instance_valid(n) and str(n.get_meta("surv_key", "")) == key:
			n.queue_free()
		elif is_instance_valid(n):
			live.append(n)
	_pulse_nodes = live
	_spawn_pulse_node(data)
	# (Nov 27) Monster-view Blood Moon pulse beep removed (too loud). The pulse is visual only.


func _refresh_heartbeat_visuals() -> void:
	var show := blood_moon and viewer_side() == "hunter"
	if not show:
		for n in _pulse_nodes:
			if is_instance_valid(n):
				n.visible = false
		return
	var live: Array = []
	for n in _pulse_nodes:
		if not is_instance_valid(n):
			continue
		if n.refresh(time, true):
			live.append(n)
		else:
			n.queue_free()
	_pulse_nodes = live
	var kept: Array = []
	for p in heartbeat_pulses:
		if time - float(p.get("t", 0.0)) < float(p.get("fade", 3.2)):
			kept.append(p)
	heartbeat_pulses = kept


func _spawn_pulse_node(data: Dictionary) -> void:
	var n = PulseScript.new()
	add_child(n)
	# Pin at the stamped world spot (chest height). Never updated to follow the survivor.
	n.global_position = data["pos"] + Vector3(0, 1.1, 0)
	n.setup(float(data.get("t", time)), float(data.get("fade", 3.2)))
	n.set_meta("surv_key", str(data.get("key", "")))
	_pulse_nodes.append(n)


## Beat-stamped Blood Moon heartbeat positions the monster AI can hunt toward (empty in regular play).
func heartbeat_clues() -> Array:
	if not blood_moon:
		return []
	var out: Array = []
	for p in heartbeat_pulses:
		out.append(p["pos"])
	return out
