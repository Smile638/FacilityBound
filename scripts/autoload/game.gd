extends Node
## Global game state: selected mode, debug flags, scene switching, LimboConsole commands.
## Autoload name: Game

enum Mode { AI_SURVIVOR_PLAYER_HUNTER = 0, SPECTATE = 1, PLAYER_SURVIVOR_AI_HUNTER = 2 }

const MODE_NAMES := ["You hunt (AI survivor)", "Spectate (AI vs AI)", "You survive (AI hunter)"]
const MENU_SCENE := "res://scenes/main_menu.tscn"
const GAME_SCENE := "res://scenes/game.tscn"
const TRAINING_SCENE := "res://scenes/training.tscn"

signal reveal_changed(on: bool)
signal map_changed(id: String)
signal settings_changed

## Selectable maps (main menu "Map" picker, training, --map=<id>). The airport stays the default;
## every map keeps its own learning memory file (LearningMemory.use_map) and training folder.
const MAPS := {
	"airport": {"name": "Airport (original)", "scene": "res://scenes/airport.tscn", "size_px": Vector2(200, 144)},
	"freight_depot": {"name": "Freight Depot (survivor-favoured: crawl holes, crevices, crawlspaces)", "scene": "res://scenes/maps/freight_depot.tscn", "size_px": Vector2(160, 120)},
	"test_range": {"name": "Test Range (melee / movement sandbox: hitbox dummies, corridors, ducts)", "scene": "res://scenes/maps/test_range.tscn", "size_px": Vector2(120, 88)},
}
## Maps that are never picked by the lobby's "random" map (sandboxes).
const NON_RANDOM_MAPS := ["test_range"]
const SETTINGS_PATH := "user://facilitybound_settings.cfg"
var map_id := "airport"

## Settings screen (menu + pause). Comfort / presentation only - nothing here changes gameplay or
## the AIs. Saved in SETTINGS_PATH [settings].
var settings := {
	"fov": 75.0, "mouse_sens": 1.0, "invert_y": false,
	"fullscreen": false, "vsync": true, "shadows": true, "max_fps": 0,
	"hearing_cue": true, "help_hints": true, "winrate_overlay": false,
	"timer_style": "countdown",
}
## Optional pre-match setup (main menu "Match setup"); defaults let you just press PLAY.
## Saved in SETTINGS_PATH [setup]. monster_look -1 = whatever hunter_stats.tres says.
var setup := {
	"mode": 2, "monster_look": -1, "ai_speed": 1.0, "ai_camera": 2, "reveal": false,
	"train_instances": 0, "train_speed": 0.0,
}
var _rules_base := {}
var _rules: GameRules  # held so the runtime settings stay on the cached resource

var mode: int = Mode.PLAYER_SURVIVOR_AI_HUNTER
var reveal_all := false
var debug_ai := false
var spectate_auto_restart := true
## Set by World while a run is active, so console commands can reach it.
var world: Node = null
## Compact in-game win-rate overlay (F3 / console `winrate`).
var show_winrate_overlay := false

# --- parallel training (replay mode) ---
## >= 0 when this process is a training worker launched by the training dashboard.
var worker_id := -1
var training_dashboard: Node = null
var training_simulate_close := ""
## Absolute folder shared by the dashboard and its workers (inbox, status, heartbeat).
var train_dir := ""
## Command-line overrides for the dashboard (-1 / 0 = use game_rules.tres).
var training_instances_override := -1
var training_speed_override := -1.0
var training_duration := 0.0
## true in the "Watch live" process the training panel opens (a windowed AI-vs-AI match whose
## POV can be switched mid-match); also a training worker, so its result is merged exactly once.
var watch_live := false
## Dashboard test hook: open the live watch as soon as the training panel starts.
var training_watch_on_start := false
## Spectate camera kept across auto-restarted runs (-1 = default). 0 survivor, 1 monster, 2 overview.
var spectate_follow_pref := -1
var _record_seq := 0
var _worker_runs := 0
var _worker_last := ""

# --- lobby (item 40): created in code as children of this autoload (no project.godot change)
const LobbyScript := preload("res://scripts/lobby/lobby.gd")
const NetScript := preload("res://scripts/net/net.gd")
const EventsScript := preload("res://scripts/net/game_events.gd")
const LobbyRoomScript := preload("res://scripts/lobby/lobby_room.gd")
var lobby: Node = null
var net: Node = null
var events: Node = null
## true while a match started from the lobby room is loading / running.
var lobby_match := false
## Host-chosen seed for the lobby match (0 = none): same layout on every machine.
var match_seed := 0
## actor key ("survivor", "survivor2", "hunter", ...) -> local | ai | remote | puppet (World._apply_net_roles)
var net_roles := {}
## Item 42: actor keys of the lobby match in slot order ([] = classic 1v1 outside the lobby).
var match_roster: Array = []
## Key of this machine's own actor in a lobby match ("" = spectating).
var local_key := ""
## "Monster look" from the lobby sheet (-1 = hunter_stats default).
var look_override := -1
## AI learns from lobby matches (lobby AI tab).
var learning_enabled := true
## Lobby Match tab: when false, the countdown hits 0 and holds; Blood Moon never starts.
## Solo / Play from the main menu stays on (current behaviour). Reset when leaving a lobby match.
var blood_moon_enabled := true
## Changed-settings lines of the running lobby match (loading screen).
var match_changes: Array = []


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	events = EventsScript.new()
	events.name = "Events"
	add_child(events)
	net = NetScript.new()
	net.name = "Net"
	add_child(net)
	lobby = LobbyScript.new()
	lobby.name = "Lobby"
	add_child(lobby)
	if DisplayServer.get_name() != "headless":
		UiStyle.apply_global()
		_apply_window_scale()
	_load_map_setting()
	_ensure_input_actions()
	_register_console_commands.call_deferred()
	_handle_cmdline.call_deferred()


## Command-line helpers (after `--`): --mode=0|1|2 starts a run directly,
## --time-scale=N speeds it up, --smoke-report prints the run state every few seconds,
## --screenshot=<png> [--shot-delay=S] saves a frame and quits, --camera=0|1|2 picks the
## spectate camera (survivor / hunter / overview), --reveal starts with reveal-all.
func _handle_cmdline() -> void:
	var args := OS.get_cmdline_user_args()
	# authoring screenshot runs time their shots from the start: keep the one-shot load there
	force_fast_load = args.has("--fast-load")
	for x in args:
		if x.begins_with("--screenshot=") or x.begins_with("--ui-shots="):
			force_fast_load = true
	for a in args:
		if a.begins_with("--load-test="):  # test: load timing + layout hash (tools/load_test.gd)
			var lt: Node = (load("res://tools/load_test.gd") as GDScript).new()
			lt.set("out", a.get_slice("=", 1))
			add_child(lt)
			return
		if a.begins_with("--fp-shots="):  # screenshots: first-person legs (tools/fp_body_shots.gd)
			var fs: Node = (load("res://tools/fp_body_shots.gd") as GDScript).new()
			fs.set("out", a.get_slice("=", 1))
			add_child(fs)
			return
		if a.begins_with("--net-test="):  # test: local P2P host/join on 127.0.0.1 (tools/net_test.gd)
			var nt: Node = (load("res://tools/net_test.gd") as GDScript).new()
			nt.set("role", a.get_slice("=", 1))
			add_child(nt)
			return
		if a.begins_with("--lobby-test="):  # test: solo room flow (tools/lobby_test.gd)
			var lb: Node = (load("res://tools/lobby_test.gd") as GDScript).new()
			lb.set("out", a.get_slice("=", 1))
			add_child(lb)
			return
		if a.begins_with("--mech-test="):  # test: door bust / close + vent grab (tools/mech_test.gd)
			var mt: Node = (load("res://tools/mech_test.gd") as GDScript).new()
			mt.set("out", a.get_slice("=", 1))
			add_child(mt)
			return
		if a.begins_with("--ui-shots="):  # authoring: screenshot every UI screen (tools/ui_shots.gd)
			var walker: Node = (load("res://tools/ui_shots.gd") as GDScript).new()
			walker.set("out", a.get_slice("=", 1))
			add_child(walker)
			return
	var smoke := false
	var cam := -1
	var training := false
	for a in args:
		if a.begins_with("--worker="):
			worker_id = int(a.get_slice("=", 1))
		elif a == "--watch-live":
			watch_live = true
		elif a == "--training-watch-live":  # test: the panel opens the live watch on start
			training_watch_on_start = true
		elif a.begins_with("--train-dir="):
			train_dir = a.substr(a.find("=") + 1)
		elif a.begins_with("--training"):
			if a.begins_with("--training-duration="):
				training_duration = float(a.get_slice("=", 1))
			elif a.begins_with("--training-speed="):
				training_speed_override = float(a.get_slice("=", 1))
			elif a.begins_with("--training-simulate-close="):  # test: "<instance>:<seconds>"
				training_simulate_close = a.get_slice("=", 1)
			elif a.begins_with("--training-stop-after="):  # test: behave like `train stop`
				var secs := float(a.get_slice("=", 1))
				get_tree().create_timer(secs, true, false, true).timeout.connect(stop_training)
			else:
				training = true
				if a.contains("="):
					training_instances_override = int(a.get_slice("=", 1))
	if worker_id >= 0:
		_start_worker(args)
		return
	if training:
		for a in args:
			if a.begins_with("--shot-delay="):
				_shot_delay = float(a.get_slice("=", 1))
		for a in args:
			if a.begins_with("--screenshot="):
				_screenshot_later(a.get_slice("=", 1))
		start_training()
		return
	for a in args:
		if a.begins_with("--shot-delay="):
			_shot_delay = float(a.get_slice("=", 1))
	for a in args:
		if a.begins_with("--time-scale="):
			Engine.time_scale = float(a.get_slice("=", 1))
		elif a == "--smoke-report":
			smoke = true
		elif a == "--speed-log":  # test: sample the hunter's speed, print plateau stats
			_speed_log_start()
		elif a == "--sprint-test":  # item 33: monster speeds / sprint / stamina; logs to user://sprint_test.log
			_sprint_test.call_deferred()
		elif a == "--momentum-test":  # test: build / switch direction / stop; logs speed
			_momentum_test.call_deferred()
		elif a == "--dash-wall-test":  # test: peak-speed dashes into walls; checks for tunneling
			_dash_wall_test.call_deferred()
		elif a == "--camera-test":  # test: run the player survivor into covers / walls; log camera-in-geometry frames
			_camera_test.call_deferred()
		elif a == "--visibility-test":  # test: light-based hunter sight table (dark/lit, torch, power, wall)
			_visibility_test.call_deferred()
		elif a == "--stuck-log":  # test: report AIs that keep a route but don't move (map/nav QA)
			_stuck_log_start()
		elif a.begins_with("--screenshot="):
			_screenshot_later(a.get_slice("=", 1))
		elif a.begins_with("--reveal"):
			reveal_all = true
		elif a.begins_with("--camera="):
			cam = int(a.get_slice("=", 1))
	var test_cue := args.has("--test-cue")
	for a in args:
		if a.begins_with("--mode="):
			var ts := Engine.time_scale
			start_game(int(a.get_slice("=", 1)))
			Engine.time_scale = ts
	if cam >= 0:
		for i in range(60):
			if world and world.is_node_ready():
				break
			await get_tree().process_frame
		if world:
			world.set_spectate_camera(cam)
	if test_cue:
		get_tree().create_timer(1.5, true, false, true).timeout.connect(func() -> void:
			cmd_test_cue(3, true)
			cmd_test_cue(0, false)
			if world:
				var who: Node = world.player_actor() if world.player_actor() else world.survivor
				print("[smoke] test cue heard: flash=%s close=%s" % [str(who.quadrant_flash), str(who.quadrant_close)]))
	if smoke:
		var t := Timer.new()
		t.wait_time = 2.0
		t.autostart = true
		t.timeout.connect(_smoke_report)
		add_child(t)


