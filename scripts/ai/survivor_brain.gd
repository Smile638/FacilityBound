class_name SurvivorBrain
extends Node
## "Brain" child of Survivor.tscn. Utility AI using only the survivor's senses
## (flashlight cone, dark vision, 4-direction hearing):
##   objective goals - breaker -> keycard -> hack panels -> exit, scored by distance and danger;
##                     hidden keycard/panels must be searched for (spot by spot)
##   flee            - when the hunter is seen: pick a point far from it, preferring low covers
##                     the hunter must path around and stash rooms behind keycard doors
##                     (closes the door behind itself), with A* weights pushing the route away
##                     from the hunter
##   hide            - when the hunter is heard but not seen: crouch in nearby cover, light off
## Learned tactic weights (sneak, sprint, hide, dark, smash, stash, avoid_danger, rush) bias
## crouching, running, hiding, flashlight use, door smashing cost, stash use and how strongly
## routes avoid learned danger (catch / sighting heat).

var s: Survivor
var stats: SurvivorStats
var rng := RandomNumberGenerator.new()
var usage: Dictionary = {}

var goal := ""
var goal_score := 0.0
var goal_target := Vector3.INF
var goal_obj: Node = null
var _think_acc := 0.0
var _repath_acc := 0.0
var _hide_until := -1.0
var _sweep := 0.0

var hunter_seen_pos := Vector3.INF
var hunter_seen_time := -1000.0
var threat_guess := Vector3.INF
var threat_time := -1000.0
var threat_close := false
var threat_kind := ""
var debug_text := ""
var _unreachable: Dictionary = {}  # Objective/Door -> time until we try it again


func setup(p_survivor: Survivor) -> void:
	s = p_survivor
	stats = s.stats
	rng.randomize()
	for t in LearningMemory.SURVIVOR_TACTICS:
		usage[t] = 0.0


func w(t: String) -> float:
	return LearningMemory.tactic("survivor", t)


var _logged_goal := ""


func drive(delta: float) -> void:
	_perceive()
	_think_acc += delta
	_repath_acc += delta
	if _think_acc >= stats.think_interval:
		_think_acc = 0.0
		_think()
		if goal != _logged_goal and goal != "":
			_logged_goal = goal
			var tgt := goal_target if goal_target != Vector3.INF else s.global_position
			s.world.log_event("survivor", "goal", "headed for " + goal, tgt, {"goal": goal})
	_steer(delta)
	_cover_crouch()
	_track_usage(delta)


## No auto-crouch any more (item 35): the AI holds crouch itself while it is under a low cover or
## its next steps go under one (a standing survivor is blocked by covers like the player).
func _cover_crouch() -> void:
	if s.want_crouch:
		return
	if s.is_under_cover():
		s.want_crouch = true
		return
	var ahead: Vector3 = s.move_input
	ahead.y = 0.0
	if ahead.length() < 0.05:
		return
	var d := ahead.normalized()
	for k in [0.6, 1.6, 2.6]:
		if s._touches_cover(s.global_position + d * (s._radius + k * 0.5)):
			s.want_crouch = true
			return
	if s.has_path() and s._touches_cover(s.next_waypoint()) and s.global_position.distance_to(s.next_waypoint()) < NavGrid.TILE * 1.5:
		s.want_crouch = true


func _track_usage(delta: float) -> void:
	if s.moving and s.crouching:
		usage["sneak"] += delta
	if s.running:
		usage["sprint"] += delta
	if goal == "hide":
		usage["hide"] += delta
	if not s.flashlight_on:
		usage["dark"] += delta
	if s.interacting and s.interact_target is Door and s.interact_target.kind == Door.Kind.BOARDED:
		usage["smash"] += delta
	if s.nav.is_stash(s.global_position):
		usage["stash"] += delta
	if s.moving and not s.crouching and not s.running:
		usage["rush"] += delta
	if s.moving and _caution() > 0.0:
		usage["avoid_danger"] += delta


