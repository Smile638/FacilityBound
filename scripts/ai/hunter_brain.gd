class_name HunterBrain
extends Node
## "Brain" child of Hunter.tscn. Deliberate utility AI: it drives the hunter through exactly the
## player's input interface (look heading, move, dash, interact) and NOTHING happens between
## decisions except committing to the last one.
##
## Every stats.decision_interval seconds (a fixed tick) it
##   1. scores the tactics from its own senses + memory (night vision within range, smell,
##      4-direction hearing, learned weights):
##        chase / flank / intercept / track_scent / investigate / guard / patrol_heat / reboard
##   2. turns the winning tactic into ONE explicit action: a target heading (the body turns to it
##      at stats.ai_turn_rate_deg, no easing or drift), a move intent (throttle), and optionally
##      "dash" (2 s wind-up, locked line) or "interact" (re-board / pry) - with a short reason.
## Sights and sounds are only *recorded* every frame; reactions happen at the next decision
## (no instant pounce, no automatic corner braking, no teleport unstick - each is a decision).
## Each decision is logged (decision_log, debug overlay, optional user://facilitybound_decisions.log).
## Scores = stats.score_* x learned tactic weight x situation. Time per tactic is reported
## to LearningMemory at the end of the run (reward +catch / -escape).
##
## It hunts, it does not sweep the map: room searches are brief and recently cleared rooms
## are skipped; after losing sight it chases the predicted heading, searches nearby, then
## cuts the survivor off at a likely objective (keycard, power, exit) using noise and scent.

const DECISION_LOG_FILE := "user://facilitybound_decisions.log"

var h: Hunter
var stats: HunterStats
var rng := RandomNumberGenerator.new()
var usage: Dictionary = {}

var goal := "patrol_heat"
var goal_score := 0.0
var goal_target := Vector3.INF
var goal_door: Door = null
var _goal_extra: Dictionary = {}
var _decide_acc := 0.0
var _repath_acc := 0.0
var _hold_until := -1.0

# the committed action (applied every frame until the next decision)
var action := {"kind": "wait", "heading": Vector3.ZERO, "throttle": 0.0, "interact": null, "reason": "start"}
var decision_log: Array[Dictionary] = []
var decisions := 0
var _log_file: FileAccess = null
var _last_logged := ""
var _scan_dir := 1.0
## A reached spot gets ONE short peek (left then right, fixed headings), then the brain moves
## on; reached / unreachable scent, guard, patrol and investigate spots are blacklisted so it
## does not walk straight back to them. Rooms it has already searched are skipped for a while.
const SPOT_BLACKLIST_TIME := 20.0
var _peek_until := -1.0
var _peek_base := Vector3.FORWARD
var _last_peek_at := -1000.0
var _done_spots: Array = []  # [pos, until]
var _area_key := ""
var _area_entered_at := -1000.0
var _cleared_areas := {}  # area key -> time left
var _local_search_until := -1.0
var _search_origin := Vector3.INF
var _done_doors := {}  # Door -> time
var _wait_door: Door = null
var _wait_door_since := -1.0
var _style := "chaser"  # chaser / flanker / stalker / ambusher — picked per match
var _delib_until := -1.0
var _delib_dirs: Array = []
var _delib_pick: Array = []
var _duct_dest = null



func _spot_done(p: Vector3, secs := SPOT_BLACKLIST_TIME) -> void:
	if p != Vector3.INF:
		_done_spots.append([p, h.now() + secs])


func _is_done_spot(p: Vector3) -> bool:
	var t := h.now()
	for i in range(_done_spots.size() - 1, -1, -1):
		if float(_done_spots[i][1]) < t:
			_done_spots.remove_at(i)
		elif (_done_spots[i][0] as Vector3).distance_to(p) < NavGrid.TILE * 2.0:
			return true
	return false


func _peek_secs() -> float:
	return stats.peek_time if stats else 0.7


func _area_of(p: Vector3) -> String:
	if h.world and h.world.has_method("zone_name"):
		var z := str(h.world.zone_name(p))
		if z != "" and z != "tarmac":
			return "z:" + z
	if h.nav:
		return "r:%d" % h.nav.room_of(p)
	return ""


func _update_area() -> void:
	var key := _area_of(h.global_position)
	if key == _area_key:
		return
	if _area_key != "" and not _clue_in_area(_area_key):
		_cleared_areas[_area_key] = h.now()
	_area_key = key
	_area_entered_at = h.now()


func _clue_in_area(key: String) -> bool:
	if key == "":
		return false
	if last_seen_pos != Vector3.INF and _area_of(last_seen_pos) == key and h.now() - last_seen_time < stats.chase_persist_time + stats.local_search_time:
		return true
	if sound_target != Vector3.INF and _area_of(sound_target) == key and h.now() - sound_time < stats.sound_memory:
		return true
	var sm := h.smell()
	if not sm.is_empty() and _area_of(sm["pos"]) == key and float(sm["age"]) < 4.0:
		return true
	return false


func _is_cleared_area(p: Vector3) -> bool:
	var key := _area_of(p)
	if key == "" or _clue_in_area(key):
		return false
	if not _cleared_areas.has(key):
		return false
	return h.now() - float(_cleared_areas[key]) < stats.room_revisit_time


func _should_leave_area() -> bool:
	if _area_key == "" or seeing or _clue_in_area(_area_key):
		return false
	return h.now() - _area_entered_at >= stats.room_search_time


func _mark_area_cleared() -> void:
	if _area_key != "":
		_cleared_areas[_area_key] = h.now()


func _is_done_door(d: Door) -> bool:
	if d == null or not _done_doors.has(d):
		return false
	if h.now() - float(_done_doors[d]) >= stats.door_revisit_time:
		_done_doors.erase(d)
		return false
	return true


func _mark_door_done(d: Door) -> void:
	if d:
		_done_doors[d] = h.now()

# knowledge (only from senses)
var seeing := false
var last_seen_pos := Vector3.INF
var last_seen_vel := Vector3.ZERO
var last_seen_time := -1000.0
var sound_target := Vector3.INF
var sound_time := -1000.0
var sound_kind := ""
var heard_hacks: Array[Vector3] = []
var visited: Dictionary = {}  # heat idx -> time
var debug_text := ""
var _was_seeing := false
var _had_scent := false
var _dash_from := Vector3.ZERO
var _dash_target_dist := 0.0
## Scored dashes this run: [{situation, success, why, t}] (merged into LearningMemory.dash_stats).
var dash_outcomes: Array = []
var _dash_pending := {}  # the dash in flight: {situation, start_gap, t}
var _last_dash_end := -100.0


