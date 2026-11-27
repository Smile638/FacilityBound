extends SceneTree
## Authoring helper: lines up the door prefabs (boarded sealed + smashed, keycard closed /
## half-slid / open, exit shutter down / half-rolled / up) in a small lit corridor and saves
## close-up screenshots. Needs a renderer:
##   godot --path . --script res://tools/door_showcase.gd -- --out=/tmp/shots

var out_dir := "user://"


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out_dir = a.get_slice("=", 1)
	var root := Node3D.new()
	get_root().add_child(root)
	var gs := GDScript.new()
	gs.source_code = "extends Node\nvar power_on := true\n"
	gs.reload()
	var fake_world := Node.new()
	fake_world.set_script(gs)
	root.add_child(fake_world)

	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.02, 0.02, 0.03)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.5, 0.5, 0.55)
	e.ambient_light_energy = 0.35
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.environment = e
	root.add_child(env)
	var floor_mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(90, 30)
	floor_mi.position = Vector3(28, 0, 0)
	floor_mi.mesh = pm
	var fm := StandardMaterial3D.new()
	fm.albedo_color = Color(0.2, 0.2, 0.22)
	floor_mi.material_override = fm
	root.add_child(floor_mi)

	# [prefab, sealed, is_open, open_amount (-1 = wherever the state puts it)]
	var specs := [
		["boarded_door", true, false, -1.0],
		["boarded_door", false, false, -1.0],
		["keycard_door", false, false, -1.0],
		["keycard_door", false, true, 0.5],
		["keycard_door", false, true, -1.0],
		["exit", false, false, -1.0],
		["exit", false, true, 0.5],
		["exit", false, true, -1.0],
	]
	var doors := []
	var wall_scene: PackedScene = load("res://scenes/prefabs/wall.tscn")
	for i in specs.size():
		var x := i * 8.0
		var d: Node3D = (load("res://scenes/prefabs/%s.tscn" % specs[i][0]) as PackedScene).instantiate()
		if specs[i][0] == "exit":
			d.set("exit_name", "N")
			d.set("size", Vector3(4, 3.6, 2))
		d.position = Vector3(x, 0, 0)
		root.add_child(d)
		doors.append([d, specs[i]])
		for side in [-1.0, 1.0]:
			var wl: Node3D = wall_scene.instantiate()
			wl.set("size", Vector3(2, 4.6, 2))
			wl.position = Vector3(x + side * 3.0, 0, 0)
			root.add_child(wl)
		var sl := SpotLight3D.new()
		sl.position = Vector3(x + 1.2, 1.7, 4.5)
		sl.look_at_from_position(sl.position, Vector3(x, 1.5, 0))
		sl.spot_range = 12.0
		sl.spot_angle = 32.0
		sl.light_energy = 3.0
		sl.shadow_enabled = true
		root.add_child(sl)
	var cam := Camera3D.new()
	cam.fov = 60
	root.add_child(cam)
	cam.current = true
	_shoot(cam, doors, fake_world)


func _shoot(cam: Camera3D, doors: Array, fake_world: Node) -> void:
	await process_frame  # doors run _ready after _initialize; set their states afterwards
	for pair in doors:
		var d: Node = pair[0]
		d.set("world", fake_world)
		if pair[1][0] == "boarded_door":
			d.set("sealed", pair[1][1])
		if pair[1][2]:
			d.set("is_open", true)
		d.call("refresh_visuals")
		d.call("snap_motion", pair[1][3])
		d.set_physics_process(false)  # freeze mid-slide for the shot
	var shots := [
		["door_boarded.png", Vector3(4.0, 1.8, 6.2), Vector3(4.0, 1.8, 0)],
		["door_keycard_closed.png", Vector3(16.3, 1.8, 5.0), Vector3(16.0, 1.9, 0)],
		["door_keycard_half.png", Vector3(24.3, 1.8, 5.0), Vector3(24.0, 1.9, 0)],
		["door_keycard_open.png", Vector3(32.3, 1.8, 5.0), Vector3(32.0, 1.9, 0)],
		["door_keycard_reader_closeup.png", Vector3(18.6, 1.45, 1.8), Vector3(18.3, 1.3, 1.0)],
		["door_exit_closed.png", Vector3(40.0, 2.2, 6.5), Vector3(40.0, 2.4, 0)],
		["door_exit_half.png", Vector3(48.0, 2.2, 6.5), Vector3(48.0, 2.4, 0)],
		["door_exit_open.png", Vector3(56.0, 2.2, 6.5), Vector3(56.0, 2.4, 0)],
		["door_lineup.png", Vector3(28.0, 5.0, 20.0), Vector3(28.0, 1.8, 0)],
	]
	for s in shots:
		cam.look_at_from_position(s[1], s[2])
		for i in 20:
			await process_frame
		var img := get_root().get_texture().get_image()
		img.save_png(out_dir.path_join(s[0]))
		print("[showcase] saved ", s[0])
	quit()
