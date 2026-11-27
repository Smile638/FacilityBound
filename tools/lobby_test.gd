extends Node
## Lobby solo-room test (item 40). Started by Game for --lobby-test=<log file>; runs headless:
##   godot --headless --path . -- --lobby-test=/tmp/lobby.log
## Room at defaults -> settings change the counter + row highlight -> reset / reset tab / reset all
## -> item 42 slots: a new room has 5 slots (4 survivor + 1 monster, host in the first), add / assign / remove, 1v1 (you + AI monster)
## -> the sheet's values are live in the match
## (speeds, dash cooldown, keycards, seed layout) -> back to the room keeps the settings (rematch)
## and restores the balance resources -> second start applies them again with the same layout ->
## leaving and opening a new room starts at the defaults -> item 42 matches: 1 human survivor only
## (spawns, no monster, no time-up, escape wins) and 2 AI survivors + 1 AI monster (3 actors, first
## catch leaves one survivor in play, the second catch = monsters win). AI learning is switched off in the sheet,
## so no learning memory is written. No full matches (a few seconds each, survivor idle).

var out := ""
var _lines: PackedStringArray = []
var _pass := 0
var _fail := 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_run.call_deferred()


func _wait(t: float) -> void:
	await get_tree().create_timer(t, true, false, true).timeout


func _log(s: String) -> void:
	print("[lobby] ", s)
	_lines.append(s)


func _check(name: String, ok: bool, detail := "") -> void:
	if ok:
		_pass += 1
	else:
		_fail += 1
	_log("%s %s %s" % ["PASS" if ok else "FAIL", name, detail])


func _room_ui() -> Node:
	return get_tree().current_scene if get_tree().current_scene and get_tree().current_scene.name == "LobbyRoom" else null


func _active_spots(w: Node) -> Array:
	var out_a: Array = []
	for o in w.objectives:
		if o.active and o.kind != Objective.Kind.BREAKER:
			out_a.append(str(w.get_path_to(o)))
	out_a.sort()
	return out_a


func _start_and_wait() -> Node:
	var lb: Node = Game.lobby
	lb.request("start", [true])
	for i in 120:
		await _wait(0.1)
		if Game.world != null and is_instance_valid(Game.world) and Game.world.is_inside_tree() and not Game.world.net_waiting:
			break
	await _wait(0.5)
	return Game.world


func _run() -> void:
	var lb: Node = Game.lobby
	var hs: HunterStats = load("res://balance/hunter_stats.tres")
	var rules: GameRules = load("res://balance/game_rules.tres")
	var ss: SurvivorStats = load("res://balance/survivor_stats.tres")
	var base_speed := hs.base_speed
	var base_cd := hs.dash_cooldown
	var base_walk := ss.walk_speed
	Game.open_solo_room()
	await _wait(0.5)
	var ui := _room_ui()
	_check("room screen open", ui != null)
	_check("defaults: 0 changes", lb.changed_count() == 0 and ui.counter_text() == "No changes", ui.counter_text())
	var sl: Array = lb.room["slots"]
	_check("new room starts with 5 slots (4 survivor + 1 monster, host in first)", sl.size() == 5
		and sl[0]["team"] == "survivor" and sl[0]["kind"] == "human" and int(sl[0]["peer"]) == 1
		and sl[1]["team"] == "survivor" and sl[1]["kind"] == "empty"
		and sl[2]["team"] == "survivor" and sl[2]["kind"] == "empty"
		and sl[3]["team"] == "survivor" and sl[3]["kind"] == "empty"
		and sl[4]["team"] == "monster" and sl[4]["kind"] == "empty", str(sl))
	# trim to a 1v1 + spectator so the later add / assign / remove checks stay the same
	lb.request("remove_slot", [3])
	lb.request("remove_slot", [2])
	lb.request("remove_slot", [1])
	lb.request("slot_set", [1, "monster", "ai"])
	lb.request("add_slot", ["spectator", "human"])
	await _wait(0.1)
	sl = lb.room["slots"]
	_check("assign (you survivor, AI monster, spectator)", sl.size() == 3 and sl[0]["kind"] == "human" and int(sl[0]["peer"]) == 1
		and sl[1]["team"] == "monster" and sl[1]["kind"] == "ai" and sl[2]["team"] == "spectator", str(sl))
	lb.request("remove_slot", [2])
	await _wait(0.1)
	_check("remove slot", lb.room["slots"].size() == 2)

	lb.request("set", ["m_speed", 120])
	await _wait(0.1)
	_check("set monster speed -> 1 change", ui.counter_text() == "1 change", ui.counter_text())
	_check("changed row highlighted", ui.is_row_highlighted("m_speed") and not ui.is_row_highlighted("s_speed"))
	lb.request("set", ["keycards", 3])
	lb.request("set", ["time_limit", 50])
	await _wait(0.1)
	_check("3 changes", ui.counter_text() == "3 changes", ui.counter_text())
	lb.request("reset", ["m_speed"])
	await _wait(0.1)
	_check("per-setting reset", ui.counter_text() == "2 changes" and not ui.is_row_highlighted("m_speed"), ui.counter_text())
	for a in OS.get_cmdline_user_args():  # optional room screenshot (needs a renderer): --shot=<png>
		if a.begins_with("--shot="):
			await _wait(0.4)
			get_viewport().get_texture().get_image().save_png(a.get_slice("=", 1))
	lb.request("reset_tab", ["Match"])
	await _wait(0.1)
	_check("reset tab (Match)", ui.counter_text() == "No changes", ui.counter_text())
	lb.request("set", ["m_speed", 150])
	lb.request("set", ["s_noise", 50])
	await _wait(0.1)
	lb.request("reset_all")
	await _wait(0.1)
	_check("reset all", ui.counter_text() == "No changes", ui.counter_text())

	# the match values
	for kv in [["m_speed", 150], ["m_dash_cd", 50], ["s_speed", 120], ["keycards", 2], ["seed", 12345], ["map", "airport"], ["ai_learning", false]]:
		lb.request("set", kv)
	var n_changes: int = lb.changed_count()
	_log("changes before start: %d -> %s" % [n_changes, ", ".join(lb.sheet.change_lines())])
	var w := await _start_and_wait()
	_check("match started from the room", w != null and Game.lobby_match)
	if w == null:
		_finish()
		return
	_check("AI monster in the match", w.hunter.brain != null and not w.hunter.is_player and w.is_classic(), str(lb.room["slots"][1]))
	_check("you play the survivor", w.survivor.is_player and Game.mode == Game.Mode.PLAYER_SURVIVOR_AI_HUNTER)
	_check("monster speed 150%% applied", is_equal_approx(hs.base_speed, base_speed * 1.5), "%.2f" % hs.base_speed)
	_check("dash cooldown 50%% applied", is_equal_approx(hs.dash_cooldown, base_cd * 0.5), "%.2f" % hs.dash_cooldown)
	_check("survivor speed 120%% applied", is_equal_approx(ss.walk_speed, base_walk * 1.2), "%.2f" % ss.walk_speed)
	var keys := 0
	for o in w.objectives:
		if o.kind == Objective.Kind.KEYCARD and o.active:
			keys += 1
	_check("2 keycards active in the match", rules.active_keycards == 2 and keys == 2, "active %d" % keys)
	_check("seed 12345 used", Game.match_seed == 12345)
	_check("loading list carries the changes", Game.match_changes.size() == n_changes, str(Game.match_changes.size()))
	var layout1 := _active_spots(w)
	await _wait(2.0)
	_check("monster AI moving", w.hunter.global_position.length() > 0.0)

	Game.rematch()
	await _wait(0.6)
	ui = _room_ui()
	_check("back in the room after the match", ui != null and lb.room["state"] == "room")
	_check("settings kept across the rematch", lb.changed_count() == n_changes and int(lb.sheet.get_value("m_speed")) == 150, "%d changes" % lb.changed_count())
	_check("balance resources restored outside the match", is_equal_approx(hs.base_speed, base_speed) and is_equal_approx(hs.dash_cooldown, base_cd))
	w = await _start_and_wait()
	_check("rematch applies the same settings", w != null and is_equal_approx(hs.base_speed, base_speed * 1.5))
	if w:
		_check("same seed -> same objective layout", _active_spots(w) == layout1)
	Game.rematch()
	await _wait(0.6)
	Game.go_to_menu()
	await _wait(0.6)
	Game.open_solo_room()
	await _wait(0.5)
	ui = _room_ui()
	_check("new room starts at the defaults", lb.changed_count() == 0 and ui != null and ui.counter_text() == "No changes")
	await _n_player_matches()
	_finish()


