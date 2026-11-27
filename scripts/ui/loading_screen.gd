class_name LoadingScreen
extends Node
## Match loading (item 29). Game.start_game() switches to this node instead of loading game.tscn in
## one blocking frame. It shows a loading screen in the UiStyle look (map picture, map name, progress
## bar + stage text, a tip, an always-moving spinner) and builds the match gradually:
##   1. game.tscn + the map scene load on a background thread (ResourceLoader threaded load)
##   2. the map is instanced, its props (walls, covers, doors, lamps, decor, ...) are taken out and
##      re-added a few per frame under a ~8 ms budget (each prop builds its meshes in _ready)
##   3. the finished map is put back into the game scene exactly where it was, the game scene
##      enters the tree (nav grid, spawns, lighting - World._ready) and the overlay fades out
##      after the first frames have rendered.
## Same nodes, same order, same transforms as the one-shot path, so the layout is identical
## (verified with Game.layout_hash). Training workers and headless runs keep the one-shot path.

const BUDGET_USEC := 8000
const TIPS := [
	"Crouch under low cover to hide - but each hiding spot only works for so long.",
	"The monster hears footsteps through walls. Walking is quieter than running.",
	"Restoring power lights the map: good for you, good for the monster too.",
	"A wooden door the monster busts through stays open - for both of you.",
	"Get all the way into a vent: half in, the monster can reach you.",
	"The monster's dash is fast but locked straight - break the line of sight.",
	"Smashing boards is loud. The monster will come to listen.",
	"Your flashlight shows you the way - and shows the monster where you are.",
]

var map_id := "airport"
var _layer: CanvasLayer
var _bar: ProgressBar
var _stage: Label
var _spinner: Control
var _root_ctl: Control
var _t := 0.0
var _progress := 0.0
var _shown := 0.0
var _done := false
var _fade := -1.0
var world: Node = null
## Longest single frame (ms) and total time seen while loading (also printed).
var stats := {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_ui()
	_load.call_deferred()


func _build_ui() -> void:
	_layer = CanvasLayer.new()
	_layer.layer = 90
	add_child(_layer)
	_root_ctl = Control.new()
	_root_ctl.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root_ctl.mouse_filter = Control.MOUSE_FILTER_STOP
	_layer.add_child(_root_ctl)
	var bg := ColorRect.new()
	bg.color = UiStyle.BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root_ctl.add_child(bg)
	var pic_path := "res://art/ui/map_%s.jpg" % map_id
	if ResourceLoader.exists(pic_path):
		var tr := TextureRect.new()
		tr.texture = load(pic_path)
		tr.set_anchors_preset(Control.PRESET_FULL_RECT)
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		tr.modulate = Color(0.32, 0.32, 0.36)
		_root_ctl.add_child(tr)
	var shade := ColorRect.new()  # bottom-heavy darkening so the text reads
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.color = Color(0.03, 0.035, 0.045, 0.55)
	_root_ctl.add_child(shade)
	var stripe := ColorRect.new()
	stripe.color = UiStyle.ACCENT
	stripe.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	stripe.custom_minimum_size = Vector2(6, 0)
	stripe.size.x = 6
	_root_ctl.add_child(stripe)

	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	box.offset_left = 80
	box.offset_right = -80
	box.offset_top = -300
	box.offset_bottom = -70
	box.add_theme_constant_override("separation", 10)
	_root_ctl.add_child(box)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 18)
	box.add_child(head)
	_spinner = Control.new()
	_spinner.custom_minimum_size = Vector2(56, 56)
	_spinner.draw.connect(_draw_spinner)
	head.add_child(_spinner)
	var titles := VBoxContainer.new()
	titles.add_theme_constant_override("separation", 0)
	head.add_child(titles)
	var small := UiStyle.label("LOADING MATCH", 18, UiStyle.ACCENT, UiStyle.font_bold())
	titles.add_child(small)
	var full: String = Game.map_name(map_id)
	var big := UiStyle.label(full.get_slice(" (", 0).to_upper(), 54, UiStyle.TEXT, UiStyle.font_head())
	titles.add_child(big)
	if full.contains(" ("):
		titles.add_child(UiStyle.label(full.get_slice(" (", 1).trim_suffix(")"), 17, UiStyle.DIM, UiStyle.font_body()))
	_bar = ProgressBar.new()
	_bar.min_value = 0.0
	_bar.max_value = 1.0
	_bar.show_percentage = false
	_bar.custom_minimum_size = Vector2(0, 14)
	box.add_child(_bar)
	_stage = UiStyle.label("Starting...", 18, UiStyle.DIM, UiStyle.font_body())
	box.add_child(_stage)
	var tip := UiStyle.label("TIP  ·  " + TIPS[randi() % TIPS.size()], 18, UiStyle.TEXT, UiStyle.font_body())
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(tip)
	# lobby match (item 40): the host's changes from the default settings sheet, for everyone to see
	if Game.lobby_match:
		var ch: Array = Game.match_changes
		var head_txt := "DEFAULT RULES" if ch.is_empty() else "%d CHANGE%s FROM DEFAULT" % [ch.size(), "" if ch.size() == 1 else "S"]
		var cl := UiStyle.label(head_txt, 18, UiStyle.ACCENT if not ch.is_empty() else UiStyle.DIM, UiStyle.font_bold())
		box.add_child(cl)
		if not ch.is_empty():
			var lines := UiStyle.label("\n".join(PackedStringArray(ch.slice(0, 12))) + ("\n..." if ch.size() > 12 else ""), 16, UiStyle.TEXT, UiStyle.font_body())
			box.add_child(lines)
			box.offset_top = -300 - 24 * mini(ch.size(), 13) - 30