## Saves the viewport to `path` after a few (real) seconds, then quits. Needs a real renderer.
var _shot_delay := 4.0


func _screenshot_later(path: String) -> void:
	await get_tree().create_timer(_shot_delay, true, false, true).timeout
	get_viewport().get_texture().get_image().save_png(path)
	print("[smoke] screenshot saved to ", path)
	get_tree().quit()


func _smoke_report() -> void:
	if world == null:
		print("[smoke] no world")
		return
	var h: Node = world.hunter
	var s: Node = world.survivor
	print("[smoke] t=%.1f power=%s key=%s hacks=%d over=%s result=%s | H %s goal=%s spd=%.1f stun=%.1f | S %s goal=%s" % [
		world.time, world.power_on, s.has_keycard, world.hacks_done, world.run_over, world.result,
		str(h.global_position.round()), h.brain.debug_text if h.brain else "player", h.current_speed, h.stun_left,
		str(s.global_position.round()), s.brain.debug_text if s.brain else "player"])
	if s.brain:
		print("[smoke]   S target=%s path=%d/%d stuck=%s crouch=%s interacting=%s" % [str(s.brain.goal_target.round()), s.path_idx, s.path.size(), s.stuck, s.crouching, s.interacting])


func player_is_survivor() -> bool:
	return mode == Mode.PLAYER_SURVIVOR_AI_HUNTER


func player_is_hunter() -> bool:
	return mode == Mode.AI_SURVIVOR_PLAYER_HUNTER


func is_spectate() -> bool:
	return mode == Mode.SPECTATE


# --------------------------------------------------------------------------- maps
func _load_map_setting() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) == OK:
		var id := str(cfg.get_value("game", "map", "airport"))
		if MAPS.has(id):
			map_id = id
		for k in settings:
			settings[k] = cfg.get_value("settings", k, settings[k])
		for k in setup:
			setup[k] = cfg.get_value("setup", k, setup[k])
	show_winrate_overlay = bool(settings["winrate_overlay"])
	apply_settings()
	for a in OS.get_cmdline_user_args():  # --map=<id> wins (training workers, tests)
		if a.begins_with("--map=") and MAPS.has(a.get_slice("=", 1)):
			map_id = a.get_slice("=", 1)


## Pick the map for the next game / training session (remembered across launches).
func set_map(id: String) -> void:
	if not MAPS.has(id) or worker_id >= 0:
		return
	map_id = id
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	cfg.set_value("game", "map", id)
	cfg.save(SETTINGS_PATH)
	LearningMemory.use_map(id)
	map_changed.emit(id)


## Save the settings + match setup (+ map) to SETTINGS_PATH.
func save_settings() -> void:
	if worker_id >= 0:
		return
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS_PATH)
	cfg.set_value("game", "map", map_id)
	for k in settings:
		cfg.set_value("settings", k, settings[k])
	for k in setup:
		cfg.set_value("setup", k, setup[k])
	cfg.save(SETTINGS_PATH)


## Push the settings into the shared GameRules (camera / HUD presentation values only) and the window.
## Safe to call any time (live from the pause menu).
func apply_settings() -> void:
	if _rules == null:
		_rules = load("res://balance/game_rules.tres") as GameRules
	var rules := _rules
	if rules == null:
		return
	if _rules_base.is_empty():
		_rules_base = {"sens": rules.mouse_sensitivity, "help": rules.hud_help_seconds}
	rules.camera_fov = clampf(float(settings["fov"]), 60.0, 100.0)
	rules.mouse_sensitivity = float(_rules_base["sens"]) * clampf(float(settings["mouse_sens"]), 0.2, 3.0)
	rules.hearing_cue_enabled = bool(settings["hearing_cue"])
	show_winrate_overlay = bool(settings["winrate_overlay"])
	if DisplayServer.get_name() != "headless" and worker_id < 0:
		var fs := bool(settings["fullscreen"])
		var cur := DisplayServer.window_get_mode()
		var is_fs := cur == DisplayServer.WINDOW_MODE_FULLSCREEN or cur == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN
		if fs != is_fs:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if fs else DisplayServer.WINDOW_MODE_WINDOWED)
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if bool(settings["vsync"]) else DisplayServer.VSYNC_DISABLED)
		Engine.max_fps = maxi(0, int(settings.get("max_fps", 0)))
		_apply_shadows(bool(settings.get("shadows", true)))
		_apply_window_scale()
		_apply_window_scale.call_deferred()  # size often updates a frame after the mode change
	if world != null and world.get("camera_rig") != null:
		var cr: Node = world.camera_rig
		if cr.has_method("refresh_fov"):
			cr.refresh_fov()
	settings_changed.emit()


## Keep the 3D view and UI scaling with the window (shrink to shrink, grow to grow, fullscreen fills).
## canvas_items + expand + fractional: UI scales, no integer-scale black bars, extra area expands the viewport.
const WINDOW_BASE := Vector2i(1600, 900)
func _apply_window_scale() -> void:
	if DisplayServer.get_name() == "headless" or worker_id >= 0:
		return
	var win := get_window()
	if win == null:
		return
	win.content_scale_size = WINDOW_BASE
	win.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	win.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	win.content_scale_stretch = Window.CONTENT_SCALE_STRETCH_FRACTIONAL
	if win.min_size.x < 1 or win.min_size.x > 640:
		win.min_size = Vector2i(640, 360)


## Shadows on/off: keep the viewport's default atlas size and fold it to 0 when off.
## 0 is Godot's "no atlas" value, so positional and directional shadows stop drawing.
var _shadow_atlas_base := -1
func _apply_shadows(on: bool) -> void:
	if DisplayServer.get_name() == "headless" or worker_id >= 0:
		return
	var vp := get_viewport()
	if vp == null:
		return
	if _shadow_atlas_base < 0:
		_shadow_atlas_base = vp.positional_shadow_atlas_size
		if _shadow_atlas_base <= 0:
			_shadow_atlas_base = 4096
	vp.positional_shadow_atlas_size = _shadow_atlas_base if on else 0
	RenderingServer.directional_shadow_atlas_set_size(_shadow_atlas_base if on else 0, true)


## Visible cursor for menus, the end screen, and the room. Safe to call any time.
func use_menu_mouse() -> void:
	if worker_id >= 0:
		return
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


## Captured cursor while playing. Never recaptures after the match is over or while paused.
func use_play_mouse() -> void:
	if worker_id >= 0:
		return
	if world != null and (bool(world.get("run_over")) or (world.get("hud") != null and world.hud.has_method("is_paused") and world.hud.is_paused())):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		return
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


## Match setup: start the chosen mode on the chosen map (menu PLAY).
func play_setup() -> void:
	save_settings()
	var m := int(setup["mode"])
	if m == Mode.SPECTATE:
		spectate_follow_pref = int(setup["ai_camera"])
		reveal_all = bool(setup["reveal"])
	else:
		reveal_all = false
	start_game(m)
	if m == Mode.SPECTATE:
		Engine.time_scale = clampf(float(setup["ai_speed"]), 1.0, 8.0)


func map_scene_path(id: String = "") -> String:
	return MAPS.get(id if id != "" else map_id, MAPS["airport"])["scene"]


func map_size_px(id: String = "") -> Vector2:
	return MAPS.get(id if id != "" else map_id, MAPS["airport"])["size_px"]


func map_name(id: String = "") -> String:
	return MAPS.get(id if id != "" else map_id, MAPS["airport"])["name"]


