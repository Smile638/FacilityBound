class_name NavGrid
extends RefCounted
## Tile grid + two AStarGrid2D planners (hunter and survivor) with per-agent costs.
## The hunter cannot pass low covers or boarded doors; the survivor crawls under covers
## and plans through boarded doors (smashing them) and powered keycard doors.

enum { FLOOR_OUT, FLOOR_IN, WALL, COVER, DOOR, FUSELAGE, CRATE, WING }

static var TILE := 2.0
const KINDS := ["hunter", "survivor"]

var w := 0
var h := 0
var tiles := PackedByteArray()
var door_at: Dictionary = {}  # Vector2i -> Door
var astar: Dictionary = {}  # kind -> AStarGrid2D
var base_weight: Dictionary = {}  # kind -> PackedFloat32Array
var room_id := PackedInt32Array()
var room_size: Dictionary = {}  # id -> int
var room_doors: Dictionary = {}  # id -> Array[Door]
var stash_rooms: Dictionary = {}  # id -> true
var _props: PropStats
## Rooms larger than this (in cells) are never treated as stash rooms.
var max_stash_cells := 500
## Agent radius used when checking straight segments.
var agent_clearance := 0.75
var segment_step := 0.5


## Rasterise the Airport scene into the grid: cells whose centre lies inside a node in group
## nav_blocker -> WALL, nav_cover -> COVER, a Door's rect -> DOOR.
func build(airport: Node, props: PropStats) -> void:
	_props = props
	TILE = airport.tile_size
	w = airport.size_tiles.x
	h = airport.size_tiles.y
	tiles.resize(w * h)
	tiles.fill(FLOOR_OUT)
	var tree := airport.get_tree()
	for n in tree.get_nodes_in_group("nav_blocker"):
		if airport.is_ancestor_of(n):
			_stamp(n.get_world_rect(), WALL)
	for n in tree.get_nodes_in_group("nav_cover"):
		if airport.is_ancestor_of(n):
			_stamp(n.get_world_rect(), COVER)
	for d in tree.get_nodes_in_group("doors"):
		if not airport.is_ancestor_of(d):
			continue
		var cells: Array[Vector2i] = _stamp(d.get_world_rect(), DOOR)
		d.cells = cells
		for c in cells:
			door_at[c] = d
	for kind in KINDS:
		var a := AStarGrid2D.new()
		a.region = Rect2i(0, 0, w, h)
		a.cell_size = Vector2(TILE, TILE)
		a.offset = Vector2(TILE, TILE) * 0.5
		a.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
		a.default_compute_heuristic = AStarGrid2D.HEURISTIC_OCTILE
		a.default_estimate_heuristic = AStarGrid2D.HEURISTIC_OCTILE
		a.update()
		astar[kind] = a
		var bw := PackedFloat32Array()
		bw.resize(w * h)
		bw.fill(1.0)
		base_weight[kind] = bw
	compute_rooms()