func setup(p_hunter: Hunter) -> void:
	h = p_hunter
	stats = h.stats
	rng.randomize()
	for t in LearningMemory.HUNTER_TACTICS:
		usage[t] = 0.0
	# Subtle per-match hunting style so routes and tactics aren't identical every run.
	var roll := rng.randf()
	if roll < 0.25:
		_style = "flanker"
	elif roll < 0.5:
		_style = "stalker"
	elif roll < 0.75:
		_style = "ambusher"
	else:
		_style = "chaser"
	h.dash_started.connect(_on_dash_started)
	if stats.log_decisions_to_file or OS.get_cmdline_user_args().has("--ai-decision-log"):
		_log_file = FileAccess.open(DECISION_LOG_FILE, FileAccess.READ_WRITE if FileAccess.file_exists(DECISION_LOG_FILE) else FileAccess.WRITE)
		if _log_file:
			_log_file.seek_end()
			_log_file.store_line("=== run start %s (worker %d) ===" % [Time.get_datetime_string_from_system(), Game.worker_id])


func w(t: String) -> float:
	var m := LearningMemory.tactic("hunter", t)
	var b: float = stats.style_bias_strength if stats else 0.35
	match _style:
		"flanker":
			if t == "flank":
				m *= 1.0 + b
			elif t == "chase":
				m *= 1.0 - b * 0.4
		"stalker":
			if t in ["track_scent", "investigate"]:
				m *= 1.0 + b
			elif t == "chase":
				m *= 1.0 - b * 0.25
		"ambusher":
			if t in ["intercept", "guard"]:
				m *= 1.0 + b
		"chaser":
			if t == "chase":
				m *= 1.0 + b
	if h.world.get("blood_moon") and t in ["chase", "intercept", "flank"]:
		m *= 1.35
	return m


func _event(kind: String, text: String, pos: Vector3 = Vector3.INF) -> void:
	if h.world.has_method("log_event"):
		h.world.log_event("hunter", kind, text, h.global_position if pos == Vector3.INF else pos)


func drive(delta: float) -> void:
	if usage.has(goal):
		usage[goal] += delta
	_perceive()
	# Deliberation is instantly interruptible if the play becomes obvious.
	if _delib_until > h.now() and (seeing or _urgent_clue()):
		_delib_until = -1.0
		if not _delib_pick.is_empty():
			_set_goal(_delib_pick)
			_delib_pick = []
	if _delib_until > h.now():
		_apply_deliberation()
		return
	_decide_acc += delta
	_repath_acc += delta
	if _decide_acc >= stats.decision_interval:
		_decide_acc -= stats.decision_interval
		_decide()
	_apply_action()
	_maybe_use_combat()


## Commit to the current action: same inputs a player would hold down.
func _apply_action() -> void:
	# route following re-aims at the next waypoint every physics tick (not only every
	# decision_interval): at 13.5 m/s the body covers ~3.4 m between decisions, and a stale heading
	# made it overshoot / circle tight corners
	if action["kind"] == "move" and h.has_path():
		var fresh := h.path_direction(maxf(stats.waypoint_reach, h.current_speed * stats.decision_interval * 1.2))
		if fresh != Vector3.ZERO:
			action["heading"] = fresh
	h.look_heading = action["heading"]
	var thr: float = action["throttle"]
	# move along the body's own facing (it turns toward the decided heading at a bounded rate)
	var aligned := Hunter.flat3(h.facing).normalized().dot(Hunter.flat3(action["heading"]).normalized()) if (action["heading"] as Vector3).length() > 0.01 else 1.0
	h.move_input = Hunter.flat3(h.facing).normalized() * thr * (1.0 if aligned > 0.5 else 0.25)
	h.throttle = 1.0 if thr >= 0.95 else thr
	h.want_interact = action["kind"] == "interact"
	h.interact_choice = action["interact"]
	h.want_sprint = _want_sprint(thr)


## Item 33: sprint only to close on a survivor it saw a moment ago (chasing, charging in for a
## catch / vent grab, or closing to dash range); otherwise it saves the stamina. Once a burst has
## started it keeps it up until the target is lost, the stamina runs out or it stops running.
func _want_sprint(thr: float) -> bool:
	var hs: HunterStats = h.stats
	if thr < 0.95 or not (action["kind"] in ["move", "charge"]) or h.stamina_locked:
		return false
	var fresh := seeing or h.now() - last_seen_time < 1.5
	if not fresh:
		return false
	if not (action["kind"] == "charge" or goal in ["chase", "flank", "intercept"]):
		return false
	if h.global_position.distance_to(last_seen_pos) > hs.ai_sprint_range:
		return false
	return h.sprinting or h.stamina >= hs.ai_sprint_min_stamina


# --------------------------------------------------------------------------- senses (record only)
func _perceive() -> void:
	var s: Survivor = h.world.nearest_survivor(h.global_position)  # item 42: nearest survivor in play
	var t := h.now()
	if h.can_see_actor(s) or _point_blank(s):
		seeing = true
		last_seen_pos = s.global_position
		last_seen_vel = s.velocity
		last_seen_time = t
		if not _was_seeing:
			_event("sighted", "spotted the survivor %.0f m away" % h.global_position.distance_to(s.global_position), s.global_position)
	else:
		seeing = false
		if _was_seeing:
			_event("lost_sight", "lost sight of the survivor", last_seen_pos)
	_was_seeing = seeing
	var ev := h.latest_heard(stats.sound_memory, true)
	if not ev.is_empty() and float(ev["t"]) > sound_time:
		var fresh_kind: bool = t - sound_time > 3.0 or ev["kind"] != sound_kind
		sound_time = float(ev["t"])
		sound_kind = ev["kind"]
		sound_target = h.guess_sound_position(ev, rng)
		if fresh_kind:
			_event("heard", "heard a %s %s" % [sound_kind, "close by" if ev["close"] else "in the distance"], sound_target)
		if sound_kind == "hack":
			heard_hacks.append(sound_target)
			if heard_hacks.size() > 6:
				heard_hacks.pop_front()
	visited[LearningMemory.heat_index(h.global_position)] = t
	_update_area()


