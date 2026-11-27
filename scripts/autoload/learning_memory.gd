extends Node
## Per-run learning memory persisted to user://ai_hunter_memory.json.
## Autoload name: LearningMemory
##
## What is stored (all biases future AI behaviour):
##  - heat maps on a coarse grid (HEAT_CELL tiles per cell):
##      survivor_heat  : where survivors spent time (hunter patrols these)
##      catch_heat     : where survivors were caught (survivor avoids, hunter patrols)
##      sighting_heat  : where the survivor spotted the hunter (survivor avoids)
##      objective_heat : where survivors completed objectives (hunter guards)
##  - exit stats: how often each exit was used / escaped through
##  - tactic weights for hunter and survivor (reinforced by reward:
##      hunter +1 catch / -1 escape, survivor +1 escape / -1 catch, timeout = +0.5 hunter / -0.5 survivor)

const PATH := "user://facilitybound_memory.json"  # airport (unchanged); other maps: facilitybound_memory_<map>.json
## Memory file of the selected map (use_map).
var path := PATH
var map_id := "airport"
const REFLECTION_LOG := "user://facilitybound_reflections.log"
const VERSION := 2
const HEAT_KEYS := ["survivor_heat", "catch_heat", "sighting_heat", "objective_heat"]

## Rewards / learning rate / decay live in res://balance/learning_config.tres.
@export var config: LearningConfig = preload("res://balance/learning_config.tres")
## Heat-map cell size in metres (World calls configure() with the airport size).
@export var heat_cell_size := 8.0
## Tile size in metres, only used to print hotspots as tile coordinates.
@export var report_tile_size := 2.0

static var HW := 25
static var HH := 18
static var CELL_PX := 8.0

const HUNTER_TACTICS := ["chase", "flank", "intercept", "track_scent", "investigate", "guard", "patrol_heat", "reboard"]
const SURVIVOR_TACTICS := ["sneak", "sprint", "hide", "dark", "smash", "stash", "avoid_danger", "rush"]

var data: Dictionary = {}
## Heat gathered during the current run, merged into data on record_run().
var run_heat: Dictionary = {}


func _ready() -> void:
	CELL_PX = heat_cell_size
	map_id = ""
	use_map(Game.map_id)
	begin_run()


## Switch to the selected map's memory file (heat grids sized to that map). Airport = the old file.
func use_map(id: String) -> void:
	var p := PATH if id == "airport" else "user://facilitybound_memory_%s.json" % id
	var sz: Vector2 = Game.map_size_px(id)
	var nw := maxi(1, ceili(sz.x / heat_cell_size))
	var nh := maxi(1, ceili(sz.y / heat_cell_size))
	if p == path and id == map_id and nw == HW and nh == HH and not data.is_empty():
		return
	map_id = id
	path = p
	CELL_PX = heat_cell_size
	HW = nw
	HH = nh
	data = {}
	load_memory()
	begin_run()
	_apply_pending_winrate_reset.call_deferred()


## Written by the repo's git hooks (post-merge / post-applypatch / post-rewrite / post-checkout)
## whenever an update is applied: the next launch backs up the memory file, resets ONLY the
## win-rate counter (back to a neutral 50 / 50 with 0 runs - learning is kept) and deletes the marker.
const WINRATE_RESET_MARKER := "res://winrate_reset_pending"


func _apply_pending_winrate_reset() -> void:
	if Game.worker_id >= 0 or not FileAccess.file_exists(WINRATE_RESET_MARKER):
		return
	var marker := ProjectSettings.globalize_path(WINRATE_RESET_MARKER)
	var note := FileAccess.get_file_as_string(WINRATE_RESET_MARKER).strip_edges()
	var keep := map_id
	for id in Game.MAPS:  # every map's scoreboard (each has its own memory file)
		use_map(id)
		if FileAccess.file_exists(path):
			var stamp := Time.get_datetime_string_from_system().replace(":", "-")
			DirAccess.copy_absolute(ProjectSettings.globalize_path(path), ProjectSettings.globalize_path(path.get_basename() + ".before_winrate_reset_%s.json" % stamp))
			reset_winrate("update " + note.get_slice("\n", 0).left(60) if note != "" else "")
	use_map(keep)
	DirAccess.remove_absolute(marker)
	print("[winrate] update applied (%s): scoreboard reset (50/50, 0 runs), learning kept" % note)


