extends SceneTree
## Authoring helper: screenshots of the monster model. Needs a renderer:
##   godot --path . --rendering-driver opengl3 --script res://tools/monster_showcase.gd -- --out=/tmp/shots
## 1) studio front / side / stooped-under-doorway with a 1.8 m survivor-sized reference,
## 2) in the real game (you survive): the survivor's first-person view of the monster in the dark,
##    flashlight on and off.

var out_dir := "/tmp"
var prefix := "v5_"


func _shot(name: String) -> void:
	await process_frame
	await process_frame
	await create_timer(0.4).timeout
	var img := get_root().get_texture().get_image()
	img.save_png(out_dir.path_join(name))
	print("[shot] ", out_dir.path_join(name))


var scene_path := "res://scenes/prefabs/monster_model.tscn"


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out_dir = a.get_slice("=", 1)
		if a.begins_with("--scene="):
			scene_path = a.get_slice("=", 1)
		if a.begins_with("--prefix="):
			prefix = a.get_slice("=", 1)
	_run.call_deferred()


func _run() -> void:
	var root := Node3D.new()
	get_root().add_child(root)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.32, 0.34, 0.38)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.8, 0.8, 0.85)
	e.ambient_light_energy = 0.5
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.environment = e
	root.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-40, 30, 0)
	sun.light_energy = 1.4
	root.add_child(sun)
	var floor_mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(40, 40)
	floor_mi.mesh = pm
	var fm := StandardMaterial3D.new()
	fm.albedo_color = Color(0.55, 0.55, 0.58)
	floor_mi.material_override = fm
	root.add_child(floor_mi)
	var stats: HunterStats = load("res://balance/hunter_stats.tres")
	var sstats: SurvivorStats = load("res://balance/survivor_stats.tres")
	var h := stats.height_scale_vs_player * sstats.stand_height
	var monster: MonsterModel = (load(scene_path) as PackedScene).instantiate()
	root.add_child(monster)
	monster.set_height(h)
	monster.rotation_degrees.y = 0.0  # faces -Z
	# survivor-sized reference (1.8 m capsule)
	var ref := MeshInstance3D.new()
	var cm := CapsuleMesh.new()
	cm.radius = 0.4
	cm.height = sstats.stand_height
	ref.mesh = cm
	var rm := StandardMaterial3D.new()
	rm.albedo_color = Color(0.25, 0.55, 0.9)
	ref.material_override = rm
	ref.position = Vector3(1.6, sstats.stand_height * 0.5, 1.6)
	root.add_child(ref)
	var cam := Camera3D.new()
	root.add_child(cam)
	cam.fov = 50
	cam.current = true
	await process_frame
	print("[monster] height %.2f m (x%.2f of survivor %.2f m), top of mesh %.2f m, eyes %.2f m" % [h, stats.height_scale_vs_player, sstats.stand_height, monster.top_height(), monster.eye_height()])
	cam.position = Vector3(0.8, 2.4, -9.5)
	cam.look_at(Vector3(0.8, 2.2, 0))
	await _shot(prefix + "monster_front.png")
	cam.position = Vector3(-9.5, 2.4, 0.3)
	cam.look_at(Vector3(0, 2.2, 0.3))
	await _shot(prefix + "monster_side.png")
	cam.position = Vector3(0.7, 4.3, -1.9)
	cam.look_at(Vector3(0, 3.85, 0))
	await _shot(prefix + "monster_head_closeup.png")
	cam.position = Vector3(1.3, 4.75, -0.9)
	cam.look_at(Vector3(0.1, 4.25, 0.05))
	await _shot(prefix + "monster_horns_closeup.png")
	cam.position = Vector3(0.9, 3.3, -2.2)
	cam.look_at(Vector3(0, 3.05, 0))
	await _shot(prefix + "monster_torso_closeup.png")
	# feet seen exactly from the side (stump pads, nothing forward/back) and the spike hands
	cam.position = Vector3(-1.3, 0.28, 0.0)
	cam.look_at(Vector3(0, 0.15, 0.0))
	await _shot(prefix + "monster_feet_side_closeup.png")
	cam.position = Vector3(0.5, 0.5, -2.0)
	cam.look_at(Vector3(0, 0.3, 0.0))
	await _shot(prefix + "monster_feet_front_closeup.png")
	var hr := monster.get_node("Rig/Hips/Spine/Chest/ArmR/Elbow/Wrist") as Node3D if monster.has_node("Rig/Hips/Spine/Chest/ArmR/Elbow/Wrist") else null
	var hp := Vector3(-0.6, 1.9, 0) if hr == null else hr.global_position
	cam.position = hp + Vector3(-0.35, -0.2, -1.1)
	cam.look_at(hp + Vector3(0, -0.28, 0))
	await _shot(prefix + "monster_hand_closeup.png")
	# whole right arm (shoulder -> elbow -> forearm spike), from the front-right
	var el := monster.get_node_or_null("Rig/Hips/Spine/Chest/ArmR/Elbow") as Node3D
	if el:
		var ep := el.global_position
		cam.position = ep + Vector3(1.6, -0.6, -2.6)
		cam.look_at(ep + Vector3(0, -0.75, 0))
		await _shot(prefix + "monster_arm_closeup.png")
	# stooped under a 3.2 m doorway frame
	monster.set_stooped(true)
	await process_frame
	print("[monster] stooped top %.2f m, eyes %.2f m (doorways are 3.2 m, exits 3.6 m)" % [monster.top_height(), monster.eye_height()])
	var frame_mat := StandardMaterial3D.new()
	frame_mat.albedo_color = Color(0.4, 0.3, 0.2)
	for p in [[Vector3(0, 1.6, 2.1), Vector3(0.3, 3.2, 0.3)], [Vector3(0, 1.6, -2.1), Vector3(0.3, 3.2, 0.3)], [Vector3(0, 3.35, 0), Vector3(0.3, 0.3, 4.5)]]:
		var b := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = p[1]
		b.mesh = bm
		b.material_override = frame_mat
		b.position = p[0]
		root.add_child(b)
	monster.rotation_degrees.y = 90.0  # walking through the doorway along -X
	ref.visible = false
	cam.position = Vector3(-1.0, 2.0, -9.0)
	cam.look_at(Vector3(0, 1.9, 0))
	await _shot(prefix + "monster_stooped_doorway.png")
	quit()