func _stamp(r: Rect2, t: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var c0 := cell_of_xz(r.position)
	var c1 := cell_of_xz(r.end)
	for y in range(c0.y, c1.y + 1):
		for x in range(c0.x, c1.x + 1):
			var c := Vector2i(x, y)
			if in_bounds(c) and r.has_point(Vector2(center(c).x, center(c).z)):
				tiles[y * w + x] = t
				out.append(c)
	return out


func tile(c: Vector2i) -> int:
	if not in_bounds(c):
		return WALL
	return tiles[c.y * w + c.x]


func in_bounds(c: Vector2i) -> bool:
	return c.x >= 0 and c.y >= 0 and c.x < w and c.y < h


static func is_blocking(t: int) -> bool:
	return t == WALL or t == FUSELAGE or t == CRATE


static func is_cover(t: int) -> bool:
	return t == COVER or t == WING


func is_cover_cell(c: Vector2i) -> bool:
	return is_cover(tile(c))


func is_cover_at(p: Vector3) -> bool:
	return is_cover(tile(cell_of(p)))


static func cell_of(p: Vector3) -> Vector2i:
	return Vector2i(floori(p.x / TILE), floori(p.z / TILE))


## Cell of a ground-plane (x, z) point given as Vector2.
static func cell_of_xz(p: Vector2) -> Vector2i:
	return Vector2i(floori(p.x / TILE), floori(p.y / TILE))


static func center(c: Vector2i) -> Vector3:
	return Vector3(c.x + 0.5, 0.0, c.y + 0.5) * TILE


func compute_rooms() -> void:
	room_id.resize(w * h)
	room_id.fill(-1)
	var next_id := 0
	for y in range(h):
		for x in range(w):
			var i := y * w + x
			var t := tiles[i]
			if room_id[i] != -1 or is_blocking(t) or t == DOOR:
				continue
			var stack: Array[Vector2i] = [Vector2i(x, y)]
			room_id[i] = next_id
			var size := 0
			var doors := {}
			while not stack.is_empty():
				var c: Vector2i = stack.pop_back()
				size += 1
				for d in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
					var n: Vector2i = c + d
					if not in_bounds(n):
						continue
					var ni := n.y * w + n.x
					var nt := tiles[ni]
					if nt == DOOR:
						if door_at.has(n):
							doors[door_at[n]] = true
						continue
					if is_blocking(nt) or room_id[ni] != -1:
						continue
					room_id[ni] = next_id
					stack.append(n)
			room_size[next_id] = size
			room_doors[next_id] = doors.keys()
			next_id += 1
	for id in room_doors:
		var ds: Array = room_doors[id]
		if ds.is_empty() or room_size[id] > max_stash_cells:
			continue
		var has_key := false
		var all_closable := true
		for d in ds:
			if d.kind == Door.Kind.KEYCARD:
				has_key = true
			elif d.kind != Door.Kind.BOARDED:
				all_closable = false
		if has_key and all_closable:
			stash_rooms[id] = true


func room_of(p: Vector3) -> int:
	var c := cell_of(p)
	if not in_bounds(c):
		return -1
	return room_id[c.y * w + c.x]


func is_stash(p: Vector3) -> bool:
	return stash_rooms.has(room_of(p))


## Rebuild solidity + weights. ctx keys: survivor_keycard_ok (bool), danger (PackedFloat32Array heat grid),
## avoid_danger (float), smash_cost (float)
func refresh(ctx: Dictionary) -> void:
	var key_ok: bool = ctx.get("survivor_keycard_ok", false)
	var danger: PackedFloat32Array = ctx.get("danger", PackedFloat32Array())
	var avoid: float = ctx.get("avoid_danger", 1.0)
	var smash_cost: float = ctx.get("smash_cost", 10.0)
	var cover_cost: float = _props.survivor_cover_path_cost
	var pry_cost: float = _props.hunter_pry_path_cost
	var swipe_cost: float = _props.survivor_keycard_path_cost
	var ha: AStarGrid2D = astar["hunter"]
	var sa: AStarGrid2D = astar["survivor"]
	var hw: PackedFloat32Array = base_weight["hunter"]
	var sw: PackedFloat32Array = base_weight["survivor"]
	for y in range(h):
		for x in range(w):
			var c := Vector2i(x, y)
			var i := y * w + x
			var t := tiles[i]
			var h_solid := false
			var s_solid := false
			var h_w := 1.0
			var s_w := 1.0
			if is_blocking(t):
				h_solid = true
				s_solid = true
			elif is_cover(t):
				h_solid = true
				s_w = cover_cost
			elif t == DOOR:
				var d: Door = door_at.get(c)
				if d == null:
					h_solid = true
					s_solid = true
				else:
					match d.kind_name():
						"boarded":
							h_solid = d.sealed
							if d.sealed:
								s_w = smash_cost
						"keycard":
							if not d.is_open:
								h_w = pry_cost  # hunter can pry it open, slowly
								if key_ok:
									s_w = swipe_cost
								else:
									s_solid = true
						"exit":
							h_solid = true
							s_solid = true
			if not s_solid and danger.size() > 0:
				var p := center(c)
				s_w += avoid * danger[LearningMemory.heat_index(p)]
			ha.set_point_solid(c, h_solid)
			sa.set_point_solid(c, s_solid)
			hw[i] = h_w
			sw[i] = s_w
			ha.set_point_weight_scale(c, h_w)
			sa.set_point_weight_scale(c, s_w)


func is_walkable(kind: String, c: Vector2i) -> bool:
	if not in_bounds(c):
		return false
	return not (astar[kind] as AStarGrid2D).is_point_solid(c)


func nearest_walkable(kind: String, c: Vector2i, max_r: int = 6) -> Vector2i:
	if is_walkable(kind, c):
		return c
	for r in range(1, max_r + 1):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if absi(dx) != r and absi(dy) != r:
					continue
				var n := c + Vector2i(dx, dy)
				if is_walkable(kind, n):
					return n
	return c


## A* path in world points (smoothed). `extra` = {Vector2i: added weight} applied temporarily.
func find_path(kind: String, from: Vector3, to: Vector3, extra: Dictionary = {}) -> PackedVector3Array:
	var a: AStarGrid2D = astar[kind]
	var fc := nearest_walkable(kind, cell_of(from))
	var tc := nearest_walkable(kind, cell_of(to))
	if not is_walkable(kind, fc) or not is_walkable(kind, tc):
		return PackedVector3Array()
	var bw: PackedFloat32Array = base_weight[kind]
	# hunter at charging speed: sealed wooden doors are passable for this plan (it busts them)
	var opened: Array[Vector2i] = []
	if kind == "hunter" and extra.has("bust"):
		for c in door_at:
			var dd: Door = door_at[c]
			if dd.can_bust() and a.is_point_solid(c):
				a.set_point_solid(c, false)
				a.set_point_weight_scale(c, float(extra["bust"]))
				opened.append(c)
	for c in extra:
		if c is Vector2i and in_bounds(c) and not a.is_point_solid(c):
			a.set_point_weight_scale(c, bw[c.y * w + c.x] + float(extra[c]))
	var ids := a.get_id_path(fc, tc, true)
	for c in extra:
		if c is Vector2i and in_bounds(c):
			a.set_point_weight_scale(c, bw[c.y * w + c.x])
	for c in opened:
		a.set_point_solid(c, true)
		a.set_point_weight_scale(c, bw[c.y * w + c.x])
	var pts := PackedVector3Array()
	for id in ids:
		pts.append(center(id))
	# only snap to the exact target if the path really reaches its cell (not a partial path)
	if pts.size() > 0 and ids[ids.size() - 1] == tc and cell_of(to) == tc:
		pts[pts.size() - 1] = to
	return smooth(kind, from, pts)


func path_length(pts: PackedVector3Array, from: Vector3) -> float:
	var total := 0.0
	var prev := from
	for p in pts:
		total += prev.distance_to(p)
		prev = p
	return total


## Greedy string pulling: skip waypoints while the straight segment stays clear.
func smooth(kind: String, from: Vector3, pts: PackedVector3Array) -> PackedVector3Array:
	if pts.size() <= 2:
		return pts
	var out := PackedVector3Array()
	var cur := from
	var i := 0
	while i < pts.size():
		var best := i
		var j := mini(pts.size() - 1, i + 14)
		while j > i:
			if segment_clear(kind, cur, pts[j]):
				best = j
				break
			j -= 1
		out.append(pts[best])
		cur = pts[best]
		i = best + 1
	return out


## True if an agent (radius ~11) can walk straight from a to b without entering solid,
## door, or (for the survivor) cover-transition cells.
func segment_clear(kind: String, a: Vector3, b: Vector3) -> bool:
	var d := b - a
	d.y = 0.0
	var length := d.length()
	if length < 0.05:
		return true
	var dir := d / length
	var perp := Vector3(-dir.z, 0.0, dir.x) * agent_clearance
	var start_cover := is_cover_at(a)
	var steps := int(length / segment_step) + 1
	for s in range(steps + 1):
		var p := a + dir * minf(s * segment_step, length)
		for off in [Vector3.ZERO, perp, -perp]:
			var c := cell_of(p + off)
			if not is_walkable(kind, c):
				return false
			var t := tile(c)
			if t == DOOR:
				var door: Door = door_at.get(c)
				if door == null or not door.is_passable():
					return false
			if kind == "survivor" and is_cover(t) != start_cover and off == Vector3.ZERO:
				return false
	return true


## Straight line free of anything that blocks movement for the hunter (used for dash decisions).
func straight_run_length(kind: String, from: Vector3, dir: Vector3, max_len: float) -> float:
	var step := TILE * 0.5
	var dist := 0.0
	while dist < max_len:
		var c := cell_of(from + dir * (dist + step))
		if not is_walkable(kind, c):
			return dist
		dist += step
	return max_len


func random_walkable(kind: String, rng: RandomNumberGenerator) -> Vector3:
	for i in range(200):
		var c := Vector2i(rng.randi_range(1, w - 2), rng.randi_range(1, h - 2))
		if is_walkable(kind, c) and tile(c) != DOOR:
			return center(c)
	return center(Vector2i(w / 2, h / 2))


## Raw A* cell path (unsmoothed), used for flank corridor penalties.
func find_cell_path(kind: String, from: Vector3, to: Vector3) -> Array[Vector2i]:
	var a: AStarGrid2D = astar[kind]
	var fc := nearest_walkable(kind, cell_of(from))
	var tc := nearest_walkable(kind, cell_of(to))
	var out: Array[Vector2i] = []
	if not is_walkable(kind, fc) or not is_walkable(kind, tc):
		return out
	for id in a.get_id_path(fc, tc, true):
		out.append(id)
	return out


## First closed door within `max_tiles` cells along the straight line a -> b (or null).
func blocking_door_between(a: Vector3, b: Vector3, max_tiles: int = 2) -> Door:
	var d := b - a
	d.y = 0.0
	var length := minf(d.length(), max_tiles * TILE)
	if length < 0.05:
		var c0 := cell_of(b)
		var door0: Door = door_at.get(c0)
		return door0 if door0 != null and not door0.is_passable() else null
	var dir := d.normalized()
	var s := 0.0
	while s <= length:
		var c := cell_of(a + dir * s)
		var door: Door = door_at.get(c)
		if door != null and not door.is_passable():
			return door
		s += TILE * 0.25
	return null


## First door within `max_tiles` cells along a -> b that the agent may pass but whose leaves are
## still sliding (Door.is_moving_blocked) - the AI waits in front of it instead of bumping.
func moving_door_between(a: Vector3, b: Vector3, max_tiles: int = 2) -> Door:
	var d := b - a
	d.y = 0.0
	var length := minf(d.length(), max_tiles * TILE)
	var dir := d.normalized() if d.length() > 0.05 else Vector3.ZERO
	var s := 0.0
	while s <= length:
		var door: Door = door_at.get(cell_of(a + dir * s))
		if door != null and door.is_moving_blocked():
			return door
		s += TILE * 0.25
	return null
