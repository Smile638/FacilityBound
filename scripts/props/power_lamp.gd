@tool
class_name PowerLamp
extends Node3D
## Hanging ceiling lamp (PowerLamp.tscn). The fixture (steel housing, diffuser, hanging rods up
## to the ceiling) is always there; the child "Light" (group power_lights, toggled by World when
## the breaker restores power) carries the light and the bright diffuser glow.

enum Mount { CEILING, POLE }

## CEILING: hangs on rods up to the ceiling. POLE: free-standing apron light (outdoors).
@export var mount: Mount = Mount.CEILING:
	set(v):
		mount = v
		_rebuild()
## Rods up to the ceiling; <= 0 = auto (reach `ceiling_y` from where the lamp hangs).
@export var rod_length := -1.0:
	set(v):
		rod_length = v
		_rebuild()
@export var fixture_length := 1.2
@export var ceiling_y := 6.0


func _ready() -> void:
	if mount == Mount.POLE:
		add_to_group("nav_blocker")  # the pole's cell is solid for the AI
	_rebuild()


## Footprint of the pole + footing (only used for POLE lamps, as a nav blocker).
func get_world_rect() -> Rect2:
	# the whole 2 m nav cell the pole stands in (a 0.7 m rect could miss every cell centre, leaving
	# an invisible-to-nav pole the AIs walked into)
	var p := global_position + global_basis * Vector3(0, 0, -0.45)
	var c := Vector2(floorf(p.x / 2.0) * 2.0 + 1.0, floorf(p.z / 2.0) * 2.0 + 1.0)
	return Rect2(c - Vector2(0.6, 0.6), Vector2(1.2, 1.2))


func _rt(parent: Node, node_name: String) -> MeshInstance3D:
	var d := parent.get_node_or_null(node_name) as MeshInstance3D
	if d == null:
		d = MeshInstance3D.new()
		d.name = node_name
		parent.add_child(d)  # runtime-only (no owner)
	return d


func _rebuild() -> void:
	if not is_inside_tree():
		return
	var steel := MeshKit.mat("map_steel_dark")
	var L := fixture_length
	var kit := MeshKit.new()
	kit.box(Vector3(L, 0.1, 0.34), Vector3(0, 0.2, 0), steel)  # housing
	kit.box(Vector3(L + 0.04, 0.03, 0.38), Vector3(0, 0.15, 0), MeshKit.mat("map_metal_panel"))  # lip
	kit.box(Vector3(L - 0.08, 0.02, 0.28), Vector3(0, 0.135, 0), MeshKit.flat(Color(0.55, 0.55, 0.5), 0.4))  # unlit diffuser
	for x in [-L * 0.25, L * 0.25]:  # louvres
		kit.box(Vector3(0.02, 0.04, 0.3), Vector3(x, 0.12, 0), steel)
	if mount == Mount.CEILING:
		var rl := rod_length if rod_length > 0.0 else maxf(0.1, ceiling_y - position.y - 0.2)
		for x in [-L * 0.4, L * 0.4]:
			kit.box(Vector3(0.025, rl, 0.025), Vector3(x, 0.25 + rl * 0.5, 0), steel)  # hanging rods
		kit.box(Vector3(0.012, rl * 0.98, 0.012), Vector3(0.05, 0.25 + rl * 0.49, 0.05), MeshKit.flat(Color(0.05, 0.05, 0.05), 0.9))  # cable
	else:
		# pole from the ground (fixture origin is `position.y` above the floor), arm over to the fixture
		var gy := -position.y
		var pole_h := -gy + 0.6
		var yel := MeshKit.mat("map_steel_yellow")
		kit.cyl(0.07, 0.09, pole_h, Vector3(0, gy + pole_h * 0.5, -0.45), yel)
		kit.box(Vector3(0.12, 0.08, 0.5), Vector3(0, 0.3, -0.22), steel)  # arm
		kit.cyl(0.25, 0.3, 0.12, Vector3(0, gy + 0.06, -0.45), MeshKit.mat("map_steel_dark"))  # base plate
		kit.box(Vector3(0.55, 0.42, 0.55), Vector3(0, gy + 0.21, -0.45), MeshKit.tinted("map_wall", Color(0.8, 0.8, 0.8)))  # concrete footing
		if get_node_or_null("_PoleBody") == null and not Engine.is_editor_hint():
			var body := StaticBody3D.new()
			body.name = "_PoleBody"
			body.collision_layer = 1
			body.collision_mask = 0
			var cs := CollisionShape3D.new()
			var sh := CylinderShape3D.new()
			sh.radius = 0.3
			sh.height = pole_h
			cs.shape = sh
			cs.position = Vector3(0, gy + pole_h * 0.5, -0.45)
			body.add_child(cs)
			add_child(body)
	var fx := _rt(self, "_Detail")
	fx.mesh = kit.commit()
	var light := get_node_or_null("Light") as Node3D
	if light:
		var gk := MeshKit.new()
		gk.box(Vector3(L - 0.1, 0.02, 0.26), Vector3(0, 0.125, 0), MeshKit.flat(Color(1, 0.93, 0.78), 0.4, 0.0, 3.0))
		var g := _rt(light, "_Glow")
		g.mesh = gk.commit()
		g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


# ------------------------------------------------------------------ flicker (visual only)
# Fluorescent strike when the power comes on (staggered per lamp), and a few "tired" tubes that
# stutter now and then. Only the rendered light energy / diffuser glow change: the AI's light
# model reads the lamp's base_energy meta + world.power_on (Hunter._light_energy), so gameplay
# visibility is untouched. Not run in the editor or headless.
var _was_on := false
var _on_t := 0.0
var _e0 := 0.0
var _next_stutter := 0.0
var _faulty := false
var _steady := false


func _process(delta: float) -> void:
	if Engine.is_editor_hint() or DisplayServer.get_name() == "headless":
		set_process(false)
		return
	var light := get_node_or_null("Light") as Light3D
	if light == null:
		set_process(false)
		return
	if not light.visible:
		if _was_on:
			light.light_energy = _e0
		_was_on = false
		_steady = false
		return
	var h := absi(hash(get_path()))
	if not _was_on:
		_was_on = true
		_on_t = 0.0
		_e0 = light.light_energy
		_faulty = h % 6 == 0
		_next_stutter = 4.0 + float(h % 900) / 100.0
	_on_t += delta
	var f := 1.0
	var delay := float(h % 60) / 100.0  # 0..0.6 s stagger across the hall
	var strike := 0.75
	if _on_t < delay:
		f = 0.0
	elif _on_t < delay + strike:
		var u := (_on_t - delay) * 18.0
		f = 1.0 if fmod(u + float(h % 7), 3.0) > 1.6 + sin(u * 0.7) * 0.8 else 0.08
	elif _faulty:
		if _on_t > _next_stutter:
			var k := _on_t - _next_stutter
			if k < 0.35:
				f = 0.15 if fmod(k * 24.0, 2.0) < 1.0 else 0.9
			else:
				_next_stutter = _on_t + 5.0 + float((h + int(_on_t)) % 1000) / 100.0
		else:
			f = 0.93 + 0.07 * sin(_on_t * 37.0)  # slight hum shimmer
	else:
		# healthy lamps: steady after the strike (World may re-set the energy on a view refresh)
		if not _steady:
			_steady = true
			light.light_energy = _e0
			var g0 := light.get_node_or_null("_Glow") as Node3D
			if g0:
				g0.visible = true
		return
	light.light_energy = _e0 * f
	var g := light.get_node_or_null("_Glow") as Node3D
	if g:
		g.visible = f > 0.5
