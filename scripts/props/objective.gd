@tool
class_name Objective
extends Node3D
## One script for Breaker.tscn, Keycard.tscn and HackPanel.tscn.
##  - breaker : always known; restores power (brightens the map for the survivor).
##  - keycard : hidden; World makes `rules.active_keycards` of the placed spots live; works without power.
##  - panel   : hidden; World makes `rules.active_panels` live; needs power; slow, faint noise,
##              and the survivor is exposed (visible from far) while hacking.
## Empty (inactive) spots stay in the map so the AI survivor has to search them.

enum Kind { BREAKER, KEYCARD, PANEL }

@export var kind: Kind = Kind.PANEL
@export var props: PropStats = preload("res://balance/prop_stats.tres")
## Can World pick this spot as live? (uncheck to disable a spot without deleting it)
@export var can_be_active := true
## Breakers only: the power room this spot belongs to ("" = a fixed breaker, always live). World
## picks which rooms / spots are live each match (GameRules.breaker_mode); room breakers start
## unknown and have to be found like keycards (the live room's lights are on).
@export var room := ""
@export_group("Look")
@export var keycard_spin_speed := 1.5
@export var powered_color := Color(0.2, 0.9, 1.0)
@export var unpowered_color := Color(0.25, 0.25, 0.3)
@export var done_color := Color(0.3, 1.0, 0.4)

var world: Node = null
var active := true
var done := false
var discovered := false
var being_used := false
var _noise_acc := 0.0


func _ready() -> void:
	add_to_group("objectives")
	if not Engine.is_editor_hint():
		add_to_group("interactables")
	discovered = kind == Kind.BREAKER
	_dress()


