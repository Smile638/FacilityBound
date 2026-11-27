extends Node
## First-person body screenshots (item 30). Started by Game for --fp-shots=<dir> (rendered run, use
## --map=<id>). Looks down (pitch -65 deg) through the player's eyes as the survivor and as the monster
## (standing / running / crouching or stooping in a doorway / survivor in a crawl space) and through
## the AI's eyes in AI vs AI (Watch POV, both sides). The other actor's AI is off and it is parked
## far away. NOTE: nothing here ends a run, but back up the memory anyway.

var out := ""
var _side := ""


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	DirAccess.make_dir_recursive_absolute(out)
	_run.call_deferred()


func _wait(t: float) -> void:
	await get_tree().create_timer(t, true, false, true).timeout


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var p := out.path_join("fp_%s_%s.png" % [Game.map_id, name])
	img.save_png(p)
	var w: Node = Game.world
	var a: Node3D = w.camera_rig.target if w else null
	var info := ""
	if a is Hunter:
		info = "real %.2f m/s stooped %s" % [(a as Hunter).real_speed, str((a as Hunter).monster.is_stooped())]
	elif a is Survivor:
		var cv: Node = (a as Survivor).cover_at(a.global_position)
		info = "speed %.2f crouching %s at %s under cover %s" % [Vector3(a.velocity.x, 0, a.velocity.z).length(), str((a as Survivor).crouching), str(a.global_position.snapped(Vector3.ONE * 0.1)), cv.name if cv else "-"]
	print("[fp-shots] ", p, " | ", info)


func _start(mode: int) -> Node:
	Game.last_load = {}
	Game.start_game(mode)
	var t := 0.0
	while (Game.world == null or not Game.world.is_inside_tree() or Game.last_load.is_empty()) and t < 60.0:
		await _wait(0.1)
		t += 0.1
	await _wait(1.2)
	return Game.world


func _open_yaw(w: Node, from: Vector3) -> float:
	var best := 0.0
	var bl := -1.0
	for i in 16:
		var ang := TAU * i / 16.0
		var dir := Vector3(-sin(ang), 0, -cos(ang))  # camera yaw convention: forward = -Z rotated
		var l := 0.0
		while l < 25.0:
			var c := NavGrid.cell_of(from + dir * (l + 0.5))
			if not w.nav.is_walkable("hunter", c) or w.nav.door_at.has(c):
				break
			l += 0.5
		if l > bl:
			bl = l
			best = ang
	return best


func _far_from(w: Node, p: Vector3, side: String) -> Vector3:
	var best := p
	var bd := -1.0
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i in 60:
		var q: Vector3 = w.nav.random_walkable(side, rng)
		if q.distance_to(p) > bd:
			bd = q.distance_to(p)
			best = q
	return best


func _look(w: Node, pitch_deg: float) -> void:
	w.camera_rig.pitch = deg_to_rad(pitch_deg)


func _run() -> void:
	await _wait(1.5)
	# ---------------- survivor (player)
	var w: Node = await _start(Game.Mode.PLAYER_SURVIVOR_AI_HUNTER)
	var s: Survivor = w.survivor
	w.hunter.brain = null
	w.hunter.global_position = _far_from(w, s.global_position, "hunter")
	# open floor to run on
	var start := s.global_position
	w.camera_rig.yaw = _open_yaw(w, start)
	_look(w, -65.0)
	await _wait(0.8)
	await _shot("survivor_stand")
	Input.action_press("move_up")
	Input.action_press("sprint")
	await _wait(0.9)
	await _shot("survivor_run")
	Input.action_release("sprint")
	Input.action_release("move_up")
	await _wait(0.6)
	Input.action_press("crouch")
	await _wait(0.9)
	await _shot("survivor_crouch")
	Input.action_press("move_up")
	await _wait(0.7)
	await _shot("survivor_crouch_walk")
	Input.action_release("move_up")
	# crawl space: deepest walkable point inside a low cover
	var spot := Vector3.INF
	var cname := ""
	for c in w.covers:
		var p: Vector3 = (c as Node3D).global_position
		p.y = 0.0
		if w.nav.is_walkable("survivor", NavGrid.cell_of(p)) and w.hunter._in_any_cover(p) and c is LowCover:
			spot = p
			cname = c.name
			break
	if spot != Vector3.INF:
		s.global_position = spot
		await _wait(1.0)
		await _shot("survivor_crawlspace")
		_look(w, -20.0)
		await _wait(0.3)
		await _shot("survivor_crawlspace_ahead")
		print("[fp-shots] crawl space: ", cname)
	Input.action_release("crouch")
	# ---------------- monster (player)
	w = await _start(Game.Mode.AI_SURVIVOR_PLAYER_HUNTER)
	var h: Hunter = w.hunter
	w.survivor.brain = null
	w.survivor.global_position = _far_from(w, h.global_position, "survivor")
	w.camera_rig.yaw = _open_yaw(w, h.global_position)
	_look(w, -65.0)
	await _wait(0.8)
	await _shot("monster_stand")
	_look(w, -80.0)
	await _wait(0.4)
	await _shot("monster_stand_straight_down")
	_look(w, -65.0)
	Input.action_press("move_up")
	await _wait(2.2)
	await _shot("monster_run")
	Input.action_release("move_up")
	await _wait(0.6)
	# stoop: stand in an open doorway (a wooden door busted open)
	var door: Door = null
	for d in w.doors():
		if d.kind == Door.Kind.BOARDED:
			door = d
			break
	if door:
		door.bust(h, Vector3.FORWARD)
		var dp := door.global_position
		h.global_position = Vector3(dp.x, 0.0, dp.z)
		h.velocity = Vector3.ZERO
		var ax := 0.0 if door.size.x > door.size.z else PI * 0.5
		w.camera_rig.yaw = ax
		await _wait(1.0)
		await _shot("monster_stoop_doorway")
	# ---------------- Watch POV (AI vs AI): both sides, looking down
	w = await _start(Game.Mode.SPECTATE)
	var keep_pitch: float = w.rules.ai_eyes_pitch_deg
	w.rules.ai_eyes_pitch_deg = -60.0  # Watch POV normally looks nearly level: tilt it down for the shot
	w.set_spectate_camera(0)
	await _wait(1.5)
	_look(w, -60.0)
	await _shot("watch_survivor")
	w.set_spectate_camera(1)
	await _wait(1.5)
	_look(w, -60.0)
	await _shot("watch_monster")
	w.rules.ai_eyes_pitch_deg = keep_pitch
	get_tree().quit()