# --------------------------------------------------------------------------- decision tick
func _decide() -> void:
	decisions += 1
	# one-shot peek after reaching a spot (unless the survivor shows up): finish it, then choose
	if h.now() < _peek_until and not seeing and goal == "":
		var side := 1.0 if h.now() < _peek_until - _peek_secs() * 0.5 else -1.0
		_set_action("look", _peek_base.rotated(Vector3.UP, deg_to_rad(70.0) * side), 0.0, null, "peeking around")
		return
	var sm := h.smell()
	if not sm.is_empty() and not _had_scent:
		_event("smelled", "picked up the survivor's scent", sm["pos"])
	elif sm.is_empty() and _had_scent and not seeing:
		_event("lost_trail", "lost the scent trail")
	_had_scent = not sm.is_empty()
	if h.duct_state != Hunter.DuctState.IDLE:
		_steer_duct()
		_finish_decision()
		return
	if h.attack_phase != Hunter.AttackPhase.IDLE:
		var aim := last_seen_pos - h.global_position if last_seen_pos != Vector3.INF else h.facing
		# keep the chase intent: light / heavy swings carry the body along it (Hunter.SWING_CARRY)
		_set_action("attack", aim, 1.0 if seeing else 0.0, null, "committed to the attack")
		_finish_decision()
		return
	if h.dash_state != Hunter.DashState.IDLE:
		_set_action("dash_commit", action["heading"], 0.0, null, "committed to the dash (cannot cancel)")
		if h.dash_state == Hunter.DashState.WINDUP and seeing:
			# still allowed to aim during the wind-up, like the player
			var aim := (last_seen_pos + last_seen_vel * stats.dash_windup * 0.5 - h.global_position)
			_set_action("dash_aim", aim, 0.0, null, "winding up, aiming at the survivor's path")
		_finish_decision()
		return
	_think()
	if _delib_until > h.now():
		_finish_decision()
		return
	_choose_action()
	_finish_decision()


func _set_action(kind: String, heading: Vector3, throttle: float, target: Node, reason: String) -> void:
	action = {"kind": kind, "heading": Hunter.flat3(heading), "throttle": throttle, "interact": target, "reason": reason}


func _finish_decision() -> void:
	var hd: Vector3 = action["heading"]
	var entry := {"t": h.now(), "goal": goal, "kind": action["kind"], "reason": action["reason"],
		"pos": h.global_position, "heading": rad_to_deg(atan2(hd.x, -hd.z)) if hd.length() > 0.01 else NAN,
		"throttle": action["throttle"]}
	decision_log.append(entry)
	while decision_log.size() > stats.decision_log_size:
		decision_log.pop_front()
	debug_text = "%s %.0f | %s: %s" % [goal, goal_score, action["kind"], action["reason"]]
	if _log_file:
		var line := "%.2f %s %s -> %s hdg=%s thr=%.2f" % [entry["t"], goal, action["kind"], action["reason"],
			"-" if is_nan(entry["heading"]) else "%.0f" % entry["heading"], entry["throttle"]]
		if line.substr(6) != _last_logged:
			_log_file.store_line(line)
			_last_logged = line.substr(6)


func _exit_tree() -> void:
	if _log_file:
		_log_file.close()


func _think() -> void:
	var t := h.now()
	if _should_leave_area():
		_mark_area_cleared()
		if goal_target != Vector3.INF and _area_of(goal_target) == _area_key:
			_spot_done(goal_target, stats.room_revisit_time)
			goal_target = Vector3.INF
			goal_score = 0.0
			goal = ""
			_hold_until = -1.0
	var cands: Array = []  # [score, tactic, target, extra]
	var nav := h.nav
	if seeing:
		_local_search_until = -1.0
		var cells := nav.find_cell_path("hunter", h.global_position, last_seen_pos)
		var plen := float(cells.size()) * NavGrid.TILE
		var eu := maxf(h.global_position.distance_to(last_seen_pos), 1.0)
		var detour := plen / eu
		var lead := last_seen_pos + last_seen_vel * maxf(stats.lead_time, 0.6)
		var flank_fit := 1.0 if detour >= stats.flank_detour_ratio else 0.35
		cands.append([stats.score_chase * w("chase") * (1.0 if detour < stats.flank_detour_ratio else 0.6), "chase", lead, {}])
		cands.append([stats.score_flank * w("flank") * flank_fit, "flank", _cutoff_point(), _corridor_penalty(cells)])
		cands.append([stats.score_intercept * w("intercept") * 0.85, "intercept", _intercept_point(), {}])
	else:
		var age := t - last_seen_time
		if last_seen_pos != Vector3.INF and age < stats.chase_persist_time:
			var k := 1.0 - age / stats.chase_persist_time
			var predicted := last_seen_pos + last_seen_vel * minf(age + 1.0, 4.0)
			cands.append([stats.score_chase * 0.85 * w("chase") * k, "chase", predicted, {}])
			cands.append([stats.score_intercept * w("intercept") * (0.7 + 0.3 * k), "intercept", _intercept_point(), {}])
			var cells2 := nav.find_cell_path("hunter", h.global_position, predicted)
			cands.append([stats.score_flank * 0.7 * w("flank") * k, "flank", _cutoff_point(), _corridor_penalty(cells2)])
		elif last_seen_pos != Vector3.INF and t < _local_search_until:
			var near := _local_search_point()
			cands.append([stats.score_investigate * w("investigate") * 0.9, "investigate", near, {}])
	var sm := h.smell()
	if not sm.is_empty() and not _is_done_spot(sm["pos"]) and (float(sm["age"]) < 4.0 or not _is_cleared_area(sm["pos"])):
		var fresh := 1.0 - float(sm["age"]) / stats.smell_max_age
		cands.append([stats.score_track_scent * w("track_scent") * fresh, "track_scent", sm["pos"], {}])
	var sage := t - sound_time
	if sage < stats.sound_memory and sound_target != Vector3.INF:
		var kind_mult := 1.0
		match sound_kind:
			"smash", "breaker", "hack", "exit": kind_mult = 1.3
			"door", "pry": kind_mult = 1.1
		cands.append([stats.score_investigate * w("investigate") * kind_mult * (1.0 - sage / stats.sound_memory), "investigate", sound_target, {}])
	# Blood Moon only: beat-stamped frozen heartbeat positions (never used in regular play)
	if h.world.get("blood_moon") and not seeing:
		for hp in h.world.heartbeat_clues():
			cands.append([stats.score_investigate * w("investigate") * 1.15, "investigate", hp, {}])
	# no contact: cut the survivor off at a likely objective instead of sweeping rooms
	if not seeing:
		var hunt := _hunt_point()
		if hunt != Vector3.INF:
			var stale := clampf(age_since_seen() / maxf(stats.chase_persist_time, 0.01), 0.0, 1.0)
			cands.append([stats.score_intercept * w("intercept") * (0.5 + 0.3 * stale), "intercept", hunt, {}])
	var progress := 1.0 + (0.5 if h.world.power_on else 0.0) + 0.25 * heard_hacks.size()
	if not _should_leave_area():
		cands.append([stats.score_guard * w("guard") * progress, "guard", _guard_point(), {}])
	cands.append([stats.score_patrol * w("patrol_heat") * (0.55 if not seeing else 1.0), "patrol_heat", _patrol_point(), {}])
	if t - last_seen_time > stats.reboard_min_quiet_time:
		var door := _smashed_door_near()
		if door:
			var why := _door_worth_closing(door)
			cands.append([stats.score_reboard * w("reboard") * (stats.reboard_useful_mult if why != "" else 1.0), "reboard", door.global_position, {"door": door}])

	if cands.is_empty():
		return
	var best: Array = cands[0]
	var current_live := 0.0
	var current_entry: Array = []
	var second := -INF
	for c in cands:
		if c[0] > best[0]:
			second = best[0]
			best = c
		elif c[0] > second:
			second = c[0]
		if c[1] == goal:
			current_live = c[0]
			current_entry = c
	# Weighted-random among close top options (temperature), unless one is an obvious winner.
	var picked := _sample_tactic(cands, best)
	var gap: float = 1.0 if float(best[0]) <= 0.01 else (float(best[0]) - maxf(second, 0.0)) / float(best[0])
	var obvious: bool = gap >= stats.deliberation_gap or seeing or _urgent_clue()
	if not obvious and picked[1] != goal:
		var amb := clampf(1.0 - gap / maxf(0.01, stats.deliberation_gap), 0.0, 1.0)
		var hold := lerpf(stats.deliberation_min, stats.deliberation_max, amb) * rng.randf_range(0.85, 1.15)
		_delib_until = h.now() + hold
		_delib_pick = picked
		_delib_dirs.clear()
		for c in cands:
			if float(c[0]) >= best[0] * 0.7 and c[2] is Vector3:
				_delib_dirs.append(Hunter.flat3(c[2] - h.global_position))
		_apply_deliberation()
		return
	if picked[1] != goal and (current_entry.is_empty() or picked[0] > current_live * stats.goal_hysteresis):
		_set_goal(picked)
	elif not current_entry.is_empty():
		goal_score = current_live
		var target_here := goal_target != Vector3.INF and _area_of(goal_target) == _area_key
		var keep_target := goal in ["guard", "patrol_heat"] and goal_target != Vector3.INF and not (_should_leave_area() and target_here)
		if not keep_target and (current_entry[2] as Vector3).distance_to(goal_target) > NavGrid.TILE:
			goal_target = current_entry[2]
			_goal_extra = {} if (current_entry[3] as Dictionary).has("door") else current_entry[3]
			_repath()
		elif _repath_acc >= stats.repath_interval and goal in ["chase", "flank", "track_scent", "intercept"]:
			_repath()


