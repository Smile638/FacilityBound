class_name ScentTrail
extends MultiMeshInstance3D
## ScentTrail node in Game.tscn. The survivor drops scent points; they decay after
## rules.scent_max_age seconds. The hunter (AI or player) smells the freshest one in range.
## Drawn (glowing floor dots, MultiMesh) only for a human hunter, spectators and reveal-all.

@export var rules: GameRules = preload("res://balance/game_rules.tres")
@export var redraw_interval := 0.2
@export var dot_height := 0.05

var points: Array[Vector3] = []  # x, z, time
var world: Node = null
var _redraw_acc := 0.0


func _ready() -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	var sphere := SphereMesh.new()
	sphere.radius = rules.scent_dot_radius
	sphere.height = rules.scent_dot_radius * 2.0
	sphere.radial_segments = 8
	sphere.rings = 4
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sphere.material = mat
	mm.mesh = sphere
	mm.instance_count = rules.scent_max_nodes
	mm.visible_instance_count = 0
	multimesh = mm
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func drop(pos: Vector3, t: float) -> void:
	points.append(Vector3(pos.x, pos.z, t))
	while points.size() > rules.scent_max_nodes:
		points.pop_front()


func freshest_near(pos: Vector3, radius: float, now: float, max_age: float) -> Dictionary:
	var best := {}
	var best_t := -INF
	var r2 := radius * radius
	var p2 := Vector2(pos.x, pos.z)
	for i in range(points.size() - 1, -1, -1):
		var p: Vector3 = points[i]
		var age := now - p.z
		if age > minf(max_age, rules.scent_max_age):
			break  # points are time-ordered
		if p.z > best_t and p2.distance_squared_to(Vector2(p.x, p.y)) <= r2:
			best_t = p.z
			best = {"pos": Vector3(p.x, 0.0, p.y), "age": age}
	return best


func _process(delta: float) -> void:
	if world == null:
		return
	var now: float = world.time
	while not points.is_empty() and now - points[0].z > rules.scent_max_age:
		points.pop_front()
	_redraw_acc += delta
	if _redraw_acc >= redraw_interval:
		_redraw_acc = 0.0
		_redraw(now)


func _redraw(now: float) -> void:
	var mm := multimesh
	if not (Game.player_is_hunter() or Game.is_spectate() or Game.reveal_all):
		mm.visible_instance_count = 0
		return
	var origin := Vector2.INF
	if Game.player_is_hunter() and world.hunter:
		origin = Vector2(world.hunter.global_position.x, world.hunter.global_position.z)
	var smell_r: float = world.hunter.stats.smell_range * rules.scent_view_range_factor if world.hunter else 0.0
	var n := 0
	for p in points:
		var pos := Vector2(p.x, p.y)
		if origin != Vector2.INF and not Game.reveal_all and pos.distance_to(origin) > smell_r:
			continue
		var fresh := 1.0 - (now - p.z) / rules.scent_max_age
		var c := rules.scent_color
		c.a = clampf(fresh, 0.0, 1.0) * 0.8
		mm.set_instance_transform(n, Transform3D(Basis(), Vector3(p.x, dot_height, p.y)))
		mm.set_instance_color(n, c)
		n += 1
		if n >= mm.instance_count:
			break
	mm.visible_instance_count = n