## Size the heat grids to the map (x/z extent in metres). Resets heat if the map size changed.
func configure(map_size_px: Vector2) -> void:
	CELL_PX = heat_cell_size
	var nw := maxi(1, ceili(map_size_px.x / CELL_PX))
	var nh := maxi(1, ceili(map_size_px.y / CELL_PX))
	if nw == HW and nh == HH:
		return
	HW = nw
	HH = nh
	for k in HEAT_KEYS:
		data[k] = _zero_grid()
	begin_run()


func default_data() -> Dictionary:
	var d := {
		"version": VERSION,
		"runs": 0,
		"lifetime_runs": 0,
		"hunter_wins": 0,
		"survivor_wins": 0,
		"timeouts": 0,
		"exit_use": {"N": 0.0, "S": 0.0},
		"exit_escapes": {"N": 0.0, "S": 0.0},
		"hunter_tactics": {},
		"survivor_tactics": {},
		"history": [],
		"reflections": [],
		"winrate": _empty_winrate(),
	}
	for k in HEAT_KEYS:
		d[k] = _zero_grid()
	for t in HUNTER_TACTICS:
		d["hunter_tactics"][t] = 1.0
	for t in SURVIVOR_TACTICS:
		d["survivor_tactics"][t] = 1.0
	return d


static func _empty_winrate() -> Dictionary:
	return {"hunter": 0, "survivor": 0, "timeout": 0, "recent": [], "since": Time.get_datetime_string_from_system()}


func _zero_grid() -> Array:
	var a := []
	a.resize(HW * HH)
	a.fill(0.0)
	return a


func load_memory() -> void:
	# If this machine has no memory yet, copy the baked starting brain (res://brain/) into user://,
	# then load it. An existing user:// file always wins, so later local learning is kept.
	if not FileAccess.file_exists(path):
		var seed := "res://brain/" + path.get_file()
		if FileAccess.file_exists(seed):
			var src := FileAccess.open(seed, FileAccess.READ)
			var dst := FileAccess.open(path, FileAccess.WRITE)
			if src and dst:
				dst.store_string(src.get_as_text())
				dst.close()
	# If the file is missing or unreadable keep what we have (a training worker may race a save).
	if not FileAccess.file_exists(path):
		if data.is_empty():
			data = default_data()
		return
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		if data.is_empty():
			data = default_data()
		return
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	if typeof(parsed) != TYPE_DICTIONARY or int(parsed.get("version", 0)) != VERSION:
		if data.is_empty():
			data = default_data()
		return
	data = default_data()
	for k in parsed:
		data[k] = parsed[k]
	# make sure newly added tactics / grids exist
	for t in HUNTER_TACTICS:
		if not data["hunter_tactics"].has(t):
			data["hunter_tactics"][t] = 1.0
	for t in SURVIVOR_TACTICS:
		if not data["survivor_tactics"].has(t):
			data["survivor_tactics"][t] = 1.0
	for k in HEAT_KEYS:
		if typeof(data.get(k)) != TYPE_ARRAY or data[k].size() != HW * HH:
			data[k] = _zero_grid()
	if typeof(data.get("reflections")) != TYPE_ARRAY:
		data["reflections"] = []
	if not parsed.has("lifetime_runs"):
		data["lifetime_runs"] = int(data.get("runs", 0))
	if typeof(parsed.get("winrate")) != TYPE_DICTIONARY:
		# first load after the update: seed the counter from the existing totals / history
		var wr := _empty_winrate()
		wr["hunter"] = int(data.get("hunter_wins", 0))
		wr["survivor"] = int(data.get("survivor_wins", 0))
		wr["timeout"] = int(data.get("timeouts", 0))
		wr["since"] = "first recorded run"
		for e in data.get("history", []):
			wr["recent"].append(_pip(str(e.get("result", ""))))
		while wr["recent"].size() > config.winrate_recent_runs:
			wr["recent"].pop_front()
		data["winrate"] = wr


## Per-situation dash bandit: dash_stats[situation] = {n, s} (decayed counts of dashes / successes).
const DASH_SITUATIONS := ["near", "mid", "far", "corridor"]