func _set_goal(c: Array) -> void:
	goal_score = c[0]
	goal = c[1]
	goal_target = c[2]
	var extra: Dictionary = c[3]
	goal_door = extra.get("door") as Door
	_goal_extra = {} if goal_door else extra
	_hold_until = -1.0
	_repath()


func _repath() -> void:
	_repath_acc = 0.0
	if goal_target == Vector3.INF:
		h.clear_path()
		return
	var ex := _goal_extra
	# running at charging speed: plan straight through sealed wooden doors (it will bust them)
	if h.real_speed >= h.bust_speed() * stats.ai_bust_plan_speed_frac:
		ex = _goal_extra.duplicate()
		ex["bust"] = stats.ai_bust_path_cost
	if rng.randf() < stats.route_vary_chance and h.nav != null:
		var jitter: float = stats.route_jitter
		# extra cell costs so the pathfinder prefers a slightly different corridor
		for _i in 8:
			var cell := NavGrid.cell_of(h.global_position + Vector3(rng.randf_range(-18, 18), 0, rng.randf_range(-18, 18)))
			ex = ex.duplicate()
			ex[cell] = float(ex.get(cell, 0.0)) + jitter * rng.randf_range(0.4, 1.0)
	h.set_path_to(goal_target, ex)


func _goal_reached() -> void:
	if goal in ["track_scent", "patrol_heat", "investigate"] or (goal == "guard" and _hold_until >= 0.0 and h.now() >= _hold_until):
		_spot_done(goal_target)
	match goal:
		"investigate":
			sound_time = -1000.0
			if _search_origin != Vector3.INF and h.now() >= _local_search_until:
				_mark_area_cleared()
		"chase", "flank", "intercept":
			if not seeing:
				# arrived at the predicted point: briefly search nearby, then go cut them off
				if _local_search_until < h.now():
					_local_search_until = h.now() + stats.local_search_time
					_search_origin = last_seen_pos if last_seen_pos != Vector3.INF else h.global_position
		"guard":
			if _hold_until < 0.0:
				_hold_until = h.now() + minf(stats.guard_hold_time, stats.room_search_time)
				return
			if h.now() < _hold_until:
				return
			_mark_area_cleared()
		"reboard":
			_mark_door_done(goal_door)
		"patrol_heat":
			_mark_area_cleared()
	goal_target = Vector3.INF
	goal_score = 0.0
	goal = ""


# --------------------------------------------------------------------------- tactic helpers
## Hunter's model of where the survivor is heading, from public information only.
func age_since_seen() -> float:
	return h.now() - last_seen_time


func _survivor_has_keycard() -> bool:
	for s2 in h.world.all_survivors:
		if s2.has_keycard:
			return true
	return false


## Map objectives the hunter can reasonably aim to cut off (announced keycard / power, exits).
func _likely_objective_points() -> Array:
	var out: Array = []  # [weight, pos]
	var has_key := _survivor_has_keycard()
	if not has_key:
		for o in h.world.objectives:
			if o.kind == Objective.Kind.KEYCARD and not o.done:
				out.append([1.15 + LearningMemory.heat01("objective_heat", o.global_position), o.global_position])
	if not h.world.power_on:
		for o in h.world.breaker_spots():
			out.append([1.0 + LearningMemory.heat01("objective_heat", o.global_position), o.global_position])
	else:
		if h.world.hacks_done < h.world.rules.hacks_required:
			for p in heard_hacks:
				out.append([1.25, p])
		for e in h.world.exits():
			var tw := LearningMemory.exit_threat(e.exit_name) * 2.0
			if has_key:
				tw *= 1.4
			out.append([tw, e.global_position])
	return out


func _survivor_goal_guess(from: Vector3, vel: Vector3) -> Vector3:
	var options: Array = _likely_objective_points()
	if options.is_empty():
		return from
	var origin := from if from != Vector3.INF else h.global_position
	var best: Vector3 = options[0][1]
	var best_s := -INF
	for o in options:
		var p: Vector3 = o[1]
		if _is_done_spot(p) or (_is_cleared_area(p) and not _clue_in_area(_area_of(p))):
			continue
		var d := origin.distance_to(p)
		var align := 0.0
		if vel.length() > 0.3:
			align = vel.normalized().dot((p - origin).normalized())
		var sc := float(o[0]) * (1.0 + align) / (1.0 + d / stats.goal_guess_distance_scale)
		if sc > best_s:
			best_s = sc
			best = p
	return best