## Detail pass (same texture/detail level as the doors): textured bodies, bolts, labels, cables.
## Built at load into runtime-only children of Visual, so it shows/hides with the item.
func _dress() -> void:
	var vis := get_node_or_null("Visual") as Node3D
	if vis == null:
		return
	var steel := MeshKit.mat("map_steel_dark")
	var panel := MeshKit.mat("map_metal_panel")
	var kit := MeshKit.new()
	match kind:
		Kind.BREAKER:
			var cab := vis.get_node_or_null("Cabinet") as MeshInstance3D
			if cab:
				cab.material_override = MeshKit.tinted("map_metal_panel", Color(1.0, 0.95, 0.55))
			kit.box(Vector3(1.04, 0.06, 0.54), Vector3(0, 1.83, 0), steel)  # lid
			kit.box(Vector3(1.1, 0.08, 0.6), Vector3(0, 0.04, 0), steel)  # plinth
			for x in [-0.46, 0.46]:
				kit.box(Vector3(0.04, 1.5, 0.03), Vector3(x, 0.95, -0.26), steel)  # door hinges / edge strips
			kit.box_uv(Vector3(0.36, 0.22, 0.01), Vector3(0.18, 0.62, -0.26), MeshKit.mat("map_sign_board"))  # warning plate
			kit.box(Vector3(0.3, 0.06, 0.01), Vector3(0.18, 0.75, -0.262), MeshKit.flat(Color(0.95, 0.7, 0.05), 0.5))  # hazard stripe
			if Engine.is_editor_hint():
				kit.box(Vector3(0.08, 0.12, 0.06), Vector3(0.25, 1.1, -0.36), MeshKit.flat(Color(0.6, 0.08, 0.05), 0.5))  # lever handle
			else:
				# animated lever: down = off, cranked up while restoring, stays up once done
				var lever := Node3D.new()
				lever.name = "_Lever"
				lever.position = Vector3(0.25, 1.02, -0.3)
				var lk := MeshKit.new()
				lk.box(Vector3(0.1, 0.06, 0.08), Vector3(0, 0, -0.02), steel)  # pivot boss
				lk.box(Vector3(0.035, 0.035, 0.16), Vector3(0, 0, -0.1), steel)  # arm
				lk.box(Vector3(0.08, 0.12, 0.06), Vector3(0, 0.03, -0.19), MeshKit.flat(Color(0.6, 0.08, 0.05), 0.5))  # handle
				var lm := MeshInstance3D.new()
				lm.mesh = lk.commit()
				lever.add_child(lm)
				vis.add_child(lever)
			# conduit up to the ceiling
			kit.cyl(0.05, 0.05, 4.2, Vector3(-0.3, 1.86 + 2.1, 0.1), steel)
			kit.cyl(0.07, 0.07, 0.12, Vector3(-0.3, 1.9, 0.1), steel)
		Kind.KEYCARD:
			var ped := vis.get_node_or_null("Pedestal") as MeshInstance3D
			if ped:
				ped.material_override = steel
			kit.cyl(0.42, 0.45, 0.06, Vector3(0, 0.03, 0), panel)  # base plate
			kit.cyl(0.31, 0.31, 0.04, Vector3(0, 0.62, 0), MeshKit.flat(Color(0.95, 0.7, 0.05), 0.5))  # hazard ring
			kit.cyl(0.27, 0.25, 0.04, Vector3(0, 0.82, 0), panel)  # top cap
			for k in 6:
				var a := TAU * k / 6.0
				kit.box(Vector3(0.03, 0.03, 0.03), Vector3(cos(a) * 0.38, 0.07, sin(a) * 0.38), MeshKit.flat(Color(0.6, 0.6, 0.62), 0.3, 0.9))  # bolts
		Kind.PANEL:
			for n in ["Stand", "Frame"]:
				var mi := vis.get_node_or_null(n) as MeshInstance3D
				if mi:
					mi.material_override = steel
			kit.box(Vector3(0.6, 0.05, 0.45), Vector3(0, 0.025, 0), panel)  # base plate
			kit.box(Vector3(1.06, 0.06, 0.18), Vector3(0, 1.8, 0), panel)  # hood
			kit.box(Vector3(0.84, 0.03, 0.02), Vector3(0, 1.69, 0.085), panel)  # bezel top
			kit.box(Vector3(0.84, 0.03, 0.02), Vector3(0, 1.11, 0.085), panel)  # bezel bottom
			kit.box(Vector3(0.3, 0.12, 0.1), Vector3(0, 0.98, 0.1), steel, Vector3(-0.5, 0, 0))  # keypad
			for i in 3:
				for j in 4:
					kit.box(Vector3(0.05, 0.02, 0.04), Vector3(-0.09 + j * 0.06, 1.0 + i * 0.03, 0.15 - i * 0.02), MeshKit.flat(Color(0.7, 0.7, 0.68), 0.6))
			for i in 4:
				kit.box(Vector3(0.02, 0.04, 0.11), Vector3(0.505, 1.25 + i * 0.1, 0.0), MeshKit.flat(Color(0.03, 0.03, 0.03), 0.9))  # side vents
			kit.cyl(0.03, 0.03, 1.1, Vector3(0.08, 0.55, -0.12), MeshKit.flat(Color(0.05, 0.05, 0.05), 0.9))  # cable down to the floor
	var d := MeshInstance3D.new()
	d.name = "_Dress"
	d.mesh = kit.commit()
	vis.add_child(d)
	if kind == Kind.KEYCARD and not Engine.is_editor_hint():
		# only the card + its screen spin; the pedestal stays put
		var spin := Node3D.new()
		spin.name = "_Spin"
		vis.add_child(spin)
		for n in ["Card", "Screen"]:
			var c := vis.get_node_or_null(n)
			if c:
				c.reparent(spin)


func kind_name() -> String:
	return ["breaker", "keycard", "panel"][kind]


func is_hidden_kind() -> bool:
	return kind != Kind.BREAKER or room != ""


func interact_point() -> Vector3:
	return global_position


func interact_range() -> float:
	return props.objective_interact_range


func can_interact(a: Node) -> bool:
	return interact_block_reason(a) == ""


func interact_block_reason(a: Node) -> String:
	if not (a is Survivor):
		return "Survivor objective"
	if not active or done:
		return "Nothing here"
	match kind:
		Kind.BREAKER:
			if world.power_on:
				return "Power already on"
		Kind.KEYCARD:
			if a.has_keycard:
				return "Already have keycard"
		Kind.PANEL:
			if not world.power_on:
				return "Panel dead: restore power first"
	return ""


func interact_label(_a: Node) -> String:
	match kind:
		Kind.BREAKER: return "Restore breaker"
		Kind.KEYCARD: return "Take keycard"
		Kind.PANEL: return "Hack panel (slow, exposed)"
	return ""


func interact_duration(_a: Node) -> float:
	match kind:
		Kind.BREAKER: return props.breaker_time
		Kind.KEYCARD: return props.keycard_pickup_time
		Kind.PANEL: return props.hack_time
	return 1.0


