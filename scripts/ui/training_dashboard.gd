extends Control
## Training.tscn: parallel AI-vs-AI training / replay mode.
## Launches N worker processes of this game (each one a full, isolated match with its own physics,
## running at training_sim_speed and auto-restarting forever). Every finished run is written by
## its worker as one JSON file into <user>/training/inbox; this dashboard is the ONLY writer of
## the learning memory: it merges the inbox files one at a time (LearningMemory.apply_run, the same
## learning step as a normal run) and saves atomically. Workers reload the merged memory before
## each run, so all instances learn from each other with no overwrite races.
## Settings: res://balance/game_rules.tres "Parallel Training" group.

@export var rules: GameRules = preload("res://balance/game_rules.tres")
@export var instance_scene: PackedScene = preload("res://scenes/ui/training_instance.tscn")
@export var poll_interval := 0.5

@onready var grid: GridContainer = %Grid
@onready var aggregate_label: Label = %AggregateLabel
@onready var tactics_label: Label = %TacticsLabel

var dir := ""
var count := 4
var speed := 4.0
## Slot states: "running", "closed" (the user closed its window: never respawned), "crashed"
## (died without saying goodbye: respawned at most rules.training_crash_respawns times), "stopped".
var workers: Array[Dictionary] = []  # {pid, watched, panel, runs, catches, escapes, timeouts, last, state, crashes}
var session := {"runs": 0, "hunter": 0, "survivor": 0, "timeout": 0}
var _start_time := 0.0
var _stopping := false
var _acc := 0.0
var _hb_acc := 0.0
var _winrate: WinRateWidget
## "Watch live": one extra windowed AI-vs-AI match (worker id = count, not a training slot) whose
## POV switches mid-match. The training instances are never touched by it.
var _watch_pid := -1
var _watch_button: Button
var _reflect_label: Label
var _speed_label: Label
var _stop_button: Button


func _ready() -> void:
	count = Game.training_instances_override if Game.training_instances_override > 0 else rules.training_instances
	speed = Game.training_speed_override if Game.training_speed_override > 0.0 else rules.training_sim_speed
	dir = ProjectSettings.globalize_path(Game.training_folder())
	LearningMemory.use_map(Game.map_id)
	DirAccess.make_dir_recursive_absolute(dir.path_join("inbox"))
	_merge_inbox()  # leftovers of an earlier session still count
	for f in DirAccess.get_files_at(dir):
		if f.begins_with("stop") or f.begins_with("status_"):
			DirAccess.remove_absolute(dir.path_join(f))
	_heartbeat()
	%BackButton.pressed.connect(_back)
	%StopButton.pressed.connect(stop_training.bind("stopped from the dashboard"))
	Game.training_dashboard = self
	%SpeedLabel.text = "%s  |  %d instances x %.1fx speed, %s" % [Game.map_name(), count, speed, "rendered" if rules.training_render else "headless"]
	_winrate = (load("res://scenes/ui/win_rate_widget.tscn") as PackedScene).instantiate()
	_winrate.custom_minimum_size = Vector2(620, 150)
	var vb := aggregate_label.get_parent()
	vb.add_child(_winrate)
	vb.move_child(_winrate, aggregate_label.get_index())
	_reflect_label = Label.new()
	_reflect_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_reflect_label.add_theme_font_size_override("font_size", 13)
	_reflect_label.modulate = Color(0.85, 0.85, 0.75)
	vb.add_child(_reflect_label)
	vb.move_child(_reflect_label, tactics_label.get_index() + 1)
	grid.columns = mini(4, count)
	_watch_button = Button.new()
	_watch_button.name = "WatchLiveButton"
	_watch_button.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_watch_button.pressed.connect(toggle_live_watch)
	var stop_btn: Button = %StopButton
	stop_btn.get_parent().add_child(_watch_button)
	stop_btn.get_parent().move_child(_watch_button, stop_btn.get_index())
	_speed_label = %SpeedLabel
	_stop_button = %StopButton
	_restyle()
	_start_time = Time.get_ticks_msec() / 1000.0
	for i in range(count):
		var panel: Control = instance_scene.instantiate()
		grid.add_child(panel)
		panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		(panel.get_node("%TitleLabel") as Label).add_theme_font_override("font", UiStyle.font_head(true))
		(panel.get_node("%TitleLabel") as Label).add_theme_font_size_override("font_size", 20)
		(panel.get_node("%StatusLabel") as Label).add_theme_color_override("font_color", UiStyle.DIM)
		(panel.get_node("%StatusLabel") as Label).add_theme_font_size_override("font_size", 14)
		(panel.get_node("%StatusLabel") as Label).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		panel.get_node("%WatchButton").pressed.connect(_toggle_watch.bind(i))
		workers.append({"pid": -1, "watched": false, "panel": panel, "runs": 0, "catches": 0, "escapes": 0, "timeouts": 0, "last": "", "state": "running", "crashes": 0})
		_launch(i)
	print("[train] started %d worker instances at %.1fx (dir %s)" % [count, speed, dir])
	_refresh()
	if Game.training_watch_on_start:
		toggle_live_watch()


