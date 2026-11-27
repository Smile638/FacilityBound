class_name BeltMotion
extends Node3D
## Moving belt for the sorter lines and conveyors: the roller seams slide along the belt and the
## bags ride it, dropping into the chute at the far end and coming back in at the start.
## Pure visuals (no collision, no nav effect). Only built in a rendered game: the editor and
## headless training workers keep the static seams / bags baked into the prop mesh.
## Local space = the prop's oriented space (belt runs along +X), see CoverKit._orient.

var run_length := 10.0  ## belt length the seams / bags travel
var speed := 0.6  ## m/s
var spacing := 0.9
var _seams: MultiMeshInstance3D
var _seam_y := 0.0
var _n_seams := 0
var _bags: Array[Dictionary] = []
var _t := 0.0


static func enabled() -> bool:
	return not Engine.is_editor_hint() and DisplayServer.get_name() != "headless"


## Replaces any previous belt under `prop` (rebuilds) and returns a fresh one oriented like the kit.
static func make(prop: Node3D, size: Vector3, p_length: float, p_speed: float) -> BeltMotion:
	var old := prop.get_node_or_null("_Belt")
	if old:
		prop.remove_child(old)
		old.queue_free()
	var b := BeltMotion.new()
	b.name = "_Belt"
	b.run_length = p_length
	b.speed = p_speed
	if size.z > size.x:
		b.rotation.y = PI * 0.5
	prop.add_child(b)  # runtime-only child (no owner): never saved into the scene
	return b


## Seam slats across the belt every `p_spacing` m (centre height y).
func seams(p_spacing: float, slat: Vector3, y: float, mat: Material) -> void:
	spacing = p_spacing
	_seam_y = y
	var bm := BoxMesh.new()
	bm.size = slat
	bm.material = mat
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = bm
	_n_seams = int(ceil(run_length / spacing)) + 1
	mm.instance_count = _n_seams
	_seams = MultiMeshInstance3D.new()
	_seams.multimesh = mm
	_seams.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_seams)
	_place_seams()


## A bag (box + optional handle) riding the belt; `bottom` = belt surface height.
func bag(bs: Vector3, x: float, bottom: float, z: float, rot_y: float, mat: Material, handle_mat: Material = null) -> void:
	var root := Node3D.new()
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = bs
	mi.mesh = bm
	mi.material_override = mat
	mi.position.y = bs.y * 0.5
	root.add_child(mi)
	if handle_mat:
		var h := MeshInstance3D.new()
		var hm := BoxMesh.new()
		hm.size = Vector3(0.16, 0.05, 0.03)
		h.mesh = hm
		h.material_override = handle_mat
		h.position.y = bs.y + 0.025
		root.add_child(h)
	root.rotation.y = rot_y
	add_child(root)
	_bags.append({"node": root, "x": x, "y": bottom, "z": z})
	_place_bag(_bags[-1])


func _process(delta: float) -> void:
	_t += delta
	if _seams:
		_place_seams()
	for b in _bags:
		b.x += speed * delta
		if b.x > run_length * 0.5 + 0.35:
			b.x = -run_length * 0.5 - 0.35
		_place_bag(b)


const DROP := 0.35  ## shrink / grow distance at the belt ends (falls into / comes out of the chute)


func _place_bag(b: Dictionary) -> void:
	var half := run_length * 0.5
	var x: float = b.x
	var k := clampf(minf(half + DROP - x, x + half + DROP) / DROP, 0.0, 1.0)
	var n: Node3D = b.node
	n.visible = k > 0.02
	n.scale = Vector3.ONE * maxf(0.02, k)
	n.position = Vector3(clampf(x, -half, half), float(b.y) - (1.0 - k) * 0.15, b.z)


func _place_seams() -> void:
	var mm := _seams.multimesh
	var half := run_length * 0.5
	var o := fmod(_t * speed, spacing)
	for i in _n_seams:
		var x := -half + o + float(i) * spacing
		var tr := Transform3D(Basis(), Vector3(x, _seam_y, 0))
		if x > half:
			tr = Transform3D(Basis.from_scale(Vector3.ONE * 0.001), Vector3(0, _seam_y, 0))
		mm.set_instance_transform(i, tr)
