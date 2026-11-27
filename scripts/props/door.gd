@tool
class_name Door
extends StaticBody3D
## One script for the three door prefabs (BoardedDoor.tscn, KeycardDoor.tscn, Exit.tscn):
##  - boarded: sealed at start; survivor smashes loudly, hunter re-boards.
##  - keycard: needs power + keycard; survivor opens/closes (shortcuts, stash rooms);
##             hunter can slowly pry it open (stays broken open).
##  - exit   : needs power + keycard + required hacks; opening it = escape.
## Timings and noise come from `props` (res://balance/prop_stats.tres).
## Motion (props "Door Motion"): keycard doors split down the middle and slide sideways into the
## wall pockets (hiss); exits are roll-up shutters that rumble up into their header housing;
## boarded doors keep the smash / splinter / re-board planks. The keycard leaves carry their own
## collision, so bodies and sight are blocked by where the leaves really are; the AI waits while a
## door it may pass is still sliding (is_moving_blocked()).
## Every doorway gets a framed header (jambs, architrave trim, header beam, sign/beacon or shutter
## housing) at the same texture/detail level as the door, built from the prefab's Header node.

enum Kind { BOARDED, KEYCARD, EXIT }

@export var kind: Kind = Kind.BOARDED:
	set(v):
		kind = v
		_apply_state()
## Footprint (x, z) and height in metres. Origin = centre of the footprint at floor level.
@export var size := Vector3(4, 3.2, 2):
	set(v):
		size = v
		_rebuild()
@export var exit_name := "N":
	set(v):
		exit_name = v
		_apply_state()
@export var props: PropStats = preload("res://balance/prop_stats.tres")

@export_group("Materials")
## Each one is a StandardMaterial3D in res://art/materials/ - open it to tweak textures/colours.
@export var plank_material: Material = preload("res://art/materials/door_plank.tres")
@export var splintered_material: Material = preload("res://art/materials/door_plank_splintered.tres")
@export var backing_material: Material = preload("res://art/materials/door_boarded_backing.tres")
@export var security_material: Material = preload("res://art/materials/door_security_metal.tres")
@export var exit_material: Material = preload("res://art/materials/door_exit_metal.tres")
@export var frame_material: Material = preload("res://art/materials/door_frame_metal.tres")
@export var reader_material: Material = preload("res://art/materials/door_reader.tres")
@export var lintel_material: Material = preload("res://art/materials/door_lintel.tres")
@export var shutter_material: Material = preload("res://art/materials/door_exit_shutter.tres")

@export_group("Look")
## Height of the wall above the doorway (fills the gap up to the wall tops).
@export var lintel_top := 6.0
## Thickness of the door leaf / plank layer (the doorway itself is the full footprint).
@export var leaf_thickness := 0.22
@export_range(2, 10) var plank_count := 5
@export var plank_height := 0.34
@export var sign_font_size := 190
## Card readers sit on the wall this far beside the opening (centre of the reader).
@export var reader_offset := 0.42

@export_group("Colors")
@export var lamp_off_color := Color(1.0, 0.12, 0.08)
@export var lamp_on_color := Color(0.15, 1.0, 0.3)
@export var lamp_unpowered_color := Color(0.25, 0.05, 0.04)
@export var sign_color := Color(0.25, 1.0, 0.45)
@export var sign_open_color := Color(0.6, 1.0, 0.7)

var cells: Array[Vector2i] = []
var world: Node = null
var sealed := true
var is_open := false
var broken := false
## Boarded (wooden) door the monster charged through: open (both sides pass) until the monster
## re-boards / closes it again; then it is a normal sealed wooden door (bustable again).
var busted := false
var busts := 0
## Times the survivor went through this doorway while it was open (AI: worth closing?).
var survivor_passes := 0
var _surv_inside := false
var _noise_acc := 0.0
## 0 = closed, 1 = fully open (keycard leaves in their pockets / shutter rolled up).
var open_amount := 0.0
var _strain := 0.0
var _strain_t := -10.0
var _leaf_shapes: Array[CollisionShape3D] = []
var _plank_nodes: Array[MeshInstance3D] = []
var _stub_nodes: Array[MeshInstance3D] = []


func _ready() -> void:
	add_to_group("doors")
	collision_layer = 4
	collision_mask = 0
	sealed = kind == Kind.BOARDED
	_rebuild()
	if not Engine.is_editor_hint():
		add_to_group("interactables")


func kind_name() -> String:
	return ["boarded", "keycard", "exit"][kind]


func get_world_rect() -> Rect2:
	return Rect2(Vector2(global_position.x - size.x * 0.5, global_position.z - size.z * 0.5), Vector2(size.x, size.z))


