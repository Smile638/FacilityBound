extends SceneTree
## Authoring helper: survivor v2 body + animation frames for survivor and monster. Needs a renderer:
##   godot --path . --rendering-driver opengl3 --script res://tools/anim_showcase.gd -- --out=/tmp/shots
## Writes surv_model_{front,back,side,closeup}.png, surv_<state>_<n>.png, mon_<state>_<n>.png and
## prints the posed body height for crouch / crawl (must stay under the 0.8 m crouch capsule / cover decks).

var out_dir := "/tmp"
var cam: Camera3D


func _shot(name: String) -> void:
	await process_frame
	await process_frame
	var img := get_root().get_texture().get_image()
	img.save_png(out_dir.path_join(name))
	print("[shot] ", out_dir.path_join(name))


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out_dir = a.get_slice("=", 1)
	_run.call_deferred()


func _studio(root: Node3D) -> void:
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.2, 0.22, 0.25)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.8, 0.8, 0.85)
	e.ambient_light_energy = 0.55
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.environment = e
	root.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-38, 35, 0)
	sun.light_energy = 1.3
	sun.shadow_enabled = true
	root.add_child(sun)
	var floor_mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(60, 60)
	floor_mi.mesh = pm
	floor_mi.material_override = MeshKit.mat("map_floor_hangar")
	root.add_child(floor_mi)


func _pose(target: Node, state: Dictionary, secs: float, is_monster := false) -> void:
	var n := int(secs * 60.0)
	for i in n:
		target.animate(state, 1.0 / 60.0)
		# fake travel for the gait: animate() advances the cycle from the speed itself


func _run() -> void:
	var root := Node3D.new()
	get_root().add_child(root)
	_studio(root)
	cam = Camera3D.new()
	root.add_child(cam)
	cam.fov = 40
	cam.current = true
	var rig := SurvivorRig.new()
	root.add_child(rig)
	rig.build()
	rig.jacket_mat.albedo_color = Color(0.95, 0.75, 0.25)
	await process_frame
	# model turnaround (idle)
	_pose(rig, {}, 1.0)
	for v in [["front", Vector3(0, 1.0, -3.6)], ["back", Vector3(0, 1.0, 3.6)], ["side", Vector3(3.6, 1.0, 0)]]:
		cam.position = v[1]
		cam.look_at(Vector3(0, 0.9, 0))
		await _shot("surv_model_%s.png" % v[0])
	cam.fov = 28
	cam.position = Vector3(0.9, 1.55, -1.6)
	cam.look_at(Vector3(0, 1.35, 0))
	await _shot("surv_model_closeup.png")
	cam.fov = 40
	# animation frames, three-quarter side view
	cam.position = Vector3(3.2, 1.0, -2.0)
	cam.look_at(Vector3(0, 0.75, 0))
	var states := [
		["idle", {}, 0.0],
		["walk", {"speed": 5.4, "run_mult": 1.0}, 0.0],
		["run", {"speed": 12.4, "running": true, "run_mult": 1.5}, 0.0],
		["crouch", {"crouching": true}, 0.0],
		["crouchwalk", {"crouching": true, "speed": 2.9}, 0.0],
		["crawl", {"crouching": true, "crawling": true, "speed": 2.9}, 0.0],
		["interact", {"interacting": true}, 0.0],
		["caught", {"caught": true}, 0.0],
		["escaped", {"won": true}, 0.0],
	]
	for st in states:
		_pose(rig, st[1], 1.2)
		for f in 3:
			_pose(rig, st[1], 0.13)
			await _shot("surv_%s_%d.png" % [st[0], f])
		if st[0] in ["crouch", "crouchwalk", "crawl"]:
			print("[anim] survivor %s: posed body top %.2f m" % [st[0], rig.pose_top()])
	rig.queue_free()
	# monster
	var stats: HunterStats = load("res://balance/hunter_stats.tres")
	var sstats: SurvivorStats = load("res://balance/survivor_stats.tres")
	var monster: MonsterModel = (load("res://scenes/prefabs/monster_model.tscn") as PackedScene).instantiate()
	root.add_child(monster)
	monster.set_height(stats.height_scale_vs_player * sstats.stand_height)
	await process_frame
	cam.position = Vector3(7.5, 2.4, -5.0)
	cam.look_at(Vector3(0, 2.0, 0))
	var mstates := [
		["idle", {}],
		["walk", {"speed_ratio": 0.6}],
		["momentum_run", {"speed_ratio": 1.5}],
		["windup", {"windup": 0.9}],
		["dash", {"dashing": true, "speed_ratio": 1.5}],
		["stun", {"stunned": 1.5}],
		["catch", {"caught": true}],
	]
	for st in mstates:
		var d: Dictionary = st[1]
		if st[0] == "catch":
			_pose(monster, {}, 0.6)
			for f in 3:
				_pose(monster, d, 0.2)
				await _shot("mon_%s_%d.png" % [st[0], f])
			continue
		_pose(monster, d, 1.2)
		for f in 3:
			_pose(monster, d, 0.15)
			await _shot("mon_%s_%d.png" % [st[0], f])
	print("[anim] monster eye height (stable) %.2f m, stooped blend eye %.2f" % [monster.eye_height(), monster._eye_stooped * monster._scale])
	quit()