## UI overhaul: header with map + actions, stat cards, styled instance cards (layout built here;
## training.tscn keeps its nodes, they are only re-parented / restyled).
func _restyle() -> void:
	var bg := get_node_or_null("Background") as ColorRect
	if bg:
		bg.color = UiStyle.BG
	var vb := aggregate_label.get_parent() as VBoxContainer
	vb.add_theme_constant_override("separation", 14)
	var title := vb.get_node_or_null("Title") as Label
	var header := UiStyle.hbox(14)
	vb.add_child(header)
	vb.move_child(header, 0)
	var hv := UiStyle.vbox(2)
	hv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(hv)
	var tl := UiStyle.hbox(14)
	tl.add_child(UiStyle.label("TRAINING", 52, UiStyle.TEXT, UiStyle.font_head(true)))
	tl.add_child(UiStyle.label("AI vs AI", 52, UiStyle.ACCENT, UiStyle.font_head(true)))
	hv.add_child(tl)
	var sl := _speed_label
	sl.get_parent().remove_child(sl)
	sl.add_theme_font_override("font", UiStyle.font_head(false))
	sl.add_theme_font_size_override("font_size", 20)
	sl.add_theme_color_override("font_color", UiStyle.DIM)
	hv.add_child(sl)
	if title:
		title.queue_free()
	var stop_btn: Button = _stop_button
	var back_btn: Button = %BackButton
	for b in [_watch_button, stop_btn, back_btn]:
		b.get_parent().remove_child(b)
		b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		header.add_child(b)
	back_btn.text = "Back to menu (Esc)"
	stop_btn.text = "Stop all"
	_watch_button.add_theme_stylebox_override("normal", UiStyle.box(UiStyle.ACCENT.darkened(0.35), UiStyle.ACCENT, 1, 3, Vector4(18, 10, 18, 10)))
	_watch_button.add_theme_stylebox_override("hover", UiStyle.box(UiStyle.ACCENT.darkened(0.15), UiStyle.ACCENT.lightened(0.3), 1, 3, Vector4(18, 10, 18, 10)))
	_watch_button.add_theme_color_override("font_color", Color(0.04, 0.04, 0.05))
	_watch_button.add_theme_color_override("font_hover_color", Color(0.02, 0.02, 0.03))
	# stat cards
	var cards := UiStyle.hbox(14)
	vb.add_child(cards)
	vb.move_child(cards, 1)
	var c1 := UiStyle.panel(UiStyle.ACCENT, 16)
	var c1v := UiStyle.vbox(8)
	c1.add_child(c1v)
	c1v.add_child(UiStyle.section("Scoreboard  ·  " + Game.map_name().get_slice(" (", 0)))
	_winrate.get_parent().remove_child(_winrate)
	c1v.add_child(_winrate)
	aggregate_label.get_parent().remove_child(aggregate_label)
	aggregate_label.add_theme_font_size_override("font_size", 15)
	c1v.add_child(aggregate_label)
	cards.add_child(c1)
	var c2 := UiStyle.panel(Color(0, 0, 0, 0), 16)
	c2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var c2v := UiStyle.vbox(8)
	c2.add_child(c2v)
	c2v.add_child(UiStyle.section("What they are learning"))
	for l in [tactics_label, _reflect_label]:
		l.get_parent().remove_child(l)
		l.modulate = Color.WHITE
		l.add_theme_font_size_override("font_size", 14)
		l.add_theme_color_override("font_color", UiStyle.DIM if l == tactics_label else UiStyle.TEXT)
		c2v.add_child(l)
	cards.add_child(c2)
	var inst_h := UiStyle.section("Instances")
	vb.add_child(inst_h)
	vb.move_child(inst_h, 2)
	var hint := vb.get_node_or_null("Hint") as Label
	if hint:
		hint.add_theme_color_override("font_color", UiStyle.DIM)
		hint.add_theme_font_size_override("font_size", 13)
		hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART  # it never wrapped: the page was ~2300 px wide
		hint.size_flags_horizontal = Control.SIZE_FILL
		hint.custom_minimum_size = Vector2(1, 0)
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 12)