## Width across the doorway and depth through it (the pivot is rotated for doors in N-S walls).
func _span() -> Vector2:
	return Vector2(maxf(size.x, size.z), minf(size.x, size.z))


func _mi(path: String) -> MeshInstance3D:
	return get_node_or_null(path) as MeshInstance3D


func _box(node: MeshInstance3D, sz: Vector3, mat: Material, pos: Vector3) -> void:
	if node == null:
		return
	var bm := BoxMesh.new()
	bm.size = sz
	node.mesh = bm
	node.material_override = mat
	node.position = pos


func _rebuild() -> void:
	if not is_inside_tree():
		return
	var shape_node := get_node_or_null("CollisionShape3D") as CollisionShape3D
	if shape_node:
		var bs := BoxShape3D.new()
		bs.size = size
		shape_node.shape = bs
		shape_node.position = Vector3(0, size.y * 0.5, 0)
	var sp := _span()
	var w := sp.x
	var dpt := sp.y
	var h := size.y
	var t := leaf_thickness
	var pivot := get_node_or_null("Pivot") as Node3D
	if pivot:
		pivot.rotation = Vector3(0, PI * 0.5 if size.z > size.x else 0.0, 0)
	var metal := kind != Kind.BOARDED
	# leaf / backing slab
	_box(_mi("Pivot/Visual"), Vector3(w - 0.04, h, t), frame_material if metal else backing_material, Vector3(0, h * 0.5, 0))
	# printed faces (front reads correctly from both sides)
	for side in [1.0, -1.0]:
		var face := _mi("Pivot/FaceFront" if side > 0 else "Pivot/FaceBack")
		if face:
			var qm := QuadMesh.new()
			qm.size = Vector2(w - 0.1, h - 0.05)
			face.mesh = qm
			face.material_override = (exit_material if kind == Kind.EXIT else security_material).duplicate() if metal else null
			face.position = Vector3(0, h * 0.5, side * (t * 0.5 + 0.005))
			face.rotation = Vector3(0, 0.0 if side > 0 else PI, 0)
			face.visible = metal
	# lintel fills the wall above the doorway
	var lt := maxf(lintel_top - h, 0.0)
	var lin := _mi("Pivot/Lintel")
	if lin:
		_box(lin, Vector3(w, maxf(lt, 0.01), dpt), lintel_material, Vector3(0, h + lt * 0.5, 0))
		lin.visible = lt > 0.01
	# keycard readers + status LEDs beside the door on both sides
	for side in [1.0, -1.0]:
		var rd := _mi("Pivot/ReaderFront" if side > 0 else "Pivot/ReaderBack")
		if rd:
			# flush on the wall face beside the opening (back plate touches the wall)
			_box(rd, Vector3(0.22, 0.34, 0.06), reader_material, Vector3(side * (w * 0.5 + reader_offset), 1.3, side * (dpt * 0.5 + 0.03 + 0.02)))
			rd.visible = metal
			var led := rd.get_node_or_null("Led") as MeshInstance3D
			if led:
				var lm := BoxMesh.new()
				lm.size = Vector3(0.12, 0.05, 0.03)
				led.mesh = lm
				led.material_override = StandardMaterial3D.new()
				led.position = Vector3(0, 0.11, side * 0.03)
			var slot := rd.get_node_or_null("Slot") as MeshInstance3D
			if slot:
				var sm := BoxMesh.new()
				sm.size = Vector3(0.03, 0.16, 0.02)
				slot.mesh = sm
				slot.material_override = frame_material
				slot.position = Vector3(0, -0.04, side * 0.035)
	var glow := get_node_or_null("Pivot/LedGlow") as OmniLight3D
	if glow:
		glow.position = Vector3(w * 0.5 + reader_offset, 1.45, dpt * 0.5 + 0.3)
		glow.omni_range = 1.8
		glow.light_energy = 0.6
		glow.shadow_enabled = false
	# exit signage over the doorway, both sides
	for side in [1.0, -1.0]:
		var lab := get_node_or_null("Pivot/Label" if side > 0 else "Pivot/SignBack") as Label3D
		if lab:
			lab.position = Vector3(0, h + 1.15, side * (dpt * 0.5 + 0.03))
			lab.rotation = Vector3(0, 0.0 if side > 0 else PI, 0)
			lab.font_size = sign_font_size
			lab.pixel_size = 0.005
			lab.outline_size = 24
			lab.double_sided = false
			lab.shaded = false
	_build_planks(w, dpt, h)
	_build_header(w, dpt, h)
	_build_moving_parts(w, dpt, h)
	_apply_state()
	_apply_motion()


