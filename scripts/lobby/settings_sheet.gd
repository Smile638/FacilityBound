extends RefCounted
## Lobby settings sheet (item 40): ONE default sheet the host edits. No presets, no save/load.
## Every default is read live from the balance resources (game_rules.tres, hunter_stats.tres,
## survivor_stats.tres), so changing a value there changes the lobby's default automatically.
##   - SPEC lists the tuned settings per tab. Numeric ones are "pct" sliders (percent of the default,
##     applied as default x pct / 100 to every listed property) or "int" counts.
##   - Experimental tab: every bool @export named exp_* in those three resources shows up on its own,
##     plus the curated EXPERIMENTAL toggles below. Add `@export var exp_my_feature := false` to show one.
## Values are a flat {id: value} Dictionary (sent as-is over the network). changes() = ids whose value
## differs from the default; apply() pushes the sheet into the shared resources at match start and
## restore() puts every touched property back to its default (leaving the room).

const TABS := ["Match", "Monster", "Survivor", "AI", "Experimental"]

## kind: pct (slider % of default) | secs (absolute seconds) | int (count) | choice | bool | seed
## min/max = slider ends; hmin/hmax (default = min/max) = hard caps the number box can type to.
## Item 43 ranges: pct 1..1000% (0 where 0 means off), time 1 s..24 h, counts 0..99 (keycards >= 1:
## the exit needs one). hacks_required is also capped at the panels actually active (World).
## res: rules | hunter | survivor | game (Game-side values, not a resource)
const SPEC := [
	{"id": "map", "tab": "Match", "label": "Map", "kind": "choice", "res": "game", "default": "airport"},
	{"id": "blood_moon", "tab": "Match", "label": "Blood Moon", "kind": "bool", "res": "game", "default": true},
	{"id": "time_limit", "tab": "Match", "label": "Time limit", "kind": "secs", "res": "rules", "props": ["round_time"], "min": 1, "max": 1800, "hmax": 86400, "unit": "s"},
	{"id": "keycards", "tab": "Match", "label": "Keycards", "kind": "int", "res": "rules", "props": ["active_keycards"], "min": 1, "max": 20, "hmax": 99},
	{"id": "panels", "tab": "Match", "label": "Hack panels", "kind": "int", "res": "rules", "props": ["active_panels"], "min": 0, "max": 20, "hmax": 99},
	{"id": "hacks", "tab": "Match", "label": "Hacks required", "kind": "int", "res": "rules", "props": ["hacks_required"], "min": 0, "max": 20, "hmax": 99},
	{"id": "breaker_mode", "tab": "Match", "label": "Breaker mode", "kind": "choice", "res": "rules", "props": ["breaker_mode"], "options": ["one_room", "per_breaker"]},
	{"id": "seed", "tab": "Match", "label": "Seed (0 = random)", "kind": "seed", "res": "game", "default": 0},

	{"id": "m_speed", "tab": "Monster", "label": "Speed", "kind": "pct", "res": "hunter", "props": ["base_speed", "momentum_start_speed", "momentum_max_speed", "dash_start_speed", "dash_peak_speed", "stoop_speed"], "min": 1, "max": 1000, "unit": "m/s"},
	{"id": "m_sprint", "tab": "Monster", "label": "Sprint speed", "kind": "pct", "res": "hunter", "props": ["sprint_speed"], "min": 1, "max": 1000, "unit": "m/s"},
	{"id": "m_stamina", "tab": "Monster", "label": "Stamina (sprint time)", "kind": "pct", "res": "hunter", "props": ["stamina_sprint_seconds"], "min": 1, "max": 1000, "unit": "s"},
	{"id": "m_dash_cd", "tab": "Monster", "label": "Dash cooldown", "kind": "pct", "res": "hunter", "props": ["dash_cooldown"], "min": 1, "max": 1000, "unit": "s"},
	{"id": "m_door_bust", "tab": "Monster", "label": "Door-bust speed threshold", "kind": "pct", "res": "hunter", "props": ["door_bust_speed_frac"], "min": 1, "max": 1000, "unit": "x sprint"},
	## detection: the night-vision light reaches further AND the light-based sight threshold drops
	{"id": "m_detect", "tab": "Monster", "label": "Detection range", "kind": "pct", "res": "hunter", "props": ["night_vision_range"], "inverse": ["visibility_threshold"], "min": 1, "max": 1000, "unit": "m"},
	{"id": "m_eye_glow", "tab": "Monster", "label": "Eye glow", "kind": "pct", "res": "hunter", "props": ["eye_glow_energy"], "min": 0, "max": 1000, "unit": ""},
	{"id": "m_look", "tab": "Monster", "label": "Look", "kind": "choice", "res": "game", "default": "Default", "options": ["Default", "Original", "Dark"]},

	{"id": "s_speed", "tab": "Survivor", "label": "Speed (walk + run)", "kind": "pct", "res": "survivor", "props": ["walk_speed", "walk_speed_max", "run_speed", "run_speed_max"], "min": 1, "max": 1000, "unit": "m/s"},
	{"id": "s_noise", "tab": "Survivor", "label": "Footstep noise", "kind": "pct", "res": "survivor", "props": ["walk_noise_radius", "run_noise_radius"], "min": 0, "max": 1000, "unit": "m"},
	{"id": "s_crouch", "tab": "Survivor", "label": "Crouch speed", "kind": "pct", "res": "survivor", "props": ["crouch_speed"], "min": 1, "max": 1000, "unit": "m/s"},

	{"id": "ai_learning", "tab": "AI", "label": "AI learns between rounds", "kind": "bool", "res": "game", "default": true},
]