## Where to go when there is no fresh contact: a likely keycard, power room or exit, skipping
## rooms already searched.
func _hunt_point() -> Vector3:
	var from := last_seen_pos if last_seen_pos != Vector3.INF and age_since_seen() < stats.chase_persist_time + 8.0 else h.global_position
	var vel := last_seen_vel if age_since_seen() < stats.chase_persist_time else Vector3.ZERO
	var g := _survivor_goal_guess(from, vel)
	if g == Vector3.INF or g == from:
		return Vector3.INF
	if last_seen_pos != Vector3.INF and age_since_seen() < stats.chase_persist_time + stats.local_search_time:
		# stand on the survivor's path to that objective, not on the objective itself
		var cells := h.nav.find_cell_path("survivor", last_seen_pos, g)
		if not cells.is_empty():
			var idx := mini(cells.size() - 1, stats.intercept_lead_tiles)
			g = NavGrid.center(h.nav.nearest_walkable("hunter", cells[idx]))
	if _is_cleared_area(g) and _should_leave_area() and _area_of(g) == _area_key:
		return Vector3.INF
	return NavGrid.center(h.nav.nearest_walkable("hunter", NavGrid.cell_of(g)))


func _local_search_point() -> Vector3:
	var origin := _search_origin if _search_origin != Vector3.INF else (last_seen_pos if last_seen_pos != Vector3.INF else h.global_position)
	var best := origin
	var best_s := -INF
	for i in range(8):
		var ang := rng.randf() * TAU
		var rad := rng.randf() * stats.search_radius
		var p := origin + Vector3(cos(ang), 0.0, sin(ang)) * rad
		p = NavGrid.center(h.nav.nearest_walkable("hunter", NavGrid.cell_of(p)))
		if _is_done_spot(p):
			continue
		var sc := 1.0 - p.distance_to(origin) / maxf(stats.search_radius, 1.0)
		sc += LearningMemory.heat01("survivor_heat", p) * 0.5
		if _is_cleared_area(p):
			sc -= 0.8
		if sc > best_s:
			best_s = sc
			best = p
	return best


func _cutoff_point() -> Vector3:
	var g := _survivor_goal_guess(last_seen_pos, last_seen_vel)
	var dir := (g - last_seen_pos)
	if dir.length() < 0.1:
		return last_seen_pos
	var p := last_seen_pos + dir.normalized() * minf(dir.length(), NavGrid.TILE * 3.0)
	return NavGrid.center(h.nav.nearest_walkable("hunter", NavGrid.cell_of(p)))


func _intercept_point() -> Vector3:
	var g := _survivor_goal_guess(last_seen_pos, last_seen_vel)
	var cells := h.nav.find_cell_path("survivor", last_seen_pos, g)
	if cells.is_empty():
		return g
	var idx := mini(cells.size() - 1, stats.intercept_lead_tiles)
	return NavGrid.center(h.nav.nearest_walkable("hunter", cells[idx]))


## Penalise the direct corridor so A* picks another route (flanking).
func _corridor_penalty(cells: Array[Vector2i]) -> Dictionary:
	var extra := {}
	var r := stats.flank_radius_tiles
	var n := cells.size()
	for i in range(1, maxi(1, n - 3)):
		var c: Vector2i = cells[i]
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				extra[c + Vector2i(dx, dy)] = stats.flank_penalty
	return extra


func _guard_point() -> Vector3:
	if goal == "guard" and goal_target != Vector3.INF and not (_should_leave_area() and _area_of(goal_target) == _area_key):
		return goal_target
	var options: Array = _likely_objective_points()
	# camp a few metres inside an exit, not in the doorway itself
	for e in h.world.exits():
		for o in options:
			if (o[1] as Vector3).distance_to(e.global_position) < 0.5:
				o[1] = e.global_position + (h.world.map_center() - e.global_position).normalized() * NavGrid.TILE * 3.0
	var fresh_opts: Array = []
	var open_opts: Array = []
	for o in options:
		if _is_done_spot(o[1]):
			continue
		open_opts.append(o)
		if not _is_cleared_area(o[1]) and not (_should_leave_area() and _area_of(o[1]) == _area_key):
			fresh_opts.append(o)
	return _weighted_pick(fresh_opts if not fresh_opts.is_empty() else (open_opts if not open_opts.is_empty() else options))


func _weighted_pick(options: Array) -> Vector3:
	if options.is_empty():
		return h.nav.random_walkable("hunter", rng)
	var total := 0.0
	for o in options:
		total += float(o[0])
	var r := rng.randf() * total
	for o in options:
		r -= float(o[0])
		if r <= 0.0:
			return NavGrid.center(h.nav.nearest_walkable("hunter", NavGrid.cell_of(o[1])))
	return options[0][1]


func _patrol_point() -> Vector3:
	if goal == "patrol_heat" and goal_target != Vector3.INF and not (_should_leave_area() and _area_of(goal_target) == _area_key):
		return goal_target
	var t := h.now()
	var best := Vector3.INF
	var best_s := -INF
	# prefer a likely objective over a random tile in some far room
	var hunt := _hunt_point()
	if hunt != Vector3.INF and not _is_done_spot(hunt):
		best = hunt
		best_s = 1.4 + LearningMemory.heat01("objective_heat", hunt)
	for i in range(stats.patrol_samples):
		var p := h.nav.random_walkable("hunter", rng)
		if _should_leave_area() and _area_of(p) == _area_key:
			continue
		if _is_cleared_area(p) or _is_done_spot(p):
			continue
		var idx := LearningMemory.heat_index(p)
		var sc := LearningMemory.heat01("survivor_heat", p) + LearningMemory.heat01("catch_heat", p) \
				+ 0.5 * LearningMemory.heat01("objective_heat", p) + rng.randf() * stats.patrol_random_weight
		if visited.has(idx) and t - float(visited[idx]) < stats.patrol_recent_visit_time:
			sc -= 1.6
		sc -= h.global_position.distance_to(p) / maxf(stats.patrol_distance_penalty * 0.45, 1.0)
		if sc > best_s:
			best_s = sc
			best = p
	if best == Vector3.INF and hunt != Vector3.INF:
		return hunt
	return best


func _smashed_door_near() -> Door:
	var best: Door = null
	var bd := stats.reboard_search_radius
	for d in h.world.doors():
		if d.kind == Door.Kind.BOARDED and not d.sealed and not _is_done_door(d):
			var dist := h.global_position.distance_to(d.global_position)
			if dist < bd:
				bd = dist
				best = d
	return best


## A busted / smashed doorway worth closing: the survivor has escaped through it, or it lies on the
## survivor's likely route (from where it was last seen) to an exit. "" = no particular reason.
var _close_cache := {}  # door -> [time, reason]
func _door_worth_closing(d: Door) -> String:
	var c: Array = _close_cache.get(d, [])
	if not c.is_empty() and h.now() - float(c[0]) < 3.0:
		return c[1]
	var why := ""
	if d.survivor_passes > 0:
		why = "the survivor used it"
	elif last_seen_pos != Vector3.INF:
		for ex in h.world.exits():
			var cells: Array[Vector2i] = h.nav.find_cell_path("survivor", last_seen_pos, ex.global_position)
			for cc in d.cells:
				if cells.has(cc):
					why = "it is on the survivor's way to exit " + ex.exit_name
					break
			if why != "":
				break
	_close_cache[d] = [h.now(), why]
	return why