func _rt_child(parent: Node, node_name: String, type: String = "MeshInstance3D") -> Node3D:
	var n := parent.get_node_or_null(node_name) as Node3D
	if n == null:
		n = ClassDB.instantiate(type) as Node3D
		n.name = node_name
		parent.add_child(n)  # runtime-only (no owner): never saved into a scene
	return n


## Framed header around / above the doorway (prefab node Pivot/Header): jambs, architrave trim on
## both wall faces, header panel or shutter housing, wall cap matching the walls.
func _build_header(w: float, dpt: float, h: float) -> void:
	var holder := get_node_or_null("Pivot/Header") as Node3D
	if holder == null:
		return
	var mi := _rt_child(holder, "_Mesh") as MeshInstance3D
	for c in mi.get_children():
		mi.remove_child(c)
		c.queue_free()
	var kit := MeshKit.new()
	var steel := MeshKit.mat("map_steel_dark")
	var panel := MeshKit.mat("map_metal_panel")
	var wood := plank_material
	var metal := kind != Kind.BOARDED
	var frame_mat: Material = frame_material if metal else wood
	var lt := maxf(lintel_top - h, 0.0)
	# wall cap + lower trims on the lintel block so it continues the walls either side
	if lt > 0.01:
		kit.box(Vector3(w, 0.14, dpt + 0.08), Vector3(0, lintel_top - 0.07, 0), panel)
	# jambs inside the opening (thin - the doorway stays as wide as the nav cells)
	for sx in [-1.0, 1.0]:
		kit.box(Vector3(0.1, h, dpt + 0.06), Vector3(sx * (w * 0.5 - 0.05), h * 0.5, 0), frame_mat)
	kit.box(Vector3(w, 0.12, dpt + 0.06), Vector3(0, h - 0.06, 0), frame_mat)  # head jamb / soffit
	for side in [1.0, -1.0]:
		var zf: float = side * (dpt * 0.5 + 0.02)
		# architrave: two posts + head trim proud of the wall face
		for sx in [-1.0, 1.0]:
			kit.box(Vector3(0.16, h + 0.16, 0.04), Vector3(sx * (w * 0.5 + 0.08), (h + 0.16) * 0.5, zf), frame_mat)
			kit.box(Vector3(0.2, 0.18, 0.06), Vector3(sx * (w * 0.5 + 0.08), 0.09, zf + side * 0.01), steel)  # kick plates
		kit.box(Vector3(w + 0.32, 0.16, 0.05), Vector3(0, h + 0.08, zf), frame_mat)
		match kind:
			Kind.KEYCARD:
				var zp: float = side * (dpt * 0.5 + 0.03)
				kit.box_uv(Vector3(w + 0.32, 0.55, 0.05), Vector3(0, h + 0.44, zp), MeshKit.mat("map_sign_board"))
				kit.box(Vector3(w + 0.38, 0.05, 0.08), Vector3(0, h + 0.74, zp), steel)
				# amber warning beacon on the header
				var bx := w * 0.5 - 0.15
				kit.cyl(0.07, 0.08, 0.06, Vector3(bx, h + 0.8, zp), steel)
				kit.sphere(0.07, Vector3(bx, h + 0.86, zp), MeshKit.flat(Color(0.9, 0.5, 0.05), 0.2, 0.0, 0.25), Vector3(1, 1.2, 1))
				# conduit from the reader up into the header
				kit.box(Vector3(0.035, h - 1.45, 0.035), Vector3(side * (w * 0.5 + reader_offset), 1.47 + (h - 1.45) * 0.5, side * (dpt * 0.5 + 0.03)), steel)
				var l := Label3D.new()
				l.text = "SECURITY  -  KEYCARD ACCESS"
				l.font_size = 64
				l.pixel_size = 0.0045
				l.outline_size = 6
				l.modulate = Color(0.95, 0.92, 0.82)
				l.outline_modulate = Color(0, 0, 0)
				l.shaded = true
				l.double_sided = false
				l.position = Vector3(0, h + 0.47, side * (dpt * 0.5 + 0.057))
				l.rotation = Vector3(0, 0.0 if side > 0 else PI, 0)
				mi.add_child(l)
			Kind.EXIT:
				# roll-up drum housing with hazard edge
				var zh: float = side * (dpt * 0.5 + 0.2)
				kit.box(Vector3(w + 0.36, 0.7, 0.4), Vector3(0, h + 0.5, zh), MeshKit.tinted("map_metal_panel", Color(0.75, 0.75, 0.78)))
				kit.box(Vector3(w + 0.38, 0.06, 0.42), Vector3(0, h + 0.17, zh), MeshKit.flat(Color(0.9, 0.7, 0.05), 0.5))
				for sx in [-1.0, 1.0]:
					kit.box(Vector3(0.06, 0.74, 0.44), Vector3(sx * (w * 0.5 + 0.18), h + 0.5, zh), steel)  # end caps
					kit.box(Vector3(0.12, 0.12, 0.12), Vector3(sx * (w * 0.5 + 0.1), h - 0.3, zf + side * 0.04), MeshKit.flat(Color(0.12, 0.12, 0.12), 0.5))  # motor box / switch
			Kind.BOARDED:
				# rough timber header beam, nailed on, with sprayed warning
				kit.box(Vector3(w + 0.5, 0.3, 0.16), Vector3(0, h + 0.33, side * (dpt * 0.5 + 0.08)), wood, Vector3(0, 0, 0.02 * side))
				for sx in [-1.0, -0.33, 0.33, 1.0]:
					kit.box(Vector3(0.025, 0.025, 0.03), Vector3(sx * (w * 0.5 + 0.15), h + 0.33, side * (dpt * 0.5 + 0.17)), MeshKit.flat(Color(0.35, 0.35, 0.37), 0.4, 0.8))
				var l2 := Label3D.new()
				l2.text = "KEEP OUT"
				l2.font_size = 96
				l2.pixel_size = 0.005
				l2.modulate = Color(0.75, 0.1, 0.08)
				l2.shaded = true
				l2.double_sided = false
				l2.position = Vector3(0, h + 1.15, side * (dpt * 0.5 + 0.005))
				l2.rotation = Vector3(0, 0.0 if side > 0 else PI, 0.04 * side)
				mi.add_child(l2)
	if kind == Kind.EXIT:
		for sx in [-1.0, 1.0]:  # guide rails the shutter runs in (middle of the wall)
			kit.box(Vector3(0.12, h, 0.18), Vector3(sx * (w * 0.5 - 0.06), h * 0.5, 0), steel)
	mi.mesh = kit.commit()