# --------------------------------------------------------------------------- senses
## The hunter's faint red floor glow: a human survivor notices it in the dark at close range, so the
## AI survivor does too (line of sight to the floor at its feet, hunter_stats.aura_visible_range).
func _sees_aura(hunter: Hunter) -> bool:
	if hunter == null or hunter.stats.aura_visible_range <= 0.0:
		return false
	if hunter.concealed_in_duct():
		return false
	if s.global_position.distance_to(hunter.global_position) > hunter.stats.aura_visible_range:
		return false
	return s.has_line_of_sight(hunter.global_position + Vector3.UP * 0.3)


func _perceive() -> void:
	var hunter: Hunter = s.world.nearest_hunter(s.global_position)  # item 42: flee the nearest monster
	if s.can_see_actor(hunter) or _sees_aura(hunter):
		if s.now() - hunter_seen_time > 1.0:
			s.world.record_sighting(s.global_position)
		hunter_seen_pos = hunter.global_position
		hunter_seen_time = s.now()
	var ev := s.latest_heard(stats.heard_threat_memory, true)
	if not ev.is_empty() and float(ev["t"]) > threat_time:
		threat_time = float(ev["t"])
		threat_kind = str(ev.get("kind", ""))
		threat_close = bool(ev["close"]) or threat_kind in ["duct", "duct_warn", "windup"]
		threat_guess = s.guess_sound_position(ev, rng)
	# A winding-up attack nearby is as urgent as seeing the monster.
	if hunter and hunter.attack_phase != 0 and s.global_position.distance_to(hunter.global_position) < 7.0:
		hunter_seen_pos = hunter.global_position
		hunter_seen_time = s.now()
		threat_close = true
		threat_kind = "windup"


func _seen_threat() -> bool:
	return s.now() - hunter_seen_time < stats.threat_memory \
			and s.global_position.distance_to(hunter_seen_pos) < stats.flee_sight_range


func _heard_threat() -> bool:
	return s.now() - threat_time < stats.heard_threat_memory


## 0 = relaxed, 1 = the hunter is around.
func _caution() -> float:
	if _seen_threat():
		return 1.0
	if _heard_threat():
		return 1.0 if threat_close else 0.6
	if s.now() - hunter_seen_time < stats.threat_memory * 6.0:
		return 0.3
	return 0.0


func _threat_pos() -> Vector3:
	if s.now() - hunter_seen_time < stats.threat_memory * 2.0:
		return hunter_seen_pos
	return threat_guess