func _learn_dashes(outcomes: Array) -> void:
	if typeof(data.get("dash_stats")) != TYPE_DICTIONARY:
		data["dash_stats"] = {}
	var decay: float = (load("res://balance/hunter_stats.tres") as HunterStats).dash_memory_decay
	for o in outcomes:
		if typeof(o) != TYPE_DICTIONARY:
			continue
		var key := str(o.get("situation", "mid"))
		var st: Dictionary = data["dash_stats"].get(key, {"n": 0.0, "s": 0.0})
		st["n"] = snappedf(float(st["n"]) * decay + 1.0, 0.001)
		st["s"] = snappedf(float(st["s"]) * decay + (1.0 if bool(o.get("success", false)) else 0.0), 0.001)
		data["dash_stats"][key] = st


## Learned dash success estimate for a situation (Laplace-smoothed: 0.5 with no data).
func dash_success_estimate(situation: String) -> float:
	var st: Dictionary = data.get("dash_stats", {}).get(situation, {"n": 0.0, "s": 0.0})
	return (float(st.get("s", 0.0)) + 1.0) / (float(st.get("n", 0.0)) + 2.0)


## Atomic save: write a temp file, then rename it over the memory file, so a parallel
## training worker reading the file never sees a half-written JSON.
func save_memory() -> void:
	if Game.worker_id >= 0:
		return  # workers never write the shared memory; the training coordinator merges for them
	var tmp := path + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify(data, "\t"))
	f.close()
	var err := DirAccess.rename_absolute(ProjectSettings.globalize_path(tmp), ProjectSettings.globalize_path(path))
	if err != OK:
		# fallback (e.g. a filesystem that cannot replace on rename)
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
		DirAccess.rename_absolute(ProjectSettings.globalize_path(tmp), ProjectSettings.globalize_path(path))


func reset_memory() -> void:
	data = default_data()
	save_memory()
	begin_run()


func begin_run() -> void:
	run_heat = {}
	for k in HEAT_KEYS:
		run_heat[k] = _zero_grid()


# --------------------------------------------------------------------------- heat
static func heat_index(world_pos: Vector3) -> int:
	var cx := clampi(int(world_pos.x / CELL_PX), 0, HW - 1)
	var cy := clampi(int(world_pos.z / CELL_PX), 0, HH - 1)
	return cy * HW + cx


static func heat_cell_center(idx: int) -> Vector3:
	var cx := idx % HW
	var cy := idx / HW
	return Vector3(cx + 0.5, 0.0, cy + 0.5) * CELL_PX


func add_run_heat(key: String, world_pos: Vector3, amount: float = 1.0) -> void:
	if run_heat.has(key):
		run_heat[key][heat_index(world_pos)] += amount


## Learned heat at a position, normalised 0..1 against the map maximum.
func heat01(key: String, world_pos: Vector3) -> float:
	var grid: Array = data.get(key, [])
	if grid.is_empty():
		return 0.0
	var mx := 0.0
	for v in grid:
		mx = maxf(mx, float(v))
	if mx <= 0.001:
		return 0.0
	return float(grid[heat_index(world_pos)]) / mx


## Cached normalised grids (recomputed when memory changes).
func normalized_grid(key: String) -> PackedFloat32Array:
	var grid: Array = data.get(key, [])
	var out := PackedFloat32Array()
	out.resize(HW * HH)
	var mx := 0.0
	for v in grid:
		mx = maxf(mx, float(v))
	if mx <= 0.001:
		return out
	for i in range(grid.size()):
		out[i] = float(grid[i]) / mx
	return out


func tactic(side: String, name: String) -> float:
	return float(data.get(side + "_tactics", {}).get(name, 1.0))


func exit_preference(exit_name: String) -> float:
	## Survivor-side: success ratio of an exit (Laplace-smoothed).
	var used: float = float(data["exit_use"].get(exit_name, 0.0))
	var esc: float = float(data["exit_escapes"].get(exit_name, 0.0))
	return (esc + 1.0) / (used + 2.0)


func exit_threat(exit_name: String) -> float:
	## Hunter-side: how often survivors head for this exit (Laplace-smoothed share).
	var n: float = float(data["exit_use"].get("N", 0.0))
	var s: float = float(data["exit_use"].get("S", 0.0))
	var mine: float = n if exit_name == "N" else s
	return (mine + 1.0) / (n + s + 2.0)


