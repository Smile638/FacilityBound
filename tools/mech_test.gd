extends Node
## Mechanics test hook (items 27/27b/28). Started by Game for --mech-test=<log file> (use with
## --map=<id>; runs headless). AI brains are switched off and the actors are driven directly:
##  DOOR  A  running at the momentum cap (13.5 m/s) into a sealed wooden door  -> busts, passes, no stun
##        B  running below the bust speed into a sealed wooden door           -> no bust (blocked)
##        C  dash into a sealed wooden door                                    -> busts, keeps dashing, no stun
##        D  busted door stays open: passable for monster + survivor (nav + collision), survivor walks through
##        E  monster closes it (hold interact) while the survivor stands in the doorway -> refused
##        F  monster closes it with the doorway clear -> sealed again (normal wooden door, bustable again)
##  VENT  G  survivor part-way (0.6 m) into a crawl space, monster at the mouth  -> grab = catch
##        H  survivor deep inside (no opening within the reach depth), monster at the nearest mouth -> no grab
## NOTE: a successful grab ends a run, which is recorded in the map's learning memory: back it up.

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
	print("[mech] ", s)
	_lines.append(s)


func _check(name: String, ok: bool, detail: String) -> void:
	if ok:
		_pass += 1
	else:
		_fail += 1
	_log("%s %s - %s" % ["PASS" if ok else "FAIL", name, detail])


func _fresh() -> Node:
	Game.start_game(1)
	await _wait(1.6)
	var w: Node = Game.world
	w.hunter.brain = null
	w.survivor.brain = null
	w.hunter.throttle = 1.0
	w.hunter.move_input = Vector3.ZERO
	w.survivor.move_input = Vector3.ZERO
	return w


func _flat(v: Vector3) -> Vector3:
	return Vector3(v.x, 0.0, v.z)


## A sealed wooden door with free floor on both sides along its depth axis: >= run m on the
## approach side and >= 3.5 m beyond. Returns [door, approach axis] (monster goes along +axis).
func _pick_door(w: Node, run: float) -> Array:
	var best := []
	var best_s := -1.0
	for d in w.doors():
		if d.kind != Door.Kind.BOARDED:
			continue
		var ax := Vector3(1, 0, 0) if d.size.x < d.size.z else Vector3(0, 0, 1)
		var half := minf(d.size.x, d.size.z) * 0.5
		for sd in [1.0, -1.0]:
			var a: Vector3 = ax * sd
			var before := _clear_len(w, d.global_position - a * (half + 0.3), -a, run + 2.0)
			var after := _clear_len(w, d.global_position + a * (half + 0.3), a, 6.0)
			_log("  candidate %s dir %s: clear %.1f m before, %.1f m after" % [d.name, a, before, after])
			if before >= run and after >= 3.5 and before + after > best_s:
				best_s = before + after
				best = [d, a]
	return best


func _clear_len(w: Node, from: Vector3, dir: Vector3, max_len: float) -> float:
	var l := 0.0
	while l < max_len:
		var p := from + dir * (l + 0.5)
		var perp := Vector3(-dir.z, 0, dir.x) * 0.5
		for off in [Vector3.ZERO, perp, -perp]:
			if not w.nav.is_walkable("hunter", NavGrid.cell_of(p + off)) or w.nav.door_at.has(NavGrid.cell_of(p + off)):
				return l
		l += 0.5
	return l


func _park_survivor(w: Node, away_from: Vector3) -> void:
	var best := Vector3.ZERO
	var bd := -1.0
	for i in 40:
		var p: Vector3 = w.nav.random_walkable("survivor", RandomNumberGenerator.new())
		var dd := p.distance_to(away_from)
		if dd > bd:
			bd = dd
			best = p
	w.survivor.global_position = best


func _reset_door(d: Node) -> void:
	d.sealed = true
	d.busted = false
	d.refresh_visuals()
	var sh := d.get_node_or_null("CollisionShape3D") as CollisionShape3D
	if sh:
		sh.disabled = false
	d.world.update_survivor_nav()


func _drive_hunter(h: Node, dir: Vector3, secs: float) -> Dictionary:
	var maxv := 0.0
	var mc := 0.0
	var contact := -1.0
	var last_real := 0.0
	var t := 0.0
	_log("  drive from %s run_over=%s result=%s stun=%.2f dash=%d grab=%.2f" % [h.global_position, h.world.run_over, h.world.result, h.stun_left, h.dash_state, h.vent_grab_left])
	h.move_input = dir
	h.facing = dir
	h.look_heading = dir
	while t < secs:
		h.move_input = dir
		h.look_heading = dir
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
		maxv = maxf(maxv, h.real_speed)
		mc = maxf(mc, h.run_speed())
		if contact < 0.0 and t > 0.05 and h.real_speed < 1.0:
			contact = last_real  # real speed on the last tick before it hit the door
		last_real = h.real_speed
	h.move_input = Vector3.ZERO
	_log("  drove %s for %.1f s, ended at %s" % [dir, secs, h.global_position])
	return {"max_real": maxv, "max_charge": mc, "contact": contact}