## Curated experimental toggles (existing bools); exp_* bools are discovered automatically.
const EXPERIMENTAL := [
	{"res": "hunter", "prop": "momentum_ease_out", "label": "Monster momentum eases out"},
	{"res": "hunter", "prop": "dash_keeps_momentum", "label": "Dash keeps momentum"},
	{"res": "rules", "prop": "survivor_depth_fog", "label": "Survivor depth fog (haze)"},
	{"res": "rules", "prop": "survivor_volumetric_fog", "label": "Survivor volumetric fog (Forward+)"},
	{"res": "rules", "prop": "fp_show_legs", "label": "First-person legs"},
]

const MODES := {
	## Modes are slot layouts (+ rules later). 2v1 / 2v2 = more entries in "slots".
	"1v1": {"name": "1v1  (survivor vs monster)", "slots": [{"team": "survivor"}, {"team": "monster"}]},
}

var resources := {}
var entries: Array = []        # resolved SPEC + experimental: {id, tab, label, kind, ..., "def": value}
var _by_id := {}
var _base := {}                # "res:prop" -> default value captured on first load (before any apply)
var values := {}


func _init() -> void:
	resources = {
		"rules": load("res://balance/game_rules.tres"),
		"hunter": load("res://balance/hunter_stats.tres"),
		"survivor": load("res://balance/survivor_stats.tres"),
	}
	_capture_base()
	for e in SPEC:
		var d: Dictionary = (e as Dictionary).duplicate(true)
		d["def"] = _default_of(d)
		_add(d)
	for x in EXPERIMENTAL:
		_add_bool_exp(str(x["res"]), str(x["prop"]), str(x["label"]))
	for r in ["rules", "hunter", "survivor"]:
		var res: Resource = resources[r]
		if res == null:
			continue
		for p in res.get_property_list():
			var n := str(p["name"])
			if n.begins_with("exp_") and int(p["type"]) == TYPE_BOOL and (int(p["usage"]) & PROPERTY_USAGE_EDITOR):
				_add_bool_exp(r, n, n.trim_prefix("exp_").capitalize())
	reset_all()


func _add(d: Dictionary) -> void:
	if _by_id.has(d["id"]):
		return
	entries.append(d)
	_by_id[d["id"]] = d


func _add_bool_exp(r: String, prop: String, label: String) -> void:
	var res: Resource = resources.get(r)
	if res == null or not (prop in res):
		return
	_add({"id": "x_%s_%s" % [r, prop], "tab": "Experimental", "label": label, "kind": "bool", "res": r, "props": [prop], "def": bool(_base_val(r, prop))})