# --------------------------------------------------------------------------- end of run
## result: "hunter" (catch), "survivor" (escape) or "timeout".
## Normal play: learn immediately and save. Parallel-training worker: hand the raw run record to
## the coordinator (single writer, merges every instance's runs in order), then reload the merged
## memory so the next run uses what all instances learned.
func record_run(result: String, exit_used: String, hunter_usage: Dictionary, survivor_usage: Dictionary, duration: float, catch_pos: Variant, reflections: Array = [], dash_outcomes: Array = []) -> Dictionary:
	if catch_pos is Vector3:
		add_run_heat("catch_heat", catch_pos, config.catch_heat_amount)
	if Game.worker_id >= 0:
		var rec := {
			"worker": Game.worker_id, "result": result, "exit": exit_used,
			"hunter_usage": hunter_usage, "survivor_usage": survivor_usage,
			"duration": duration, "heat": run_heat, "mode": Game.mode,
			"reflections": _json_safe(reflections),
			"dash_outcomes": dash_outcomes.duplicate(true),
		}
		Game.write_worker_record(rec)
		var preview := _rewards(result)
		load_memory()
		begin_run()
		return {"hunter_reward": preview, "survivor_reward": -preview, "hunter_changes": {}, "survivor_changes": {}}
	if Game.lobby_match and not Game.learning_enabled:
		# lobby AI tab "learns between rounds" off: nothing is written (memory, tactics, scoreboard)
		var pv := _rewards(result)
		begin_run()
		return {"hunter_reward": pv, "survivor_reward": -pv, "hunter_changes": {}, "survivor_changes": {}}
	var out := apply_run(result, exit_used, hunter_usage, survivor_usage, duration, run_heat, Game.mode, -1, _json_safe(reflections), dash_outcomes)
	save_memory()
	begin_run()
	return out


func _rewards(result: String) -> float:
	match result:
		"hunter": return config.catch_reward
		"survivor": return -config.escape_punish
	return config.timeout_hunter_reward


## Merge one finished run (from this process or a training worker) into the memory.
func apply_run(result: String, exit_used: String, hunter_usage: Dictionary, survivor_usage: Dictionary, duration: float, heat: Dictionary, mode: int, worker: int, reflections: Array = [], dash_outcomes: Array = []) -> Dictionary:
	_learn_dashes(dash_outcomes)
	data["runs"] = int(data["runs"]) + 1
	# never reset (the scoreboard `runs` is cleared on every update; reflection numbering uses this)
	data["lifetime_runs"] = int(data.get("lifetime_runs", 0)) + 1
	var hunter_reward := _rewards(result)
	match result:
		"hunter":
			data["hunter_wins"] = int(data["hunter_wins"]) + 1
		"survivor":
			data["survivor_wins"] = int(data["survivor_wins"]) + 1
		_:
			data["timeouts"] = int(data["timeouts"]) + 1
	var survivor_reward := -hunter_reward

	if exit_used != "":
		data["exit_use"][exit_used] = float(data["exit_use"].get(exit_used, 0.0)) + 1.0
		if result == "survivor":
			data["exit_escapes"][exit_used] = float(data["exit_escapes"].get(exit_used, 0.0)) + 1.0

	for k in HEAT_KEYS:
		var g: Array = data[k]
		var r: Array = heat.get(k, [])
		for i in range(g.size()):
			var add := float(r[i]) if i < r.size() else 0.0
			g[i] = snappedf(float(g[i]) * config.heat_decay + add, 0.001)

	var h_changes := _reinforce(data["hunter_tactics"], hunter_usage, hunter_reward)
	var s_changes := _reinforce(data["survivor_tactics"], survivor_usage, survivor_reward)

	var entry := {
		"run": data["runs"],
		"result": result,
		"exit": exit_used,
		"duration": snappedf(duration, 0.1),
		"mode": mode,
		"time": Time.get_datetime_string_from_system(),
	}
	if worker >= 0:
		entry["worker"] = worker
	var hist: Array = data["history"]
	hist.append(entry)
	while hist.size() > config.history_length:
		hist.pop_front()
	_count_winrate(result)
	var r_changes := apply_reflections(reflections, int(data["lifetime_runs"]), worker)
	for k in r_changes.get("hunter", {}):
		h_changes[k] = snappedf(float(h_changes.get(k, 0.0)) + float(r_changes["hunter"][k]), 0.001)
	for k in r_changes.get("survivor", {}):
		s_changes[k] = snappedf(float(s_changes.get(k, 0.0)) + float(r_changes["survivor"][k]), 0.001)
	return {"hunter_reward": hunter_reward, "survivor_reward": survivor_reward, "hunter_changes": h_changes, "survivor_changes": s_changes}