## Training folder per map (inbox / status files never mix between maps).
func training_folder() -> String:
	return "user://training" if map_id == "airport" else "user://training_%s" % map_id


func start_game(p_mode: int) -> void:
	mode = clampi(p_mode, 0, 2)
	get_tree().paused = false
	if worker_id < 0 and mode == Mode.SPECTATE and spectate_follow_pref < 0:
		spectate_follow_pref = int(setup["ai_camera"])  # match setup: starting camera for AI vs AI
	_probe_begin()
	if _use_gradual_load():
		var ls := LoadingScreen.new()
		ls.map_id = map_id
		ls.name = "LoadingScreen"
		get_tree().change_scene_to_node(ls)
	else:
		get_tree().change_scene_to_file(GAME_SCENE)


# --------------------------------------------------------------------------- match loading (item 29)
## Gradual loading with the loading screen for real windows; training workers and headless runs keep
## the one-shot change_scene_to_file (throughput, nothing to look at). --fast-load forces one-shot.
var force_fast_load := false
func _use_gradual_load() -> bool:
	return not force_fast_load and worker_id < 0 and DisplayServer.get_name() != "headless"


## Load probe: longest frame + total time from start_game() until the match has rendered 3 frames.
var _probe := {}
func _probe_begin() -> void:
	_probe = {"t0": Time.get_ticks_usec(), "last": Time.get_ticks_usec(), "max": 0.0, "frames": 0, "after": 0,
		"mode": "gradual" if _use_gradual_load() else "one-shot", "map": map_id}


func _process(_delta: float) -> void:
	if _probe.is_empty():
		return
	var now := Time.get_ticks_usec()
	var dt := (now - int(_probe["last"])) / 1000.0
	_probe["last"] = now
	_probe["frames"] = int(_probe["frames"]) + 1
	_probe["max"] = maxf(float(_probe["max"]), dt)
	if dt > 50.0 and OS.get_cmdline_user_args().has("--load-verbose"):
		var ls := get_tree().root.get_node_or_null("LoadingScreen")
		print("[load] long frame %.0f ms at frame %d (%s)" % [dt, _probe["frames"], ls._stage.text if ls and ls._stage else "-"])
	var ready := world != null and is_instance_valid(world) and world.is_inside_tree() and get_tree().current_scene == world \
		and get_tree().root.get_node_or_null("LoadingScreen") == null
	if ready:
		_probe["after"] = int(_probe["after"]) + 1
		if int(_probe["after"]) >= 3:
			var total := (now - int(_probe["t0"])) / 1000.0
			last_load = {"map": _probe["map"], "mode": _probe["mode"], "total_ms": total, "max_frame_ms": _probe["max"], "frames": _probe["frames"]}
			print("[load] map %s %s: total %.0f ms, longest frame %.1f ms over %d frames" % [_probe["map"], _probe["mode"], total, _probe["max"], _probe["frames"]])
			_probe = {}
var last_load := {}


## Layout fingerprint of the current match (every node under the map: path, class, global transform,
## mesh AABB) + the nav grid tiles - used to check that gradual loading builds the same map.
var _anon := RegEx.create_from_string("@([A-Za-z0-9]+)@[0-9]+")  # auto names (@Label3D@171) differ per load
func layout_hash(dump_path := "") -> String:
	if world == null:
		return ""
	var map: Node = world.get_node_or_null("Map")
	var parts: PackedStringArray = []
	var stack: Array[Node] = [map]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n != map and (n.name.begins_with("_Belt") or n.name.begins_with("_Spin") or n.name.begins_with("_Beacon")):
			continue  # animated every frame (conveyor luggage, spinning keycards): not layout
		var line := _anon.sub(str(map.get_path_to(n)), "@$1@", true) + "|" + n.get_class()
		if n is Node3D:
			var t: Transform3D = (n as Node3D).global_transform
			line += "|%.4f,%.4f,%.4f|%.4f,%.4f,%.4f,%.4f,%.4f,%.4f,%.4f,%.4f,%.4f" % [t.origin.x, t.origin.y, t.origin.z, t.basis.x.x, t.basis.x.y, t.basis.x.z, t.basis.y.x, t.basis.y.y, t.basis.y.z, t.basis.z.x, t.basis.z.y, t.basis.z.z]
		if n is MeshInstance3D and (n as MeshInstance3D).mesh:
			var ab: AABB = (n as MeshInstance3D).mesh.get_aabb()
			line += "|%.4f,%.4f,%.4f,%.4f,%.4f,%.4f" % [ab.position.x, ab.position.y, ab.position.z, ab.size.x, ab.size.y, ab.size.z]
		parts.append(line)
		var ch := n.get_children()
		ch.reverse()
		for c in ch:
			stack.append(c)
	parts.sort()
	if dump_path != "":
		var df := FileAccess.open(dump_path, FileAccess.WRITE)
		if df:
			df.store_string("\n".join(parts))
	var nodes_hash := "\n".join(parts).md5_text()
	var nav_hash: String = world.nav.tiles.hex_encode().md5_text() if world.nav else ""
	return "nodes %d %s nav %s" % [parts.size(), nodes_hash, nav_hash]


## Parallel AI-vs-AI training dashboard (menu button, console `train`, --training[=N]).
func start_training(instances: int = -1) -> void:
	if instances <= 0 and worker_id < 0 and int(setup["train_instances"]) > 0:
		instances = int(setup["train_instances"])  # match setup: training instances
	if training_speed_override <= 0.0 and float(setup["train_speed"]) > 0.0:
		training_speed_override = float(setup["train_speed"])
	if instances > 0:
		training_instances_override = instances
	mode = Mode.SPECTATE
	Engine.time_scale = 1.0
	use_menu_mouse()
	get_tree().paused = false
	world = null
	get_tree().change_scene_to_file(TRAINING_SCENE)


# --------------------------------------------------------------------------- training worker
func _start_worker(args: PackedStringArray) -> void:
	var rules: GameRules = load("res://balance/game_rules.tres")
	var speed := rules.training_sim_speed
	var cam := -1
	for a in args:
		if a.begins_with("--time-scale="):
			speed = float(a.get_slice("=", 1))
		elif a.begins_with("--camera="):
			cam = int(a.get_slice("=", 1))
	speed = maxf(speed, 0.1)
	if cam >= 0:
		spectate_follow_pref = cam
	_maybe_simulate_close(args)
	Engine.physics_ticks_per_second = int(60.0 * maxf(speed, 1.0))
	Engine.max_physics_steps_per_frame = int(8.0 * maxf(speed, 1.0))
	spectate_auto_restart = true
	start_game(Mode.SPECTATE)
	Engine.time_scale = speed
	DisplayServer.window_set_title("FacilityBound - Watching live (AI vs AI) - Tab / V switches POV" if watch_live else "FacilityBound - training instance %d" % worker_id)
	if watch_live:
		_maybe_watch_test(args)
	var t := Timer.new()
	t.wait_time = rules.training_status_interval
	t.ignore_time_scale = true
	t.autostart = true
	t.timeout.connect(_worker_tick.bind(rules))
	add_child(t)
	if cam >= 0:
		for i in range(60):
			if world and world.is_node_ready():
				break
			await get_tree().process_frame
		if world:
			world.set_spectate_camera(cam)


func _worker_tick(rules: GameRules) -> void:
	# stop request or orphaned (dashboard gone)
	if FileAccess.file_exists(train_dir.path_join("stop_all")) or FileAccess.file_exists(train_dir.path_join("stop_%d" % worker_id)):
		get_tree().quit()
		return
	var hb := train_dir.path_join("heartbeat")
	if FileAccess.file_exists(hb):
		var age := Time.get_unix_time_from_system() - float(FileAccess.get_modified_time(hb))
		if age > rules.training_orphan_timeout:
			print("[worker %d] dashboard heartbeat lost, quitting" % worker_id)
			get_tree().quit()
			return
	var st := {"id": worker_id, "runs": _worker_runs, "last": _worker_last, "pid": OS.get_process_id()}
	if world and world.is_node_ready():
		var h: Node = world.hunter
		var s: Node = world.survivor
		st["t"] = snappedf(world.time, 0.1)
		st["power"] = world.power_on
		st["keycard"] = s.has_keycard
		st["hacks"] = world.hacks_done
		st["hunter"] = h.brain.goal if h.brain else ""
		st["survivor"] = s.brain.goal if s.brain else ""
		st["over"] = world.run_over
	_write_json_atomic(train_dir.path_join("status_%d.json" % worker_id), st)


## Called by LearningMemory.record_run in a worker: one JSON file per finished run in the inbox.
func write_worker_record(rec: Dictionary) -> void:
	_record_seq += 1
	_worker_runs += 1
	_worker_last = str(rec.get("result", ""))
	var name := "w%02d_%d_%06d.json" % [worker_id, OS.get_process_id(), _record_seq]
	_write_json_atomic(train_dir.path_join("inbox").path_join(name), rec)
	print("[worker %d] run %d finished: %s" % [worker_id, _worker_runs, _worker_last])


static func _write_json_atomic(path: String, d: Dictionary) -> void:
	var tmp := path + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify(d))
	f.close()
	if DirAccess.rename_absolute(tmp, path) != OK:
		DirAccess.remove_absolute(path)
		DirAccess.rename_absolute(tmp, path)


# --------------------------------------------------------------------------- lobby (item 40)
## Main menu HOST GAME: open the room for other players (ENet on `port`, UPnP attempt).
## Async (EOS signs in first); returns false with net.last_error set on failure.
func host_online_room(p_port: int = 24680) -> bool:
	if await net.host_room(p_port):
		go_to_room()
		return true
	return false