func _draw_spinner() -> void:
	var c := _spinner.size * 0.5
	var r := minf(c.x, c.y) - 4.0
	_spinner.draw_arc(c, r, 0.0, TAU, 48, Color(UiStyle.BORDER, 0.9), 4.0, true)
	var a := _t * 4.2
	var span := 1.1 + 0.6 * sin(_t * 2.3)
	_spinner.draw_arc(c, r, a, a + span, 24, UiStyle.ACCENT, 4.0, true)


func _process(delta: float) -> void:
	_t += delta
	_shown = move_toward(_shown, _progress, delta * 2.5)
	if _bar:
		_bar.value = maxf(_shown, 0.02 + 0.01 * sin(_t * 3.0))
	if _spinner:
		_spinner.queue_redraw()
	if _fade >= 0.0:
		_fade += delta
		_root_ctl.modulate.a = clampf(1.0 - _fade / 0.35, 0.0, 1.0)
		if _fade >= 0.35:
			queue_free()


func _set_stage(text: String, p: float) -> void:
	_stage.text = text
	_progress = clampf(p, 0.0, 1.0)


func _frame() -> void:
	await get_tree().process_frame


func _threaded_load(path: String, p0: float, p1: float) -> Resource:
	ResourceLoader.load_threaded_request(path)
	var st := ResourceLoader.THREAD_LOAD_IN_PROGRESS
	while st == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		var arr := []
		st = ResourceLoader.load_threaded_get_status(path, arr)
		if st == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			var frac := float(arr[0]) if arr.size() > 0 else 0.0
			_set_stage("Loading map data...", lerpf(p0, p1, frac))
			await _frame()
	if st == ResourceLoader.THREAD_LOAD_LOADED:
		_set_stage("Loading map data...", p1)
		return ResourceLoader.load_threaded_get(path)
	# Failed / invalid: fall back to a blocking load so the screen cannot spin forever.
	push_warning("threaded load failed for %s (status %d), trying a direct load" % [path, st])
	return load(path)