## Defaults are captured once per process from the resources as loaded from disk, so a match that
## applied a changed sheet can never become the next room's "default".
static var _captured := {}
func _capture_base() -> void:
	if _captured.is_empty():
		for r in resources:
			var res: Resource = resources[r]
			if res == null:
				continue
			for p in res.get_property_list():
				if int(p["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE:
					var v: Variant = res.get(p["name"])
					if v is Object:
						continue
					_captured["%s:%s" % [r, p["name"]]] = v
	_base = _captured


func _base_val(r: String, prop: String) -> Variant:
	return _base.get("%s:%s" % [r, prop])


func _default_of(d: Dictionary) -> Variant:
	match str(d["kind"]):
		"pct":
			return 100
		"secs":
			return int(round(float(_base_val(str(d["res"]), str(d["props"][0])))))
		"int", "choice":
			if d["res"] == "game":
				if d["id"] == "map":
					return "airport"
				return d["default"]
			return _base_val(str(d["res"]), str(d["props"][0]))
		"bool":
			if d["res"] == "game":
				return bool(d["default"])
			return bool(_base_val(str(d["res"]), str(d["props"][0])))
		"seed":
			return 0
	return null


func entry(id: String) -> Dictionary:
	return _by_id.get(id, {})


func tab_entries(tab: String) -> Array:
	return entries.filter(func(e: Dictionary) -> bool: return e["tab"] == tab)


func options_of(id: String) -> Array:
	var e := entry(id)
	if id == "map":
		return ["random"] + Array(Game.MAPS.keys())
	if id == "mode":
		return MODES.keys()
	return e.get("options", [])


func option_label(id: String, v: Variant) -> String:
	if id == "map":
		return "Random" if str(v) == "random" else Game.map_name(str(v)).get_slice(" (", 0)
	if id == "mode":
		return MODES.get(str(v), {}).get("name", str(v))
	return str(v)


func get_value(id: String) -> Variant:
	return values.get(id, entry(id).get("def"))


func default_of(id: String) -> Variant:
	return entry(id).get("def")


func is_changed(id: String) -> bool:
	return str(get_value(id)) != str(default_of(id))


func set_value(id: String, v: Variant) -> void:
	var e := entry(id)
	if e.is_empty():
		return
	match str(e["kind"]):
		"pct", "int", "secs":
			v = clampi(int(v), hard_min(id), hard_max(id))
		"bool":
			v = bool(v)
		"seed":
			v = maxi(0, int(v))
		"choice":
			v = str(v)
			if not options_of(id).has(v):
				return
	values[id] = v


func hard_min(id: String) -> int:
	var e := entry(id)
	return int(e.get("hmin", e.get("min", 0)))


func hard_max(id: String) -> int:
	var e := entry(id)
	return int(e.get("hmax", e.get("max", 9999)))


func reset(id: String) -> void:
	values[id] = default_of(id)


func reset_tab(tab: String) -> void:
	for e in tab_entries(tab):
		reset(e["id"])


func reset_all() -> void:
	values.clear()
	for e in entries:
		values[e["id"]] = e["def"]


func changes() -> Array:
	var out: Array = []
	for e in entries:
		if is_changed(e["id"]):
			out.append(e["id"])
	return out


## Human-readable value ("120%  (8.4 m/s)", "On", "Freight Depot").
func value_text(id: String, v: Variant = null) -> String:
	var e := entry(id)
	if v == null:
		v = get_value(id)
	match str(e.get("kind", "")):
		"pct":
			var base: float = float(_base_val(str(e["res"]), str(e["props"][0])))
			var actual := base * float(v) / 100.0
			return "%d%%  (%s %s)" % [int(v), _num(actual), e.get("unit", "")]
		"secs":
			return "%d s  (%d:%02d)" % [int(v), int(v) / 60, int(v) % 60] if int(v) < 3600 else "%d s  (%.1f h)" % [int(v), float(v) / 3600.0]
		"bool":
			return "On" if bool(v) else "Off"
		"seed":
			return "Random" if int(v) == 0 else str(v)
		"choice":
			return option_label(id, v)
	return str(v)


static func _num(f: float) -> String:
	return str(snappedf(f, 0.01)).trim_suffix(".0")


## "Monster: Speed 120% (was 100%)" lines for the counter popup and the loading screen.
func change_lines(vals: Dictionary = {}) -> PackedStringArray:
	var out: PackedStringArray = []
	var keep := values
	if not vals.is_empty():
		values = vals
	for id in changes():
		var e := entry(id)
		out.append("%s: %s  %s  (default %s)" % [e["tab"], e["label"], value_text(id), value_text(id, default_of(id))])
	values = keep
	return out


## Push the sheet into the shared balance resources (match start). AI timing stays at the
## resource defaults (the old Normal tier); there is no difficulty choice.
func apply() -> void:
	restore()
	for e in entries:
		var res: Resource = resources.get(e["res"])
		if res == null:
			continue
		var v: Variant = get_value(e["id"])
		match str(e["kind"]):
			"pct":
				var k := float(v) / 100.0
				for p in e["props"]:
					res.set(p, float(_base_val(e["res"], p)) * k)
				for p in e.get("inverse", []):
					res.set(p, float(_base_val(e["res"], p)) / maxf(0.05, k))
			"int":
				for p in e["props"]:
					res.set(p, int(v))
			"secs":
				for p in e["props"]:
					res.set(p, float(v))
			"choice", "bool":
				for p in e["props"]:
					res.set(p, v)
	var rules: Resource = resources["rules"]
	rules.set("hacks_required", mini(int(rules.get("hacks_required")), int(rules.get("active_panels"))))


## Every property the sheet can touch back to its captured default.
func restore() -> void:
	var touched := {"hunter": ["decision_interval", "ai_turn_rate_deg"], "survivor": ["think_interval", "repath_interval"], "rules": ["hacks_required"]}
	for e in entries:
		if e["res"] == "game":
			continue
		var l: Array = touched.get(e["res"], [])
		for p in e.get("props", []) + e.get("inverse", []):
			l.append(p)
		touched[e["res"]] = l
	for r in touched:
		var res: Resource = resources.get(r)
		if res == null:
			continue
		for p in touched[r]:
			var b: Variant = _base_val(r, p)
			if b != null:
				res.set(p, b)