func _run() -> void:
	_lines.append("")
	var w := await _fresh()
	var h: Hunter = w.hunter
	var st: HunterStats = h.stats
	_lines[0] = "map %s  bust speed %.3f m/s (momentum cap %.2f, sprint %.2f, frac %.2f)" % [Game.map_id, h.bust_speed(), st.momentum_max_speed, st.sprint_speed, st.door_bust_speed_frac]
	var pick := _pick_door(w, 5.5)
	if pick.is_empty():
		_check("door setup", false, "no wooden door with clear run-up on this map")
	else:
		var d: Door = pick[0]
		var ax: Vector3 = pick[1]
		var half := minf(d.size.x, d.size.z) * 0.5
		_log("door %s at %s (axis %s)" % [d.name, d.global_position, ax])
		# A: at the cap
		_park_survivor(w, d.global_position)
		h.global_position = d.global_position - ax * (half + 4.5)
		h.momentum_time = st.momentum_ramp_time
		h.real_speed = st.momentum_max_speed
		var r := await _drive_hunter(h, ax, 1.2)
		var through := (h.global_position - d.global_position).dot(ax) > half
		_check("A bust at full speed", d.busted and not d.sealed and through and h.stun_left <= 0.0,
			"busted=%s passed=%s stun=%.2f charge speed %.2f m/s, real speed after the bust %.2f m/s" % [d.busted, through, h.stun_left, r["max_charge"], h.real_speed])
		# D: open for both sides
		var cells_ok := true
		for c in d.cells:
			if not (w.nav.is_walkable("hunter", c) and w.nav.is_walkable("survivor", c)):
				cells_ok = false
		var sh := d.get_node_or_null("CollisionShape3D") as CollisionShape3D
		var s: Survivor = w.survivor
		s.global_position = d.global_position - ax * (half + 2.0)
		_park_survivor(w, d.global_position)  # parks the survivor far away ...
		h.global_position = s.global_position  # ... then the monster goes there, out of the way
		s.global_position = d.global_position - ax * (half + 2.0)
		var t := 0.0
		while t < 2.5:
			s.move_input = ax
			s.aim_dir = ax
			await get_tree().physics_frame
			t += get_physics_process_delta_time()
		s.move_input = Vector3.ZERO
		var s_through := (s.global_position - d.global_position).dot(ax) > half
		_check("D busted door stays open for both", cells_ok and sh != null and sh.disabled and s_through and not d.sealed,
			"nav walkable both=%s collider off=%s survivor walked through=%s" % [cells_ok, sh.disabled if sh else null, s_through])
		# E: close refused with the survivor in the doorway
		s.global_position = d.global_position
		h.global_position = d.global_position - ax * (half + 1.0)
		h.momentum_time = 0.0
		h.want_interact = true
		h.interact_choice = d
		t = 0.0
		while t < w.props.reboard_time + 0.6:
			await get_tree().physics_frame
			t += get_physics_process_delta_time()
		_check("E no closing onto someone", not d.sealed, "survivor in doorway -> reason '%s', sealed=%s" % [d.interact_block_reason(h), d.sealed])
		# F: close with a clear doorway
		_park_survivor(w, d.global_position)
		var label: String = d.interact_label(h)
		t = 0.0
		while t < 5.0 and not d.sealed:
			h.want_interact = true
			h.interact_choice = d
			await get_tree().physics_frame
			t += get_physics_process_delta_time()
		h.want_interact = false
		_check("F monster closes it", d.sealed and not d.busted and d.can_bust() and not sh.disabled,
			"prompt '%s', sealed after %.1f s, bustable again=%s, collider on=%s" % [label, t, d.can_bust(), not sh.disabled])
		# B: just below the bust speed: charge speed 9.45 m/s (mult 1.05) from 2.5 m out, so it reaches
		# the door at ~9.5 m/s (< 10.125) - the momentum keeps building on the way
		h.global_position = d.global_position - ax * (half + 2.5)
		var below := st.base_speed * 1.05
		h.momentum_time = st.momentum_ramp_time * (below - st.momentum_start_speed) / (st.momentum_max_speed - st.momentum_start_speed)
		h.real_speed = below
		r = await _drive_hunter(h, ax, 2.0)
		_check("B no bust below the threshold", d.sealed and not d.busted,
			"sealed=%s, real speed when it reached the door %.2f m/s (< %.3f); then kept pushing (requested speed climbed to %.2f, real ~0: no bust), stopped %.2f m before the door centre" % [d.sealed, r["contact"], h.bust_speed(), r["max_charge"], -(h.global_position - d.global_position).dot(ax)])
		# C: dash into it
		_reset_door(d)
		h.global_position = d.global_position - ax * (half + 5.0)
		h.facing = ax
		h.look_heading = ax
		h.dash_ready_at = 0.0
		var started: bool = h.request_dash()
		t = 0.0
		var busted_at := -1.0
		var past := -99.0
		var hits_at_door := -1
		var still_dashing := false
		while t < st.dash_windup + 1.5:
			await get_tree().physics_frame
			t += get_physics_process_delta_time()
			if busted_at < 0.0 and d.busted:
				busted_at = t
			past = (h.global_position - d.global_position).dot(ax)
			if hits_at_door < 0 and past > half + 2.0:
				hits_at_door = h.dash_wall_hits  # through the doorway: any stun after this is a later wall
				still_dashing = h.is_dashing()
		_check("C dash busts and continues", started and d.busted and hits_at_door == 0 and still_dashing,
			"busted at t=%.2f s; 2 m past the door: still dashing=%s, wall hits so far %d (ended %.1f m past it, total wall hits %d - a later wall is a normal stun)" % [busted_at, still_dashing, hits_at_door, past, h.dash_wall_hits])
	# ---------------------------------------------------------------- vent grab
	w = await _fresh()
	await _vent_case(w, true)
	w = await _fresh()
	await _vent_case(w, false)
	_log("RESULT %d passed, %d failed" % [_pass, _fail])
	var f := FileAccess.open(out, FileAccess.WRITE)
	if f:
		f.store_string("\n".join(_lines) + "\n")
	get_tree().quit()