# --------------------------------------------------------------------------- decision
func _think() -> void:
	var cands: Array = []  # [score, goal, target, obj]
	var world: Node = s.world
	for k in _unreachable.keys():
		if s.now() > float(_unreachable[k]):
			_unreachable.erase(k)
	var low_hp := s.health <= 45.0
	var duct_fear := threat_kind in ["duct", "duct_warn"] and _heard_threat()
	if _seen_threat() or low_hp and _heard_threat() or duct_fear and threat_kind == "duct_warn":
		var fp := _flee_point()
		var sc := stats.score_flee * (1.5 if low_hp else 1.0) * (1.4 if duct_fear else 1.0)
		if s.world.get("blood_moon"):
			sc *= 1.2
		cands.append([sc, "flee", fp, null])
	elif (_heard_threat() or (goal == "hide" and s.now() < _hide_until)) and _hiding_available() and not s.world.get("blood_moon"):
		var hp := _hide_point()
		if hp != Vector3.INF:
			cands.append([stats.score_hide * w("hide") * (1.3 if threat_close else 0.8), "hide", hp, null])
	var pos := s.global_position
	var danger_here := _danger(pos)
	if world.power_on and s.has_keycard and world.hacks_done >= world.rules.hacks_required:
		for e in world.exits():
			var d := pos.distance_to(e.global_position) * stats.path_cost_estimate_factor
			var sc: float = stats.score_exit * LearningMemory.exit_preference(e.exit_name) * 2.0 / (1.0 + d / stats.exit_distance_falloff)
			if world.get("blood_moon"):
				sc *= 2.2
			cands.append([sc * (1.0 - 0.5 * _danger(e.global_position)), "exit", e.global_position, e])
	else:
		for o in world.objectives:
			if o.done or _unreachable.has(o):
				continue
			if world.has_method("claimed_by_other") and world.claimed_by_other(o, s):
				continue
			var d2 := pos.distance_to(o.global_position) * stats.path_cost_estimate_factor
			var falloff := 1.0 / (1.0 + d2 / stats.distance_score_falloff)
			var dz := 1.0 - 0.5 * _danger(o.global_position)
			match o.kind:
				Objective.Kind.BREAKER:
					if not world.power_on:
						if o.room == "" or (o.discovered and o.active):
							cands.append([stats.score_breaker * falloff * dz, "breaker", o.global_position, o])
						elif o.room != "" and not world.is_checked(o) and not o.discovered:
							# power rooms (item 32): the live room is unknown - check the rooms' breaker spots
							cands.append([stats.score_breaker * 0.85 * falloff * dz, "search", o.global_position, o])
				Objective.Kind.KEYCARD:
					if s.has_keycard:
						continue
					if o.discovered and o.active:
						cands.append([stats.score_take_keycard * falloff * dz, "keycard", o.global_position, o])
					elif not world.is_checked(o):
						cands.append([stats.score_search * falloff * dz, "search", o.global_position, o])
				Objective.Kind.PANEL:
					if world.hacks_done >= world.rules.hacks_required:
						continue
					if o.discovered and o.active:
						if world.power_on:
							cands.append([stats.score_hack * falloff * dz, "hack", o.global_position, o])
					elif not world.is_checked(o):
						cands.append([stats.score_search * 0.9 * falloff * dz, "search", o.global_position, o])
	if cands.is_empty():
		cands.append([1.0, "wander", s.nav.random_walkable("survivor", rng), null])
	var best: Array = cands[0]
	var cur: Array = []
	for c in cands:
		if c[0] > best[0]:
			best = c
		if c[1] == goal and c[3] == goal_obj:
			cur = c
	var committed := s.now() < _commit_until and not cur.is_empty()
	var margin := stats.goal_commit_override if committed else stats.goal_hysteresis
	if cur.is_empty() or (best[1] != goal or best[3] != goal_obj) and best[0] > float(cur[0]) * margin:
		_set_goal(best)
	elif goal == "flee" and _repath_acc > stats.repath_interval:
		goal_target = _flee_point()
		_repath()
	debug_text = "%s %.0f (danger %.2f)" % [goal, goal_score, danger_here]


var _commit_until := -1.0
func _set_goal(c: Array) -> void:
	if s.world.has_method("_release_claims"):
		s.world._release_claims(s)
	_commit_until = s.now() + stats.goal_commit_time if c[1] in ["flee", "hack", "breaker", "keycard", "exit", "smash"] else -1.0
	goal_score = c[0]
	goal = c[1]
	goal_target = c[2]
	goal_obj = c[3]
	if goal_obj != null and goal in ["breaker", "keycard", "hack", "exit", "search"] and s.world.has_method("claim_objective"):
		s.world.claim_objective(goal_obj, s)
	if goal == "hide":
		_hide_until = s.now() + rng.randf_range(stats.hide_time_min, stats.hide_time_max)
	_repath()
	# a partial path (target behind a door we cannot open yet): try something else for a while
	if goal_obj != null and goal != "exit":
		var end: Vector3 = s.path[s.path.size() - 1] if s.path.size() > 0 else s.global_position
		if end.distance_to(goal_target) > NavGrid.TILE * 1.5 and s.global_position.distance_to(goal_target) > NavGrid.TILE * 1.5:
			_unreachable[goal_obj] = s.now() + stats.unreachable_retry_time
			goal = ""
			goal_obj = null


func _repath() -> void:
	_repath_acc = 0.0
	var extra := {}
	var tp := _threat_pos()
	if tp != Vector3.INF and _caution() > 0.0:
		var hc := NavGrid.cell_of(tp)
		var r := stats.hunter_avoid_radius_tiles
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				extra[hc + Vector2i(dx, dy)] = stats.hunter_avoid_weight * _caution()
	s.set_path_to(goal_target, extra)


func _danger(p: Vector3) -> float:
	var d := LearningMemory.heat01("catch_heat", p) + 0.5 * LearningMemory.heat01("sighting_heat", p)
	var hp := hunter_seen_pos if hunter_seen_pos != Vector3.INF else threat_guess
	if hp != Vector3.INF and s.now() - hunter_seen_time < 20.0:
		var dist := p.distance_to(hp)
		d += clampf(1.0 - dist / 22.0, 0.0, 0.85)
	return clampf(d, 0.0, 1.0)


