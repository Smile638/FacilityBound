@tool
extends Node3D
## Test Range floor markings (scenes/maps/test_range.tscn). Purely visual - no collision, not on the
## nav grid. Built procedurally so the numbers stay exact:
##  RINGS - distance rings around the node (radii in m, labelled) plus angle spokes (deg, 0 = the
##          node's -Z / "north", positive = clockwise seen from above), labelled at the tip.
##  GRID  - a floor grid of `size` (centred on the node) every `spacing` m, numbered along the edges.
##  LANE  - a centre line `length` m long running +Z from the node with a tick + number every `spacing` m.
##  LABEL - a standing billboard text `text` at `height` m.

enum Mode { RINGS, GRID, LANE, LABEL }

@export var mode: Mode = Mode.RINGS:
	set(v):
		mode = v
		_queue_build()
@export var radii := PackedFloat32Array([1.0, 2.0, 2.4, 3.0, 4.0]):
	set(v):
		radii = v
		_queue_build()
@export var angles := PackedFloat32Array([0.0, 35.0, -35.0, 55.0, -55.0]):
	set(v):
		angles = v
		_queue_build()
@export var size := Vector2(40, 20):
	set(v):
		size = v
		_queue_build()
@export var spacing := 10.0:
	set(v):
		spacing = v
		_queue_build()
@export var length := 40.0:
	set(v):
		length = v
		_queue_build()
@export var text := "":
	set(v):
		text = v
		_queue_build()
@export var height := 2.6:
	set(v):
		height = v
		_queue_build()
@export var color := Color(1.0, 0.92, 0.3):
	set(v):
		color = v
		_queue_build()

const Y := 0.035
const LINE_W := 0.06
var _pending := false


func _ready() -> void:
	_build()


func _queue_build() -> void:
	if not is_inside_tree() or _pending:
		return
	_pending = true
	_build.call_deferred()


func _mat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = c
	return m


func _bar(from: Vector3, to: Vector3, w: float, m: Material) -> void:
	var d := to - from
	var l := Vector2(d.x, d.z).length()
	if l < 0.01:
		return
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(w, 0.01, l)
	mi.mesh = bm
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = (from + to) * 0.5 + Vector3(0, Y, 0)
	mi.rotation.y = atan2(d.x, d.z)
	_add(mi)


func _ring(r: float, m: Material) -> void:
	var mi := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = r - LINE_W * 0.5
	tm.outer_radius = r + LINE_W * 0.5
	tm.rings = 96
	mi.mesh = tm
	mi.scale = Vector3(1, 0.15, 1)
	mi.position.y = Y
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_add(mi)


func _floor_text(s: String, p: Vector3, px := 0.012, yaw := 0.0) -> void:
	var l := Label3D.new()
	l.text = s
	l.font_size = 64
	l.outline_size = 12
	l.pixel_size = px
	l.modulate = color
	l.rotation = Vector3(-PI * 0.5, yaw, 0)
	l.position = p + Vector3(0, Y + 0.01, 0)
	_add(l)


func _add(n: Node) -> void:
	n.set_meta("mark_part", true)
	add_child(n)


## Unit direction for an angle in degrees (0 = -Z, clockwise from above).
static func dir_of(deg: float) -> Vector3:
	var a := deg_to_rad(deg)
	return Vector3(sin(a), 0.0, -cos(a))


func _build() -> void:
	_pending = false
	for c in get_children():
		if c.has_meta("mark_part"):
			remove_child(c)
			c.queue_free()
	var m := _mat(color)
	match mode:
		Mode.RINGS:
			var rmax := 0.0
			for r in radii:
				_ring(r, m)
				rmax = maxf(rmax, r)
				_floor_text("%s m" % str(snappedf(r, 0.1)), Vector3(0.25, 0, r + 0.25), 0.008)
			for a in angles:
				var d := dir_of(a)
				_bar(d * 0.3, d * (rmax + 0.6), LINE_W * 0.7, m)
				_floor_text("%d°" % roundi(a), d * (rmax + 1.1), 0.008)
			_ring(0.25, _mat(Color(1, 1, 1)))  # stand here
			_bar(Vector3(0, 0, 0.6), Vector3(0, 0, -0.6), 0.12, _mat(Color(1, 1, 1)))  # facing arrow shaft (north)
		Mode.GRID:
			var hx := size.x * 0.5
			var hz := size.y * 0.5
			var x := -hx
			while x <= hx + 0.01:
				_bar(Vector3(x, 0, -hz), Vector3(x, 0, hz), LINE_W, m)
				_floor_text("%d" % roundi(x + hx), Vector3(x + 0.4, 0, hz - 0.8))
				x += spacing
			var z := -hz
			while z <= hz + 0.01:
				_bar(Vector3(-hx, 0, z), Vector3(hx, 0, z), LINE_W, m)
				_floor_text("%d" % roundi(z + hz), Vector3(-hx + 0.8, 0, z + 0.4))
				z += spacing
		Mode.LANE:
			_bar(Vector3.ZERO, Vector3(0, 0, length), LINE_W, m)
			var t := 0.0
			while t <= length + 0.01:
				_bar(Vector3(-1.2, 0, t), Vector3(1.2, 0, t), LINE_W * 1.5, m)
				_floor_text("%d m" % roundi(t), Vector3(2.2, 0, t))
				t += spacing
		Mode.LABEL:
			var l := Label3D.new()
			l.text = text
			l.font_size = 56
			l.outline_size = 14
			l.pixel_size = 0.01
			l.modulate = color
			l.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
			l.position.y = height
			_add(l)