## Main menu PLAY ONLINE: search the LAN for ~2 s, join the first host found, or host one.
## Uses ENet direct P2P only (no Steam, no lobby browser). Steam can be absent.
func play_online() -> bool:
	net.transport_kind = "enet"
	net.status.emit("Looking for a game...")
	var found: Dictionary = await net.find_lan_game(2.0)
	if not found.is_empty():
		if await join_online_room("%s:%d" % [str(found["address"]), int(found["port"])]):
			net.status.emit("Joined")
			return true
		return false
	if await host_online_room():
		net.status.emit("Hosting, waiting for players...")
		return true
	return false


## Main menu JOIN GAME: invite code or IP[:port]. The room screen shows "Connecting..." until the
## host's room arrives; a failure drops back to the main menu.
func join_online_room(target: String) -> bool:
	if await net.join_room(target):
		go_to_room()
		return true
	return false


## Main menu PLAY SOLO: a fresh room at the defaults, AI in the other slot, no network.
func open_solo_room() -> void:
	net.leave()
	lobby.open_room(false)
	go_to_room()


## Switch to the room screen (the room state itself lives in Game.lobby and survives matches).
func go_to_room() -> void:
	_end_lobby_match()
	Engine.time_scale = 1.0
	use_menu_mouse()
	get_tree().paused = false
	world = null
	var room := LobbyRoomScript.new()
	room.name = "LobbyRoom"
	get_tree().change_scene_to_node(room)


func _end_lobby_match() -> void:
	if lobby_match:
		lobby_match = false
		spectate_auto_restart = true
		net_roles = {}
		match_roster = []
		local_key = ""
		match_seed = 0
	if lobby.sheet != null:
		lobby.sheet.restore()  # balance resources back to their defaults outside a lobby match
	blood_moon_enabled = true


## Lobby room: every machine starts the match the host described (settings, map, seed, slot roles).
func begin_lobby_match(info: Dictionary) -> void:
	var me: int = net.local_id()
	var server: bool = net.is_server()
	net_roles = {}
	var roles: Dictionary = info.get("roles", {})
	match_roster = info.get("roster", roles.keys())
	local_key = ""
	for key in roles:
		var r: Dictionary = roles[key]
		if str(r.get("kind", "ai")) == "human":
			var mine := int(r.get("peer", 0)) == me
			net_roles[key] = "local" if mine else ("remote" if server else "puppet")
			if mine and local_key == "":
				local_key = key
		else:
			net_roles[key] = "ai" if server else "puppet"
	lobby.sheet.apply()
	var m := str(info.get("map", map_id))
	if MAPS.has(m):
		map_id = m
	match_seed = int(info.get("seed", 0))
	match_changes = info.get("changes", [])
	look_override = ["Default", "Original", "Dark"].find(str(lobby.sheet.get_value("m_look"))) - 1
	learning_enabled = bool(lobby.sheet.get_value("ai_learning"))
	blood_moon_enabled = bool(lobby.sheet.get_value("blood_moon"))
	lobby_match = true
	spectate_auto_restart = false
	reveal_all = false
	var p_mode: int = Mode.SPECTATE
	if local_key.begins_with("survivor"):
		p_mode = Mode.PLAYER_SURVIVOR_AI_HUNTER
	elif local_key.begins_with("hunter"):
		p_mode = Mode.AI_SURVIVOR_PLAYER_HUNTER
	spectate_follow_pref = 2 if p_mode == Mode.SPECTATE else spectate_follow_pref
	start_game(p_mode)


## End screen "again": lobby matches go back to the room (same settings), others restart.
func rematch() -> void:
	if lobby_match:
		lobby.back_to_room()
	else:
		start_game(mode)


## Esc after a match / quit: back to the room in a lobby match, else the main menu.
func leave_match() -> void:
	if lobby_match:
		lobby.back_to_room()
	else:
		go_to_menu()


func go_to_menu() -> void:
	_end_lobby_match()
	net.leave()  # clients: closing the connection is the "leave" (the host drops us from the room)
	if lobby.is_open() or lobby.sheet != null:
		lobby.close_room()
	Engine.time_scale = 1.0
	use_menu_mouse()
	get_tree().paused = false
	world = null
	get_tree().change_scene_to_file(MENU_SCENE)


func set_reveal(on: bool) -> void:
	reveal_all = on
	reveal_changed.emit(on)


# --------------------------------------------------------------------------- input
func _ensure_input_actions() -> void:
	# project.godot defines these too; this is a safety net so the game always has controls.
	var defs := {
		"move_up": [KEY_W, KEY_UP],
		"move_down": [KEY_S, KEY_DOWN],
		"move_left": [KEY_A, KEY_LEFT],
		"move_right": [KEY_D, KEY_RIGHT],
		"sprint": [KEY_SHIFT],
		"crouch": [KEY_CTRL, KEY_C],
		"interact": [KEY_E],
		"flashlight": [KEY_F],
		"switch_camera": [KEY_TAB],
		"toggle_reveal": [KEY_R],
		"restart_run": [KEY_ENTER],
		"back_to_menu": [KEY_ESCAPE],
	}
	for action in defs:
		if not InputMap.has_action(action):
			InputMap.add_action(action)
		if InputMap.action_get_events(action).is_empty():
			for key in defs[action]:
				var ev := InputEventKey.new()
				ev.physical_keycode = key
				InputMap.action_add_event(action, ev)
	# item 33: the monster's dash moved off Shift (Shift is now its sprint): Space or the right mouse
	# button, R1 on a pad. Sprint also on L3. (The survivor's controls are unchanged.)
	if not InputMap.has_action("monster_dash"):
		InputMap.add_action("monster_dash")
		var k := InputEventKey.new()
		k.physical_keycode = KEY_SPACE
		InputMap.action_add_event("monster_dash", k)
		var mb := InputEventMouseButton.new()
		mb.button_index = MOUSE_BUTTON_RIGHT
		InputMap.action_add_event("monster_dash", mb)
		var jb := InputEventJoypadButton.new()
		jb.button_index = JOY_BUTTON_RIGHT_SHOULDER
		InputMap.action_add_event("monster_dash", jb)
	var has_l3 := false
	for ev in InputMap.action_get_events("sprint"):
		if ev is InputEventJoypadButton and (ev as InputEventJoypadButton).button_index == JOY_BUTTON_LEFT_STICK:
			has_l3 = true
	if not has_l3:
		var l3 := InputEventJoypadButton.new()
		l3.button_index = JOY_BUTTON_LEFT_STICK
		InputMap.action_add_event("sprint", l3)
	# Light: LMB / pad face (A/X). Heavy: Q + Middle Mouse + pad X/Square. RMB is already dash.
	if not InputMap.has_action("monster_attack"):
		InputMap.add_action("monster_attack")
		var atk_m := InputEventMouseButton.new()
		atk_m.button_index = MOUSE_BUTTON_LEFT
		InputMap.action_add_event("monster_attack", atk_m)
		var atk_j := InputEventJoypadButton.new()
		atk_j.button_index = JOY_BUTTON_A
		InputMap.action_add_event("monster_attack", atk_j)
	if not InputMap.has_action("monster_attack_heavy"):
		InputMap.add_action("monster_attack_heavy")
		var hv_k := InputEventKey.new()
		hv_k.physical_keycode = KEY_Q
		InputMap.action_add_event("monster_attack_heavy", hv_k)
		var hv_m := InputEventMouseButton.new()
		hv_m.button_index = MOUSE_BUTTON_MIDDLE
		InputMap.action_add_event("monster_attack_heavy", hv_m)
		var hv_j := InputEventJoypadButton.new()
		hv_j.button_index = JOY_BUTTON_X
		InputMap.action_add_event("monster_attack_heavy", hv_j)


# --------------------------------------------------------------------------- console
func _register_console_commands() -> void:
	var console := get_node_or_null("/root/LimboConsole")
	if console == null or not console.has_method("register_command"):
		return
	console.register_command(cmd_mode, "mode", "Switch mode and restart: 0 = you hunt, 1 = spectate, 2 = you survive")
	console.register_command(cmd_reveal, "reveal", "Toggle reveal-all (see everything, both agents, hidden panels)")
	console.register_command(cmd_memory, "memory", "Print the persisted learning memory summary")
	console.register_command(cmd_reset_memory, "reset_memory", "Wipe the learning memory file")
	console.register_command(cmd_restart, "restart", "Restart the current run")
	console.register_command(cmd_menu, "menu", "Back to the main menu")
	console.register_command(cmd_power, "power", "Debug: restore power immediately")
	console.register_command(cmd_keycard, "keycard", "Debug: give the survivor the keycard")
	console.register_command(cmd_ai_debug, "ai_debug", "Toggle AI debug overlay (goals, paths, sound guesses)")
	console.register_command(cmd_speed, "speed", "Set time scale (e.g. speed 4) for fast AI-vs-AI training")
	console.register_command(cmd_mouse, "mouse", "Toggle mouse capture (mouse look)")
	console.register_command(cmd_camera, "camera", "Spectate camera: 0 = survivor eyes, 1 = hunter eyes, 2 = overview")
	console.register_command(cmd_test_cue, "test_cue", "Emit a test sound near the viewer: test_cue <0 front|1 right|2 back|3 left> [close=true]")
	console.register_command(cmd_winrate, "winrate", "Win rate: `winrate` toggles the in-game overlay and prints it, `winrate reset` restarts the counter (learning is kept)")
	console.register_command(cmd_reflect, "reflect", "Print the latest post-game reflections: reflect [n]")
	console.register_command(cmd_train, "train", "Parallel AI-vs-AI training: train [instances] to start, train stop to end every instance")


func _say(text: String) -> void:
	var console := get_node_or_null("/root/LimboConsole")
	if console:
		console.info(text)
	else:
		print(text)