func _flee_point() -> Vector3:
	var threat := _threat_pos()
	var nav := s.nav
	var pos := s.global_position
	var best := pos
	var best_s := -INF
	var can_stash: bool = s.has_keycard and s.world.power_on
	for i in range(stats.flee_samples):
		var ang := rng.randf() * TAU
		var dist := rng.randf_range(stats.flee_ring_min_tiles, stats.flee_ring_max_tiles) * NavGrid.TILE
		var p := pos + Vector3(cos(ang), 0.0, sin(ang)) * dist
		var c := NavGrid.cell_of(p)
		if not nav.is_walkable("survivor", c):
			continue
		var cp := NavGrid.center(c)
		var sc := cp.distance_to(threat) - pos.distance_to(threat)
		sc -= maxf(0.0, (cp - pos).normalized().dot((threat - pos).normalized())) * stats.flee_toward_hunter_penalty
		if nav.is_cover_cell(c) and _cover_usable(cp):
			sc += stats.flee_cover_bonus
		if can_stash and nav.is_stash(cp):
			sc += stats.flee_stash_bonus * w("stash")
		sc -= _danger(cp) * stats.flee_danger_penalty * w("avoid_danger")
		if sc > best_s:
			best_s = sc
			best = cp
	return best


## Hiding limit: is any cover usable for concealment right now?
func _hiding_available() -> bool:
	if s.hide_cover != null:
		return not s.hide_exhausted and s.hide_time_left() > stats.ai_hide_leave_margin
	return s.hide_cooldown_left <= 0.0


## Would the cover at this point still hide us (cooldown, per-cover uses)?
func _cover_usable(p: Vector3) -> bool:
	var c: Node = s.cover_at(p)
	if c == null:
		return false
	if c == s.hide_cover:
		return not s.hide_exhausted and s.hide_time_left() > stats.ai_hide_leave_margin
	return s.can_hide_under(c)


func _hide_point() -> Vector3:
	if goal == "hide" and goal_target != Vector3.INF and _cover_usable(goal_target):
		return goal_target
	var nav := s.nav
	var here := NavGrid.cell_of(s.global_position)
	var threat := _threat_pos()
	var best := Vector3.INF
	var best_s := -INF
	var r := stats.hide_search_radius_tiles
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			var c := here + Vector2i(dx, dy)
			if not nav.is_cover_cell(c):
				continue
			var cp := NavGrid.center(c)
			if not _cover_usable(cp):
				continue
			var sc := -s.global_position.distance_to(cp)
			if threat != Vector3.INF:
				sc += cp.distance_to(threat) * 0.5
			if sc > best_s:
				best_s = sc
				best = cp
	return best


