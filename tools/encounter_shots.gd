extends Node
## Authoring helper (run as a scene so autoloads exist; needs a renderer):
##   godot --path . res://tools/encounter_shots.tscn -- --out=/tmp/shots
## "Encounter in the dark": starts "You survive" with gameplay lighting/fog (power off), puts the
## survivor in the North office and the monster ~8 m away, freezes both and saves
## (a) first-person flashlight on, (b) first-person flashlight off (eyes + aura only),
## (c) an over-the-shoulder third-person shot of both.

var out_dir := "/tmp"
var dist := 8.0


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out_dir = a.get_slice("=", 1)
	Engine.set_meta("aih_seed", 20261116)
	seed(20261116)
	_run.call_deferred()


func _shot(n: String) -> void:
	await get_tree().process_frame
	await get_tree().create_timer(0.6).timeout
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
	# survivor near the North office's east side, looking west across the desks
	var spos := Vector3(45.0, s.global_position.y, 17.0)
	var fwd := Vector3(-1, 0, 0)
	for cand in [[Vector3(45, 0, 17), Vector3(-1, 0, 0)], [Vector3(45, 0, 15), Vector3(-1, 0, 0)], [Vector3(37, 0, 19), Vector3(0, 0, -1)]]:
		var p: Vector3 = cand[0]
		p.y = s.global_position.y
		if w.nav.segment_clear("hunter", p, p + (cand[1] as Vector3) * dist):
			spos = p
			fwd = cand[1]
			break
	s.global_position = spos
	hu.global_position = Vector3(spos.x, hu.global_position.y, spos.z) + fwd * dist
	hu.facing = -fwd
	hu.model.rotation.y = atan2(fwd.x, fwd.z)
	var rig: CameraRig = w.camera_rig
	rig.yaw = atan2(-fwd.x, -fwd.z)
	rig.pitch = deg_to_rad(16)
	s.aim_dir = fwd
	s.model.rotation.y = atan2(-fwd.x, -fwd.z)
	Game.reveal_all = false
	w.set_process(false)  # freeze; keep the monster drawn (normally only when seen)
	hu.set_model_visible(true)
	s.flashlight_on = true
	s.flash_light.visible = true
	await _shot("encounter_a_fp_flashlight_on.png")
	s.flashlight_on = false
	s.flash_light.visible = false
	await _shot("encounter_b_fp_flashlight_off.png")
	# over-the-shoulder: behind and right of the survivor, survivor body visible
	s.flashlight_on = true
	s.flash_light.visible = true
	var cam := Camera3D.new()
	cam.fov = 65
	w.add_child(cam)
	var right := fwd.cross(Vector3.UP).normalized()
	var cpos := spos - fwd * 3.2 + right * 1.1 + Vector3.UP * 2.3
	cam.look_at_from_position(cpos, spos + fwd * dist * 0.6 + Vector3.UP * 2.0)
	cam.environment = rig.camera.environment if rig.camera else null
	cam.current = true
	await _shot("encounter_c_over_shoulder.png")
	print("[enc] survivor %s -> monster %.1f m (%s), flashlight + aura on" % [str(spos), dist, str(fwd)])
	get_tree().quit()