## `train` / `train 6` starts the dashboard, `train stop` ends every instance (nothing respawns).
func cmd_train(arg: String = "") -> void:
	if arg.strip_edges().to_lower() == "stop":
		stop_training()
		return
	var instances := int(arg) if arg.is_valid_int() else -1
	_say("Starting parallel training (%s instances)" % (str(instances) if instances > 0 else "default"))
	start_training(instances)


func stop_training() -> void:
	if training_dashboard != null and is_instance_valid(training_dashboard):
		training_dashboard.stop_training("train stop")
		_say("Training stopped: every instance closed, nothing will respawn.")
	else:
		# no dashboard in this process: still ask any orphaned workers to quit
		var d := ProjectSettings.globalize_path(training_folder())
		DirAccess.make_dir_recursive_absolute(d)
		var f := FileAccess.open(d.path_join("stop_all"), FileAccess.WRITE)
		if f:
			f.store_string("stop")
		_say("No training dashboard here; asked any running training instances to stop.")


## Keep the F3 / console toggle and the Settings checkbox on the same saved value.
func _toggle_winrate_overlay() -> void:
	settings["winrate_overlay"] = not bool(settings.get("winrate_overlay", false))
	apply_settings()
	save_settings()


## `winrate` toggles the F3 overlay and prints the numbers; `winrate reset` zeroes only the
## win-rate counter (tactic weights, heat maps and reflections are kept).
func cmd_winrate(arg: String = "") -> void:
	if arg.strip_edges().to_lower() == "reset":
		LearningMemory.reset_winrate()
		_say("Scoreboard reset: 50/50, 0 runs (learning memory kept).")
		return
	_toggle_winrate_overlay()
	_say(LearningMemory.winrate_text() + "\n(overlay %s - F3 toggles it too)" % ("on" if show_winrate_overlay else "off"))


func cmd_reflect(n: int = 2) -> void:
	_say(LearningMemory.reflections_text(maxi(1, n)))


func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_F3:
		_toggle_winrate_overlay()
	elif event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_F11 and worker_id < 0:
		settings["fullscreen"] = not bool(settings["fullscreen"])  # F11: fullscreen (also in Settings)
		apply_settings()
		save_settings()


func cmd_camera(i: int) -> void:
	if world and is_spectate():
		world.set_spectate_camera(i)
		_say("Camera -> %d" % i)
	else:
		_say("camera only works while spectating (mode 1)")


func cmd_mode(m: int) -> void:
	_say("Mode -> %d (%s)" % [m, MODE_NAMES[clampi(m, 0, 2)]])
	start_game(m)


func cmd_reveal() -> void:
	set_reveal(not reveal_all)
	_say("Reveal all: %s" % reveal_all)


func cmd_memory() -> void:
	_say(LearningMemory.summary_text())


func cmd_reset_memory() -> void:
	LearningMemory.reset_memory()
	_say("Learning memory reset.")


func cmd_restart() -> void:
	start_game(mode)


func cmd_menu() -> void:
	go_to_menu()


func cmd_power() -> void:
	if world and world.has_method("restore_power"):
		world.restore_power(null)
		_say("Power restored.")


func cmd_keycard() -> void:
	if world and world.survivor:
		world.survivor.has_keycard = true
		world.refresh_navigation()
		_say("Survivor has the keycard.")


func cmd_ai_debug() -> void:
	debug_ai = not debug_ai
	_say("AI debug overlay: %s" % debug_ai)


func cmd_speed(scale: float) -> void:
	Engine.time_scale = clampf(scale, 0.1, 10.0)
	_say("Time scale %.1f" % Engine.time_scale)


func cmd_mouse() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED else Input.MOUSE_MODE_CAPTURED


## Debug: emits a real SoundBus noise in a quadrant around the player (or survivor), so the
## hearing cue and positional audio can be checked. Source = the opponent.
func cmd_test_cue(quadrant: int = 0, close: bool = true) -> void:
	if world == null:
		return
	var who: Node = world.player_actor()
	if who == null:
		who = world.survivor
	var dir: Vector3 = SoundBus.quadrant_vector(who.facing, posmod(quadrant, 4))
	var dist := 3.0 if close else 9.0
	SoundBus.emit_sound(who.global_position + dir * dist, 14.0 if close else 20.0, "hammer", world.hunter if who == world.survivor else world.survivor)


## Test: --watch-test-shots=<dir> (live watch only) saves the window with the monster POV, switches
## to the survivor POV mid-match (same run, clock keeps going), saves again, switches back, saves
## again, then carries on watching. Prints the run clock at each step.
func _maybe_watch_test(args: PackedStringArray) -> void:
	var out := ""
	for a in args:
		if a.begins_with("--watch-test-shots="):
			out = a.substr(a.find("=") + 1)
	if out == "":
		return
	DirAccess.make_dir_recursive_absolute(out)
	await get_tree().create_timer(10.0, true, false, true).timeout
	var run_id: Node = world
	var steps := [["watch_1_monster.png", -1], ["watch_2_survivor.png", 0], ["watch_3_monster_again.png", 1]]
	for st in steps:
		if int(st[1]) >= 0:
			world.toggle_watch_pov()
			await get_tree().create_timer(2.5, true, false, true).timeout
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(out.path_join(st[0]))
		print("[watchtest] %s | viewer %s | run clock %.1f s | same run %s | run over %s" % [st[0], world.viewer_side(), world.time, str(world == run_id), str(world.run_over)])
		await get_tree().create_timer(1.0, true, false, true).timeout


## A training instance whose window the user closes leaves a "closed_<id>" marker so the
## dashboard knows it was deliberate and never respawns it.
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and worker_id >= 0 and train_dir != "":
		var f := FileAccess.open(train_dir.path_join("closed_%d" % worker_id), FileAccess.WRITE)
		if f:
			f.store_string(str(Time.get_unix_time_from_system()))
			f.close()
		get_tree().quit()


## Test helper: --simulate-close=<seconds> makes a worker behave exactly as if its window
## was closed by the user after that many (real) seconds.
func _maybe_simulate_close(args: PackedStringArray) -> void:
	for a in args:
		if a.begins_with("--simulate-close="):
			await get_tree().create_timer(float(a.get_slice("=", 1)), true, false, true).timeout
			_notification(NOTIFICATION_WM_CLOSE_REQUEST)


# --------------------------------------------------------------------------- speed log (test)
var _speed_samples: Array[float] = []
var _speed_dash_samples: Array[float] = []


## --sprint-test (--mode=0, player monster; headless OK). Item 33: W 7 s (momentum to the 10.5 cap),
## + Shift held 7 s (sprint to 12.8, stamina runs dry ~5 s -> LOCKED), Shift still held 3 s (locked:
## no sprint), release 4.5 s (1 s delay then refill; unlocks at 30 %), Shift 2 s (sprints again),
## stop, then one dash on a clear line. Prints every 0.25 s and a summary to user://sprint_test.log.
func _sprint_test() -> void:
	for i in range(600):
		await get_tree().process_frame
		if world and world.is_node_ready() and world.hunter and world.hunter.world:
			break
	await get_tree().create_timer(0.5).timeout
	var h: Hunter = world.hunter
	var rig: Node = world.camera_rig
	var out: Array[String] = []
	var say := func(t: String) -> void:
		print(t)
		out.append(t)
	world.survivor.set_physics_process(false)
	world.survivor.global_position = Vector3(-500, 0, -500)
	say.call("[sprint] base %.2f m/s  momentum cap %.2f m/s  sprint %.2f m/s  dash %.1f -> %.1f m/s  bust >= %.2f m/s" % [h.stats.base_speed,
		h.stats.momentum_max_speed, h.stats.sprint_speed, h.stats.dash_start_speed,
		h.stats.dash_peak_speed, h.bust_speed()])
	say.call("[sprint] stamina: %.1f s of sprint, refill %.1f s after %.1f s, locked until %.0f%%" % [h.stats.stamina_sprint_seconds, h.stats.stamina_refill_seconds, h.stats.stamina_regen_delay, h.stats.stamina_unlock_frac * 100.0])
	# the longest clear straight line, and the run goes back and forth along it (turning keeps momentum)
	var best := [0.0, Vector3.ZERO, Vector3.ZERO]
	var trng := RandomNumberGenerator.new()
	trng.seed = 7
	for _c in 400:
		var p0: Vector3 = world.nav.random_walkable("hunter", trng)
		for k in 8:
			var dv := Vector3.FORWARD.rotated(Vector3.UP, k * PI / 4.0)
			var L: float = world.nav.straight_run_length("hunter", p0, dv, 160.0)
			if L > best[0]:
				best = [L, p0, dv]
	h.global_position = best[1]
	h.facing = best[2]
	rig.yaw = atan2(-best[2].x, -best[2].z)
	var t0 := Time.get_ticks_msec()
	var phases := [[7.0, false, "W"], [7.0, true, "W+Shift"], [3.0, true, "W+Shift (locked)"], [4.5, false, "W (refill)"], [2.0, true, "W+Shift again"], [1.0, false, "stop"]]
	var peak_sprint := 0.0
	var dry_at := -1.0
	var unlock_at := -1.0
	var run_start := best[1] as Vector3
	var dirv := best[2] as Vector3
	for ph in phases:
		if ph[2] == "stop":
			Input.action_release("move_up")
		else:
			Input.action_press("move_up")
		if ph[1]:
			Input.action_press("sprint")
		else:
			Input.action_release("sprint")
		var end_t: float = (Time.get_ticks_msec() - t0) / 1000.0 + float(ph[0])
		var next_log := 0.0
		while (Time.get_ticks_msec() - t0) / 1000.0 < end_t:
			await get_tree().physics_frame
			var tt := (Time.get_ticks_msec() - t0) / 1000.0
			# turn round near the end of the clear line
			var along := (h.global_position - run_start).dot(dirv)
			if along > best[0] - 8.0 or along < 4.0:
				var back := -dirv if along > best[0] * 0.5 else dirv
				rig.yaw = atan2(-back.x, -back.z)
			if h.sprinting:
				peak_sprint = maxf(peak_sprint, h.current_speed)
			if h.stamina_locked and dry_at < 0.0:
				dry_at = tt
			if dry_at >= 0.0 and not h.stamina_locked and unlock_at < 0.0:
				unlock_at = tt
			if tt >= next_log:
				next_log = tt + 0.25
				say.call("[sprint] t=%5.2f %-17s speed %5.2f m/s  stamina %3.0f%%%s%s" % [tt, ph[2], h.current_speed, h.stamina * 100.0, "  SPRINTING" if h.sprinting else "", "  LOCKED" if h.stamina_locked else ""])
	Input.action_release("sprint")
	Input.action_release("move_up")
	say.call("[sprint] summary: peak sprint %.2f m/s, ran dry at t=%.2f (sprint started t=7.00 -> %.2f s), unlocked at t=%.2f, sprint bursts %d, lockouts %d, sprint time %.2f s" % [peak_sprint, dry_at, dry_at - 7.0, unlock_at, h.sprint_count, h.stamina_lockouts, h.sprint_time])
	# dash speed check
	h.global_position = best[1]
	h.facing = best[2]
	rig.yaw = atan2(-best[2].x, -best[2].z)
	await get_tree().physics_frame
	h.dash_ready_at = 0.0
	var st_before := h.stamina
	Input.action_press("monster_dash")
	await get_tree().physics_frame
	await get_tree().physics_frame
	Input.action_release("monster_dash")
	var dmax := 0.0
	for _i in 300:
		await get_tree().physics_frame
		if h.dash_state == Hunter.DashState.DASHING:
			dmax = maxf(dmax, h.current_speed)
		elif dmax > 0.0:
			break
	say.call("[sprint] dash: peak %.1f m/s, stamina before %.0f%% after %.0f%% (dash does not use stamina)" % [dmax, st_before * 100.0, h.stamina * 100.0])
	var f := FileAccess.open("user://sprint_test.log", FileAccess.WRITE)
	if f:
		f.store_string("\n".join(out) + "\n")
	get_tree().quit()