## Tactics used more than average this run are pushed in the direction of the reward.
func _reinforce(weights: Dictionary, usage: Dictionary, reward: float) -> Dictionary:
	var total := 0.0
	for k in usage:
		total += float(usage[k])
	var changes := {}
	if total <= 0.01:
		return changes
	var n := float(weights.size())
	for k in weights:
		var frac := float(usage.get(k, 0.0)) / total
		var delta := config.learning_rate * reward * (frac - 1.0 / n)
		var w := float(weights[k])
		w = lerpf(w, 1.0, config.regression_to_neutral) + delta
		w = clampf(w, config.weight_min, config.weight_max)
		changes[k] = snappedf(w - float(weights[k]), 0.001)
		weights[k] = snappedf(w, 0.001)
	return changes


func summary_text() -> String:
	var lines: Array[String] = []
	lines.append("Learning memory (%s)" % ProjectSettings.globalize_path(path))
	lines.append("Runs %d | hunter wins %d | survivor escapes %d | timeouts %d" % [data["runs"], data["hunter_wins"], data["survivor_wins"], data["timeouts"]])
	lines.append("Exit use N %.0f / S %.0f   escapes N %.0f / S %.0f" % [data["exit_use"]["N"], data["exit_use"]["S"], data["exit_escapes"]["N"], data["exit_escapes"]["S"]])
	var ht: Array[String] = []
	for k in HUNTER_TACTICS:
		ht.append("%s %.2f" % [k, tactic("hunter", k)])
	lines.append("Hunter tactics: " + ", ".join(ht))
	var st: Array[String] = []
	for k in SURVIVOR_TACTICS:
		st.append("%s %.2f" % [k, tactic("survivor", k)])
	lines.append("Survivor tactics: " + ", ".join(st))
	var hotspots: Array[String] = []
	for key in ["survivor_heat", "catch_heat"]:
		var g: Array = data[key]
		var best := -1
		var bv := 0.0
		for i in range(g.size()):
			if float(g[i]) > bv:
				bv = float(g[i])
				best = i
		if best >= 0:
			var c := heat_cell_center(best) / report_tile_size
			hotspots.append("%s hottest near tile (%d,%d)" % [key, int(c.x), int(c.z)])
	if not hotspots.is_empty():
		lines.append(", ".join(hotspots))
	return "\n".join(lines)


# --------------------------------------------------------------------------- reflections
## Vector3 -> [x, z] so records survive JSON (training workers hand them over as files).
func _json_safe(v: Variant) -> Variant:
	if v is Vector3:
		return [snappedf(v.x, 0.1), snappedf(v.z, 0.1)]
	if v is Array:
		return v.map(func(x): return _json_safe(x))
	if v is Dictionary:
		var d := {}
		for k in v:
			d[k] = _json_safe(v[k])
		return d
	return v


static func _pos(v: Variant) -> Vector3:
	if v is Vector3:
		return v
	if v is Array and v.size() >= 2:
		return Vector3(float(v[0]), 0.0, float(v[1]))
	return Vector3.ZERO


## Apply the bounded lessons of this run's reflections and store / log them.
func apply_reflections(reflections: Array, run_no: int, worker: int) -> Dictionary:
	var changes := {"hunter": {}, "survivor": {}}
	if reflections.is_empty():
		return changes
	var f: FileAccess = null
	if Game.worker_id < 0:
		f = FileAccess.open(REFLECTION_LOG, FileAccess.READ_WRITE if FileAccess.file_exists(REFLECTION_LOG) else FileAccess.WRITE)
		if f:
			f.seek_end()
	for r in reflections:
		if typeof(r) != TYPE_DICTIONARY:
			continue
		var side := str(r.get("side", ""))
		var weights: Dictionary = data.get(side + "_tactics", {})
		var applied := {}
		for k in r.get("lessons", {}):
			if not weights.has(k):
				continue
			var d := clampf(float(r["lessons"][k]), -config.reflection_step, config.reflection_step)
			var before := float(weights[k])
			weights[k] = snappedf(clampf(before + d, config.weight_min, config.weight_max), 0.001)
			applied[k] = snappedf(float(weights[k]) - before, 0.001)
		if changes.has(side):
			changes[side] = applied
		for hh in r.get("heat", []):
			var key := str(hh.get("key", ""))
			if HEAT_KEYS.has(key):
				var g: Array = data[key]
				var idx := heat_index(_pos(hh.get("pos")))
				g[idx] = snappedf(float(g[idx]) + clampf(float(hh.get("amount", 0.0)), 0.0, config.reflection_heat_max), 0.001)
		var entry := {"run": run_no, "side": side, "result": r.get("result", ""), "text": r.get("text", ""),
			"applied": applied, "time": Time.get_datetime_string_from_system()}
		if worker >= 0:
			entry["worker"] = worker
		var arr: Array = data["reflections"]
		arr.append(entry)
		while arr.size() > config.reflections_kept:
			arr.pop_front()
		if f:
			var ch: Array[String] = []
			for k in applied:
				ch.append("%s %+.3f" % [k, applied[k]])
			f.store_line("[run %d %s %s] %s: %s  (lessons: %s)" % [run_no, entry["time"], entry["result"], side.to_upper(), entry["text"], ", ".join(ch) if not ch.is_empty() else "none"])
	if f:
		f.close()
	return changes


