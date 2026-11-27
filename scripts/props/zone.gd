@tool
class_name Zone
extends Node3D
## Floor area (terminal, hangar, tarmac...). Visual only; resize with `size` (x, z).
## Origin = centre of the area.
## `floor_style` picks the textured floor; indoor zones get a ceiling (`ceiling_height`, render
## layer CEILING_LAYER so the top-down overview camera looks straight through it) and a hanging
## wayfinding sign showing `title` (placed at `sign_offset` from the centre). Same texture /
## detail level as the doors.

enum FloorStyle { TARMAC, TERMINAL, HANGAR, PLAIN, GRATING }

## Render layer bit of ceilings (excluded from the overview camera).
const CEILING_LAYER := 16

@export var size := Vector2(20, 20):
	set(v):
		size = v
		_rebuild()
@export var color := Color(0.18, 0.18, 0.2):
	set(v):
		color = v
		_rebuild()
@export var title := "":
	set(v):
		title = v
		_rebuild()
## Small lift so overlapping floors don't z-fight.
@export var floor_offset := 0.0:
	set(v):
		floor_offset = v
		_rebuild()
@export var floor_style: FloorStyle = FloorStyle.PLAIN:
	set(v):
		floor_style = v
		_rebuild()
## 0 = open sky (tarmac). Indoor zones use the wall height.
@export var ceiling_height := 0.0:
	set(v):
		ceiling_height = v
		_rebuild()
## Hangar-style steel roof beams instead of a drop ceiling.
@export var roof_beams := false:
	set(v):
		roof_beams = v
		_rebuild()
@export var sign_offset := Vector3.ZERO:
	set(v):
		sign_offset = v
		_rebuild()
@export var sign_height := 5.15  # bottom edge clears the 4.5 m monster


## Footstep surface for a floor style (Sfx picks step_<speed>_<surface>_<n>).
static func surface_name(style: int) -> String:
	match style:
		FloorStyle.TERMINAL: return "tile"
		FloorStyle.TARMAC: return "asphalt"
		FloorStyle.GRATING: return "metal"
	return "concrete"


func _ready() -> void:
	_rebuild()


func _rt(node_name: String) -> MeshInstance3D:
	var d := get_node_or_null(node_name) as MeshInstance3D
	if d == null:
		d = MeshInstance3D.new()
		d.name = node_name
		add_child(d)  # runtime-only child (no owner): never saved into the scene
	return d


func _rebuild() -> void:
	if not is_inside_tree():
		return
	var floor_mesh := get_node_or_null("Floor") as MeshInstance3D
	if floor_mesh:
		var pm := PlaneMesh.new()
		pm.size = size
		match floor_style:
			FloorStyle.TARMAC:
				pm.material = MeshKit.mat("map_floor_tarmac")
			FloorStyle.TERMINAL:
				pm.material = MeshKit.tinted("map_floor_terminal", Color(color.r / 0.3, color.g / 0.27, color.b / 0.24).clamp(Color(0.6, 0.6, 0.6), Color(1.3, 1.3, 1.3)))
			FloorStyle.HANGAR:
				pm.material = MeshKit.mat("map_floor_hangar")
			FloorStyle.GRATING:
				pm.material = MeshKit.mat("map_floor_grating")
			_:
				var mat := StandardMaterial3D.new()
				mat.albedo_color = color
				mat.roughness = 0.95
				pm.material = mat
		floor_mesh.mesh = pm
		floor_mesh.position = Vector3(0, floor_offset, 0)
	var ceil_mi := _rt("_Ceiling")
	ceil_mi.layers = CEILING_LAYER
	ceil_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if ceiling_height > 0.0:
		var kit := MeshKit.new()
		var y := ceiling_height - 0.05 - floor_offset
		if roof_beams:
			kit.box(Vector3(size.x, 0.06, size.y), Vector3(0, y + 0.02, 0), MeshKit.mat("map_metal_panel"))
			var n := int(size.y / 6.0)
			for i in range(1, n):
				var z := -size.y * 0.5 + size.y * float(i) / float(n)
				kit.box(Vector3(size.x, 0.45, 0.22), Vector3(0, y - 0.22, z), MeshKit.mat("map_steel_dark"))  # I-beam web
				kit.box(Vector3(size.x, 0.05, 0.4), Vector3(0, y - 0.45, z), MeshKit.mat("map_steel_dark"))  # bottom flange
		else:
			kit.box(Vector3(size.x, 0.04, size.y), Vector3(0, y, 0), MeshKit.mat("map_ceiling"))
		ceil_mi.mesh = kit.commit()
	else:
		ceil_mi.mesh = null
	_build_sign()
	var label := get_node_or_null("Title") as Label3D
	if label:
		label.visible = false  # the old floating floor label; the hanging sign replaces it
		label.text = title


func _build_sign() -> void:
	var sign_mi := _rt("_Sign")
	for c in sign_mi.get_children():
		sign_mi.remove_child(c)
		c.queue_free()
	if title == "" or ceiling_height <= 0.0:
		sign_mi.mesh = null
		return
	var w := 0.5 + 0.32 * title.length()
	var hgt := 0.7
	var kit := MeshKit.new()
	var board := MeshKit.mat("map_sign_board")
	kit.box_uv(Vector3(w, hgt, 0.12), Vector3(0, 0, 0), board)
	kit.box(Vector3(w + 0.06, 0.05, 0.16), Vector3(0, hgt * 0.5 + 0.02, 0), MeshKit.mat("map_steel_dark"))
	kit.box(Vector3(w - 0.3, 0.04, 0.13), Vector3(0, -hgt * 0.5 + 0.12, 0), MeshKit.flat(Color(1.0, 0.75, 0.2), 0.4, 0.0, 0.6))  # backlit strip
	var rod := ceiling_height - sign_height - hgt * 0.5
	for x in [-w * 0.4, w * 0.4]:
		kit.box(Vector3(0.03, rod, 0.03), Vector3(x, hgt * 0.5 + rod * 0.5, 0), MeshKit.mat("map_steel_dark"))
	sign_mi.mesh = kit.commit()
	sign_mi.position = sign_offset + Vector3(0, sign_height, 0)
	for side in [1.0, -1.0]:
		var l := Label3D.new()
		l.text = title
		l.font_size = 72
		l.pixel_size = 0.004
		l.outline_size = 8
		l.modulate = Color(0.95, 0.92, 0.8)
		l.outline_modulate = Color(0, 0, 0)
		l.position = Vector3(0, 0.05, side * 0.065)
		l.rotation = Vector3(0, 0.0 if side > 0 else PI, 0)
		l.double_sided = false
		l.shaded = true  # lit by lamps / flashlight only - no glowing text in the dark
		sign_mi.add_child(l)