## --momentum-test (--mode=0 tests the player hunter, --mode=2 the player survivor). Hunter: W 6 s while turning, A 2 s, S 2 s (meter kept), full stop 1.5 s (reset), W 3 s
## (circling), releases W 1.5 s, holds again 3 s. Prints the momentum multiplier every 0.5 s.
func _momentum_test() -> void:
	for i in range(600):
		await get_tree().process_frame
		if world and world.is_node_ready() and world.hunter and world.hunter.world:
			break
	await get_tree().create_timer(1.0).timeout
	var h: Node = world.hunter if world.hunter.is_player else world.survivor
	var rig: Node = world.camera_rig
	if h == world.hunter:
		print("[momentum] HUNTER start %.2f m/s cap %.2f m/s ramp %.1f s | base %.2f m/s" % [h.stats.momentum_start_speed, h.stats.momentum_max_speed, h.stats.momentum_ramp_time, h.stats.base_speed])
	else:
		print("[momentum] SURVIVOR meter walk %.2f -> %.2f m/s, run %.2f -> %.2f m/s, ramp %.1f s (decays at the same rate)" % [h.stats.walk_speed, h.stats.walk_speed_max, h.stats.run_speed, h.stats.run_speed_max, h.stats.survivor_speed_ramp_time])
	# [seconds, action held (or ""), yaw deg/s]
	var phases := [[6.0, "move_up", 120.0], [2.0, "move_left", 0.0], [2.0, "move_down", -90.0], [1.5, "", 0.0], [3.0, "move_up", 0.0], [9.0, "dash", 0.0], [5.0, "dash_catch", 0.0]]
	if h != world.hunter:  # survivor meter: build, instant stop + decay, resume from the meter
		phases = [[7.0, "move_up", 120.0], [3.0, "", 0.0], [3.0, "move_up", -90.0], [7.0, "", 0.0]]
	var t0 := Time.get_ticks_msec()
	for ph in phases:
		for a in ["move_up", "move_left", "move_down", "move_right"]:
			Input.action_release(a)
		if ph[1] == "dash" or ph[1] == "dash_catch":
			# line the hunter up on the longest clear straight line on the map
			var best := [0.0, Vector3.ZERO, Vector3.ZERO]
			var trng := RandomNumberGenerator.new()
			trng.seed = 7
			for _c in 400:
				var p0: Vector3 = world.nav.random_walkable("hunter", trng)
				for k in 8:
					var dv := Vector3.FORWARD.rotated(Vector3.UP, k * PI / 4.0)
					var L: float = world.nav.straight_run_length("hunter", p0, dv, 160.0)
					if L > best[0]:
						best = [L, p0, dv]
			h.global_position = best[1]
			h.velocity = Vector3.ZERO
			h.facing = best[2]
			rig.yaw = atan2(-best[2].x, -best[2].z)
			h.dash_ready_at = 0.0
			h.stun_left = 0.0
			print("[momentum] dash test line: %.0f m clear from (%.0f, %.0f) dir (%.2f, %.2f)" % [best[0], best[1].x, best[1].z, best[2].x, best[2].z])
			if ph[1] == "dash_catch":
				world.survivor.set_physics_process(false)
				world.survivor.global_position = best[1] + best[2] * 30.0
				print("[momentum] survivor parked 30 m down the line (expect 0 m catch sweep, run ends 'hunter')")
			world.run_finished.connect(func(r, _i): print("[momentum] RUN ENDED: %s  hunter at %s, survivor at %s, dist %.2f" % [r, h.global_position, world.survivor.global_position, h.global_position.distance_to(world.survivor.global_position)]), CONNECT_ONE_SHOT)
			Input.action_press("move_up")
			Input.action_press("monster_dash")
			await get_tree().physics_frame
			await get_tree().physics_frame
			Input.action_release("monster_dash")
		elif ph[1] != "":
			Input.action_press(ph[1])
		var key: String = {"move_up": "W", "move_left": "A", "move_down": "S", "move_right": "D", "": "-", "dash": "DASH", "dash_catch": "DASH"}[ph[1]]
		var end_t: float = (Time.get_ticks_msec() - t0) / 1000.0 + float(ph[0])
		var next_log := 0.0
		var cam_last: Vector3 = rig.camera.global_position
		var cam_v: Array[float] = []
		while (Time.get_ticks_msec() - t0) / 1000.0 < end_t:
			await get_tree().process_frame
			var dt := get_process_delta_time()
			rig.yaw += deg_to_rad(float(ph[2])) * dt
			var cp: Vector3 = rig.camera.global_position
			if h == world.hunter and h.is_dashing() and not world.run_over and h.dash_elapsed > 0.3 and dt > 0.0:
				cam_v.append(cp.distance_to(cam_last) / dt)
			cam_last = cp
			var t := (Time.get_ticks_msec() - t0) / 1000.0
			if t >= next_log:
				next_log = t + (0.25 if key == "DASH" else 0.5)
				var extra := ""
				if h == world.hunter:
					extra = " state=%s dash_dist=%.1f m stun=%.2f" % [["idle", "windup", "DASH"][h.dash_state], h.dash_distance, h.stun_left]
				print("[momentum] t=%5.2f key=%s yaw=%4.0f meter=x%.3f speed=%.2f m/s%s" % [t, key, fmod(rad_to_deg(rig.yaw) + 3600.0, 360.0), h.speed_multiplier() if h.has_method("speed_multiplier") else (h.momentum_speed() / maxf(0.01, h.stats.base_speed)), (h.velocity as Vector3).length(), extra])
		if cam_v.size() > 5:
			var mean := 0.0
			for v in cam_v:
				mean += v
			mean /= cam_v.size()
			var sd := 0.0
			for v in cam_v:
				sd += (v - mean) * (v - mean)
			sd = sqrt(sd / cam_v.size())
			print("[momentum] camera during dash: %d frames, speed mean %.1f m/s, min %.1f, max %.1f, CV %.2f" % [cam_v.size(), mean, cam_v.min(), cam_v.max(), sd / maxf(0.01, mean)])
	for a in ["move_left", "move_down", "move_right"]:
		Input.action_release(a)
	Input.action_release("move_up")
	get_tree().quit()