## Keycard: two leaves (each half of the security-door print) that slide sideways into the
## wall pockets, with their own collision. Exit: the shutter (FaceFront/FaceBack + slab).
func _build_moving_parts(w: float, dpt: float, h: float) -> void:
	var pivot := get_node_or_null("Pivot") as Node3D
	if pivot == null:
		return
	for f in ["Pivot/FaceFront", "Pivot/FaceBack"]:
		var face := _mi(f)
		if face:
			face.visible = false
	for n in ["_LeafL", "_LeafR"]:
		var old := pivot.get_node_or_null(n)
		if old and kind != Kind.KEYCARD:
			old.queue_free()
	for cs in _leaf_shapes:
		if is_instance_valid(cs):
			cs.queue_free()
	_leaf_shapes.clear()
	var t := leaf_thickness
	match kind:
		Kind.KEYCARD:
			for i in 2:
				var sgn := -1.0 if i == 0 else 1.0
				var leaf := _rt_child(pivot, "_LeafL" if i == 0 else "_LeafR", "Node3D")
				var lw := w * 0.5
				var slab := _rt_child(leaf, "Slab") as MeshInstance3D
				var kit := MeshKit.new()
				kit.box(Vector3(lw - 0.02, h - 0.02, t), Vector3(0, h * 0.5, 0), frame_material)
				kit.box(Vector3(0.04, h - 0.04, t + 0.03), Vector3(-sgn * (lw * 0.5 - 0.02), h * 0.5, 0), MeshKit.flat(Color(0.05, 0.05, 0.05), 0.9))  # rubber seal at the meeting edge
				kit.box(Vector3(0.05, 0.5, 0.05), Vector3(-sgn * (lw * 0.5 - 0.2), 1.1, t * 0.5 + 0.03), MeshKit.flat(Color(0.55, 0.56, 0.58), 0.3, 0.9))  # pull bar
				kit.box(Vector3(0.05, 0.5, 0.05), Vector3(-sgn * (lw * 0.5 - 0.2), 1.1, -t * 0.5 - 0.03), MeshKit.flat(Color(0.55, 0.56, 0.58), 0.3, 0.9))
				slab.mesh = kit.commit()
				for side in [1.0, -1.0]:
					var face := _rt_child(leaf, "Front" if side > 0 else "Back") as MeshInstance3D
					var qm := QuadMesh.new()
					qm.size = Vector2(lw - 0.06, h - 0.05)
					face.mesh = qm
					var m := (security_material as StandardMaterial3D).duplicate() as StandardMaterial3D
					# left leaf shows the left half from the front (right half from behind) and vice versa
					var left_half: bool = (i == 0) == (side > 0)
					m.uv1_scale = Vector3(0.5, 1, 1)
					m.uv1_offset = Vector3(0.0 if left_half else 0.5, 0, 0)
					face.material_override = m
					face.position = Vector3(0, h * 0.5, side * (t * 0.5 + 0.005))
					face.rotation = Vector3(0, 0.0 if side > 0 else PI, 0)
				if not Engine.is_editor_hint():
					var cs := CollisionShape3D.new()
					cs.name = "_LeafShape%d" % i
					var bs := BoxShape3D.new()
					bs.size = Vector3(lw, h, maxf(t, 0.3))
					cs.shape = bs
					add_child(cs)
					_leaf_shapes.append(cs)
		Kind.EXIT:
			for side in [1.0, -1.0]:
				var face := _mi("Pivot/FaceFront" if side > 0 else "Pivot/FaceBack")
				if face:
					var qm := QuadMesh.new()
					qm.size = Vector2(w - 0.2, h - 0.02)
					face.mesh = qm
					face.material_override = (shutter_material as StandardMaterial3D).duplicate()
					face.position = Vector3(0, h * 0.5, side * (t * 0.5 + 0.005))
					face.rotation = Vector3(0, 0.0 if side > 0 else PI, 0)
					face.visible = true


