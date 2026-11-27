@tool
class_name PowerRoom
extends Node3D
## A dedicated breaker / power room (Freight Depot, item 32). Placed by tools/gen_freight_depot.py
## at the room's centre; `size` is the room's floor (m). Breaker spots in the room carry the same
## `room` id (Objective.room). World picks the live room(s) each match (GameRules.breaker_mode):
##  live    : amber emergency lights + a slow red rotating beacon over the door side, switchgear hum
##            glow; after the breaker is thrown the room goes to full white work light.
##  dead    : everything off - the room stays dark (its switchgear is still there to hide behind).
## Pure visuals + lights; the room's walls / props / crawl spaces are normal map nodes.

@export var room_id := "A"
@export var size := Vector2(12, 14):
	set(v):
		size = v
		_rebuild()
@export var ceiling_y := 6.0
@export var emergency_color := Color(1.0, 0.55, 0.18)
@export var emergency_energy := 1.6
@export var work_color := Color(0.95, 0.97, 1.0)
@export var work_energy := 2.4

var live := true
var powered := false
var _lights: Array[OmniLight3D] = []
var _beacon: SpotLight3D = null
var _beacon_mesh: MeshInstance3D = null
var _glows: Array[MeshInstance3D] = []
var _t := 0.0


func _ready() -> void:
	add_to_group("power_rooms")
	_rebuild()


func _rebuild() -> void:
	if not is_inside_tree():
		return
	for c in get_children():
		if c.name.begins_with("_"):
			c.free()
	_lights.clear()
	_glows.clear()
	# two emergency lights along the long axis, under the ceiling
	var long_x := size.x >= size.y
	for k in [-0.28, 0.28]:
		var l := OmniLight3D.new()
		l.name = "_Emergency%d" % _lights.size()
		l.position = Vector3(size.x * k if long_x else 0.0, ceiling_y - 1.2, 0.0 if long_x else size.y * k)
		l.omni_range = maxf(size.x, size.y) * 0.75
		l.omni_attenuation = 1.4
		l.shadow_enabled = false
		add_child(l)
		_lights.append(l)
		# the fitting: a small caged bulkhead lamp
		var mi := MeshInstance3D.new()
		mi.name = "_Fitting%d" % _glows.size()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.5, 0.18, 0.3)
		mi.mesh = bm
		mi.position = l.position + Vector3(0, 0.25, 0)
		var m := StandardMaterial3D.new()
		m.emission_enabled = true
		mi.material_override = m
		add_child(mi)
		_glows.append(mi)
	# rotating beacon
	_beacon = SpotLight3D.new()
	_beacon.name = "_Beacon"
	_beacon.position = Vector3(0, ceiling_y - 0.6, 0)
	_beacon.spot_range = maxf(size.x, size.y) * 0.9
	_beacon.spot_angle = 28.0
	_beacon.light_color = Color(1.0, 0.12, 0.08)
	_beacon.light_energy = 3.0
	add_child(_beacon)
	_beacon_mesh = MeshInstance3D.new()
	_beacon_mesh.name = "_BeaconDome"
	var sm := SphereMesh.new()
	sm.radius = 0.16
	sm.height = 0.22
	_beacon_mesh.mesh = sm
	_beacon_mesh.position = _beacon.position + Vector3(0, 0.12, 0)
	var bmat := StandardMaterial3D.new()
	bmat.albedo_color = Color(0.6, 0.05, 0.03)
	bmat.emission_enabled = true
	bmat.emission = Color(1.0, 0.1, 0.05)
	_beacon_mesh.material_override = bmat
	add_child(_beacon_mesh)
	_apply()


func set_active(on: bool) -> void:
	live = on
	_apply()


func set_powered(on: bool) -> void:
	powered = on
	_apply()


func _apply() -> void:
	var on := live or Engine.is_editor_hint()
	for l in _lights:
		l.visible = on
		l.light_color = work_color if powered else emergency_color
		l.light_energy = work_energy if powered else emergency_energy
	for g in _glows:
		var m := g.material_override as StandardMaterial3D
		if m:
			m.albedo_color = Color(0.2, 0.2, 0.2) if not on else (work_color if powered else emergency_color)
			m.emission = m.albedo_color
			m.emission_energy_multiplier = 0.0 if not on else 2.0
	if _beacon:
		_beacon.visible = on and not powered
	if _beacon_mesh:
		var bm := _beacon_mesh.material_override as StandardMaterial3D
		if bm:
			bm.emission_energy_multiplier = 3.0 if on and not powered else 0.0


func _process(delta: float) -> void:
	if _beacon == null or not _beacon.visible:
		return
	_t += delta
	_beacon.rotation = Vector3(deg_to_rad(-35.0), _t * 2.4, 0)
