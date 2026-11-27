extends MeshInstance3D
## DebugOverlay in Game.tscn: draws AI paths and goals (ImmediateMesh lines) when
## Game.debug_ai is on (console: ai_debug).

@export var hunter_color := Color(1, 0.3, 0.3, 0.9)
@export var survivor_color := Color(1, 0.9, 0.3, 0.9)
@export var line_height := 0.3
@export var goal_marker_size := 0.6

@onready var world: World = get_parent()
var _im := ImmediateMesh.new()


func _ready() -> void:
	mesh = _im
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.no_depth_test = true
	material_override = mat
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _process(_delta: float) -> void:
	_im.clear_surfaces()
	if not Game.debug_ai or world == null or world.hunter == null:
		return
	var up := Vector3(0, line_height, 0)
	_im.surface_begin(Mesh.PRIMITIVE_LINES)
	var any := false
	for pair in [[world.hunter, hunter_color], [world.survivor, survivor_color]]:
		var a: Actor = pair[0]
		var col: Color = pair[1]
		var prev := a.global_position
		for i in range(a.path_idx, a.path.size()):
			_line(prev + up, a.path[i] + up, col)
			prev = a.path[i]
			any = true
		if a.brain and a.brain.goal_target != Vector3.INF:
			var g: Vector3 = a.brain.goal_target + up
			var s := goal_marker_size
			_line(g + Vector3(-s, 0, -s), g + Vector3(s, 0, s), col)
			_line(g + Vector3(-s, 0, s), g + Vector3(s, 0, -s), col)
			_line(g, g + Vector3(0, s * 4.0, 0), col)
			any = true
	if not any:
		_line(Vector3.ZERO, Vector3.ZERO, Color.TRANSPARENT)
	_im.surface_end()


func _line(a: Vector3, b: Vector3, c: Color) -> void:
	_im.surface_set_color(c)
	_im.surface_add_vertex(a)
	_im.surface_set_color(c)
	_im.surface_add_vertex(b)