## Place the leaves / shutter for `open_amount` (+ their collision).
func _apply_motion() -> void:
	if not is_inside_tree():
		return
	var pivot := get_node_or_null("Pivot") as Node3D
	if pivot == null:
		return
	var sp := _span()
	var w := sp.x
	var h := size.y
	var t := leaf_thickness
	match kind:
		Kind.KEYCARD:
			var jam := 0.035 if broken else 0.0  # pried leaves hang crooked
			for i in 2:
				var sgn := -1.0 if i == 0 else 1.0
				var leaf := pivot.get_node_or_null("_LeafL" if i == 0 else "_LeafR") as Node3D
				var lx := sgn * (w * 0.25 + open_amount * w * 0.5)
				if leaf:
					leaf.position = Vector3(lx, 0, 0)
					leaf.rotation = Vector3(0, 0, sgn * jam)
					leaf.visible = open_amount < 0.995
				if i < _leaf_shapes.size():
					var cs := _leaf_shapes[i]
					cs.transform = pivot.transform * Transform3D(Basis(), Vector3(lx, h * 0.5, 0))
					cs.set_deferred("disabled", open_amount >= props.door_clear_fraction)
		Kind.EXIT:
			var vis_h := maxf(0.02, (h - 0.02) * (1.0 - open_amount))
			for side in [1.0, -1.0]:
				var face := _mi("Pivot/FaceFront" if side > 0 else "Pivot/FaceBack")
				if face and face.mesh is QuadMesh:
					(face.mesh as QuadMesh).size = Vector2(w - 0.2, vis_h)
					face.position = Vector3(0, h - 0.01 - vis_h * 0.5, side * (t * 0.5 + 0.005))
					var m := face.material_override as StandardMaterial3D
					if m:
						# the slats travel up with the shutter: show the lower part of the print
						m.uv1_scale = Vector3(1, 1.0 - open_amount, 1)
						m.uv1_offset = Vector3(0, open_amount, 0)
					face.visible = open_amount < 0.995
			var vis := _mi("Pivot/Visual")
			if vis:
				var bm := BoxMesh.new()
				bm.size = Vector3(w - 0.2, vis_h, t)
				vis.mesh = bm
				vis.material_override = frame_material
				vis.position = Vector3(0, h - 0.01 - vis_h * 0.5, 0)
				vis.visible = open_amount < 0.995
			var shape_node := get_node_or_null("CollisionShape3D") as CollisionShape3D
			if shape_node and not Engine.is_editor_hint():
				shape_node.set_deferred("disabled", open_amount >= 0.6)