## Opens / closes the live watch window. Opening never restarts or pauses a training instance.
func toggle_live_watch() -> void:
	if _stopping:
		return
	if _watch_pid > 0 and OS.is_process_running(_watch_pid):
		OS.kill(_watch_pid)  # only our own child; its unfinished match is simply not recorded
		print("[train] live watch closed (pid %d)" % _watch_pid)
		_watch_pid = -1
		_refresh()
		return
	var args := PackedStringArray(["--resolution", "%dx%d" % [rules.watch_window_size.x, rules.watch_window_size.y]])
	if not OS.has_feature("template"):
		args.append_array(["--path", ProjectSettings.globalize_path("res://")])
	args.append("--")
	args.append_array(["--worker=%d" % count, "--watch-live", "--train-dir=" + dir, "--time-scale=%s" % rules.watch_speed, "--camera=%d" % rules.watch_start_pov, "--map=" + Game.map_id])
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--watch-test-shots="):
			args.append(a)
	DirAccess.remove_absolute(dir.path_join("stop_%d" % count))
	DirAccess.remove_absolute(dir.path_join("closed_%d" % count))
	_watch_pid = OS.create_process(OS.get_executable_path(), args, false)
	print("[train] live watch launched (pid %d, window, %.1fx, POV %s) - training instances untouched" % [_watch_pid, rules.watch_speed, "monster" if rules.watch_start_pov == 1 else "survivor"])
	_refresh()


func _launch(i: int) -> void:
	var w: Dictionary = workers[i]
	var args := PackedStringArray()
	var rendered: bool = rules.training_render or w["watched"]
	if not rendered:
		args.append("--headless")
	else:
		args.append_array(["--resolution", "%dx%d" % [rules.training_window_size.x, rules.training_window_size.y]])
	if not OS.has_feature("template"):
		args.append_array(["--path", ProjectSettings.globalize_path("res://")])
	args.append("--")
	args.append_array(["--worker=%d" % i, "--train-dir=" + dir, "--time-scale=%s" % speed, "--map=" + Game.map_id])
	if w["watched"]:
		args.append("--camera=2")
	if Game.training_simulate_close.get_slice(":", 0) == str(i):
		args.append("--simulate-close=" + Game.training_simulate_close.get_slice(":", 1))
		Game.training_simulate_close = ""  # only the first launch
	DirAccess.remove_absolute(dir.path_join("stop_%d" % i))
	DirAccess.remove_absolute(dir.path_join("closed_%d" % i))
	w["state"] = "running"
	w["pid"] = OS.create_process(OS.get_executable_path(), args, false)
	print("[train] instance %d launched (pid %d, %s)" % [i, w["pid"], "window" if rendered else "headless"])


func _toggle_watch(i: int) -> void:
	if _stopping:
		return
	var w: Dictionary = workers[i]
	if w["state"] != "running":
		_launch(i)  # the user explicitly restarts a closed / crashed slot
		_refresh()
		return
	w["watched"] = not w["watched"]
	_kill(i)
	_launch(i)


func _kill(i: int) -> void:
	var pid: int = workers[i]["pid"]
	if pid > 0 and OS.is_process_running(pid):
		OS.kill(pid)  # only ever our own child processes
	workers[i]["pid"] = -1


