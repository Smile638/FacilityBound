extends SceneTree
## Authoring helper (item 37): monster turnaround + animation frames with a player-height reference.
##   godot --path . --rendering-driver opengl3 --script res://tools/monster_turnaround.gd -- --out=DIR --prefix=after_ [--scene=res://...] [--height-scale=2.5]
## Shots: front / side / 3-4 (orthographic, 1 m grid on the back wall, a 1.8 m survivor rig beside it),
## then animation frames (side view): idle, walk, momentum run, sprint, wind-up, dash, stun, catch,
## vent reach, stooped. Prints the measurements (top, eye, shoulder, head-vs-shoulder, hunch angle).

var out_dir := "/tmp"
var prefix := ""
var scene_path := "res://scenes/prefabs/monster_model.tscn"
var hscale := -1.0


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out_dir = a.get_slice("=", 1)
		elif a.begins_with("--scene="):
			scene_path = a.get_slice("=", 1)
		elif a.begins_with("--prefix="):
			prefix = a.get_slice("=", 1)
		elif a.begins_with("--height-scale="):
			hscale = float(a.get_slice("=", 1))
	DirAccess.make_dir_recursive_absolute(out_dir)
	_run.call_deferred()


func _shot(name: String) -> void:
	await process_frame
	await process_frame
	await create_timer(0.25).timeout
	var img := get_root().get_texture().get_image()
	img.save_png(out_dir.path_join(prefix + name))
	print("[shot] ", out_dir.path_join(prefix + name))


func _gpos(m: Node3D, p: String) -> Vector3:
	var n := m.get_node_or_null(p) as Node3D
	return n.global_position if n else Vector3.ZERO