# --------------------------------------------------------------------------- action selection
## Dash straight-line travel (metres) from the stats: used to check the line is clear.
## Distance the dash covers in `secs` seconds (dash_start_speed -> dash_peak_speed ramp, then hold).
func dash_travel(secs := -1.0) -> float:
	var d := stats.dash_max_duration if secs < 0.0 else secs
	var r := minf(d, stats.dash_ramp_time)
	var ramp := r * (stats.dash_start_speed + 0.5 * (stats.dash_peak_speed - stats.dash_start_speed) * r / maxf(0.01, stats.dash_ramp_time))
	return ramp + stats.dash_peak_speed * maxf(0.0, d - r)


func _dash_situation(dist: float) -> String:
	if dist < 0.0:
		return "corridor"
	return "near" if dist < 14.0 else ("mid" if dist < 28.0 else "far")


## Learned go / no-go for a dash in `situation`: estimate >= dash_min_success, or explore.
func _dash_worth_it(situation: String) -> Array:
	var est := LearningMemory.dash_success_estimate(situation)
	if est >= stats.dash_min_success:
		return [true, est, "learned success %.0f%%" % (est * 100.0)]
	if rng.randf() < stats.dash_explore_chance:
		return [true, est, "exploring (learned success only %.0f%%)" % (est * 100.0)]
	return [false, est, "learned success %.0f%% is too low" % (est * 100.0)]


func _start_dash(situation: String, gap: float) -> void:
	h.request_dash()
	_dash_from = h.global_position
	_dash_target_dist = gap
	_dash_pending = {"situation": situation, "start_gap": gap, "t": h.now()}


## Score the dash that just ended (called from Hunter._end_dash via on_dash_finished).
func _score_dash(stunned: bool) -> void:
	if _dash_pending.is_empty():
		return
	var o := {"situation": _dash_pending["situation"], "t": snappedf(h.now(), 0.1)}
	var gap := h.global_position.distance_to(h.world.nearest_survivor(h.global_position).global_position)
	if stunned:
		o["success"] = false
		o["why"] = "hit a wall"
	elif float(_dash_pending["start_gap"]) < 0.0:
		o["success"] = h.dash_distance >= 15.0
		o["why"] = "covered %.0f m of corridor" % h.dash_distance
	elif gap <= float(_dash_pending["start_gap"]) * stats.dash_success_gap_frac:
		o["success"] = true
		o["why"] = "closed the gap %.0f -> %.0f m" % [_dash_pending["start_gap"], gap]
	else:
		o["success"] = false
		o["why"] = "missed (gap %.0f -> %.0f m)" % [_dash_pending["start_gap"], gap]
	dash_outcomes.append(o)
	_dash_pending = {}
	_last_dash_end = h.now()


## Run over: a dash still in flight that caught them, or a catch right after a dash, is a success.
func finalize_dashes(result: String) -> void:
	if not _dash_pending.is_empty():
		dash_outcomes.append({"situation": _dash_pending["situation"], "t": snappedf(h.now(), 0.1),
			"success": result == "hunter", "why": "caught them mid-dash" if result == "hunter" else "run ended mid-dash"})
		_dash_pending = {}
		if result == "hunter":
			_event("dash_caught", "my dash caught the survivor")
		return
	if result == "hunter" and not dash_outcomes.is_empty() and h.now() - _last_dash_end <= stats.dash_success_window:
		var last: Dictionary = dash_outcomes[dash_outcomes.size() - 1]
		if not bool(last["success"]):
			last["success"] = true
			last["why"] = str(last["why"]) + ", then caught them within %.0f s" % stats.dash_success_window


