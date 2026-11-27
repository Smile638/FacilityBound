class_name CeilingVent
extends Node3D
## Runtime-placed ceiling grate. Hunters hold Interact to climb in (~2 s). Never blocks survivors.

var network
var index := 0
var ceiling := 3.2
var _grate: MeshInstance3D
var _mat: StandardMaterial3D
var _warn := 0.0


func _ready() -> void:
	add_to_group("interactables")
	add_to_group("ceiling_vents")
	_mat = StandardMaterial3D.new()
	_mat.albedo_color = Color(0.18, 0.16, 0.16)
	_mat.metallic = 0.7
	_mat.roughness = 0.4
	_mat.emission_enabled = true
	_mat.emission = Color(0.7, 0.08, 0.06)
	_mat.emission_energy_multiplier = 0.0
	var box := BoxMesh.new()
	box.size = Vector3(1.35, 0.08, 1.35)
	_grate = MeshInstance3D.new()
	_grate.mesh = box
	_grate.material_override = _mat
	_grate.position = Vector3(0, 0, 0)
	add_child(_grate)
	var bars := BoxMesh.new()
	bars.size = Vector3(1.2, 0.04, 0.08)
	for i in 4:
		var b := MeshInstance3D.new()
		b.mesh = bars
		b.material_override = _mat
		b.position = Vector3(0, -0.04, -0.45 + i * 0.3)
		add_child(b)


func _process(delta: float) -> void:
	if _warn > 0.0:
		_warn = maxf(0.0, _warn - delta)
		_mat.emission_energy_multiplier = 2.4 * (_warn / 0.4) * (0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.04))
	else:
		_mat.emission_energy_multiplier = 0.0


func warn(secs: float) -> void:
	_warn = maxf(_warn, secs)


func floor_point() -> Vector3:
	return Vector3(global_position.x, 0.0, global_position.z)


func interact_point() -> Vector3:
	return floor_point()


## Horizontal (XZ) distance to the floor point under the grate. The climb lifts the
## hunter toward the ceiling, so a 3D distance would leave range mid-climb and abort it.
func interact_distance(from: Vector3) -> float:
	var fp := floor_point()
	return Vector2(from.x - fp.x, from.z - fp.z).length()


func interact_range() -> float:
	var hs = _hunter_stats()
	return hs.duct_enter_range if hs else 1.8


func can_interact(a: Node) -> bool:
	if not (a is Hunter):
		return false
	var h: Hunter = a
	return h.can_enter_duct() and interact_distance(h.global_position) <= interact_range()


func interact_block_reason(a: Node) -> String:
	if a is Hunter:
		return "" if can_interact(a) else "duct not ready"
	return ""


func interact_label(_a: Node) -> String:
	return "Climb into duct"


func interact_duration(a: Node) -> float:
	var hs = _hunter_stats()
	return hs.duct_entry_time if hs else 2.0


func interact_tick(a: Node, _delta: float) -> void:
	if a.has_method("begin_duct_entry"):
		a.begin_duct_entry(self)


func interact_complete(a: Node) -> void:
	if a.has_method("finish_duct_entry"):
		a.finish_duct_entry(self)


func _hunter_stats():
	if network and network.world and not network.world.hunters.is_empty() and network.world.hunters[0].stats:
		return network.world.hunters[0].stats
	return null