func reflections_text(n: int = 2) -> String:
	var arr: Array = data.get("reflections", [])
	var lines: Array[String] = []
	for i in range(maxi(0, arr.size() - n), arr.size()):
		var r: Dictionary = arr[i]
		lines.append("[run %d] %s: %s" % [int(r.get("run", 0)), str(r.get("side", "")).to_upper(), r.get("text", "")])
	return "\n".join(lines) if not lines.is_empty() else "(no reflections yet)"


# --------------------------------------------------------------------------- win-rate counter
## Separate from learning: `winrate reset` clears only this, so balance tweaks can be measured.
static func _pip(result: String) -> String:
	match result:
		"hunter": return "h"
		"survivor": return "s"
	return "t"


func _count_winrate(result: String) -> void:
	var wr: Dictionary = data["winrate"]
	var k := result if result in ["hunter", "survivor"] else "timeout"
	wr[k] = int(wr.get(k, 0)) + 1
	var rec: Array = wr["recent"]
	rec.append(_pip(result))
	while rec.size() > config.winrate_recent_runs:
		rec.pop_front()


## `winrate reset` and the after-update reset: clears the scoreboard (win-rate counter, runs,
## hunter_wins, survivor_wins, timeouts, run history) - the learned data (tactic weights, heat
## maps, exit stats, reflections, lifetime_runs) is kept.
func reset_winrate(since := "") -> void:
	data["winrate"] = _empty_winrate()
	data["runs"] = 0
	data["hunter_wins"] = 0
	data["survivor_wins"] = 0
	data["timeouts"] = 0
	data["history"] = []
	if since != "":
		data["winrate"]["since"] = "%s (%s)" % [Time.get_datetime_string_from_system(), since]
	save_memory()


## {hunter, survivor, timeout, total, hunter_pct, survivor_pct, recent:[...], recent_hunter_pct, since}
func winrate() -> Dictionary:
	var wr: Dictionary = data.get("winrate", _empty_winrate())
	var h := int(wr.get("hunter", 0))
	var s := int(wr.get("survivor", 0))
	var t := int(wr.get("timeout", 0))
	var total := h + s + t
	var rec: Array = wr.get("recent", [])
	var rh := rec.count("h")
	# no runs since the last reset: a neutral 50 / 50 baseline instead of 0 / 0
	return {"hunter": h, "survivor": s, "timeout": t, "total": total,
		"hunter_pct": 100.0 * h / total if total > 0 else 50.0,
		"survivor_pct": 100.0 * s / total if total > 0 else 50.0,
		"timeout_pct": 100.0 * t / maxf(total, 1),
		"recent": rec, "recent_hunter_pct": 100.0 * rh / rec.size() if rec.size() > 0 else 50.0,
		"recent_survivor_pct": 100.0 * rec.count("s") / rec.size() if rec.size() > 0 else 50.0,
		"since": wr.get("since", "")}


func winrate_text() -> String:
	var w := winrate()
	var strip := "".join(w["recent"].map(func(x): return {"h": "H", "s": "s", "t": "."}.get(x, "?")))
	return "Win rate since %s: HUNTER %.0f%% (%d) | SURVIVOR %.0f%% (%d) | timeouts %d | %d runs\nLast %d: [%s] hunter %.0f%% / survivor %.0f%%" % [
		w["since"], w["hunter_pct"], w["hunter"], w["survivor_pct"], w["survivor"], w["timeout"], w["total"],
		w["recent"].size(), strip, w["recent_hunter_pct"], w["recent_survivor_pct"]]
