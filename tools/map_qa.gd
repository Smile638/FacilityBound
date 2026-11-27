extends SceneTree
## Map QA pass (authoring helper, headless OK): loads airport.tscn with a stand-in world and
## reports anything placed wrong - floating / sunk props, overlapping solids, hanging things the
## monster (4.5 m) would walk through, card readers with no wall behind them, hanging fixtures
## with no ceiling above, objectives inside blocked cells, signs clipping walls.
##   godot --headless --path . --script res://tools/map_qa.gd [-- --map=freight_depot]
## Exit code 0 = clean, 1 = problems (listed).

const MONSTER_H := 4.5
const CEIL := 5.95
var problems: Array[String] = []

const MAP_SCENES := {"airport": "res://scenes/airport.tscn", "freight_depot": "res://scenes/maps/freight_depot.tscn", "test_range": "res://scenes/maps/test_range.tscn"}
var map_path := "res://scenes/airport.tscn"


func _pick_map() -> void:  # --map=<id or res:// path>
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--map="):
			var v := a.get_slice("=", 1)
			map_path = MAP_SCENES.get(v, v)


func _initialize() -> void:
	_pick_map()
	var gs := GDScript.new()
	gs.source_code = "extends Node\nvar power_on := true\nvar time := 0.0\nvar survivor = null\n"
	gs.reload()
	var fake_world := Node.new()
	fake_world.set_script(gs)
	get_root().add_child(fake_world)
	var airport: Node3D = (load(map_path) as PackedScene).instantiate()
	get_root().add_child(airport)
	_run.call_deferred(airport, fake_world)


func _is(n: Object, cls: String) -> bool:
	var sc: Script = n.get_script() if n else null
	while sc:
		if sc.get_global_name() == cls:
			return true
		sc = sc.get_base_script()
	return false


func _aabb_of(n: Node) -> AABB:
	var box := AABB()
	var first := true
	var stack: Array[Node] = [n]
	while not stack.is_empty():
		var c: Node = stack.pop_back()
		if c is MeshInstance3D and (c as MeshInstance3D).mesh != null and (c as Node3D).is_visible_in_tree():
			var a: AABB = (c as MeshInstance3D).global_transform * (c as MeshInstance3D).get_aabb()
			box = a if first else box.merge(a)
			first = false
		for k in c.get_children():
			stack.append(k)
	return box


func _rect3(n: Node) -> AABB:
	var r: Rect2 = n.get_world_rect()
	var h := 6.0
	if _is(n, "CoverProp"):
		h = n.size().y
	elif "size" in n and n.get("size") is Vector3:
		h = (n.get("size") as Vector3).y
	return AABB(Vector3(r.position.x, 0, r.position.y), Vector3(r.size.x, h, r.size.y))