func _choose_action() -> void:
	if _delib_until > h.now():
		_apply_deliberation()
		return
	var s: Survivor = h.world.nearest_survivor(h.global_position)
	var pos := h.global_position
	# stuck against something: a deliberate side-step this tick, new route next tick
	if h.stuck:
		h.stuck = false
		var side := h.facing.rotated(Vector3.UP, PI * 0.5 * (1.0 if rng.randf() < 0.5 else -1.0))
		_set_action("sidestep", side, 1.0, null, "blocked - side-stepping, then re-routing")
		_repath_acc = stats.repath_interval
		return
	# survivor (seen just now) only part-way into a vent / crawl hole: go to that mouth and reach in
	if (seeing or h.now() - last_seen_time < 1.5) and pos.distance_to(s.global_position) <= stats.ai_vent_grab_range:
		var vi := h.vent_reach_info(s)
		if not vi.is_empty():
			var m: Vector3 = vi["mouth"]
			_set_action("charge", m - pos, 1.0 if pos.distance_to(m) > 2.0 else 0.5, null, "survivor only %.1f m into the crawl space - reaching in" % vi["depth"])
			return
	# Active attacks when the survivor will still be in reach when the swing lands (swing / stomp /
	# grounded sprint-heavy). Out of reach or outside the arc: keep closing instead of whiffing.
	if seeing and h.can_attack() and _try_swing(s):
		return
	# Duct ambush: climb a nearby grate and drop on a last-known / heartbeat area.
	if _try_duct_action(s, pos):
		return
	# close, visible, clear straight line: go straight at it (and maybe dash)
	if seeing:
		var dist := pos.distance_to(s.global_position)
		var clear := h.nav.segment_clear("hunter", pos, s.global_position)
		var why_no_dash := ""
		if clear and dist < stats.pounce_range:
			var lead := s.global_position + s.velocity * stats.lead_time * 0.5 - pos
			# dash only if, after the 2 s wind-up, the survivor is predicted on a clear straight line in reach
			var pred := s.global_position + s.velocity * stats.dash_windup
			var pdist := pos.distance_to(pred)
			if h.can_dash() and dist >= stats.dash_min_target_distance and pdist <= stats.dash_max_target_distance \
					and pdist <= dash_travel() and h.nav.segment_clear("hunter", pos, pred) \
					and h.nav.segment_clear("hunter", pos, s.global_position):
				var sit := _dash_situation(pdist)
				var go := _dash_worth_it(sit)
				if go[0]:
					_start_dash(sit, dist)
					_event("dash", "started a dash wind-up at the survivor %.0f m away (%s)" % [dist, go[2]], s.global_position)
					_set_action("dash", pred - pos, 0.0, null, "survivor %.0f m, predicted %.0f m on a clear line, %s - dash" % [dist, pdist, go[2]])
					return
				why_no_dash = "no dash: %s %s" % [sit, go[2]]
			_set_action("charge", lead, 1.0, null, "survivor visible %.0f m, clear line - straight at it%s" % [dist, (" (" + why_no_dash + ")") if why_no_dash != "" else ""])
			return
	# re-boarding a smashed door
	if goal == "reboard" and goal_door:
		if goal_door.sealed:
			_goal_reached()
		elif pos.distance_to(goal_door.global_position) <= goal_door.interact_range() - 0.25:
			if goal_door._in_doorway(h, 0.2):
				# standing in the doorway itself: step back out before closing it (never board onto anyone)
				var ax := Vector3(1, 0, 0) if goal_door.size.x < goal_door.size.z else Vector3(0, 0, 1)
				var side := signf((pos - goal_door.global_position).dot(ax))
				_set_action("sidestep", ax * (side if side != 0.0 else 1.0), 1.0, null, "stepping out of the doorway to close it")
				return
			var reason := _door_worth_closing(goal_door)
			_set_action("interact", goal_door.global_position - pos, 0.0, goal_door, ("closing the busted door - " if goal_door.busted else "re-boarding the smashed door - ") + (reason if reason != "" else "cutting off a route"))
			return
	# route planned through a sealed wooden door but no longer at charging speed: re-plan around it
	if h.has_path() and _repath_acc > 0.3:
		var wd := h.nav.blocking_door_between(pos, h.next_waypoint(), 3)
		if wd and wd.can_bust() and h.real_speed < h.bust_speed() * 0.97:
			_repath()
	# closed keycard door on the route: pry it
	if h.has_path():
		var door := h.nav.blocking_door_between(pos, h.next_waypoint())
		if door and door.kind == Door.Kind.KEYCARD and pos.distance_to(door.global_position) <= door.interact_range():
			_set_action("interact", door.global_position - pos, 0.0, door, "prying the locked door on my route")
			return
	# a door on the route is still sliding open: wait briefly, then re-route so it does not loop
	if h.has_path():
		var moving := h.nav.moving_door_between(pos, h.next_waypoint())
		if moving:
			if _is_done_door(moving) or (_wait_door == moving and h.now() - _wait_door_since > 2.5):
				_mark_door_done(moving)
				_wait_door = null
				_repath()
			else:
				if _wait_door != moving:
					_wait_door = moving
					_wait_door_since = h.now()
				_set_action("wait", moving.global_position - pos, 0.0, null, "waiting for the door to slide open")
				return
		else:
			_wait_door = null
	if _repath_acc >= stats.repath_interval and goal in ["chase", "flank", "track_scent", "intercept"]:
		_repath()
	var reach := maxf(stats.waypoint_reach, h.current_speed * stats.decision_interval * 1.2)
	var dir := h.path_direction(reach)
	if dir == Vector3.ZERO:
		var now := h.now()
		if now < _peek_until:
			# one short peek: first half left, second half right (fixed headings, no flip-flopping)
			var side := 1.0 if now < _peek_until - _peek_secs() * 0.5 else -1.0
			_set_action("look", _peek_base.rotated(Vector3.UP, deg_to_rad(70.0) * side), 0.0, null, "peeking around")
			return
		if goal_target != Vector3.INF and pos.distance_to(goal_target) < NavGrid.TILE * 1.5:
			var g := goal
			_goal_reached()
			# one brief peek, and not if we just peeked or we need to leave this room
			var can_peek := goal == "" and not _should_leave_area() and now - _last_peek_at > 2.0
			if can_peek:
				_peek_until = now + _peek_secs()
				_peek_base = Hunter.flat3(h.facing).normalized()
				_last_peek_at = now
				_set_action("look", h.facing, 0.0, null, "reached the %s spot - one look around, then moving on" % g)
			else:
				_decide_acc = stats.decision_interval
				_set_action("move", h.facing, 1.0, null, "reached the %s spot - moving on" % g)
			return
		elif goal_target != Vector3.INF:
			_repath()
			if not h.has_path() or h.path_remaining() < NavGrid.TILE:
				# unreachable: drop it (and don't come back to it for a while) instead of scanning
				_spot_done(goal_target)
				goal_target = Vector3.INF
				goal_score = 0.0
				goal = ""
				_hold_until = -1.0
				_decide_acc = stats.decision_interval
		_decide_acc = stats.decision_interval
		_set_action("look", h.facing, 0.0, null, "no route - picking a new goal")
		return
	var to_next := pos.distance_to(h.next_waypoint())
	var corner_ahead := h.path_idx + 1 < h.path.size()
	var urgent := goal in ["chase", "flank", "intercept"] or (goal == "investigate" and sound_kind in ["smash", "hack", "breaker", "exit"])
	# long straight urgent corridor: a deliberate dash (only if the whole dash line is clear)
	if urgent and h.can_dash() and to_next >= 30.0 and h.nav.segment_clear("hunter", pos, pos + dir * minf(to_next, dash_travel(1.5))) \
			and _dash_worth_it("corridor")[0]:
		_start_dash("corridor", -1.0)
		_event("dash", "dashed down a long clear corridor while on %s (learned success %.0f%%)" % [goal, LearningMemory.dash_success_estimate("corridor") * 100.0])
		_set_action("dash", dir, 0.0, null, "%s: %.0f m straight and clear - dash" % [goal, to_next])
		return
	var thr := 1.0
	var why := "%s: following my route" % goal
	if corner_ahead and h.current_speed > stats.base_speed * 1.1 and to_next < h.current_speed * stats.brake_distance_factor:
		thr = 0.6
		why = "%s: slowing for the corner ahead" % goal
	_set_action("move", dir, thr, null, why)


func _on_dash_started(_dir: Vector3) -> void:
	pass


## Called by World when a dash ends without a catch (for the reflection timeline).
func on_dash_finished(stunned: bool) -> void:
	_score_dash(stunned)
	if stunned:
		_event("dash_stunned", "my dash slammed into a wall and stunned me")
	else:
		_event("dash_missed", "my dash missed")


func _urgent_clue() -> bool:
	var ev := h.latest_heard(1.2, true)
	if ev.is_empty():
		return false
	return bool(ev.get("close", false)) and ev.get("kind", "") in ["smash", "hack", "breaker", "exit", "duct", "duct_warn"]


func _sample_tactic(cands: Array, best: Array) -> Array:
	var T: float = maxf(0.05, stats.tactic_temperature)
	var pool: Array = []
	for c in cands:
		if float(c[0]) >= float(best[0]) * 0.55:
			pool.append(c)
	if pool.size() <= 1 or T < 0.08:
		return best
	var weights: Array = []
	var tot := 0.0
	for c in pool:
		var w := exp(float(c[0]) / (T * maxf(1.0, float(best[0]))))
		weights.append(w)
		tot += w
	var r := rng.randf() * tot
	var acc := 0.0
	for i in pool.size():
		acc += weights[i]
		if r <= acc:
			return pool[i]
	return best