func _run() -> void:
	var root := Node3D.new()
	get_root().add_child(root)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.30, 0.32, 0.36)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.8, 0.8, 0.85)
	e.ambient_light_energy = 0.55
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.environment = e
	root.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-35, 35, 0)
	sun.light_energy = 1.3
	root.add_child(sun)
	var floor_mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(40, 40)
	floor_mi.mesh = pm
	var fm := StandardMaterial3D.new()
	fm.albedo_color = Color(0.5, 0.5, 0.53)
	floor_mi.material_override = fm
	root.add_child(floor_mi)
	# 1 m height lines on a backdrop (two backdrops: behind for the front view, beside for the side view)
	var lm := StandardMaterial3D.new()
	lm.albedo_color = Color(0.85, 0.85, 0.3)
	lm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var lines: Array[Node3D] = []
	for y in range(1, 7):
		for spec in [[Vector3(0, y, 3.0), Vector3(8, 0.02, 0.02)], [Vector3(-3.0, y, 0), Vector3(0.02, 0.02, 8)]]:
			var b := MeshInstance3D.new()
			var bm := BoxMesh.new()
			bm.size = spec[1]
			b.mesh = bm
			b.material_override = lm
			b.position = spec[0]
			root.add_child(b)
			lines.append(b)
	var stats: HunterStats = load("res://balance/hunter_stats.tres")
	var sstats: SurvivorStats = load("res://balance/survivor_stats.tres")
	var hs := hscale if hscale > 0.0 else stats.height_scale_vs_player
	var h := hs * sstats.stand_height
	var monster: MonsterModel = (load(scene_path) as PackedScene).instantiate()
	root.add_child(monster)
	monster.set_height(h)
	# survivor rig reference (1.8 m), standing beside it
	var surv: Node3D = null
	var sscn := "res://scenes/prefabs/survivor_rig.tscn"
	if ResourceLoader.exists(sscn):
		surv = (load(sscn) as PackedScene).instantiate()
	else:
		surv = SurvivorRig.new()
	root.add_child(surv)
	surv.position = Vector3(1.7, 0, 0)
	var cam := Camera3D.new()
	root.add_child(cam)
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 6.4
	cam.current = true
	await process_frame
	await process_frame
	# measurements
	var top := monster.top_height()
	var eye := monster.eye_height()
	var sh := (_gpos(monster, "Rig/Hips/Spine/Chest/ArmL") + _gpos(monster, "Rig/Hips/Spine/Chest/ArmR")) * 0.5
	var head := _gpos(monster, MonsterModel.HEAD_PATH)
	var hips := _gpos(monster, "Rig/Hips")
	var neck := _gpos(monster, "Rig/Hips/Spine/Chest/Neck")
	var trunk := neck - hips
	var hunch := rad_to_deg(atan2(-trunk.z, trunk.y))
	var tipmin := 99.0
	for m in monster.find_children("ForearmSpike", "MeshInstance3D", true, false):
		var mi := m as MeshInstance3D
		tipmin = minf(tipmin, (mi.global_transform * mi.get_aabb()).position.y)
	var knee := _gpos(monster, "Rig/Hips/LegL/Knee")
	print("[turn] %s height_scale %.2f -> target %.2f m | top %.2f m | eye %.2f m | shoulders y %.2f z %.2f | head y %.2f z %.2f (head %.2f m %s shoulders, %.2f m in front) | hips %.2f | knee %.2f | spike tips lowest %.2f m | trunk hunch %.0f deg from vertical"
		% [prefix, hs, h, top, eye, sh.y, sh.z, head.y, head.z, absf(head.y - sh.y), "below" if head.y < sh.y else "above", sh.z - head.z, hips.y, knee.y, tipmin, hunch])
	var mid := top * 0.5
	cam.position = Vector3(0.85, mid, -12)
	cam.look_at(Vector3(0.85, mid, 0))
	await _shot("turn_front.png")
	surv.position = Vector3(0, 0, 1.6)
	cam.position = Vector3(-12, mid, 0.3)
	cam.look_at(Vector3(0, mid, 0.3))
	await _shot("turn_side.png")
	surv.position = Vector3(1.3, 0, -0.4)
	for l in lines:
		l.visible = false
	cam.projection = Camera3D.PROJECTION_PERSPECTIVE
	cam.fov = 38
	cam.position = Vector3(-6.5, mid + 0.8, -7.5)
	cam.look_at(Vector3(0.5, mid - 0.1, 0.0))
	await _shot("turn_34.png")
	# animation frames (side view, perspective 3/4 from the front-left)
	surv.visible = false
	var poses := [
		["idle", {"speed_ratio": 0.0}, 1.5],
		["walk", {"speed_ratio": 0.6}, 1.3],
		["run", {"speed_ratio": 1.5}, 1.1],
		["sprint", {"speed_ratio": 12.8 / 7.0}, 1.0],
		["windup", {"speed_ratio": 0.0, "windup": 0.8}, 1.2],
		["dash", {"speed_ratio": 1.5, "dashing": true}, 0.9],
		["stun", {"speed_ratio": 0.0, "stunned": 1.0}, 0.83],
		["catch", {"speed_ratio": 0.0, "caught": true}, 1.0],
		["reach", {"speed_ratio": 0.0, "reach": 0.8}, 1.0],
	]
	cam.position = Vector3(-8.5, mid + 0.6, -5.5)
	cam.look_at(Vector3(0, mid - 0.2, 0))
	for p in poses:
		var st: Dictionary = p[1]
		var n := int(float(p[2]) * 60.0)
		for i in n:
			monster.animate(st, 1.0 / 60.0)
		await process_frame
		var tm := monster.top_height()
		var sp := 99.0
		for m in monster.find_children("ForearmSpike", "MeshInstance3D", true, false):
			var mi := m as MeshInstance3D
			sp = minf(sp, (mi.global_transform * mi.get_aabb()).position.y)
		print("[turn] %s anim %-7s top %.2f m  spike tips lowest %.2f m  eye(stable) %.2f" % [prefix, p[0], tm, sp, monster.eye_height()])
		await _shot("anim_%s.png" % p[0])
	monster.set_stooped(true)
	for i in 90:
		monster.animate({"speed_ratio": 0.6}, 1.0 / 60.0)
	await process_frame
	print("[turn] %s stooped top %.2f m eye %.2f m" % [prefix, monster.top_height(), monster.eye_height()])
	await _shot("anim_stoop_walk.png")
	quit()
