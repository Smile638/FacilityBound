extends Node
## UI screenshot walk (authoring helper; needs a renderer). Started by Game for --ui-shots=<dir>:
## main menu (+ match setup / settings when the overhaul is present), survivor / monster /
## spectate HUD, pause, both end screens, training panel. Note: the end screens record a run
## into the learning memory of the selected map - back the memory up first.

var out := ""


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_walk.call_deferred()


func _wait(t: float) -> void:
	await get_tree().create_timer(t, true, false, true).timeout


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out.path_join(name + ".png"))
	print("[ui-shots] ", name)


func _menu() -> Node:
	return get_tree().current_scene


func _walk() -> void:
	DirAccess.make_dir_recursive_absolute(out)
	await _wait(2.5)
	await _shot("01_main_menu")
	var m := _menu()
	if m and m.has_method("show_setup"):
		m.show_setup(true)
		await _wait(0.6)
		await _shot("02_match_setup")
		m.show_setup(false)
	if m and m.has_method("show_settings"):
		m.show_settings(true)
		await _wait(0.6)
		await _shot("03_settings")
		m.show_settings(false)
	for spec in [[2, "04_hud_survivor"], [0, "05_hud_monster"], [1, "06_hud_spectate"]]:
		Game.start_game(spec[0])
		await _wait(4.0)
		await _shot(spec[1])
	Game.start_game(2)
	await _wait(3.0)
	var hud: Node = Game.world.hud if Game.world else null
	if hud and hud.has_method("show_pause"):
		hud.show_pause(true)
		await _wait(0.6)
		await _shot("07_pause")
		hud.show_pause(false)
	# input check: Esc pauses, Esc resumes (real key events through the input pipeline)
	if hud and hud.has_method("is_paused"):
		_press(KEY_ESCAPE)
		await _wait(0.4)
		var p1: bool = get_tree().paused and hud.is_paused()
		_press(KEY_ESCAPE)
		await _wait(0.4)
		print("[ui-shots] esc check: paused after 1st Esc=%s, after 2nd Esc=%s" % [p1, get_tree().paused])
	Game.world._end_run("survivor", "N", null)
	await _wait(1.5)
	await _shot("08_end_survivor")
	Game.start_game(2)
	await _wait(3.0)
	Game.world._end_run("hunter", "", Game.world.survivor.global_position)
	await _wait(1.5)
	await _shot("09_end_caught")
	Game.start_training(2)
	await _wait(8.0)
	await _shot("10_training")
	var d: Node = get_tree().current_scene
	if d and d.has_method("stop_training"):
		d.stop_training("ui shots")
	await _wait(1.0)
	get_tree().quit()


func _press(key: Key) -> void:
	for down in [true, false]:
		var ev := InputEventKey.new()
		ev.physical_keycode = key
		ev.keycode = key
		ev.pressed = down
		Input.parse_input_event(ev)