func _build_planks(w: float, dpt: float, h: float) -> void:
	var holder := get_node_or_null("Pivot/Planks") as Node3D
	_plank_nodes.clear()
	_stub_nodes.clear()
	if holder == null:
		return
	for c in holder.get_children():
		holder.remove_child(c)
		c.queue_free()
	if kind != Kind.BOARDED:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(name) ^ int(global_position.x * 13.0 + global_position.z * 7.0) if is_inside_tree() else 1
	var length := w + 0.3
	var depth := 0.07
	for side in [1.0, -1.0]:
		for i in plank_count:
			var y := 0.35 + (h - 0.7) * (float(i) + 0.5) / float(plank_count) + rng.randf_range(-0.12, 0.12)
			var mi := MeshInstance3D.new()
			var bm := BoxMesh.new()
			bm.size = Vector3(length, plank_height, depth)
			mi.mesh = bm
			# triplanar mapping: one plank texture across this plank, nails at both ends
			var mat := (plank_material as StandardMaterial3D).duplicate() as StandardMaterial3D if plank_material is StandardMaterial3D else null
			if mat:
				mat.uv1_scale = Vector3(1.0 / length, 1.0 / plank_height, 1.0 / length)
				mat.uv1_offset = Vector3(0.5, -0.5, 0.5)
				mat.albedo_color = Color.from_hsv(0.08, 0.15, rng.randf_range(0.8, 1.05))
			mi.material_override = mat if mat else plank_material
			mi.position = Vector3(0, y, side * (leaf_thickness * 0.5 + depth * 0.5 + 0.01))
			mi.rotation = Vector3(0, 0, rng.randf_range(-0.05, 0.05))
			holder.add_child(mi)
			_plank_nodes.append(mi)
		# smashed state: a few splintered stubs still hanging off the frame
		for j in 3:
			var st := MeshInstance3D.new()
			var sb := BoxMesh.new()
			var sl := rng.randf_range(0.5, 1.2)
			sb.size = Vector3(sl, plank_height * rng.randf_range(0.6, 1.0), depth)
			st.mesh = sb
			st.material_override = splintered_material
			var left := rng.randf() < 0.5
			var px := (-1.0 if left else 1.0) * (w * 0.5 - sl * 0.45)
			if j == 2:  # one broken piece lying on the floor
				st.position = Vector3(rng.randf_range(-w * 0.3, w * 0.3), depth * 0.5, side * rng.randf_range(0.3, dpt * 0.5))
				st.rotation = Vector3(PI * 0.5, rng.randf_range(-PI, PI), 0)
			else:
				st.position = Vector3(px, rng.randf_range(0.4, h - 0.4), side * (dpt * 0.5 - 0.15))
				st.rotation = Vector3(rng.randf_range(-0.2, 0.2), rng.randf_range(-0.3, 0.3), rng.randf_range(-0.9, 0.9))
			holder.add_child(st)
			_stub_nodes.append(st)


func is_passable() -> bool:
	match kind:
		Kind.BOARDED:
			return not sealed
		Kind.KEYCARD:
			return is_open or broken
	return false


## Physically clear right now (leaves far enough into their pockets / shutter high enough).
func is_physically_clear() -> bool:
	match kind:
		Kind.BOARDED:
			return not sealed
		Kind.KEYCARD:
			return open_amount >= props.door_clear_fraction - 0.001
		Kind.EXIT:
			return open_amount >= 0.6
	return false


## The door may be passed (logically open) but its leaves are still sliding: wait for it.
func is_moving_blocked() -> bool:
	return is_passable() and not is_physically_clear()


func _open_target() -> float:
	match kind:
		Kind.KEYCARD:
			if broken:
				return props.pried_jam_open
			return 1.0 if is_open else 0.0
		Kind.EXIT:
			return 1.0 if is_open else _strain
	return 0.0


func _physics_process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	if kind == Kind.BOARDED:
		if not sealed and world != null and world.survivor != null:
			var inside := _in_doorway(world.survivor, 0.1)
			if inside and not _surv_inside:
				survivor_passes += 1
			_surv_inside = inside
		return
	if kind == Kind.EXIT and not is_open and _strain > 0.0 and world != null and world.time - _strain_t > 0.25:
		_strain = maxf(0.0, _strain - delta * 0.5)  # let go of the shutter: it sinks back
	var target := _open_target()
	if is_equal_approx(open_amount, target):
		return
	if target < open_amount and open_amount >= props.door_clear_fraction - 0.05 and _someone_in_doorway():
		return  # never slide the leaves (and their colliders) shut onto someone standing in the doorway
	var dur := props.exit_rollup_time
	if kind == Kind.KEYCARD:
		dur = props.keycard_slide_open_time if target > open_amount else props.keycard_slide_close_time
	elif not is_open:
		dur = 1.0 / maxf(0.01, props.exit_strain_lift) * 1.2  # slow straining lift
	open_amount = move_toward(open_amount, target, delta / maxf(0.05, dur))
	_apply_motion()


func _in_doorway(a: Node3D, margin: float) -> bool:
	var r := get_world_rect().grow(margin)
	return r.has_point(Vector2(a.global_position.x, a.global_position.z))


## Wooden (boarded) door that is sealed right now: the monster can bust it at speed.
func can_bust() -> bool:
	return kind == Kind.BOARDED and sealed