func interact_tick(a: Node, delta: float) -> void:
	being_used = true
	_noise_acc += delta
	match kind:
		Kind.PANEL:
			if _noise_acc >= props.hack_noise_interval:
				_noise_acc = 0.0
				SoundBus.emit_sound(global_position, props.hack_noise_radius, "hack", a)
		Kind.BREAKER:
			if _noise_acc >= props.breaker_hum_interval:
				_noise_acc = 0.0
				SoundBus.emit_sound(global_position, props.breaker_hum_radius, "breaker", a)


func interact_complete(a: Node) -> void:
	being_used = false
	_noise_acc = 0.0
	match kind:
		Kind.BREAKER:
			done = true
			SoundBus.emit_sound(global_position, props.breaker_clunk_radius, "breaker", a)
			world.restore_power(self)
		Kind.KEYCARD:
			done = true
			a.has_keycard = true
			world.on_keycard_taken(self)
		Kind.PANEL:
			done = true
			SoundBus.emit_sound(global_position, props.hack_complete_noise_radius, "hack", a)
			world.on_panel_hacked(self)


var _anim_t := 0.0
var _used_vis := false  # being_used as of the last frame (visual feedback only)


func _process(_delta: float) -> void:
	if Engine.is_editor_hint() or world == null:
		return
	_anim_t += _delta
	var vis := get_node_or_null("Visual") as Node3D
	var using := being_used or _used_vis
	_used_vis = being_used
	if vis:
		# live items always exist and are drawn at any distance (no range/discovery toggle); in the
		# dark they are simply too dark to make out until a light or the fog lets you see them
		vis.visible = active and not (kind == Kind.KEYCARD and done)
		if kind == Kind.KEYCARD:
			var spin := vis.get_node_or_null("_Spin") as Node3D
			(spin if spin else vis).rotate_y(_delta * keycard_spin_speed)
			if spin:  # gentle hover bob (visual only; the pickup point is the objective itself)
				spin.position.y = sin(_anim_t * 2.2) * 0.035
		elif kind == Kind.BREAKER:
			var lever := vis.get_node_or_null("_Lever") as Node3D
			if lever:
				var want := 1.05 if done else (0.35 + 0.35 * absf(sin(_anim_t * 6.0)) if using else -0.55)
				lever.rotation.x = lerpf(lever.rotation.x, want, clampf(_delta * 10.0, 0.0, 1.0))
	var screen := get_node_or_null("Visual/Screen") as MeshInstance3D
	if screen == null:
		screen = get_node_or_null("Visual/_Spin/Screen") as MeshInstance3D
	if screen:
		var col := done_color if done else (powered_color if world.power_on else unpowered_color)
		var mat := screen.get_surface_override_material(0) as StandardMaterial3D
		if mat == null:
			mat = StandardMaterial3D.new()
			mat.emission_enabled = true
			screen.set_surface_override_material(0, mat)
		var energy := 2.0 if world.power_on else 0.0
		if kind == Kind.PANEL and world.power_on and not done:
			if using:
				# hacking: fast data flicker between cyan and amber + pulse
				var f := absf(sin(_anim_t * 23.0)) * absf(sin(_anim_t * 7.3 + 1.0))
				col = powered_color.lerp(Color(1.0, 0.7, 0.15), 0.6 if f > 0.55 else 0.0)
				energy = 1.6 + 2.2 * f
			else:
				energy = 1.7 + 0.3 * sin(_anim_t * 2.0)  # idle standby breathing
		elif done and kind == Kind.PANEL:
			energy = 2.0 + 0.6 * maxf(0.0, sin(_anim_t * 3.0))
		mat.albedo_color = col
		mat.emission = col
		mat.emission_energy_multiplier = energy
	var glow := get_node_or_null("Glow") as OmniLight3D
	if glow:
		glow.visible = kind == Kind.PANEL and active and world.power_on and (using or done) and vis != null and vis.visible
	being_used = false


## Whether the player's side "knows" about this item (HUD markers / announcements). Rendering
## no longer depends on it - see _process.
func visible_to_player() -> bool:
	if Game.reveal_all or Game.is_spectate():
		return active
	if kind == Kind.BREAKER and room == "":
		return true
	if not active:
		return false
	if Game.player_is_survivor():
		return discovered
	# a human hunter only spots panels while they are being hacked or already hacked
	return kind == Kind.PANEL and (being_used or done)
