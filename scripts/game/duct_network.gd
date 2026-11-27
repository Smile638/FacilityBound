class_name DuctNetwork
extends Node
const VentScript = preload("res://scripts/props/ceiling_vent.gd")
## Runtime ceiling-vent graph on top of the nav grid. Vents sit over open indoor room floors only.

var world: World
var vents: Array = []  # CeilingVent
var links: Dictionary = {}  # index -> Array[int]


func setup(p_world: World) -> void:
	world = p_world
	_place_vents()
	_link_vents()


func nearest_vent(pos: Vector3, max_range := 999.0):
	var best = null
	var best_d := max_range
	for v in vents:
		var d: float = Vector3(pos.x, 0, pos.z).distance_to(v.floor_point())
		if d < best_d:
			best_d = d
			best = v
	return best


func neighbors(v) -> Array:
	var out: Array = []
	for i in links.get(v.index, []):
		out.append(vents[i])
	return out


## Short hop list from a to b (indices). Empty if missing.
func route(a, b) -> Array:
	if a == null or b == null:
		return []
	if a == b:
		return [a]
	var q: Array = [a.index]
	var prev := {a.index: -1}
	var qi := 0
	while qi < q.size():
		var i: int = q[qi]
		qi += 1
		if i == b.index:
			break
		for j in links.get(i, []):
			if not prev.has(j):
				prev[j] = i
				q.append(j)
	if not prev.has(b.index):
		return [a, b]
	var chain: Array = []
	var cur: int = b.index
	while cur != -1:
		chain.push_front(vents[cur])
		cur = int(prev.get(cur, -1))
		if chain.size() > 40:
			break
	return chain


func _place_vents() -> void:
	var nav: NavGrid = world.nav
	if nav == null or nav.w <= 0:
		return
	# Maps author their grates (Marker3D in group "vent_spot", e.g. Map/VentSpots/*); maps without
	# authored spots fall back to one grate per indoor building. Either way every grate sits over a
	# 3x3 block of open floor (no wall, cover, door or objective under it), so the hunter can stand
	# exactly under it (0 m offset) and the 2 s climb never fights a prop for range.
	var kept: Array = _authored_spots()
	if kept.is_empty():
		kept = _auto_spots()
	var i := 0
	for p in kept:
		var v = VentScript.new()
		v.network = self
		v.index = i
		v.ceiling = maxf(2.6, _ceiling_at(p) - 0.12)
		world.add_child(v)
		v.global_position = Vector3(p.x, v.ceiling, p.z)
		vents.append(v)
		i += 1


## Open floor for the hunter straight from the rasterised tiles. nav.is_walkable() is not usable
## here: the A* solids are only filled by nav.refresh() (update_survivor_nav), which runs after the
## ducts are placed, so every in-bounds cell read as walkable and grates landed on covers / walls.
func _floor_tile(c: Vector2i) -> bool:
	var t: int = world.nav.tile(c)
	return t == NavGrid.FLOOR_OUT or t == NavGrid.FLOOR_IN


## Cell c and its 8 neighbours are open floor under a ceiling, and no objective stands within 2.5 m.
func _clear_under(c: Vector2i) -> bool:
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			if not _floor_tile(c + Vector2i(dx, dy)):
				return false
	var p := NavGrid.center(c)
	if _ceiling_at(p) <= 0.0:
		return false
	for o in world.get_tree().get_nodes_in_group("objectives"):
		if o is Node3D and world.airport.is_ancestor_of(o):
			var op: Vector3 = (o as Node3D).global_position
			if Vector2(op.x - p.x, op.z - p.z).length() < 2.5:
				return false
	return true


## Nearest clear cell to c within max_r rings (c itself first). Vector2i(-1, -1) when none.
func _nearest_clear(c: Vector2i, max_r: int) -> Vector2i:
	if _clear_under(c):
		return c
	for r in range(1, max_r + 1):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if absi(dx) != r and absi(dy) != r:
					continue
				if _clear_under(c + Vector2i(dx, dy)):
					return c + Vector2i(dx, dy)
	return Vector2i(-1, -1)


## Authored grates: every Marker3D of the map in group "vent_spot", in scene order, snapped to the
## nearest clear cell (2 rings at most); spots closer than 6 m to an earlier grate are dropped.
func _authored_spots() -> Array:
	var kept: Array = []
	for m in world.get_tree().get_nodes_in_group("vent_spot"):
		if not (m is Node3D) or not world.airport.is_ancestor_of(m):
			continue
		var c := _nearest_clear(NavGrid.cell_of((m as Node3D).global_position), 2)
		if c == Vector2i(-1, -1):
			push_warning("vent spot %s has no clear floor under it" % m.name)
			continue
		var p := NavGrid.center(c)
		var ok := true
		for q in kept:
			if Vector2(p.x - q.x, p.z - q.z).length() < 6.0:
				ok = false
				break
		if ok:
			kept.append(p)
	return kept