func _run(airport: Node3D, fake_world: Node) -> void:
	await process_frame
	await process_frame
	for d in get_nodes_in_group("doors"):
		d.world = fake_world
		d.refresh_visuals()
	var space := airport.get_world_3d().direct_space_state
	await physics_frame
	await physics_frame
	# ---------------------------------------------------------------- floor contact
	var standing: Array[Node] = []
	for n in airport.find_children("*", "", true, false):
		if _is(n, "CoverProp") or _is(n, "LowCover") or (_is(n, "WallBlock")) or _is(n, "Objective"):
			standing.append(n)
	for n in standing:
		var a := _aabb_of(n)
		if a.size == Vector3.ZERO:
			continue
		if _is(n, "Objective") and not n.get_node("Visual").visible:
			continue
		if a.position.y > 0.06:
			problems.append("FLOATING  %s bottom at %.2f m" % [n.name, a.position.y])
		if a.position.y < -0.06:
			problems.append("SUNK      %s bottom at %.2f m" % [n.name, a.position.y])
		if a.end.y > CEIL + 0.3 and not (_is(n, "WallBlock")) and not (_is(n, "Objective")):
			problems.append("THROUGH CEILING %s top at %.2f m" % [n.name, a.end.y])
	# ---------------------------------------------------------------- overlapping solids
	var solids: Array[Node] = []
	for n in airport.find_children("*", "", true, false):
		if (_is(n, "CoverProp") or _is(n, "LowCover") or (_is(n, "Door"))) and n.has_method("get_world_rect"):
			solids.append(n)
	var walls: Array[Node] = []
	for n in get_nodes_in_group("nav_blocker"):
		if _is(n, "WallBlock"):
			walls.append(n)
	for i in solids.size():
		var a := _rect3(solids[i]).grow(-0.03)
		for j in range(i + 1, solids.size()):
			if _is(solids[i], "Door") and _is(solids[j], "Door"):
				continue
			if a.intersects(_rect3(solids[j]).grow(-0.03)):
				problems.append("OVERLAP   %s <-> %s" % [solids[i].name, solids[j].name])
		if _is(solids[i], "Door"):
			continue
		for wl in walls:
			if a.intersects(_rect3(wl).grow(-0.03)):
				problems.append("CLIPS WALL %s <-> %s" % [solids[i].name, wl.name])
	# objectives must stand on free floor, clear of solids
	for o in get_nodes_in_group("objectives"):
		var p: Vector3 = o.global_position
		var pa := AABB(p - Vector3(0.4, 0, 0.4), Vector3(0.8, 2, 0.8))
		for s in solids + walls:
			if pa.intersects(_rect3(s).grow(-0.03)):
				problems.append("OBJECTIVE BLOCKED %s inside %s" % [o.name, s.name])
	# ---------------------------------------------------------------- hanging things
	var ceilings: Array[AABB] = []
	for z in airport.find_children("*", "", true, false).filter(func(x): return _is(x, "Zone")):
		if z.ceiling_height > 0.0:
			ceilings.append(AABB(z.global_position - Vector3(z.size.x * 0.5, 0, z.size.y * 0.5), Vector3(z.size.x, z.ceiling_height, z.size.y)))
	for l in airport.find_children("*", "", true, false).filter(func(x): return _is(x, "PowerLamp")):
		var a := _aabb_of(l.get_node("_Detail"))
		var fixture_bottom: float = l.global_position.y + 0.1
		if fixture_bottom < MONSTER_H + 0.1:
			problems.append("HEAD HEIGHT %s fixture at %.2f m (monster is %.1f m)" % [l.name, fixture_bottom, MONSTER_H])
		var p: Vector3 = l.global_position
		var covered := false
		for c in ceilings:
			if c.has_point(Vector3(p.x, 1.0, p.z)):
				covered = true
		if l.mount == 0 and not covered:
			problems.append("NO CEILING %s hangs from rods with nothing above" % l.name)
		if l.mount == 1 and a.position.y > 0.06:
			problems.append("FLOATING  %s pole base at %.2f" % [l.name, a.position.y])
		for wl in walls:
			if _rect3(wl).has_point(Vector3(p.x, 1.0, p.z)):
				problems.append("IN WALL   %s inside %s" % [l.name, wl.name])
	for z in airport.find_children("*", "", true, false).filter(func(x): return _is(x, "Zone")):
		var sg := z.get_node_or_null("_Sign") as MeshInstance3D
		if sg and sg.mesh:
			var a: AABB = sg.global_transform * sg.get_aabb()
			if a.position.y < MONSTER_H + 0.1:
				problems.append("HEAD HEIGHT sign %s bottom at %.2f" % [z.name, a.position.y])
			for wl in walls:
				if a.intersects(_rect3(wl)):
					problems.append("SIGN CLIPS %s <-> %s" % [z.name, wl.name])
		var title := z.get_node_or_null("Title") as Label3D
		if title and title.visible and title.text != "":
			problems.append("FLOATING LABEL %s title '%s' standing at floor level" % [z.name, title.text])
	# ---------------------------------------------------------------- door readers need a wall behind
	for d in get_nodes_in_group("doors"):
		if d.kind == 0:
			continue
		for rp in ["Pivot/ReaderFront", "Pivot/ReaderBack"]:
			var rd := d.get_node_or_null(rp) as MeshInstance3D
			if rd == null or not rd.visible:
				continue
			var pivot := d.get_node("Pivot") as Node3D
			var out_dir: Vector3 = (pivot.global_basis * Vector3(0, 0, 1 if rp.ends_with("Front") else -1)).normalized()
			var from := rd.global_position + out_dir * 0.2
			var q := PhysicsRayQueryParameters3D.create(from, rd.global_position - out_dir * 0.3, 1)
			var hit := space.intersect_ray(q)
			if hit.is_empty():
				problems.append("FLOATING  reader %s/%s at %s (no wall behind it)" % [d.name, rp.get_file(), str(rd.global_position.snapped(Vector3.ONE * 0.01))])
			elif (hit["position"] as Vector3).distance_to(rd.global_position) > 0.12:
				problems.append("GAP       reader %s/%s %.2f m off the wall" % [d.name, rp.get_file(), (hit["position"] as Vector3).distance_to(rd.global_position)])
	print("[qa] checked %d standing props, %d solids, %d walls, %d lamps, %d doors, %d objectives" % [standing.size(), solids.size(), walls.size(), airport.find_children("*", "", true, false).filter(func(x): return _is(x, "PowerLamp")).size(), get_nodes_in_group("doors").size(), get_nodes_in_group("objectives").size()])
	for p in problems:
		print(p)
	print("[qa] %d problem(s)" % problems.size())
	quit(1 if problems.size() > 0 else 0)