## The monster charged through: boards burst, doorway open for both sides (stays open until the
## monster closes it again). Sound = the existing wood_crack (via the "smash" sound kind).
func bust(by: Node, hit_dir: Vector3 = Vector3.ZERO) -> void:
	if not can_bust():
		return
	sealed = false
	busted = true
	busts += 1
	var shape_node := get_node_or_null("CollisionShape3D") as CollisionShape3D
	if shape_node:
		shape_node.disabled = true  # now, not deferred: the charging monster moves through this same tick
	_noise_acc = 0.0
	var radius := 40.0
	if by != null and "stats" in by and "door_bust_noise_radius" in by.stats:
		radius = by.stats.door_bust_noise_radius
	SoundBus.emit_sound(global_position, radius, "smash", by)
	_apply_state()
	_splinter_burst(hit_dir)
	if world:
		world.on_door_changed(self, "busted")


## One-shot burst of plank splinters flying the way the monster went (visual only; skipped headless).
func _splinter_burst(hit_dir: Vector3) -> void:
	if DisplayServer.get_name() == "headless" or not is_inside_tree():
		return
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.emitting = false
	p.amount = 70
	p.lifetime = 1.4
	p.explosiveness = 0.95
	var bm := BoxMesh.new()
	bm.size = Vector3(0.32, 0.05, 0.07)
	p.mesh = bm
	p.material_override = splintered_material
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	p.emission_box_extents = Vector3(size.x * 0.45, size.y * 0.4, size.z * 0.45)
	var d := hit_dir
	d.y = 0.0
	p.direction = (d.normalized() if d.length() > 0.01 else Vector3.FORWARD) + Vector3(0, 0.35, 0)
	p.spread = 40.0
	p.initial_velocity_min = 4.0
	p.initial_velocity_max = 10.0
	p.gravity = Vector3(0, -14.0, 0)
	p.angular_velocity_min = -720.0
	p.angular_velocity_max = 720.0
	p.scale_amount_min = 0.6
	p.scale_amount_max = 1.6
	add_child(p)
	p.position = Vector3(0, size.y * 0.5, 0)
	p.restart()
	get_tree().create_timer(p.lifetime + 0.5).timeout.connect(p.queue_free)


func _someone_in_doorway() -> bool:
	if world == null:
		return false
	for a in world.all_actors():
		if a == null or a.caught:
			continue
		var lp: Vector3 = to_local(a.global_position)
		if absf(lp.x) < size.x * 0.5 + 0.1 and absf(lp.z) < size.z * 0.5 + 0.5:
			return true
	return false


## Jump the leaves / shutter straight to where the current state puts them (tools, screenshots).
func snap_motion(amount := -1.0) -> void:
	open_amount = _open_target() if amount < 0.0 else amount
	_apply_motion()


func _apply_state() -> void:
	if not is_inside_tree():
		return
	var pass_through := is_passable()
	var shape_node := get_node_or_null("CollisionShape3D") as CollisionShape3D
	if shape_node and not Engine.is_editor_hint():
		# keycard doors collide through their two moving leaves instead (see _apply_motion)
		var off := pass_through or kind == Kind.KEYCARD
		if kind == Kind.EXIT:
			off = open_amount >= 0.6
		shape_node.set_deferred("disabled", off)
	var powered: bool = world != null and world.power_on
	var vis := _mi("Pivot/Visual")
	if vis:
		# boarded: the backing behind the planks; exit: the shutter slab; keycard: the leaves instead
		vis.visible = (kind == Kind.BOARDED and sealed) or (kind == Kind.EXIT and open_amount < 0.995)
	for p in _plank_nodes:
		p.visible = sealed
	for st in _stub_nodes:
		st.visible = not sealed
	var led_col := lamp_unpowered_color
	if powered:
		led_col = lamp_on_color if (kind == Kind.KEYCARD and (is_open or broken)) or (kind == Kind.EXIT and is_open) else lamp_off_color
	if kind == Kind.KEYCARD and broken:
		led_col = Color(1.0, 0.6, 0.1)
	for r in ["Pivot/ReaderFront/Led", "Pivot/ReaderBack/Led"]:
		var led := _mi(r)
		if led and led.material_override is StandardMaterial3D:
			var lm := led.material_override as StandardMaterial3D
			lm.albedo_color = led_col
			lm.emission_enabled = true
			lm.emission = led_col
			lm.emission_energy_multiplier = 3.0 if powered else 0.4
	var glow := get_node_or_null("Pivot/LedGlow") as OmniLight3D
	if glow:
		glow.visible = kind != Kind.BOARDED and powered
		glow.light_color = led_col
	for l in ["Pivot/Label", "Pivot/SignBack"]:
		var label := get_node_or_null(l) as Label3D
		if label:
			label.visible = kind == Kind.EXIT
			label.text = "EXIT  " + exit_name
			label.modulate = sign_open_color if is_open else sign_color
			label.outline_modulate = Color(0, 0.08, 0.02)


func refresh_visuals() -> void:
	_apply_state()
	_apply_motion()


func interact_point() -> Vector3:
	return global_position