func _process(delta: float) -> void:
	if _stopping:
		return
	_acc += delta
	_hb_acc += delta
	if _hb_acc >= 1.0:
		_hb_acc = 0.0
		_heartbeat()
	if _acc < poll_interval:
		return
	_acc = 0.0
	_merge_inbox()
	# Replay happens INSIDE each instance (it restarts its own run). The dashboard only reacts to
	# instances that exited: a window the user closed stays closed; a crash is retried at most
	# rules.training_crash_respawns times. Nothing else is ever relaunched.
	for i in range(workers.size()):
		var w: Dictionary = workers[i]
		if w["state"] != "running":
			continue
		var pid: int = w["pid"]
		if pid > 0 and OS.is_process_running(pid):
			continue
		_merge_inbox()
		if FileAccess.file_exists(dir.path_join("closed_%d" % i)):
			w["state"] = "closed"
			w["pid"] = -1
			print("[train] instance %d closed by the user - not respawning" % i)
		elif w["crashes"] < rules.training_crash_respawns:
			w["crashes"] += 1
			print("[train] instance %d exited unexpectedly - respawning once (%d/%d)" % [i, w["crashes"], rules.training_crash_respawns])
			_launch(i)
		else:
			w["state"] = "crashed"
			w["pid"] = -1
			print("[train] instance %d exited unexpectedly again - leaving it stopped" % i)
	_refresh()
	var alive := 0
	for w in workers:
		if w["state"] == "running":
			alive += 1
	if alive == 0:
		stop_training("all instances were closed")
		return
	if Game.training_duration > 0.0 and Time.get_ticks_msec() / 1000.0 - _start_time >= Game.training_duration:
		_finish_and_quit()


func _heartbeat() -> void:
	var f := FileAccess.open(dir.path_join("heartbeat"), FileAccess.WRITE)
	if f:
		f.store_string(str(Time.get_unix_time_from_system()))


## Single-writer merge of every finished run in the inbox (oldest first).
func _merge_inbox() -> void:
	var inbox := dir.path_join("inbox")
	var files := Array(DirAccess.get_files_at(inbox)).filter(func(f: String) -> bool: return f.ends_with(".json"))
	if files.is_empty():
		return
	files.sort()
	var merged := 0
	for f in files:
		var path := inbox.path_join(f)
		var txt := FileAccess.get_file_as_string(path)
		var rec: Variant = JSON.parse_string(txt)
		DirAccess.remove_absolute(path)
		if typeof(rec) != TYPE_DICTIONARY:
			push_warning("training: skipped unreadable record " + f)
			continue
		var result := str(rec.get("result", "timeout"))
		var wid := int(rec.get("worker", -1))
		LearningMemory.apply_run(result, str(rec.get("exit", "")), rec.get("hunter_usage", {}), rec.get("survivor_usage", {}),
				float(rec.get("duration", 0.0)), rec.get("heat", {}), int(rec.get("mode", Game.Mode.SPECTATE)), wid, rec.get("reflections", []), rec.get("dash_outcomes", []))
		merged += 1
		session["runs"] += 1
		session[result if session.has(result) else "timeout"] += 1
		if wid == count:
			print("[train] merged live-watch run: %s" % result)
		if wid >= 0 and wid < workers.size():
			var w: Dictionary = workers[wid]
			w["runs"] += 1
			w["last"] = result
			match result:
				"hunter": w["catches"] += 1
				"survivor": w["escapes"] += 1
				_: w["timeouts"] += 1
		print("[train] merged instance %d run: %s (session runs %d, memory runs %d)" % [wid, result, session["runs"], LearningMemory.data["runs"]])
	if merged > 0:
		LearningMemory.save_memory()


