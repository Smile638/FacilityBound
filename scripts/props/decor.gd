@tool
class_name Decor
extends Node3D
## Visual-only set dressing for the Freight Depot map (no collision, no nav effect): door-gap
## headers, painted floor markings, wall pipework / cable trays, wall signage, hanging chains.
## Sized with `size` (x, y, z); origin = centre of the footprint at floor level.
##  HEADER       : steel lintel beam over an open doorway (bottom edge >= 4.8 m, clears the 4.5 m monster)
##  FLOOR_LINE   : painted lane line (yellow), `size.x` x `size.z`
##  HAZARD_FLOOR : black / yellow hazard stripes painted on the floor
##  WALL_PIPES   : pipes + brackets along a wall face (+Z face of the footprint), at `size.y` height
##  CABLE_TRAY   : ceiling cable tray on drop rods (top at `size.y`)
##  SIGN         : wall sign board with `text` (faces +Z)
##  CHAINS       : hanging chain + hook from the ceiling (bottom at `size.y`)

enum Kind { HEADER, FLOOR_LINE, HAZARD_FLOOR, WALL_PIPES, CABLE_TRAY, SIGN, CHAINS }

@export var kind: Kind = Kind.HEADER:
	set(v):
		kind = v
		_rebuild()
@export var size := Vector3(4, 1.2, 2):
	set(v):
		size = v
		_rebuild()
@export var text := "":
	set(v):
		text = v
		_rebuild()
@export var color := Color(0.9, 0.7, 0.05)


func _ready() -> void:
	_rebuild()


func _rt() -> MeshInstance3D:
	var d := get_node_or_null("_Detail") as MeshInstance3D
	if d == null:
		d = MeshInstance3D.new()
		d.name = "_Detail"
		add_child(d)  # runtime-only (no owner)
	return d


func _rebuild() -> void:
	if not is_inside_tree():
		return
	var kit := MeshKit.new()
	var steel := MeshKit.mat("map_steel_dark")
	var yel := MeshKit.mat("map_steel_yellow")
	var paint := MeshKit.flat(color, 0.75)
	match kind:
		Kind.HEADER:
			# I-beam lintel spanning the opening from 4.85 m up to the wall top, hazard band underneath
			var top := 6.0
			var bot := 4.85
			kit.box(Vector3(size.x + 0.3, top - bot, size.z * 0.6), Vector3(0, bot + (top - bot) * 0.5, 0), MeshKit.mat("map_wall"))
			kit.box(Vector3(size.x + 0.4, 0.12, size.z + 0.1), Vector3(0, bot - 0.06, 0), steel)
			for k in int(size.x / 0.4):
				kit.box(Vector3(0.2, 0.025, size.z + 0.12), Vector3(-size.x * 0.5 + 0.2 + k * 0.4, bot - 0.13, 0), MeshKit.flat(Color(0.9, 0.7, 0.05) if k % 2 == 0 else Color(0.05, 0.05, 0.05), 0.5))
			for sx in [-1.0, 1.0]:  # steel jamb protectors at both sides of the opening
				kit.box(Vector3(0.12, 1.2, size.z + 0.04), Vector3(sx * (size.x * 0.5 - 0.06), 0.6, 0), yel)
		Kind.FLOOR_LINE:
			kit.box(Vector3(size.x, 0.012, size.z), Vector3(0, 0.006, 0), paint)
		Kind.HAZARD_FLOOR:
			var along_x := size.x >= size.z
			var n := int((size.x if along_x else size.z) / 0.5)
			for k in n:
				var o := -(size.x if along_x else size.z) * 0.5 + 0.25 + k * 0.5
				var c := Color(0.9, 0.7, 0.05) if k % 2 == 0 else Color(0.06, 0.06, 0.06)
				kit.box(Vector3(0.5, 0.012, size.z) if along_x else Vector3(size.x, 0.012, 0.5), Vector3(o, 0.006, 0) if along_x else Vector3(0, 0.006, o), MeshKit.flat(c, 0.7))
		Kind.WALL_PIPES:
			var y := size.y
			var z := size.z * 0.5 + 0.18
			for i in 3:
				kit.cyl(0.06 - i * 0.012, 0.06 - i * 0.012, size.x, Vector3(0, y + i * 0.2, z + i * 0.02), steel if i != 1 else MeshKit.tinted("map_steel_dark", Color(0.6, 0.15, 0.12)), Vector3(0, 0, PI * 0.5), 10)
			for k in int(size.x / 2.0) + 1:
				kit.box(Vector3(0.05, 0.55, 0.22), Vector3(-size.x * 0.5 + k * size.x / maxf(1.0, float(int(size.x / 2.0))), y + 0.2, z - 0.06), steel)
		Kind.CABLE_TRAY:
			var y := size.y
			kit.box(Vector3(size.x, 0.04, 0.4), Vector3(0, y - 0.15, 0), MeshKit.mat("map_floor_grating"))
			for sz in [-1.0, 1.0]:
				kit.box(Vector3(size.x, 0.1, 0.02), Vector3(0, y - 0.1, sz * 0.2), steel)
			for k in int(size.x / 2.4) + 1:
				var x := -size.x * 0.5 + k * size.x / maxf(1.0, float(int(size.x / 2.4)))
				for sz in [-1.0, 1.0]:
					kit.box(Vector3(0.02, 6.0 - y + 0.15, 0.02), Vector3(x, (6.0 + y - 0.15) * 0.5, sz * 0.2), steel)
			for k in 3:  # cable bundles in the tray
				kit.cyl(0.03, 0.03, size.x, Vector3(0, y - 0.1, -0.1 + k * 0.1), MeshKit.flat([Color(0.05, 0.05, 0.05), Color(0.6, 0.1, 0.05), Color(0.1, 0.2, 0.5)][k], 0.8), Vector3(0, 0, PI * 0.5), 6)
		Kind.SIGN:
			kit.box_uv(Vector3(size.x, size.y, 0.05), Vector3(0, 0, 0), MeshKit.mat("map_sign_board"))
			kit.box(Vector3(size.x + 0.06, 0.05, 0.08), Vector3(0, size.y * 0.5 + 0.02, 0), steel)
		Kind.CHAINS:
			var top := 6.0
			var n := int((top - size.y) / 0.12)
			for k in n:
				kit.box(Vector3(0.03, 0.1, 0.07) if k % 2 == 0 else Vector3(0.07, 0.1, 0.03), Vector3(0, top - 0.06 - k * 0.12, 0), steel)
			kit.box(Vector3(0.05, 0.25, 0.18), Vector3(0, size.y - 0.1, 0.05), yel, Vector3(0.3, 0, 0))
	var d := _rt()
	d.mesh = kit.commit() if not kit.is_empty() else null
	d.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if kind in [Kind.FLOOR_LINE, Kind.HAZARD_FLOOR] else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	var lbl := get_node_or_null("_Text") as Label3D
	if kind == Kind.SIGN and text != "":
		if lbl == null:
			lbl = Label3D.new()
			lbl.name = "_Text"
			add_child(lbl)
		lbl.text = text
		lbl.font_size = 64
		lbl.pixel_size = 0.004
		lbl.outline_size = 6
		lbl.shaded = true
		lbl.double_sided = false
		lbl.modulate = Color(0.95, 0.92, 0.8)
		lbl.outline_modulate = Color(0, 0, 0)
		lbl.position = Vector3(0, 0, 0.03)
	elif lbl:
		lbl.queue_free()