## half_in: survivor 0.6 m inside an opening, monster 0.9 m outside it -> grab expected.
## not half_in: survivor at a spot with no opening within the reach depth -> no grab expected.
func _vent_case(w: Node, half_in: bool) -> void:
	var h: Hunter = w.hunter
	var s: Survivor = w.survivor
	var st: HunterStats = h.stats
	var found := {}
	for c in w.covers:
		var r: Rect2 = c.get_world_rect()
		# candidate survivor points on a 0.3 m grid inside the cover
		var x := r.position.x + 0.3
		while x < r.end.x - 0.3 and found.is_empty():
			var z := r.position.y + 0.3
			while z < r.end.y - 0.3 and found.is_empty():
				var p := Vector3(x, 0, z)
				var near := _nearest_opening(w, h, p, 4.0)
				if not near.is_empty():
					var depth: float = near["depth"]
					if (half_in and absf(depth - 0.6) < 0.16) or (not half_in and depth > st.vent_reach_depth + 0.3 and depth < 2.6):
						found = {"surv": p, "mouth": near["mouth"], "depth": depth, "cover": c.name}
				z += 0.3
			x += 0.3
		if not found.is_empty():
			break
	var name := "G grab survivor half in" if half_in else "H no grab when fully in"
	if found.is_empty():
		_check(name, false, "no suitable crawl space found")
		return
	var out_dir: Vector3 = _flat(found["mouth"] - found["surv"]).normalized()
	s.crouching = true
	s.want_crouch = true
	s.global_position = found["surv"]
	h.global_position = found["mouth"] + out_dir * 0.9
	h.facing = -out_dir
	_log("%s: cover %s survivor %.2f m in, monster %.2f m from the mouth, %.2f m from the survivor" % [name, found["cover"], found["depth"], 0.9, h.global_position.distance_to(s.global_position)])
	var t := 0.0
	while t < 1.5 and not w.run_over:
		s.want_crouch = true
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
	if half_in:
		_check(name, w.run_over and w.result == "hunter" and h.vent_grabs == 1, "run over=%s result=%s grabs=%d after %.2f s" % [w.run_over, w.result, h.vent_grabs, t])
	else:
		_check(name, not w.run_over and h.vent_grabs == 0, "run over=%s grabs=%d over %.2f s (reach depth %.2f m)" % [w.run_over, h.vent_grabs, t, st.vent_reach_depth])


## Nearest point outside every cover from p (same rules as Hunter.vent_reach_info), up to max_r.
func _nearest_opening(w: Node, h: Hunter, p: Vector3, max_r: float) -> Dictionary:
	var best := {}
	var bd := INF
	var space := h.get_world_3d().direct_space_state
	for i in 24:
		var a := TAU * float(i) / 24.0
		var dv := Vector3(cos(a), 0.0, sin(a))
		var r := 0.1
		while r <= max_r:
			var q := p + dv * r
			if not h._in_any_cover(q):
				if w.nav.is_blocking(w.nav.tile(NavGrid.cell_of(q))):
					break
				var rq := PhysicsRayQueryParameters3D.create(p + Vector3(0, 0.3, 0), q + Vector3(0, 0.3, 0), Actor.LAYER_WALL)
				if not space.intersect_ray(rq).is_empty():
					break
				# the monster must be able to stand 0.9 m further out
				var stand := q + dv * 0.9
				if w.nav.is_walkable("hunter", NavGrid.cell_of(stand)) and not h._in_any_cover(stand) and r < bd:
					bd = r
					best = {"mouth": q, "depth": r}
				break
			r += 0.1
	return best