## --dash-wall-test (--mode=0): N straight dashes at PEAK dash speed (dash_peak_speed)
## from random walkable cells toward walls 3-60 m away. Tunneling = a wall/cover/door collider
## between the start and the end position (physics ray) or an end position off the walkable grid.
func _dash_wall_test() -> void:
	for i in range(600):
		await get_tree().process_frame
		if world and world.is_node_ready() and world.hunter and world.hunter.world:
			break
	await get_tree().create_timer(1.0).timeout
	var h: Hunter = world.hunter
	var peak: float = h.stats.dash_peak_speed
	print("[dashwall] base %.2f m/s, peak dash %.2f m/s, %.3f m per 60 Hz tick, substep %.2f m" % [h.stats.base_speed, peak, peak / 60.0, h.stats.dash_substep])
	world.survivor.set_physics_process(false)
	world.survivor.global_position = Vector3(-500, 0, -500)
	var rng := RandomNumberGenerator.new()
	rng.seed = 2026
	var trials := 0
	var tunneled := 0
	var stunned := 0
	var guard := 0
	while trials < 40 and guard < 4000:
		guard += 1
		var p0: Vector3 = world.nav.random_walkable("hunter", rng)
		var dv := Vector3.FORWARD.rotated(Vector3.UP, rng.randi_range(0, 7) * PI / 4.0)
		var L: float = world.nav.straight_run_length("hunter", p0, dv, 80.0)
		if L < 3.0 or L > 60.0:
			continue
		trials += 1
		h.stun_left = 0.0
		h.velocity = Vector3.ZERO
		h.global_position = p0
		h.facing = dv
		await get_tree().physics_frame
		h.dash_state = Hunter.DashState.DASHING
		h.dash_dir = dv
		h.dash_timer = h.stats.dash_max_duration
		h.dash_elapsed = h.stats.dash_ramp_time
		h.dash_distance = 0.0
		var t_end := Time.get_ticks_msec() + 4000
		while h.dash_state == Hunter.DashState.DASHING and Time.get_ticks_msec() < t_end:
			await get_tree().physics_frame
		var p1: Vector3 = h.global_position
		var was_stun := h.stun_left > 0.0
		if was_stun:
			stunned += 1
		var q := PhysicsRayQueryParameters3D.create(p0 + Vector3.UP, p1 + Vector3.UP, h.collision_mask, [h.get_rid()])
		var hit := h.get_world_3d().direct_space_state.intersect_ray(q)
		var bad := ""
		if not hit.is_empty():
			bad = "collider %s between start and end" % (hit["collider"] as Node).name
		elif p0.distance_to(p1) > L + 3.0:
			bad = "went %.1f m past the grid's clear length" % (p0.distance_to(p1) - L)
		if bad != "":
			tunneled += 1
		print("[dashwall] #%02d clear %.1f m, travelled %.1f m, end %s, %s%s" % [trials, L, p0.distance_to(p1), "STUN" if was_stun else "no-stun", "OK" if bad == "" else "TUNNEL? ", bad])
		h.stun_left = 0.0
		h.dash_state = Hunter.DashState.IDLE
	print("[dashwall] RESULT: %d dashes at %.1f m/s, %d wall stuns, %d tunneling" % [trials, peak, stunned, tunneled])
	get_tree().quit()


## --camera-test (--mode=2): the player survivor sprints (W + shift, speed meter climbing) at
## several low covers and a wall from 6 m out. Every rendered frame logs whether the first-person
## camera is inside a cover deck / any solid, and render-frame camera jumps.
func _camera_test() -> void:
	for i in range(600):
		await get_tree().process_frame
		if world and world.is_node_ready() and world.survivor and world.survivor.world:
			break
	await get_tree().create_timer(1.0).timeout
	var rig: CameraRig = world.camera_rig
	if world.hunter.is_player:
		await _camera_test_doors(rig)
		get_tree().quit()
		return
	var s: Node = world.survivor
	var space: PhysicsDirectSpaceState3D = s.get_world_3d().direct_space_state
	var targets: Array = []
	var stride := maxi(1, world.covers.size() / 6)
	for i in range(0, world.covers.size(), stride):
		targets.append(world.covers[i])
	var total_bad := 0
	var judder: Array[float] = []
	var total_frames := 0
	var max_jump := 0.0
	# item 35 (no auto-crouch): every cover twice - standing (must be blocked at the edge) and holding
	# crouch, letting go of crouch once under the deck (must stay crouched until there is headroom)
	var runs: Array = []
	for c in targets:
		runs.append([c, false])
		runs.append([c, true])
	for run in runs:
		var c: Node = run[0]
		var crouch_run: bool = run[1]
		var released := false
		var stood_under := 0
		var r: Rect2 = c.get_world_rect()
		var ctr := Vector3(r.get_center().x, 0, r.get_center().y)
		# approach along the short axis from the side that is walkable
		var dirs := [Vector3(0, 0, 1), Vector3(0, 0, -1), Vector3(1, 0, 0), Vector3(-1, 0, 0)]
		var start := Vector3.ZERO
		var d := Vector3.ZERO
		for dd in dirs:
			var half: float = (r.size.y if absf(dd.z) > 0.5 else r.size.x) * 0.5
			var p: Vector3 = ctr - dd * (half + 6.0)
			if s.nav.is_walkable("survivor", NavGrid.cell_of(p)) and not s.nav.is_cover_at(p):
				start = p
				d = dd
				break
		if d == Vector3.ZERO:
			continue
		s.global_position = start
		s.velocity = Vector3.ZERO
		rig.yaw = atan2(-d.x, -d.z)
		rig.pitch = 0.0
		await get_tree().physics_frame
		await get_tree().process_frame
		await get_tree().process_frame
		Input.action_press("move_up")
		Input.action_press("sprint")
		if crouch_run:
			Input.action_press("crouch")
		var bad := 0
		var frames := 0
		var prev := rig.camera.global_position
		var under_frames := 0
		var steps: Array[float] = []
		var clr: float = c.clearance if "clearance" in c else 1.0
		var first_bad := ""
		var n_frames := int(3.5 * Engine.get_frames_per_second()) if false else 500
		for _f in n_frames:
			await get_tree().process_frame
			frames += 1
			var cp := rig.camera.global_position
			max_jump = maxf(max_jump, cp.distance_to(prev))
			if _f > 30 and _f < 150:
				steps.append(Vector2(cp.x - prev.x, cp.z - prev.z).length())
			prev = cp
			var pq := PhysicsPointQueryParameters3D.new()
			pq.position = cp
			pq.collide_with_bodies = true
			pq.collision_mask = 0xFFFF
			var hits: Array = []
			for hh in space.intersect_point(pq, 8):
				if not hh.collider.is_in_group("nav_cover"):
					hits.append(hh)  # (the survivor crouches inside a cover's box on purpose)
			if r.has_point(Vector2(cp.x, cp.z)):
				under_frames += 1
				if crouch_run and under_frames == 40:
					Input.action_release("crouch")  # let go while under the deck
					released = true
				if released and not s.crouching and s.is_under_cover():
					stood_under += 1
			var in_cover := r.grow(-0.02).has_point(Vector2(cp.x, cp.z)) and cp.y > clr - 0.06
			if hits.size() > 0 or in_cover:
				bad += 1
				if first_bad == "":
					first_bad = "cam y %.2f eye %.2f crouch %s inside %s" % [cp.y, s.eye_height(), str(s.crouching), (hits[0].collider.name if hits.size() > 0 else c.name)]
		Input.action_release("move_up")
		Input.action_release("sprint")
		Input.action_release("crouch")
		var mean := 0.0
		for st in steps:
			mean += st
		mean /= maxf(1.0, steps.size())
		var vari := 0.0
		for st in steps:
			vari += (st - mean) * (st - mean)
		var cv := sqrt(vari / maxf(1.0, steps.size())) / maxf(0.0001, mean)
		judder.append(cv)
		total_bad += bad
		total_frames += frames
		print("[camtest] %s %s (clearance %.2f): %d/%d frames camera inside geometry (%d frames under it, ended %.1f m from start%s) %s" % [c.name, "CROUCH (released under it)" if crouch_run else "STANDING", clr, bad, frames, under_frames, s.global_position.distance_to(start), (", stood up under it %d frames" % stood_under) if crouch_run else "", first_bad])
		if s.crouching:  # get out from under the deck before the next run (crouch is held until headroom)
			s.global_position = start
		await get_tree().create_timer(0.3).timeout
	var jm := 0.0
	for j in judder:
		jm += j
	print("[camtest] TOTAL %d/%d bad frames | max per-frame camera jump %.3f m | judder (CV of per-frame camera step while running straight; 0 = perfectly smooth) %.2f" % [total_bad, total_frames, max_jump, jm / maxf(1.0, judder.size())])
	get_tree().quit()


## Hunter half of --camera-test (--mode=0): the 4.5 m monster walks through doorways (forced open);
## logs the lowest margin between its first-person camera and the door's lintel while under it.
func _camera_test_doors(rig: CameraRig) -> void:
	var h: Node = world.hunter
	var bad_total := 0
	var n := 0
	for d in world.doors():
		if n >= 8:
			break
		n += 1
		d.sealed = false
		d.is_open = true
		d.broken = false
		d._apply_state()
		d.snap_motion(1.0)
		var fwd: Vector3 = d.global_basis.z
		fwd.y = 0.0
		fwd = fwd.normalized()
		var start: Vector3 = d.global_position - fwd * 6.0
		if not h.nav.is_walkable("hunter", NavGrid.cell_of(start)):
			fwd = -fwd
			start = d.global_position - fwd * 6.0
		h.global_position = Vector3(start.x, 0, start.z)
		h.velocity = Vector3.ZERO
		rig.yaw = atan2(-fwd.x, -fwd.z)
		rig.pitch = 0.0
		await get_tree().physics_frame
		await get_tree().process_frame
		await get_tree().process_frame
		Input.action_press("move_up")
		var min_margin := 99.0
		var bad := 0
		var under := 0
		for _f in 400:
			await get_tree().process_frame
			var cp := rig.camera.global_position
			var lp: Vector3 = d.to_local(cp)
			if absf(lp.x) < d.size.x * 0.5 + 0.3 and absf(lp.z) < d.size.z * 0.5 + 0.35:
				under += 1
				var m: float = d.size.y - cp.y
				min_margin = minf(min_margin, m)
				if m < 0.1:
					bad += 1
		Input.action_release("move_up")
		bad_total += bad
		print("[camtest] door %s (h %.2f): camera under lintel %d frames, %d inside/too close, min clearance %.2f m (stooped %s, eye %.2f)" % [d.name, d.size.y, under, bad, min_margin, str(h.stooped), h.camera_eye_height()])
		await get_tree().create_timer(0.2).timeout
	print("[camtest] HUNTER TOTAL bad frames %d" % bad_total)