## Item 42: matches built from any slot set.
func _n_player_matches() -> void:
	var lb: Node = Game.lobby
	lb.request("set", ["ai_learning", false])
	# new rooms start with 5 slots; leave only the host's survivor seat for the 1-player match
	lb.request("remove_slot", [4])
	lb.request("remove_slot", [3])
	lb.request("remove_slot", [2])
	lb.request("remove_slot", [1])
	await _wait(0.1)
	var w := await _start_and_wait()
	_check("1 human survivor only: match loads", w != null and w.survivors.size() == 1 and w.hunters.is_empty())
	if w == null:
		return
	_check("  your survivor spawned and is yours", w.survivor.is_player and w.survivor.visible and not w.survivor.caught and w.survivor.global_position.y > -1.0
		and w.player_actor() == w.survivor and not w.hunter.visible)
	w.time = w.rules.round_time + 1.0
	await _wait(0.2)
	_check("  no monster -> no time-up", not w.run_over)
	w.on_survivor_escaped("test")
	await _wait(0.1)
	_check("  escape ends it (survivors win)", w.run_over and w.result == "survivor")
	Game.rematch()
	await _wait(0.6)
	lb.request("slot_set", [0, "survivor", "ai"])  # host -> spectator
	lb.request("add_slot", ["survivor", "ai"])
	lb.request("add_slot", ["monster", "ai"])
	await _wait(0.1)
	w = await _start_and_wait()
	_check("2 AI survivors + 1 AI monster: 3 actors spawn", w != null and w.survivors.size() == 2 and w.hunters.size() == 1 and w.all_actors().size() == 3
		and w.actor_by_key("survivor2") != null and w.actor_by_key("survivor2").brain != null and Game.is_spectate(), str(Game.match_roster))
	if w == null:
		return
	var s1: Node3D = w.survivors[0]
	var s2: Node3D = w.survivors[1]
	_check("  spawned apart", s1.global_position.distance_to(s2.global_position) > 0.5, "%.1f m" % s1.global_position.distance_to(s2.global_position))
	await _wait(1.0)
	var h: Node3D = w.hunters[0]
	h.global_position = s1.global_position
	await _wait(0.2)
	_check("  first catch: that survivor out, match goes on", s1.caught and not s1.visible and w.survivors == [s2] and not w.run_over, w.result)
	h.global_position = s2.global_position
	await _wait(0.2)
	_check("  last survivor caught -> monsters win", w.run_over and w.result == "hunter", w.result)
	Game.rematch()
	await _wait(0.6)


func _finish() -> void:
	_log("RESULT %d passed, %d failed" % [_pass, _fail])
	if out != "":
		var f := FileAccess.open(out, FileAccess.WRITE)
		if f:
			f.store_string("\n".join(_lines) + "\n")
	get_tree().quit(0 if _fail == 0 else 1)