func interact_range() -> float:
	return maxf(size.x, size.z) * 0.5 + props.door_interact_extra_range


# --------------------------------------------------------------------------- interaction API
func can_interact(a: Node) -> bool:
	return interact_block_reason(a) == ""


## Empty string = allowed. Otherwise a short reason for the HUD.
func interact_block_reason(a: Node) -> String:
	var is_surv: bool = a is Survivor
	match kind:
		Kind.BOARDED:
			if is_surv:
				return "" if sealed else "Doorway already smashed"
			if sealed:
				return "Already boarded"
			for sv in world.survivors:
				if sv.global_position.distance_to(global_position) < props.reboard_block_radius or _in_doorway(sv, 0.5):
					return "Survivor in the doorway"
			if _in_doorway(a, 0.2):
				return "Step out of the doorway first"  # never board / close it onto anyone (incl. yourself)
			return ""
		Kind.KEYCARD:
			if broken:
				return "Door is broken open"
			if is_surv:
				if not world.power_on:
					return "Keycard door: no power"
				if not a.has_keycard:
					return "Keycard door: need keycard"
				return ""
			return "" if not is_open else "Already open"
		Kind.EXIT:
			if not is_surv:
				return "Exit"
			if not world.power_on:
				return "Exit: restore power first"
			if not a.has_keycard:
				return "Exit: need keycard"
			if world.hacks_done < world.rules.hacks_required:
				return "Exit: hack %d more panel(s)" % (world.rules.hacks_required - world.hacks_done)
			return ""
	return "?"


func interact_label(a: Node) -> String:
	var is_surv: bool = a is Survivor
	match kind:
		Kind.BOARDED:
			if is_surv:
				return "Smash boards (LOUD)"
			return "Close busted door (re-board)" if busted else "Re-board doorway"
		Kind.KEYCARD:
			if is_surv:
				return "Close door" if is_open else "Swipe keycard"
			return "Pry door open (loud)"
		Kind.EXIT:
			return "Open %s exit" % exit_name
	return ""


func interact_duration(a: Node) -> float:
	var is_surv: bool = a is Survivor
	var t := 1.0
	match kind:
		Kind.BOARDED:
			t = props.smash_time if is_surv else props.reboard_time
		Kind.KEYCARD:
			t = props.swipe_time if is_surv else props.pry_time
		Kind.EXIT:
			t = props.exit_open_time
		_:
			t = 1.0
	if (not is_surv) and world != null and world.get("blood_moon") and a != null and a.get("stats") != null and a.stats.get("blood_door_time_mult") != null:
		t *= float(a.stats.blood_door_time_mult)
	return t


func interact_tick(a: Node, delta: float) -> void:
	_noise_acc += delta
	var is_surv: bool = a is Survivor
	var interval := props.smash_noise_interval
	var radius := 0.0
	var snd := "door"
	match kind:
		Kind.BOARDED:
			radius = props.smash_noise_radius if is_surv else props.reboard_noise_radius
			interval = props.smash_noise_interval if is_surv else props.reboard_noise_interval
			snd = "smash" if is_surv else "hammer"
		Kind.KEYCARD:
			radius = 0.0 if is_surv else props.pry_noise_radius
			interval = props.pry_noise_interval
			snd = "pry"
		Kind.EXIT:
			radius = props.exit_noise_radius
			interval = props.exit_noise_interval
			snd = "exit"
			if a.has_method("interact_fraction"):
				_strain = maxf(_strain, a.interact_fraction() * props.exit_strain_lift)
				_strain_t = world.time if world else 0.0
	if radius > 0.0 and _noise_acc >= interval:
		_noise_acc = 0.0
		SoundBus.emit_sound(global_position, radius, snd, a)


func interact_complete(a: Node) -> void:
	_noise_acc = 0.0
	var is_surv: bool = a is Survivor
	match kind:
		Kind.BOARDED:
			sealed = not is_surv
			busted = false
			SoundBus.emit_sound(global_position, props.smash_final_noise_radius if is_surv else props.reboard_noise_radius, "smash" if is_surv else "hammer", a)
			world.on_door_changed(self, "smashed" if is_surv else "reboarded")
		Kind.KEYCARD:
			if is_surv:
				is_open = not is_open
				SoundBus.emit_sound(global_position, props.swipe_noise_radius, "door", a)
				world.on_door_changed(self, "opened" if is_open else "closed")
			else:
				broken = true
				is_open = true
				SoundBus.emit_sound(global_position, props.pry_final_noise_radius, "pry", a)
				world.on_door_changed(self, "pried")
		Kind.EXIT:
			is_open = true
			world.on_survivor_escaped(exit_name, a)
	_apply_state()