## --visibility-test (--mode=1): freezes both AIs and prints Hunter.visibility_breakdown() for the
## survivor in a dark spot and right under a lamp, at several distances (with a clear view), torch
## on/off (pointed away / at the hunter), power on/off, crouched, and behind a wall.
func _visibility_test() -> void:
	for i in range(600):
		await get_tree().process_frame
		if world and world.is_node_ready() and world.hunter and world.survivor and world.survivor.world:
			break
	await get_tree().create_timer(0.5).timeout
	var h: Hunter = world.hunter
	var s: Survivor = world.survivor
	for a in [h, s]:
		a.set_physics_process(false)
		if a.brain:
			a.brain.set_process(false)
			a.brain.set_physics_process(false)
	var lamps: Array = get_tree().get_nodes_in_group("power_lights")
	var nav: NavGrid = world.nav
	# dark spot: walkable cell farthest from every lamp; lit spot: walkable cell under a lamp
	var dark := Vector3.ZERO
	var best := -1.0
	var lit := Vector3.ZERO
	var lit_d := 99.0
	for x in range(2, 98):
		for z in range(2, 70):
			var c := Vector2i(x, z)
			if not nav.is_walkable("survivor", c) or nav.is_cover_at(NavGrid.center(c)):
				continue
			var p := NavGrid.center(c)
			var md := 999.0
			for l in lamps:
				md = minf(md, Vector2(p.x - l.global_position.x, p.z - l.global_position.z).length())
			# prefer open spots (8 walkable neighbours) for the dark one
			var open := 0
			for dx in [-1, 0, 1]:
				for dz in [-1, 0, 1]:
					if nav.is_walkable("hunter", c + Vector2i(dx, dz)):
						open += 1
			if open == 9 and md > best:
				best = md
				dark = p
			if open == 9 and md < lit_d:
				lit_d = md
				lit = p
	print("[vis] threshold %.2f | dark spot %s (%.1f m from nearest lamp) | lit spot %s (%.1f m from a lamp)" % [h.stats.visibility_threshold, str(dark), best, str(lit), lit_d])
	var rows: Array[String] = []
	for spot_name in ["dark", "lit"]:
		var sp: Vector3 = dark if spot_name == "dark" else lit
		for power in [false, true]:
			world.power_on = power
			for dist in [3.0, 6.0, 9.0, 14.0, 25.0, 40.0]:
				var hp := await _vis_place(h, s, sp, dist, true)
				if hp == Vector3.INF:
					rows.append("%-4s power %-3s d=%4.0f m : (no clear line found)" % [spot_name, "on" if power else "off", dist])
					continue
				for cfg in [["stand", false, false, false], ["crouch still", true, false, false], ["torch away", false, true, false], ["torch at hunter", false, true, true]]:
					s.crouching = cfg[1]
					s.moving = not cfg[1]
					s.flashlight_on = cfg[2]
					var to_h := (h.global_position - s.global_position)
					to_h.y = 0
					var aim: Vector3 = to_h.normalized() if cfg[3] else -to_h.normalized()
					s.aim_dir = aim
					s.model.rotation.y = atan2(-aim.x, -aim.z)
					await get_tree().physics_frame
					var b: Dictionary = h.visibility_breakdown(s)
					rows.append("%-4s power %-3s d=%4.0f m %-15s light %.3f x mult %.2f x rays %.2f = %.3f -> %s" % [spot_name, "on" if power else "off", dist, cfg[0], b.light, b.mult, b.rays, b.value, "SEEN" if b.value >= h.stats.visibility_threshold else "hidden"])
				s.crouching = false
				s.flashlight_on = false
			# behind a wall
			var hw := Vector3.INF
			for wd in [4.0, 6.0, 8.0, 10.0, 12.0, 16.0]:
				hw = await _vis_place(h, s, sp, wd, false)
				if hw != Vector3.INF:
					break
			if hw != Vector3.INF:
				s.flashlight_on = true
				await get_tree().physics_frame
				var b2: Dictionary = h.visibility_breakdown(s)
				rows.append("%-4s power %-3s BEHIND WALL d=%.0f m torch on : light %.3f rays %.2f = %.3f -> %s" % [spot_name, "on" if power else "off", h.global_position.distance_to(s.global_position), b2.light, b2.rays, b2.value, "SEEN" if b2.value >= h.stats.visibility_threshold else "hidden"])
				s.flashlight_on = false
	for r in rows:
		print("[vis] ", r)
	get_tree().quit()


## Put the survivor at `sp` and the hunter `dist` m away in a direction with (want_clear) or without
## a clear view. Returns the hunter position or INF.
func _vis_place(h: Hunter, s: Survivor, sp: Vector3, dist: float, want_clear: bool) -> Vector3:
	s.global_position = sp
	for k in 24:
		var ang := TAU * float(k) / 24.0
		var hp := sp + Vector3(cos(ang), 0, sin(ang)) * dist
		if not world.nav.is_walkable("hunter", NavGrid.cell_of(hp)):
			continue
		h.global_position = hp
		var f := (sp - hp)
		f.y = 0
		h.facing = f.normalized()
		h.model.rotation.y = atan2(-f.x, -f.z)
		await get_tree().physics_frame
		var fr: float = h._sight_fraction(s)
		if (want_clear and fr >= 1.0) or (not want_clear and fr <= 0.0):
			return hp
	return Vector3.INF


var _stuck_hist := {}
var _stuck_events: Array[String] = []


func _stuck_log_start() -> void:
	var t := Timer.new()
	t.wait_time = 0.5
	t.autostart = true
	t.timeout.connect(_stuck_log_tick)
	add_child(t)


## Every 0.5 s: an AI that has had a route the whole last 6 s but moved under 1 m (and wasn't
## interacting) is stuck. Printed once per spot when the run ends.
func _stuck_log_tick() -> void:
	if world == null or world.hunter == null or world.survivor == null:
		return
	if world.run_over:
		if _stuck_hist.has("printed"):
			return
		_stuck_hist["printed"] = true
		print("[stuck] run over (%s) after %.0f s | stuck events: %d" % [str(world.result), world.time, _stuck_events.size()])
		for e in _stuck_events:
			print("[stuck]   ", e)
		return
	for a in [world.hunter, world.survivor]:
		var k: String = a.side
		var h: Array = _stuck_hist.get(k, [])
		var act: Variant = a.brain.get("action") if a.brain else null
		var deliberate_stop: bool = act is Dictionary and (act.get("kind", "") == "look" or act.get("kind", "") == "wait")
		var routed: bool = a.path_idx < a.path.size() and not a.interacting and not deliberate_stop
		h.append([a.global_position, routed])
		if h.size() > 12:
			h.pop_front()
		_stuck_hist[k] = h
		if h.size() < 12:
			continue
		var all_routed := true
		for e in h:
			all_routed = all_routed and e[1]
		if all_routed and (h[0][0] as Vector3).distance_to(h[-1][0]) < 1.0:
			var tile := Vector2i(int(a.global_position.x / 2.0), int(a.global_position.z / 2.0))
			var nxt: Vector3 = a.path[mini(a.path_idx, a.path.size() - 1)]
			var hit := ""
			var cb := a as CharacterBody3D
			for ci in cb.get_slide_collision_count():
				var col := cb.get_slide_collision(ci).get_collider() as Node
				if col and not (col is StaticBody3D and col.name == "Floor"):
					hit += " " + str(col.get_path()).get_file() + "(" + col.get_parent().name + ")"
			var msg := "%s at tile %s -> next %s (t=%.0f s, %s) touching:%s" % [k, str(tile), str(Vector2i(int(nxt.x / 2.0), int(nxt.z / 2.0))), world.time, _stuck_action(a), hit]
			if _stuck_events.is_empty() or not _stuck_events[-1].begins_with("%s at tile %s" % [k, str(tile)]):
				_stuck_events.append(msg)
			h.clear()


func _stuck_action(a: Node) -> String:
	if a.brain == null:
		return "?"
	var act: Variant = a.brain.get("action")
	if act is Dictionary:
		return "%s: %s" % [act.get("kind", "?"), act.get("reason", "")]
	return "goal %s: %s" % [str(a.brain.get("goal")), str(a.brain.get("debug_text")).replace("\n", " / ")]


func _speed_log_start() -> void:
	var t := Timer.new()
	t.wait_time = 0.25
	t.autostart = true
	t.timeout.connect(_speed_log_tick)
	add_child(t)


func _speed_log_tick() -> void:
	if world == null or world.hunter == null:
		return
	var h: Node = world.hunter
	if world.run_over:
		if not _speed_samples.is_empty():
			_speed_log_print()
		return
	var m: float = h.current_speed / h.stats.base_speed
	if h.get("dash_state") != null and int(h.dash_state) != 0:
		_speed_dash_samples.append(m)
	else:
		_speed_samples.append(m)


func _speed_log_print() -> void:
	var a := _speed_samples.duplicate()
	a.sort()
	var n := a.size()
	var mx: float = a[n - 1]
	var p99: float = a[int(n * 0.99)]
	var above := 0
	for v in a:
		if v > 1.26:
			above += 1
	var dmx := 0.0
	for v in _speed_dash_samples:
		dmx = maxf(dmx, v)
	print("[speed] passive samples=%d max=x%.2f p99=x%.2f p90=x%.2f time>1.26x=%.1f%% | dash samples=%d dash max=x%.2f | base %.2f m/s" % [
		n, mx, p99, a[int(n * 0.9)], 100.0 * above / n, _speed_dash_samples.size(), dmx, world.hunter.stats.base_speed])
	_speed_samples.clear()
	_speed_dash_samples.clear()