func _apply_deliberation() -> void:
	# Glance toward the actual competing options and ease speed — do not freeze or flip ±70°.
	var look := h.facing
	if not _delib_dirs.is_empty():
		var i := int((h.now() * 2.2)) % _delib_dirs.size()
		var d: Vector3 = _delib_dirs[i]
		if d.length() > 0.01:
			look = d
	_set_action("move", look, stats.deliberation_creep, null, "weighing options")
	h.look_heading = look
	h.move_input = Hunter.flat3(h.facing).normalized() * stats.deliberation_creep
	h.throttle = stats.deliberation_creep
	h.want_sprint = false
	h.want_interact = false


func _maybe_use_combat() -> void:
	# Mid-tick attack if a survivor walked into range after the last decision.
	if h.attack_phase != Hunter.AttackPhase.IDLE or h.duct_state != Hunter.DuctState.IDLE:
		return
	if not seeing or not h.can_attack():
		return
	var s: Survivor = h.world.nearest_survivor(h.global_position)
	if s == null:
		return
	_try_swing(s)


## Point-blank sense: a survivor within arm's reach on a clear line is felt / heard / smelled even
## when too dark (or too crouched) to clear the light-based visibility threshold. Without it a
## still, crouched survivor 1 m in front of the monster was invisible to the AI, and since walking
## into a survivor no longer catches, the AI could never attack them. Hiding under cover (concealed)
## still works.
const POINT_BLANK_SENSE := 3.0

func _point_blank(s: Survivor) -> bool:
	if s == null or s.caught or s.is_concealed():
		return false
	if Hunter.flat3(s.global_position - h.global_position).length() > POINT_BLANK_SENSE:
		return false
	return h.sight_fraction_of(s) > 0.0


## Predicts where the survivor and the (carried) monster are when the swing lands; starts the swing
## only if the survivor will be inside its reach and arc then. Returns true if a swing started.
func _try_swing(s: Survivor) -> bool:
	if s == null or not h.can_attack():
		return false
	var hs: HunterStats = h.stats
	var fast := h.sprinting and h.current_speed >= hs.sprint_heavy_min_speed_frac * hs.sprint_speed * (hs.blood_speed_mult if h.world.is_blood_moon() else 1.0)
	var kinds: Array = []
	if fast:
		kinds.append(["sprint_heavy", true])
	elif rng.randf() < (0.7 if not h.sprinting else 0.9):
		kinds.append(["heavy", true])
	kinds.append(["light", false])
	for k in kinds:
		if _swing_lands(s, str(k[0]), fast):
			h.request_attack(bool(k[1]))
			if h.attack_phase == Hunter.AttackPhase.IDLE:
				return false
			_set_action("attack", s.global_position - h.global_position, 1.0, null,
				"%s swing at the survivor (%.1f m)" % [k[0], h.global_position.distance_to(s.global_position)])
			return true
	return false


func _swing_lands(s: Survivor, kind: String, fast: bool) -> bool:
	var hs: HunterStats = h.stats
	var windup := float(hs.get(kind + "_windup"))
	var reach := float(hs.get(kind + "_range"))
	var arc := deg_to_rad(float(hs.get(kind + "_arc_deg")) * 0.5)
	var fwd := Hunter.flat3(h.facing).normalized()
	var carry := 0.0
	if kind == "sprint_heavy" and fast:
		carry = maxf(h.current_speed, h.run_speed()) * hs.sprint_heavy_windup_speed_keep
	else:
		carry = h.swing_carry_speed(fwd, h.run_speed() * Hunter.SWING_CARRY, windup)
	var hp := h.global_position + fwd * carry * windup
	var sp := s.global_position + Hunter.flat3(s.velocity) * windup
	var to := Hunter.flat3(sp - hp)
	var d := to.length()
	if d <= 0.35:
		return true
	return d <= reach * 0.95 and fwd.angle_to(to / d) <= arc * 0.9


func _try_duct_action(s: Survivor, pos: Vector3) -> bool:
	var net = h.world.get("ducts")
	if net == null or not h.has_method("can_enter_duct"):
		return false
	if h.duct_state != Hunter.DuctState.IDLE:
		_steer_duct()
		return true
	if not h.can_enter_duct():
		return false
	var prefer: bool = bool(h.world.get("blood_moon")) or _style == "ambusher" or (not seeing and last_seen_pos != Vector3.INF and pos.distance_to(last_seen_pos) > 14.0)
	if not prefer and rng.randf() > 0.08:
		return false
	var dest_pos := last_seen_pos if last_seen_pos != Vector3.INF else (s.global_position if s else Vector3.INF)
	if h.world.get("blood_moon"):
		var clues = h.world.heartbeat_clues()
		if not clues.is_empty():
			dest_pos = clues[0]
	if dest_pos == Vector3.INF:
		return false
	var enter = net.nearest_vent(pos, 16.0)
	var drop = net.nearest_vent(dest_pos, 24.0)
	if enter == null or drop == null or enter == drop and pos.distance_to(dest_pos) < 8.0:
		return false
	_duct_dest = drop
	if pos.distance_to(enter.floor_point()) <= enter.interact_range():
		_set_action("interact", enter.floor_point() - pos, 0.0, enter, "climbing into the ceiling ducts")
		return true
	# walk to the grate first
	if goal_target.distance_to(enter.floor_point()) > 1.0:
		h.set_path_to(enter.floor_point())
	var dir := h.path_direction(1.5)
	if dir == Vector3.ZERO:
		dir = enter.floor_point() - pos
	_set_action("move", dir, 1.0, null, "heading to a ceiling vent")
	return true


func _steer_duct() -> void:
	if h.duct_state == Hunter.DuctState.TRAVELING:
		var dest_pos := last_seen_pos
		if _duct_dest:
			dest_pos = _duct_dest.floor_point()
		if dest_pos == Vector3.INF:
			dest_pos = h.global_position + h.facing * 8.0
		var to := Hunter.flat3(dest_pos - h.global_position)
		h.move_input = to.normalized() if to.length() > 0.4 else Vector3.ZERO
		h.look_heading = to if to.length() > 0.01 else h.facing
		h.want_sprint = false
		# drop when close to the planned grate or a heartbeat / last-seen point
		if to.length() < 3.5 or (last_seen_pos != Vector3.INF and Hunter.flat3(last_seen_pos - h.global_position).length() < 4.0):
			h.want_interact = true
			h.request_duct_exit()
			_set_action("duct_exit", to, 0.0, null, "dropping from the ducts")
		else:
			_set_action("duct", to, 1.0, null, "moving through the ducts")
	else:
		_set_action("duct", h.facing, 0.0, null, "in the ducts")