func _refresh() -> void:
	for i in range(workers.size()):
		var w: Dictionary = workers[i]
		var panel: Control = w["panel"]
		var st := {}
		var sp := dir.path_join("status_%d.json" % i)
		if FileAccess.file_exists(sp):
			var v: Variant = JSON.parse_string(FileAccess.get_file_as_string(sp))
			if typeof(v) == TYPE_DICTIONARY:
				st = v
		var state_txt := ""
		match w["state"]:
			"closed": state_txt = "  [CLOSED by you]"
			"crashed": state_txt = "  [CRASHED - stopped]"
			"stopped": state_txt = "  [STOPPED]"
		panel.get_node("%TitleLabel").text = "Instance %d  (pid %d)%s%s" % [i, w["pid"], "  [WATCHING]" if w["watched"] and w["state"] == "running" else "", state_txt]
		var line := "runs %d | catches %d | escapes %d | timeouts %d | last: %s" % [w["runs"], w["catches"], w["escapes"], w["timeouts"], w["last"]]
		if st.has("t"):
			line += "\nt=%.0fs power %s key %s hacks %d\nhunter: %s | survivor: %s" % [st["t"], "ON" if st.get("power") else "off",
					"yes" if st.get("keycard") else "no", int(st.get("hacks", 0)), st.get("hunter", ""), st.get("survivor", "")]
		else:
			line += "\nstarting..."
		panel.get_node("%StatusLabel").text = line
		var btn: Button = panel.get_node("%WatchButton")
		btn.text = "Restart" if w["state"] != "running" else ("Stop watching" if w["watched"] else "Watch")
		btn.disabled = _stopping
	if _watch_button:
		var watching := _watch_pid > 0 and OS.is_process_running(_watch_pid)
		if not watching:
			_watch_pid = -1
		_watch_button.text = "Close live watch" if watching else "WATCH LIVE  (Tab / V switches POV)"
		_watch_button.disabled = _stopping
	var n: int = maxi(1, session["runs"])
	var d: Dictionary = LearningMemory.data
	var mins := (Time.get_ticks_msec() / 1000.0 - _start_time) / 60.0
	aggregate_label.text = ("Session: %d runs in %.1f min | hunter catches %d (%.0f%%) | survivor escapes %d (%.0f%%) | timeouts %d\n" +
			"Learning memory total: %d runs | hunter wins %d | survivor escapes %d | timeouts %d") % [
			session["runs"], mins, session["hunter"], 100.0 * session["hunter"] / n, session["survivor"], 100.0 * session["survivor"] / n,
			session["timeout"], d["runs"], d["hunter_wins"], d["survivor_wins"], d["timeouts"]]
	var ht: Array[String] = []
	for k in LearningMemory.HUNTER_TACTICS:
		ht.append("%s %.2f" % [k, LearningMemory.tactic("hunter", k)])
	var stt: Array[String] = []
	for k in LearningMemory.SURVIVOR_TACTICS:
		stt.append("%s %.2f" % [k, LearningMemory.tactic("survivor", k)])
	if _winrate:
		_winrate.refresh()
	if _reflect_label:
		_reflect_label.text = "Latest reflections:\n" + LearningMemory.reflections_text(2)
	tactics_label.text = "Hunter tactic weights: " + ", ".join(ht) + "\nSurvivor tactic weights: " + ", ".join(stt)


func _stop_all() -> void:
	if _stopping:
		return
	_stopping = true
	var f := FileAccess.open(dir.path_join("stop_all"), FileAccess.WRITE)
	if f:
		f.store_string("stop")
		f.close()
	for i in range(workers.size()):
		_kill(i)
		if workers[i]["state"] == "running":
			workers[i]["state"] = "stopped"
	if _watch_pid > 0 and OS.is_process_running(_watch_pid):
		OS.kill(_watch_pid)
	_watch_pid = -1
	_merge_inbox()


## Ends the whole session: every instance is stopped and nothing respawns. Used by the Stop
## button, `train stop`, closing the dashboard, and when the user closed every instance.
func stop_training(reason: String = "stopped") -> void:
	if _stopping:
		return
	_stop_all()
	_refresh()
	_speed_label.text = "Training ended (%s). Back returns to the menu." % reason
	_stop_button.disabled = true
	print("[train] session ended: %s | %s" % [reason, aggregate_label.text.replace("\n", " || ")])
	if Game.training_duration > 0.0 or DisplayServer.get_name() == "headless":
		get_tree().quit()


func _back() -> void:
	_stop_all()
	Game.go_to_menu()


func _finish_and_quit() -> void:
	_stop_all()
	_refresh()
	print("[train] DONE: " + aggregate_label.text.replace("\n", " || "))
	print("[train] " + tactics_label.text.replace("\n", " || "))
	get_tree().quit()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_PREDELETE:
		if not _stopping and not workers.is_empty():
			_stop_all()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("back_to_menu"):
		_back()