func _load() -> void:
	var t0 := Time.get_ticks_usec()
	var map_path: String = Game.map_scene_path(map_id)
	# 1) threaded resource loading. Load game.tscn first, then the map only if it is not
	# already cached as a dependency. Requesting both in parallel deadlocks the ResourceLoader
	# when a script or the game scene also preloads / instances that map.
	_set_stage("Loading map data...", 0.02)
	await _frame()
	var game_ps := await _threaded_load(Game.GAME_SCENE, 0.02, 0.14) as PackedScene
	var map_ps: PackedScene
	if ResourceLoader.has_cached(map_path):
		map_ps = ResourceLoader.load(map_path) as PackedScene
	else:
		map_ps = await _threaded_load(map_path, 0.14, 0.22) as PackedScene
	# 2) instance the game scene (off-tree) and the map, then build the map in budgeted chunks
	_set_stage("Setting up the match...", 0.24)
	await _frame()
	world = game_ps.instantiate()
	var cur := world.get_node_or_null("Map")
	if cur == null:
		cur = world.get_node_or_null("Airport")
	var map: Node = cur
	var idx := cur.get_index() if cur else 0
	if map_ps and (cur == null or cur.scene_file_path != map_path):
		map = map_ps.instantiate()
		if cur:
			world.remove_child(cur)
			cur.free()
		map.name = "Map"
	elif cur:
		world.remove_child(cur)
		if map:
			map.name = "Map"
	await _frame()
	# take every prop out of its group node (kept in order), add the bare map, then re-add
	var work: Array = []  # [parent, child]
	for g in map.get_children():
		for c in g.get_children():
			work.append([g, c])
	for w in work:
		w.append((w[1] as Node).owner)  # owner restored after re-adding (no owner warnings)
		(w[1] as Node).owner = null
		(w[0] as Node).remove_child(w[1])
	var map_owner := map.owner
	map.owner = null
	var staging := Node3D.new()
	staging.name = "LoadingStaging"
	add_child(staging)
	staging.add_child(map)
	# shader warm-up: a tiny off-screen camera looks down on the whole map while it is built, so each
	# new material compiles in the chunk that adds it instead of all at once on the match's first frame
	var warm := SubViewport.new()
	warm.size = Vector2i(192, 108)
	warm.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(warm)
	var wcam := Camera3D.new()
	var msz: Vector2 = Game.map_size_px(map_id)
	wcam.position = Vector3(msz.x * 0.5, maxf(msz.x, msz.y) * 0.9, msz.y * 0.5 + maxf(msz.x, msz.y) * 0.25)
	wcam.rotation = Vector3(deg_to_rad(-70.0), 0, 0)
	wcam.far = 2000.0
	warm.add_child(wcam)
	wcam.current = true
	var n := work.size()
	var i := 0
	while i < n:
		var f0 := Time.get_ticks_usec()
		var label := ""
		while i < n and (Time.get_ticks_usec() - f0) < BUDGET_USEC:
			var w: Array = work[i]
			(w[0] as Node).add_child(w[1])
			(w[1] as Node).owner = w[2]
			label = String((w[0] as Node).name)
			i += 1
		_set_stage("Building %s  (%d / %d)" % [_nice(label), i, n], 0.26 + 0.6 * float(i) / float(maxi(1, n)))
		await _frame()
	# 3) put the built map back where it was and start the match
	_set_stage("Placing the monster and the survivor...", 0.9)
	await _frame()
	staging.remove_child(map)
	staging.queue_free()
	warm.queue_free()
	world.add_child(map)
	world.move_child(map, idx)
	map.owner = map_owner
	var root := get_tree().root
	root.add_child(world)
	get_tree().current_scene = world
	_set_stage("Lighting the map...", 0.97)
	# keep the overlay up while the first frames render (shader warm-up), then fade
	for k in 3:
		await _frame()
	if world != null and world.get("net_waiting") == true:
		_set_stage("Waiting for the other players to load...", 0.99)
		while is_instance_valid(world) and world.net_waiting:
			await _frame()
	_set_stage("Ready", 1.0)
	var total := (Time.get_ticks_usec() - t0) / 1000.0
	stats["build_ms"] = total
	_done = true
	_fade = 0.0
	if _layer:
		_layer.layer = 90


static func _nice(group: String) -> String:
	match group:
		"Walls": return "walls"
		"Obstacles": return "obstacles"
		"LowCovers": return "crawl spaces and low cover"
		"Doors": return "doors"
		"Decor": return "set dressing"
		"PowerLamps": return "lights"
		"CoverProps": return "props"
		"Spawns": return "spawn points"
		"Zones": return "zones"
		"Objectives", "Breakers", "PanelSpots", "KeycardSpots": return "objectives"
	return group.to_lower()