# --------------------------------------------------------------------------- steering
func _steer(delta: float) -> void:
	s.want_interact = false
	s.want_run = false
	var caution := _caution()
	s.want_crouch = (caution > 0.0 and caution * w("sneak") > 0.5 * w("rush")) or (hunter_seen_pos != Vector3.INF and s.global_position.distance_to(hunter_seen_pos) < 14.0 and s.now() - hunter_seen_time < 8.0 and goal != "flee")
	s.flashlight_on = not (caution > 0.0 and w("dark") > 0.8) and goal != "hide"

	# stash: close the keycard door behind us when the hunter is around
	if caution > 0.0 and s.nav.is_stash(s.global_position) and s.has_keycard and s.world.power_on:
		for d in s.world.doors():
			if d.kind == Door.Kind.KEYCARD and d.is_open and not d.broken \
					and s.global_position.distance_to(d.global_position) <= d.interact_range() \
					and s.nav.room_of(s.world.nearest_hunter(s.global_position).global_position) != s.nav.room_of(s.global_position):
				var me_cell := NavGrid.cell_of(s.global_position)
				if not d.cells.has(me_cell):
					s.move_input = Vector3.ZERO
					s.want_interact = true
					s.interact_choice = d
					return

	if goal == "flee":
		var hunter_d := s.global_position.distance_to(_threat_pos())
		s.want_run = w("sprint") >= w("sneak") or hunter_d < stats.run_if_hunter_closer_than or s.health <= 45.0 or s.world.get("blood_moon")
		if s.want_run:
			s.want_crouch = false
		# Close a door behind us while fleeing if we're standing next to one.
		if hunter_d < 18.0:
			for d in s.world.doors() if s.world.has_method("doors") else []:
				if d.is_open and d.kind != Door.Kind.EXIT and s.global_position.distance_to(d.global_position) <= d.interact_range() and d.can_interact(s):
					s.move_input = Vector3.ZERO
					s.want_interact = true
					s.interact_choice = d
					return
		# Sidestep a telegraphed swing / stomp / dash wind-up instead of running into it.
		var hh = s.world.nearest_hunter(s.global_position)
		if hh and (hh.attack_phase == Hunter.AttackPhase.WINDUP or hh.dash_state == Hunter.DashState.WINDUP) and hunter_d < 6.0:
			var away := Hunter.flat3(s.global_position - hh.global_position)
			var side := Vector3(-away.z, 0, away.x)
			if side.length() > 0.01:
				s.move_input = (away.normalized() * 0.4 + side.normalized() * (1.0 if rng.randf() < 0.5 else -1.0)).normalized()
				s.want_run = true
				s.want_crouch = false
				return

	if goal == "hide" and goal_target != Vector3.INF and s.global_position.distance_to(goal_target) < NavGrid.TILE * 0.6:
		s.move_input = Vector3.ZERO
		s.want_crouch = true
		if threat_guess != Vector3.INF:
			s.aim_dir = (threat_guess - s.global_position).normalized()
		var overstay: bool = s.hide_cover != null and (s.hide_exhausted or s.hide_time_left() <= stats.ai_hide_leave_margin)
		if overstay:
			# hiding limit: break cover before it stops working and go somewhere else
			goal = ""
			goal_target = Vector3.INF
			_think()
		elif s.now() > _hide_until and not _heard_threat():
			goal = ""
			return
		else:
			return

	# objective interaction
	if goal_obj != null and goal in ["breaker", "keycard", "hack", "exit"]:
		var in_range: bool = s.global_position.distance_to(goal_obj.interact_point()) <= goal_obj.interact_range() - 0.25
		if in_range:
			var abort := _seen_threat() or (goal == "hack" and stats.abort_hack_if_heard_close and _heard_threat() and threat_close)
			if not abort and goal_obj.can_interact(s):
				s.move_input = Vector3.ZERO
				s.want_interact = true
				s.interact_choice = goal_obj
				s.aim_dir = (goal_obj.global_position - s.global_position).normalized()
				return
	if goal == "search" and goal_obj != null and (s.world.is_checked(goal_obj) or goal_obj.discovered):
		goal = ""  # spot resolved, re-think next tick

	# doors on the route: smash boarded, swipe keycard
	if s.has_path():
		var door := s.nav.blocking_door_between(s.global_position, s.next_waypoint())
		if door and s.global_position.distance_to(door.global_position) <= door.interact_range() and door.can_interact(s) and door.kind != Door.Kind.EXIT:
			s.move_input = Vector3.ZERO
			s.want_interact = true
			s.interact_choice = door
			s.aim_dir = (door.global_position - s.global_position).normalized()
			return

	# a door on the route is still sliding open: wait in front of it
	if s.has_path():
		var moving := s.nav.moving_door_between(s.global_position, s.next_waypoint())
		if moving:
			s.move_input = Vector3.ZERO
			s.aim_dir = (moving.global_position - s.global_position).normalized()
			return

	var dir := s.path_direction()
	if dir == Vector3.ZERO:
		if goal_target != Vector3.INF and s.global_position.distance_to(goal_target) > NavGrid.TILE and _repath_acc > stats.repath_interval:
			_repath()
		elif goal in ["search", "wander", "flee"]:
			goal = ""
	if s.stuck:
		s.stuck = false
		_repath()
	s.move_input = dir
	if dir != Vector3.ZERO:
		_sweep += delta * stats.flashlight_sweep_speed
		var sweep := deg_to_rad(stats.flashlight_sweep_deg) * sin(_sweep) if goal == "search" else 0.0
		s.aim_dir = dir.rotated(Vector3.UP, sweep)
