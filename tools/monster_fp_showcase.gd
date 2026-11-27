extends Node
## Authoring helper (run as a scene so autoloads exist; needs a renderer):
##   godot --path . --rendering-driver opengl3 res://tools/monster_fp_showcase.tscn -- --out=/tmp/shots
## Starts "You survive", puts the monster 9 m in front of the survivor in the dark, freezes both and
## saves the survivor's first-person view with the flashlight on and off.

var out_dir := "/tmp"
var prefix := "v5_"


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out_dir = a.get_slice("=", 1)
		if a.begins_with("--prefix="):
			prefix = a.get_slice("=", 1)
		if a == "--variant=dark":
			(load("res://balance/hunter_stats.tres") as HunterStats).monster_variant = HunterStats.MonsterVariant.DARK
	Engine.set_meta("aih_seed", 20261115)  # same map/spawns for every variant's shots
	seed(20261115)
	_run.call_deferred()


func _shot(n: String) -> void:
	await get_tree().process_frame
	await get_tree().create_timer(0.5).timeout
	get_viewport().get_texture().get_image().save_png(out_dir.path_join(n))
	print("[shot] ", out_dir.path_join(n))


func _run() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	Game.mode = Game.Mode.PLAYER_SURVIVOR_AI_HUNTER
	get_tree().root.add_child.call_deferred((load(Game.GAME_SCENE) as PackedScene).instantiate())
	for i in range(300):
		await get_tree().process_frame
		if Game.world and Game.world.is_node_ready() and Game.world.hunter and Game.world.hunter.world:
			break
	await get_tree().create_timer(1.0).timeout
	var w: World = Game.world
	var s: Survivor = w.survivor
	var hu: Hunter = w.hunter
	hu.set_physics_process(false)
	s.set_physics_process(false)
	var fwd := Vector3(1, 0, 0)
	var spos := s.global_position
	for d in [Vector3(1, 0, 0), Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(0, 0, -1)]:
		if w.nav.segment_clear("hunter", spos, spos + d * 10.0):
			fwd = d
			break
	hu.global_position = spos + fwd * 9.0
	hu.facing = -fwd
	hu.model.rotation.y = atan2(fwd.x, fwd.z)
	var rig: CameraRig = w.camera_rig
	rig.yaw = atan2(-fwd.x, -fwd.z)
	rig.pitch = deg_to_rad(14)
	s.aim_dir = fwd
	s.model.rotation.y = atan2(-fwd.x, -fwd.z)  # flashlight hangs off the survivor's model
	Game.reveal_all = false
	w.set_process(false)  # keep the monster body drawn for the shot (normally only when seen)
	hu.set_model_visible(true)
	s.flashlight_on = true
	s.flash_light.visible = true
	await _shot(prefix + "survivor_fp_flashlight_on_monster.png")
	s.flashlight_on = false
	s.flash_light.visible = false
	await _shot(prefix + "survivor_fp_dark_no_flashlight.png")
	# same views without the red aura, to show how the black body itself reads in the dark
	hu.aura_light.visible = false
	await _shot(prefix + "survivor_fp_dark_no_flashlight_aura_hidden.png")
	s.flashlight_on = true
	s.flash_light.visible = true
	await _shot(prefix + "survivor_fp_flashlight_on_aura_hidden.png")
	print("[fp] monster %.2f m tall, camera(survivor eyes) %.2f m, distance 9 m" % [hu.height, rig.global_position.y])
	get_tree().quit()
