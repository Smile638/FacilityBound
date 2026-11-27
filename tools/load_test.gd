extends Node
## Load test (item 29). Started by Game for --load-test=<out file>; add --fast-load for the old
## one-shot path. Loads the selected map (--map=) twice as AI vs AI (cold, then warm, via the menu),
## and writes each load's total time + longest frame + the layout hash (Game.layout_hash).

var out := ""
var _lines: PackedStringArray = []


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_run.call_deferred()


func _wait(t: float) -> void:
	await get_tree().create_timer(t, true, false, true).timeout


func _run() -> void:
	await _wait(2.0)
	Engine.set_meta("aih_seed", 4242)  # same spawns / picks in every load (layout hash comparable)
	for k in 2:
		Game.last_load = {}
		Game.start_game(1)
		var t := 0.0
		var shots := 0
		while Game.last_load.is_empty() and t < 60.0:
			await _wait(0.1)
			t += 0.1
			var ls := get_tree().root.get_node_or_null("LoadingScreen")
			if k == 0 and ls and shots < 3 and t >= [0.35, 1.1, 1.9][shots]:
				await RenderingServer.frame_post_draw
				get_viewport().get_texture().get_image().save_png(out.get_basename() + "_loading%d.png" % shots)
				shots += 1
		await _wait(0.5)
		var r: Dictionary = Game.last_load
		var line := "%s %s %s: total %.0f ms, longest frame %.1f ms, frames %d | layout %s" % [r.get("map", "?"), r.get("mode", "?"), "cold" if k == 0 else "warm", r.get("total_ms", -1.0), r.get("max_frame_ms", -1.0), r.get("frames", 0), Game.layout_hash(out + ".layout%d.txt" % k)]
		print("[load-test] ", line)
		_lines.append(line)
		get_tree().paused = false
		get_tree().change_scene_to_file(Game.MENU_SCENE)
		await _wait(1.5)
	var f := FileAccess.open(out, FileAccess.WRITE)
	if f:
		f.store_string("\n".join(_lines) + "\n")
	get_tree().quit()
