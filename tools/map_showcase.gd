extends SceneTree
## Authoring helper: loads the real airport.tscn with the power on and saves a screenshot
## walkthrough (rooms, props, doors, overview) - the QA eyeball pass. Needs a renderer:
##   godot --path . --rendering-driver opengl3 --script res://tools/map_showcase.gd -- --out=/tmp/shots [--only=name]
##   [--map=freight_depot] [--shot=name.png,px,py,pz,tx,ty,tz ...]  (--shot replaces the airport list)
## Ambient is brighter than the game's night so the art reads; --dark uses game-like lighting.

var out_dir := "user://"
var only := ""
var dark := false
var shots: Array = []

const MAP_SCENES := {"airport": "res://scenes/airport.tscn", "freight_depot": "res://scenes/maps/freight_depot.tscn"}
var map_path := "res://scenes/airport.tscn"


func _pick_map() -> void:  # --map=<id or res:// path>
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--map="):
			var v := a.get_slice("=", 1)
			map_path = MAP_SCENES.get(v, v)

# name, camera position, look-at target
const SHOTS := [
	["map_office_n.png", Vector3(37.0, 1.7, 19.5), Vector3(26.0, 0.8, 4.0)],
	["map_office_s.png", Vector3(37.0, 1.7, 124.5), Vector3(26.0, 0.8, 140.0)],
	["map_storage_n.png", Vector3(58.0, 1.7, 19.5), Vector3(72.0, 0.8, 5.0)],
	["map_exit_hall_n.png", Vector3(100.0, 1.7, 19.0), Vector3(100.0, 1.8, 1.0)],
	["map_gate_lounge_n.png", Vector3(124.0, 1.7, 19.5), Vector3(140.0, 0.8, 6.0)],
	["map_maintenance_n.png", Vector3(169.0, 1.7, 19.5), Vector3(154.0, 0.8, 4.0)],
	["map_concourse_n.png", Vector3(57.0, 1.7, 37.0), Vector3(110.0, 1.2, 30.0)],
	["map_west_hangar.png", Vector3(26.0, 1.8, 84.0), Vector3(14.0, 1.0, 60.0)],
	["map_tarmac_aircraft.png", Vector3(70.0, 2.2, 46.0), Vector3(90.0, 1.0, 60.0)],
	["map_keycard_door_room.png", Vector3(88.0, 1.7, 12.0), Vector3(81.0, 1.8, 12.0)],
	["map_reader_closeup.png", Vector3(84.2, 1.45, 9.6), Vector3(82.0, 1.3, 9.6)],
	["map_survivor_eyes.png", Vector3(100.0, 1.5, 110.0), Vector3(100.0, 1.4, 130.0)],
	["map_overview.png", Vector3(100.0, 175.0, 72.0), Vector3(100.0, 0.0, 72.0)],
]


func _initialize() -> void:
	_pick_map()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="):
			var f := a.get_slice("=", 1).split(",")
			shots.append([f[0], Vector3(float(f[1]), float(f[2]), float(f[3])), Vector3(float(f[4]), float(f[5]), float(f[6]))])
		if a.begins_with("--out="):
			out_dir = a.get_slice("=", 1)
		elif a.begins_with("--only="):
			only = a.get_slice("=", 1)
		elif a == "--dark":
			dark = true
	var gs := GDScript.new()
	gs.source_code = "extends Node\nvar power_on := true\nvar time := 0.0\nvar survivor = null\n"
	gs.reload()
	var fake_world := Node.new()
	fake_world.set_script(gs)
	get_root().add_child(fake_world)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.03, 0.035, 0.05)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.55, 0.58, 0.65)
	e.ambient_light_energy = 0.12 if dark else 0.55
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.environment = e
	get_root().add_child(env)
	var moon := DirectionalLight3D.new()
	moon.rotation_degrees = Vector3(-55, 30, 0)
	moon.light_energy = 0.08 if dark else 0.35
	moon.light_color = Color(0.7, 0.75, 0.9)
	moon.shadow_enabled = true
	get_root().add_child(moon)
	var airport: Node3D = (load(map_path) as PackedScene).instantiate()
	get_root().add_child(airport)
	var cam := Camera3D.new()
	cam.fov = 70
	cam.far = 400
	get_root().add_child(cam)
	cam.current = true
	_shoot.call_deferred(cam, fake_world)


func _shoot(cam: Camera3D, fake_world: Node) -> void:
	await process_frame
	for d in get_nodes_in_group("doors"):
		d.set("world", fake_world)
		d.call("refresh_visuals")
		d.call("snap_motion")
	for l in get_nodes_in_group("power_lights"):
		(l as Node3D).visible = true
	if shots.is_empty():
		shots = SHOTS
	for s in shots:
		if only != "" and not (s[0] as String).contains(only):
			continue
		cam.cull_mask = 0xFFFFF
		if (s[0] as String).contains("overview"):
			cam.cull_mask &= ~16  # same as the OVERVIEW camera: look through the ceilings
			cam.fov = 60
		else:
			cam.fov = 70
		var up := Vector3.UP if absf((s[1] - s[2]).normalized().y) < 0.95 else Vector3(0, 0, -1)
		cam.look_at_from_position(s[1], s[2], up)
		for i in 24:
			await process_frame
		var img := get_root().get_texture().get_image()
		img.save_png(out_dir.path_join(s[0]))
		print("[map] saved ", s[0])
	quit()