## Fallback: one grate per indoor building, near its middle, at least 8 m apart (max 14).
func _auto_spots() -> Array:
	var nav: NavGrid = world.nav
	# Indoor components: open floor cells under a ceiling, flood-filled only through other indoor
	# cells. Nav rooms can merge indoor wings through an outdoor yard, which collapsed Freight Depot
	# to a single grate; grouping by indoor connectivity keeps a vent in each building.
	var indoor: Array[Vector2i] = []
	var seen := {}
	for y in nav.h:
		for x in nav.w:
			var c := Vector2i(x, y)
			if _floor_tile(c) and _ceiling_at(NavGrid.center(c)) > 0.0:
				indoor.append(c)
	var rooms: Array = []  # Array of Array[Vector2i]
	for start in indoor:
		if seen.has(start):
			continue
		var stack: Array[Vector2i] = [start]
		var cells: Array[Vector2i] = []
		seen[start] = true
		while not stack.is_empty():
			var c: Vector2i = stack.pop_back()
			cells.append(c)
			for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var n: Vector2i = c + d
				if seen.has(n) or not _floor_tile(n):
					continue
				if _ceiling_at(NavGrid.center(n)) <= 0.0:
					continue
				seen[n] = true
				stack.append(n)
		rooms.append(cells)
	var candidates: Array = []
	for cells in rooms:
		if cells.size() < 6:
			continue
		var open: Array[Vector2i] = []
		for c in cells:
			if _clear_under(c):
				open.append(c)
		if open.is_empty():
			continue
		var sx := 0
		var sz := 0
		for c in open:
			sx += c.x
			sz += c.y
		var mid := Vector2i(sx / open.size(), sz / open.size())
		var pick: Vector2i = open[0]
		var best := 99999
		for c in open:
			var d: int = absi(c.x - mid.x) + absi(c.y - mid.y)
			if d < best:
				best = d
				pick = c
		candidates.append(NavGrid.center(pick))
	# spread: drop a candidate if it's closer than 8 m to one already kept
	var kept: Array = []
	candidates.sort_custom(func(a, b): return a.x < b.x)
	for p in candidates:
		var ok := true
		for q in kept:
			if Vector3(p.x, 0, p.z).distance_to(Vector3(q.x, 0, q.z)) < 8.0:
				ok = false
				break
		if ok:
			kept.append(p)
	# cap so dense maps don't sprout a grate in every closet
	if kept.size() > 14:
		kept = kept.slice(0, 14)
	return kept


func _link_vents() -> void:
	var n := vents.size()
	for i in n:
		links[i] = []
	if n <= 1:
		return
	# k-nearest plus a chain so the graph stays connected across the map
	for i in n:
		var order: Array = []
		for j in n:
			if i == j:
				continue
			order.append([vents[i].floor_point().distance_to(vents[j].floor_point()), j])
		order.sort_custom(func(a, b): return a[0] < b[0])
		var k := mini(3, order.size())
		for t in k:
			var j: int = order[t][1]
			if not (j in links[i]):
				links[i].append(j)
			if not (i in links[j]):
				links[j].append(i)
	# join any separate clusters (k-nearest can leave two far wings unlinked): repeatedly link the
	# closest pair of grates across the first cluster and the rest until one graph remains
	while true:
		var comp := _component_of(0)
		if comp.size() >= n:
			break
		var best_a := -1
		var best_b := -1
		var best_d := INF
		for a in comp:
			for b in n:
				if comp.has(b):
					continue
				var d: float = vents[a].floor_point().distance_to(vents[b].floor_point())
				if d < best_d:
					best_d = d
					best_a = a
					best_b = b
		if best_b < 0:
			break
		links[best_a].append(best_b)
		links[best_b].append(best_a)
	# MST-like pass on remaining isolation
	for i in n:
		if (links[i] as Array).is_empty() and n > 1:
			var best_j := (i + 1) % n
			var best_d := INF
			for j in n:
				if i == j:
					continue
				var d: float = vents[i].floor_point().distance_to(vents[j].floor_point())
				if d < best_d:
					best_d = d
					best_j = j
			links[i].append(best_j)
			links[best_j].append(i)


## Grate indices reachable from grate i through the links.
func _component_of(i: int) -> Dictionary:
	var seen := {i: true}
	var q: Array = [i]
	while not q.is_empty():
		var a: int = q.pop_back()
		for b in links.get(a, []):
			if not seen.has(b):
				seen[b] = true
				q.append(b)
	return seen


func _ceiling_at(p: Vector3) -> float:
	if world.airport == null:
		return 0.0
	var best := 0.0
	for z in world.airport.find_children("*", "Zone", true, false):
		if not (z is Node3D) or not ("ceiling_height" in z) or not ("size" in z):
			continue
		var h: float = z.ceiling_height
		if h <= 0.0:
			continue
		var sz: Vector2 = z.size
		var d: Vector3 = p - (z as Node3D).global_position
		if absf(d.x) <= sz.x * 0.5 - 0.4 and absf(d.z) <= sz.y * 0.5 - 0.4:
			best = maxf(best, h)
	return best
